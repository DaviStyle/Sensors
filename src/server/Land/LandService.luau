--[[
	LandService
	Buying land and the 5-hour bidding. Lives in ServerScriptService.Server.Land.LandService.

	How it works:
	1. Mark: a player picks a free area and pays its listed price (from LandGrid). The KTs are held,
	   and the land is "Marked" for 5 hours (2 minutes when testing in Studio).
	   Nobody is notified: other players only find out by coming across the orange land.
	2. Bid: anyone else can bid at least 5% more. Their KTs are held and the previous top bidder gets
	   theirs back straight away. A bid in the last 5 minutes pushes the end back to 5 minutes.
	3. Finish: when time runs out the top bidder owns the land.
	4. The 2% reward: if the top bidder isn't the first bidder, the game owes the first bidder 2% of
	   the listed price. They choose:
	     - "Take KTs": the game pays them the KTs, or
	     - "Ask for a share": the owner is asked. If the owner accepts, the first bidder gets a 2%
	       share of the land (not KTs). If the owner refuses, or doesn't answer in time, the game
	       pays the KTs instead, so the first bidder never ends up with nothing.

	Everything is checked here on the server. Players' devices only ask; they can't decide.

	All claims in a block are saved together in one record ("LandClaims_v1", key "<region>/<block>"),
	so two servers can never sell the same square twice: Store.update re-checks for overlaps
	against the latest saved copy before every change.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)
local LandClaims = require(ReplicatedStorage.Shared.LandClaims)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local CrossServer = require(script.Parent.Parent.Data.CrossServer)
local Store = require(script.Parent.Parent.Data.Store)
local WalletService = require(script.Parent.Parent.Economy.WalletService)
local ClaimVisuals = require(script.Parent.ClaimVisuals)

local LandService = {}

local CLAIMS = "LandClaims_v1"
local BLOCK_KEY = `{CityLayout.REGION_ID}/{CityLayout.BLOCK_ID}`
local CHANGED_TOPIC = "LandChanged"
local REFRESH_SECONDS = 20 -- re-read saved claims this often, in case a message was missed
local REQUEST_COOLDOWN = 1 -- seconds between land requests from one player

type Bid = {
	userId: number,
	name: string,
	amount: number,
	kts: number,
	starter: number,
}

-- The latest saved copy of this block's claims that this server has seen
local block: { claims: { [string]: any } } = { claims = {} }
local blockText = "" -- the last saved data we drew, to skip redrawing when nothing changed
local lastRequest: { [Player]: number } = {}

local function auctionSeconds(): number
	if RunService:IsStudio() then
		return Config.Land.STUDIO_AUCTION_SECONDS
	end
	return Config.Land.AUCTION_DURATION_SECONDS
end

local function lateBidSeconds(): number
	if RunService:IsStudio() then
		return 20
	end
	return Config.Land.LATE_BID_EXTENSION_SECONDS
end

local function use(doc: any)
	local text = HttpService:JSONEncode(doc or {})
	if text == blockText then
		return
	end
	blockText = text
	block = doc or { claims = {} }
	ClaimVisuals.render(block.claims)
end

local function changed(doc: any)
	use(doc)
	CrossServer.publish(CHANGED_TOPIC, { block = BLOCK_KEY })
end

local function reload()
	local ok, doc = Store.get(CLAIMS, BLOCK_KEY)
	if ok then
		use(doc)
	end
end

local function refund(bid: Bid, reason: string)
	WalletService.give(bid.userId, { kts = bid.kts, starter = bid.starter }, reason)
end

local function isWholeNumber(value: any): boolean
	return type(value) == "number" and value == value and math.floor(value) == value
end

local function tooSoon(player: Player): boolean
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < REQUEST_COOLDOWN then
		return true
	end
	lastRequest[player] = now
	return false
end

-- Step 1: mark a free area by paying its listed price.
local function markLand(player: Player, rect: any): (boolean, string)
	if type(rect) ~= "table" then
		return false, "Something went wrong. Try again."
	end
	for _, field in { "minX", "minZ", "maxX", "maxZ" } do
		if not isWholeNumber(rect[field]) then
			return false, "Something went wrong. Try again."
		end
	end
	local selection = LandGrid.selectionFromCorners(rect.minX, rect.minZ, rect.maxX, rect.maxZ)
	local valid, problem = LandGrid.validateSelection(selection)
	if not valid then
		return false, problem :: string
	end
	if LandClaims.findOverlap(block.claims, selection) then
		return false, "Part of this land is already claimed."
	end

	local price = LandGrid.selectionPrice(selection)
	local paid, spend = WalletService.payForLand(player.UserId, price)
	if not paid or not spend then
		return false, `You need {LandGrid.formatKTs(price)} to mark this land.`
	end

	local bid: Bid = {
		userId = player.UserId,
		name = player.DisplayName,
		amount = price,
		kts = spend.kts,
		starter = spend.starter,
	}
	local id = HttpService:GenerateGUID(false)
	local now = os.time()
	local added = false
	local ok, doc = Store.update(CLAIMS, BLOCK_KEY, function(old)
		local current = old or { claims = {} }
		added = false
		if LandClaims.findOverlap(current.claims, selection) then
			return nil
		end
		current.claims[id] = {
			id = id,
			minX = selection.minX,
			minZ = selection.minZ,
			maxX = selection.maxX,
			maxZ = selection.maxZ,
			status = "Marked",
			listPrice = price,
			startedAt = now,
			endsAt = now + auctionSeconds(),
			firstBid = bid,
			topBid = bid,
			bidCount = 1,
		}
		added = true
		return current
	end)

	if not (ok and added) then
		refund(bid, "land mark didn't go through")
		reload()
		return false, "Someone claimed part of this land just now. Your KTs were returned."
	end
	changed(doc)
	print(
		`[Land] {player.Name} marked {selection.maxX - selection.minX + 1}x{selection.maxZ - selection.minZ + 1} squares for {price} KTs`
	)
	return true, `Marked for {LandGrid.formatKTs(price)}! If nobody outbids you, it's yours when bidding ends.`
end

-- Step 2: outbid the current top bidder.
local function placeBid(player: Player, claimId: any, amount: any): (boolean, string)
	if type(claimId) ~= "string" or not isWholeNumber(amount) then
		return false, "Something went wrong. Try again."
	end
	local claim = block.claims[claimId]
	if not claim or claim.status ~= "Marked" or os.time() >= claim.endsAt then
		return false, "Bidding on this land has closed."
	end
	if claim.topBid.userId == player.UserId then
		return false, "You're already the top bidder."
	end
	local minimum = LandClaims.minNextBid(claim.topBid.amount)
	if amount < minimum then
		return false, `Your bid must be at least {LandGrid.formatKTs(minimum)}.`
	end

	local paid, spend = WalletService.payForLand(player.UserId, amount)
	if not paid or not spend then
		return false, `You don't have {LandGrid.formatKTs(amount)}.`
	end

	local bid: Bid = {
		userId = player.UserId,
		name = player.DisplayName,
		amount = amount,
		kts = spend.kts,
		starter = spend.starter,
	}
	local accepted = false
	local outbid: Bid? = nil
	local ok, doc = Store.update(CLAIMS, BLOCK_KEY, function(old)
		accepted = false
		outbid = nil
		local current = old or { claims = {} }
		local latest = current.claims[claimId]
		local now = os.time()
		if not latest or latest.status ~= "Marked" or now >= latest.endsAt then
			return nil
		end
		if latest.topBid.userId == bid.userId or bid.amount < LandClaims.minNextBid(latest.topBid.amount) then
			return nil
		end
		outbid = latest.topBid
		latest.topBid = bid
		latest.bidCount += 1
		if latest.endsAt - now < lateBidSeconds() then
			latest.endsAt = now + lateBidSeconds()
		end
		accepted = true
		return current
	end)

	if not (ok and accepted) then
		refund(bid, "bid didn't go through")
		reload()
		return false, "Someone else bid just before you. Your KTs were returned, so check the new price."
	end
	if outbid then
		refund(outbid, "outbid on land")
	end
	changed(doc)
	print(`[Land] {player.Name} bid {amount} KTs on {claimId}`)
	return true, `You're the top bidder at {LandGrid.formatKTs(amount)}!`
end

-- Step 3: hand over land whose bidding time is up. Safe to run on every server at once:
-- only the server whose save actually made the change pays out.
local function settle(claimId: string)
	local ticket = HttpService:GenerateGUID(false)
	local ok, doc = Store.update(CLAIMS, BLOCK_KEY, function(old)
		local current = old
		local claim = current and current.claims[claimId]
		if not claim or claim.status ~= "Marked" or os.time() < claim.endsAt then
			return nil
		end
		claim.status = "Owned"
		claim.access = "Open" -- the owner can change this to "Visit" or "Private"
		claim.guests = {}
		claim.ownerUserId = claim.topBid.userId
		claim.ownerName = claim.topBid.name
		claim.settledAt = os.time()
		claim.settleTicket = ticket
		if claim.firstBid.userId ~= claim.topBid.userId then
			claim.reward = {
				userId = claim.firstBid.userId,
				name = claim.firstBid.name,
				amount = math.floor(claim.listPrice * Config.Land.FIRST_BIDDER_REWARD),
				percent = math.floor(Config.Land.FIRST_BIDDER_REWARD * 100 + 0.5),
				status = "Choosing", -- then "AskingOwner", and finally "PaidKTs" or "ShareGranted"
			}
		end
		return current
	end)
	if not ok or not doc then
		return
	end
	local claim = doc.claims[claimId]
	if not claim or claim.settleTicket ~= ticket then
		return -- another server finished it
	end

	WalletService.addPlot(claim.ownerUserId)
	print(`[Land] {claimId} now belongs to {claim.ownerName} for {claim.topBid.amount} KTs`)
	changed(doc)
end

local function ownerAnswerSeconds(): number
	if RunService:IsStudio() then
		return 60
	end
	return Config.Land.OWNER_ANSWER_SECONDS
end

--[[
	Move a claim's 2% reward from one status to the next. `allowed` checks the latest saved claim
	(the player's role, the current status). Only the server whose save made the change acts on it,
	so KTs are never paid twice. Returns the claim after the change, or nil if nothing changed.
]]
local function moveReward(claimId: string, toStatus: string, allowed: (any) -> boolean, extra: ((any) -> ())?): any
	local ticket = HttpService:GenerateGUID(false)
	local ok, doc = Store.update(CLAIMS, BLOCK_KEY, function(old)
		local claim = old and old.claims[claimId]
		if not claim or not claim.reward or not allowed(claim) then
			return nil
		end
		claim.reward.status = toStatus
		claim.reward.ticket = ticket
		if extra then
			extra(claim)
		end
		return old
	end)
	if not ok or not doc then
		return nil
	end
	local claim = doc.claims[claimId]
	if not claim or claim.reward.ticket ~= ticket then
		return nil
	end
	changed(doc)
	return claim
end

local function payRewardKTs(claim: any, why: string)
	WalletService.give(claim.reward.userId, { kts = claim.reward.amount, starter = 0 }, why)
end

-- The first bidder or the owner answers the 2% question.
local function answerReward(player: Player, claimId: any, choice: any): (boolean, string)
	if type(claimId) ~= "string" or type(choice) ~= "string" then
		return false, "Something went wrong. Try again."
	end
	local userId = player.UserId
	local function isFirstBidder(claim)
		return claim.reward.userId == userId and claim.reward.status == "Choosing"
	end
	local function isOwnerBeingAsked(claim)
		return claim.ownerUserId == userId and claim.reward.status == "AskingOwner"
	end

	if choice == "TakeKTs" then
		local claim = moveReward(claimId, "PaidKTs", isFirstBidder)
		if not claim then
			return false, "This has already been answered."
		end
		payRewardKTs(claim, "2% reward for finding the land first")
		return true, `{LandGrid.formatKTs(claim.reward.amount)} added to your wallet.`
	elseif choice == "AskShare" then
		local claim = moveReward(claimId, "AskingOwner", isFirstBidder, function(latest)
			latest.reward.askedAt = os.time()
		end)
		if not claim then
			return false, "This has already been answered."
		end
		return true, `Asked {claim.ownerName}. If they say no, you get the KTs instead.`
	elseif choice == "AcceptShare" then
		local claim = moveReward(claimId, "ShareGranted", isOwnerBeingAsked, function(latest)
			latest.shares = latest.shares or {}
			table.insert(latest.shares, {
				userId = latest.reward.userId,
				name = latest.reward.name,
				percent = latest.reward.percent,
			})
		end)
		if not claim then
			return false, "This has already been answered."
		end
		return true, `{claim.reward.name} now has a {claim.reward.percent}% share of your land.`
	elseif choice == "RefuseShare" then
		local claim = moveReward(claimId, "PaidKTs", isOwnerBeingAsked)
		if not claim then
			return false, "This has already been answered."
		end
		payRewardKTs(claim, "2% reward (owner said no to a share)")
		return true, `OK. The game pays {claim.reward.name} the KTs instead.`
	end
	return false, "Something went wrong. Try again."
end

local function settleFinished()
	local now = os.time()
	for id, claim in block.claims do
		if claim.status == "Marked" and now >= claim.endsAt then
			settle(id)
		end
		-- An owner who doesn't answer in time counts as "no": the first bidder gets the KTs.
		local reward = claim.reward
		if reward and reward.status == "AskingOwner" and now - (reward.askedAt or now) >= ownerAnswerSeconds() then
			local paid = moveReward(id, "PaidKTs", function(latest)
				return latest.reward.status == "AskingOwner"
					and os.time() - (latest.reward.askedAt or 0) >= ownerAnswerSeconds()
			end)
			if paid then
				payRewardKTs(paid, "2% reward (owner didn't answer in time)")
			end
		end
	end
end

local function makeRemote(name: string): RemoteFunction
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end
	local remote = Instance.new("RemoteFunction")
	remote.Name = name
	remote.Parent = folder
	return remote
end

--[[
	Change one claim and save it. `transform` gets the latest saved claim and returns nil to go
	ahead, or a reason to refuse. Returns ok plus the reason or the changed claim. Used by
	LandAccess for access levels and guest lists.
]]
function LandService.changeClaim(claimId: string, transform: (any) -> string?): (boolean, any)
	local refusedFor: string? = nil
	local ok, doc = Store.update(CLAIMS, BLOCK_KEY, function(old)
		local claim = old and old.claims[claimId]
		if not claim then
			refusedFor = "That land doesn't exist any more."
			return nil
		end
		refusedFor = transform(claim)
		if refusedFor then
			return nil
		end
		return old
	end)
	if not ok or not doc then
		return false, refusedFor or "Couldn't save that. Try again."
	end
	changed(doc)
	return true, doc.claims[claimId]
end

-- Every claim in this block, as last saved. Read-only: change claims through this service.
function LandService.getClaims(): { [string]: any }
	return block.claims
end

-- Exposed so the land rules can be tested from Studio without a second real player.
LandService.markLand = markLand
LandService.placeBid = placeBid
LandService.settleFinished = settleFinished
LandService.answerReward = answerReward

function LandService.start()
	ClaimVisuals.render({}) -- makes the Claims folder right away, even if loading is slow
	reload()

	makeRemote("MarkLand").OnServerInvoke = function(player, rect)
		if tooSoon(player) then
			return false, "Slow down a little."
		end
		return markLand(player, rect)
	end
	makeRemote("PlaceBid").OnServerInvoke = function(player, claimId, amount)
		if tooSoon(player) then
			return false, "Slow down a little."
		end
		return placeBid(player, claimId, amount)
	end
	makeRemote("AnswerReward").OnServerInvoke = function(player, claimId, choice)
		if tooSoon(player) then
			return false, "Slow down a little."
		end
		return answerReward(player, claimId, choice)
	end

	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)

	CrossServer.subscribe(CHANGED_TOPIC, function(data)
		if data.block == BLOCK_KEY then
			reload()
		end
	end)

	-- Countdown labels every few seconds; re-read and finish auctions every REFRESH_SECONDS.
	task.spawn(function()
		local sinceReload = 0
		while true do
			task.wait(5)
			sinceReload += 5
			if sinceReload >= REFRESH_SECONDS then
				sinceReload = 0
				reload()
			end
			settleFinished()
			ClaimVisuals.refreshLabels(block.claims)
		end
	end)
end

return LandService
