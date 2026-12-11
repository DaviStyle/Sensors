--[[
	LandOffers
	Players can offer to buy land someone already owns. Lives in
	ServerScriptService.Server.Land.LandOffers.

	The deal is only between the buyer and the owner: the buyer names a price, the owner accepts or
	refuses, and the owner gets all of it (the game takes nothing).

	- Making an offer holds the buyer's KTs (normal KTs only, starter KTs are for new land). That way
	  the owner can accept any time, even when the buyer is offline. One offer per buyer per land;
	  a new offer replaces the old one (only the difference is held or given back).
	- The buyer can take their offer back, and the owner can refuse it. Either way the KTs go back.
	- When the owner accepts, the land, its buildings and businesses go to the buyer. Spots already
	  sold stay with their owners, spots still for sale are taken down, the guest list and passes are
	  cleared, the land goes back to Open, and every other offer is paid back.
	- Offer amounts are private: they're sent only to the owner and the buyer (GetLandOffers), never
	  put on the land for everyone to see.

	Saved on the claim as offers = { [userId] = { name, amount, at } }.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local BuildService = require(script.Parent.Parent.Building.BuildService)
local WalletService = require(script.Parent.Parent.Economy.WalletService)
local LandService = require(script.Parent.LandService)

local LandOffers = {}

local MAX_OFFERS = 20 -- open offers on one piece of land
local MAX_AMOUNT = 100000000

local function tell(userId: number, kind: string, data: any?)
	local player = Players:GetPlayerByUserId(userId)
	local event = ReplicatedStorage:FindFirstChild("Remotes")
		and ReplicatedStorage.Remotes:FindFirstChild("LandAccessEvent")
	if player and event then
		(event :: RemoteEvent):FireClient(player, kind, data)
	end
end

local function count(list: { [any]: any }?): number
	local n = 0
	for _ in list or {} do
		n += 1
	end
	return n
end

local function refund(userId: number, amount: number, why: string)
	WalletService.give(userId, { kts = amount, starter = 0 }, why)
end

local function landName(claim: any): string
	return `{claim.ownerName}'s land`
end

local function makeOffer(player: Player, claimId: any, amount: any): (boolean, string)
	if type(claimId) ~= "string" then
		return false, "Something went wrong. Try again."
	end
	if type(amount) ~= "number" or amount ~= math.floor(amount) or amount < 1 or amount > MAX_AMOUNT then
		return false, "Type a price in whole KTs."
	end
	local claim = LandService.getClaims()[claimId]
	if not claim or claim.status ~= "Owned" then
		return false, "You can only make offers on land someone owns."
	end
	if claim.ownerUserId == player.UserId then
		return false, "This is your own land."
	end
	-- Hold only the difference when changing an offer: more KTs if it went up, some back if down.
	local key = tostring(player.UserId)
	local previous = claim.offers and claim.offers[key]
	local held = if previous then previous.amount else 0
	local extra = amount - held
	if extra > 0 and not WalletService.spend(player.UserId, extra, `offer for land {claimId}`) then
		return false, `You need {LandGrid.formatKTs(extra)} more (starter KTs are only for new land).`
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		if latest.status ~= "Owned" or latest.ownerUserId == player.UserId then
			return "That land can't be bought right now."
		end
		latest.offers = latest.offers or {}
		local current = latest.offers[key]
		if (if current then current.amount else 0) ~= held then
			return "Your offer just changed. Try again."
		end
		if not current and count(latest.offers) >= MAX_OFFERS then
			return "This land has too many offers right now. Try again later."
		end
		latest.offers[key] = { name = player.DisplayName, amount = amount, at = os.time() }
		return nil
	end)
	if not ok then
		if extra > 0 then
			refund(player.UserId, extra, "refund, offer not made")
		end
		return false, result
	end
	if extra < 0 then
		refund(player.UserId, -extra, "refund, offer lowered")
	end
	tell(
		result.ownerUserId,
		"Notice",
		`{player.DisplayName} offered {LandGrid.formatKTs(amount)} for your land! Answer in Who can come in.`
	)
	tell(result.ownerUserId, "Offers")
	return true, `Offer sent: {LandGrid.formatKTs(amount)}. Your KTs are held until {result.ownerName} answers.`
end

-- Take an offer off the land, as the buyer (taking it back) or as the owner (refusing it).
local function removeOffer(claimId: string, buyerId: number, byOwnerId: number?): (boolean, any)
	local key = tostring(buyerId)
	local removed: any = nil
	local ok, result = LandService.changeClaim(claimId, function(latest)
		removed = latest.offers and latest.offers[key]
		if not removed then
			return "That offer is gone."
		end
		if byOwnerId and latest.ownerUserId ~= byOwnerId then
			return "You can only answer offers on your own land."
		end
		latest.offers[key] = nil
		return nil
	end)
	if not ok then
		return false, result
	end
	refund(buyerId, removed.amount, "refund, offer ended")
	return true, result
end

local function withdrawOffer(player: Player, claimId: any): (boolean, string)
	if type(claimId) ~= "string" then
		return false, "Something went wrong. Try again."
	end
	local ok, result = removeOffer(claimId, player.UserId, nil)
	if not ok then
		return false, result
	end
	tell(result.ownerUserId, "Offers")
	return true, "Offer taken back. Your KTs are back in your wallet."
end

local function acceptOffer(player: Player, claimId: string, buyerId: number): (boolean, string)
	local key = tostring(buyerId)
	local offer: any = nil
	local others: { [string]: any } = {}
	local ok, result = LandService.changeClaim(claimId, function(latest)
		offer = nil
		others = {}
		if latest.ownerUserId ~= player.UserId then
			return "You can only answer offers on your own land."
		end
		offer = latest.offers and latest.offers[key]
		if not offer then
			return "That offer was taken back."
		end
		for otherKey, other in latest.offers do
			if otherKey ~= key then
				others[otherKey] = other
			end
		end
		latest.offers = {}
		latest.ownerUserId = buyerId
		latest.ownerName = offer.name
		latest.access = "Open"
		latest.guests = {}
		latest.buildingGuests = {}
		for spotId, spot in latest.spots or {} do
			if spot.status ~= "Sold" then
				latest.spots[spotId] = nil
			end
		end
		latest.lastSale = { fromUserId = player.UserId, amount = offer.amount, at = os.time() }
		return nil
	end)
	if not ok then
		return false, result
	end
	-- A sale between players: the seller gets the full price.
	WalletService.give(player.UserId, { kts = offer.amount, starter = 0 }, `sold land {claimId}`)
	for otherKey, other in others do
		local otherId = tonumber(otherKey) :: number
		refund(otherId, other.amount, "refund, land sold to someone else")
		tell(otherId, "Notice", `{player.DisplayName} sold their land to someone else. Your KTs are back.`)
	end
	BuildService.handOver(claimId, player.UserId, buyerId)
	WalletService.removePlot(player.UserId)
	WalletService.addPlot(buyerId)
	tell(buyerId, "Notice", `{player.DisplayName} accepted your offer! The land is yours.`)
	tell(buyerId, "Offers")
	print(`[Land] {claimId} sold by {player.Name} to {offer.name} for {offer.amount} KTs`)
	return true, `Sold to {offer.name} for {LandGrid.formatKTs(offer.amount)}!`
end

local function answerOffer(player: Player, claimId: any, buyerId: any, accept: any): (boolean, string)
	if type(claimId) ~= "string" or type(buyerId) ~= "number" or type(accept) ~= "boolean" then
		return false, "Something went wrong. Try again."
	end
	if accept then
		return acceptOffer(player, claimId, buyerId)
	end
	local ok, result = removeOffer(claimId, buyerId, player.UserId)
	if not ok then
		return false, result
	end
	tell(buyerId, "Notice", `{player.DisplayName} said no to your offer. Your KTs are back.`)
	tell(buyerId, "Offers")
	return true, "Offer refused. Their KTs went back to them."
end

--[[
	The offers a player can see: offers on their land ("received"), and their own offers on other
	people's land ("made").
]]
local function getOffers(player: Player): any
	local received, made = {}, {}
	local key = tostring(player.UserId)
	for claimId, claim in LandService.getClaims() do
		if claim.status == "Owned" then
			for buyerKey, offer in claim.offers or {} do
				if claim.ownerUserId == player.UserId then
					table.insert(received, {
						claimId = claimId,
						userId = tonumber(buyerKey),
						name = offer.name,
						amount = offer.amount,
					})
				elseif buyerKey == key then
					table.insert(made, { claimId = claimId, land = landName(claim), amount = offer.amount })
				end
			end
		end
	end
	table.sort(received, function(a, b)
		return a.amount > b.amount
	end)
	return { received = received, made = made }
end

LandOffers.makeOffer = makeOffer
LandOffers.withdrawOffer = withdrawOffer
LandOffers.answerOffer = answerOffer
LandOffers.getOffers = getOffers

function LandOffers.start(guarded: (any) -> any)
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local function makeRemote(name: string): RemoteFunction
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.Parent = remotes
		return remote
	end
	makeRemote("MakeLandOffer").OnServerInvoke = guarded(makeOffer)
	makeRemote("WithdrawLandOffer").OnServerInvoke = guarded(withdrawOffer)
	makeRemote("AnswerLandOffer").OnServerInvoke = guarded(answerOffer)
	makeRemote("GetLandOffers").OnServerInvoke = getOffers
end

return LandOffers
