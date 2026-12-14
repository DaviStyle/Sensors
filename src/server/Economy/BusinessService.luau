--[[
	BusinessService
	Runs every business in the city. Lives in ServerScriptService.Server.Economy.BusinessService.
	The rules (kinds, prices, how visitors choose) are in ReplicatedStorage.Shared.BusinessRules.

	- A business exists while its counter (ticket booth, shop counter, workbench) stands on owned
	  land. One business of each kind per piece of land.
	- Every round, city visitors are shared out between businesses (cheaper and better ones get
	  more). Their money waits at the business until the owner collects it. Rounds that were missed
	  while no server was running are paid when one starts again (up to 12 hours).
	- Real players can buy at the counter (a "Buy" prompt). Starter KTs can't be used for that.
	  A snack bought at a shop goes into the buyer's food bag (FoodService), so hungry players
	  come to shops.
	- The game keeps 10% of every sale.
	Each business is shown to players as a Folder in ReplicatedStorage.Businesses with attributes:
		Kind, ClaimId, OwnerUserId, OwnerName, Price, Quality, Visitors (per round), Waiting
		(KTs ready to collect), X, Z (where its counter is)

	Saved in Businesses_v1 under the block key:
		{ lastRound, gameKept, businesses = { [businessId] = { price, waiting, carry, earned } } }
	A businessId is "<claimId>/<kind>", or "<claimId>:<spotId>/<kind>" on a spot someone bought.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local BusinessRules = require(ReplicatedStorage.Shared.BusinessRules)
local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local LandAccessRules = require(ReplicatedStorage.Shared.LandAccessRules)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local BuildService = require(script.Parent.Parent.Building.BuildService)
local CrossServer = require(script.Parent.Parent.Data.CrossServer)
local Store = require(script.Parent.Parent.Data.Store)
local FoodService = require(script.Parent.Parent.Food.FoodService)
local LandService = require(script.Parent.Parent.Land.LandService)
local WalletService = require(script.Parent.WalletService)

local BusinessService = {}

local BUSINESSES = "Businesses_v1"
local BLOCK_KEY = `{CityLayout.REGION_ID}/{CityLayout.BLOCK_ID}`
local CHANGED_TOPIC = "BusinessesChanged"
local CHECK_SECONDS = 5

export type Business = {
	id: string,
	kind: BusinessRules.Kind,
	claim: any,
	ownerUserId: number, -- the land owner, or whoever bought the spot it stands on
	ownerName: string,
	spot: any?, -- the spot it stands on, if any
	quality: number,
	counterId: string, -- the ready-made item that is its counter
	position: Vector3, -- middle of the counter's square(s), on the ground
}

local saved: any = { businesses = {} }
local folder: Folder
local event: RemoteEvent
local lastRequest: { [Player]: number } = {}

local function roundSeconds(): number
	return if RunService:IsStudio() then BusinessRules.STUDIO_ROUND_SECONDS else BusinessRules.ROUND_SECONDS
end

local function fire(player: Player, kind: string, data: any)
	if event then
		event:FireClient(player, kind, data)
	end
end

--[[
	Who an item on a claim belongs to, as a "place": the land owner's land, or a spot someone
	bought on it. Returns the place key ("<claimId>" or "<claimId>:<spotId>"), owner id and name.
]]
local function placeOf(claim: any, item: any): (string?, number?, string?, any)
	if item.ownerUserId == claim.ownerUserId then
		return claim.id, claim.ownerUserId, claim.ownerName, nil
	end
	for spotId, spot in claim.spots or {} do
		if
			spot.status == "Sold"
			and spot.ownerUserId == item.ownerUserId
			and item.x >= spot.minX
			and item.x <= spot.maxX
			and item.z >= spot.minZ
			and item.z <= spot.maxZ
		then
			return `{claim.id}:{spotId}`, spot.ownerUserId, spot.ownerName, spot
		end
	end
	return nil, nil, nil, nil
end

-- Every business standing in the city right now, worked out from what is built on owned land
-- (and on spots players bought).
local function current(): { [string]: Business }
	local claims = LandService.getClaims()
	local items = BuildService.getItems()
	-- How many of each item stand in each place
	local counts: { [string]: { [string]: number } } = {}
	local ids = {}
	for id, item in items do
		local claim = claims[item.claimId]
		local place = claim and claim.status == "Owned" and placeOf(claim, item)
		if place then
			table.insert(ids, id)
			counts[place] = counts[place] or {}
			counts[place][item.kind] = (counts[place][item.kind] or 0) + 1
		end
	end
	table.sort(ids) -- so the same counter is picked every time
	local found: { [string]: Business } = {}
	for _, id in ids do
		local item = items[id]
		local kind = BusinessRules.kindForCounter(item.kind)
		local claim = claims[item.claimId]
		if kind then
			local place, ownerUserId, ownerName, spot = placeOf(claim, item)
			local businessId = `{place}/{kind.id}`
			if place and not found[businessId] then
				local w, d = BuildCatalog.footprint(item.kind, item.rot)
				local origin = LandGrid.ORIGIN
				found[businessId] = {
					id = businessId,
					kind = kind,
					claim = claim,
					ownerUserId = ownerUserId :: number,
					ownerName = ownerName :: string,
					spot = spot,
					quality = BusinessRules.quality(kind, counts[place :: string]),
					counterId = id,
					position = Vector3.new(
						origin.X + (item.x - 1 + w / 2) * LandGrid.CELL_SIZE,
						origin.Y,
						origin.Z + (item.z - 1 + d / 2) * LandGrid.CELL_SIZE
					),
				}
			end
		end
	end
	return found
end

local function priceOf(doc: any, business: Business): number
	local entry = doc.businesses[business.id]
	local price = entry and entry.price
	return if BusinessRules.validPrice(business.kind, price) then price else business.kind.fairPrice
end

local function entryOf(doc: any, businessId: string): any
	doc.businesses[businessId] = doc.businesses[businessId] or { waiting = 0, carry = 0, earned = 0 }
	return doc.businesses[businessId]
end

-- Visitors each business gets per round right now.
local function visitorsNow(doc: any, businesses: { [string]: Business }): { [string]: number }
	local result = {}
	for _, kind in BusinessRules.KINDS do
		local list, ids = {}, {}
		for id, business in businesses do
			if business.kind == kind then
				table.insert(list, { price = priceOf(doc, business), quality = business.quality })
				table.insert(ids, id)
			end
		end
		local visitors = BusinessRules.shareVisitors(kind, list)
		for i, id in ids do
			result[id] = visitors[i]
		end
	end
	return result
end

-- The "Buy" prompt on a business's counter.
local function updatePrompt(business: Business, price: number)
	local model = BuildService.modelOf(business.counterId)
	local counter = model and model:FindFirstChild("Counter", true)
	if not counter or not counter:IsA("BasePart") then
		return
	end
	local prompt = counter:FindFirstChild("BuyPrompt") :: ProximityPrompt?
	if not prompt then
		local newPrompt = Instance.new("ProximityPrompt")
		newPrompt.Name = "BuyPrompt"
		newPrompt.HoldDuration = 0.4
		newPrompt.MaxActivationDistance = 12
		newPrompt.RequiresLineOfSight = false
		newPrompt:SetAttribute("BusinessId", business.id)
		newPrompt.Parent = counter
		prompt = newPrompt
		newPrompt.Triggered:Connect(function(player)
			BusinessService.buy(player, newPrompt:GetAttribute("BusinessId"))
		end)
	end
	local p = prompt :: ProximityPrompt
	p:SetAttribute("BusinessId", business.id)
	p.ActionText = `Buy a {business.kind.product} ({LandGrid.formatKTs(price)})`
	p.ObjectText = `{business.ownerName}'s {business.kind.name}`
end

-- Show every business to players (ReplicatedStorage.Businesses) and keep the Buy prompts right.
local function publish()
	if not folder then
		return -- not started (only happens in tests)
	end
	local businesses = current()
	local visitors = visitorsNow(saved, businesses)
	for id, business in businesses do
		local name = HttpService:UrlEncode(id)
		local info = folder:FindFirstChild(name) or Instance.new("Folder")
		local entry = saved.businesses[id] or {}
		local price = priceOf(saved, business)
		info.Name = name
		info:SetAttribute("BusinessId", id)
		info:SetAttribute("Kind", business.kind.id)
		info:SetAttribute("ClaimId", business.claim.id)
		info:SetAttribute("OwnerUserId", business.ownerUserId)
		info:SetAttribute("OwnerName", business.ownerName)
		info:SetAttribute("PrivateSpot", business.spot ~= nil and business.spot.access ~= "Open")
		info:SetAttribute("Price", price)
		info:SetAttribute("Quality", math.floor(business.quality * 100 + 0.5) / 100)
		info:SetAttribute("Visitors", math.floor(visitors[id] * 100 + 0.5) / 100)
		info:SetAttribute("Waiting", entry.waiting or 0)
		info:SetAttribute("Earned", entry.earned or 0)
		info:SetAttribute("X", business.position.X)
		info:SetAttribute("Z", business.position.Z)
		info.Parent = folder
		updatePrompt(business, price)
	end
	for _, info in folder:GetChildren() do
		if not businesses[info:GetAttribute("BusinessId")] then
			info:Destroy()
		end
	end
end

local function use(doc: any)
	saved = doc or { businesses = {} }
	saved.businesses = saved.businesses or {}
	publish()
end

local function reload()
	local ok, doc = Store.get(BUSINESSES, BLOCK_KEY)
	if ok then
		use(doc)
	end
end

-- Change the saved doc. `transform` returns nil to save, or a reason to cancel.
local function save(transform: (any) -> string?): (boolean, string?)
	local reason: string? = nil
	local ok, doc = Store.update(BUSINESSES, BLOCK_KEY, function(old)
		old = old or { businesses = {} }
		old.businesses = old.businesses or {}
		reason = transform(old)
		if reason then
			return nil
		end
		return old
	end)
	if ok and doc then
		use(doc)
		CrossServer.publish(CHANGED_TOPIC, { block = BLOCK_KEY })
		return true, nil
	end
	return false, reason or "Couldn't save that. Try again."
end

--[[
	Pay out any city-visitor rounds that are due. Safe to run on every server at once: the
	saved lastRound decides, so each round is only paid once.
]]
local function runRounds()
	local businesses = current()
	local length = roundSeconds()
	save(function(doc)
		local now = os.time()
		if not doc.lastRound then
			doc.lastRound = now
			return nil
		end
		local due = math.floor((now - doc.lastRound) / length)
		if due < 1 then
			return "not yet"
		end
		if due > BusinessRules.MAX_CATCH_UP_ROUNDS then
			due = BusinessRules.MAX_CATCH_UP_ROUNDS
			doc.lastRound = now
		else
			doc.lastRound += due * length
		end
		for id, visitors in visitorsNow(doc, businesses) do
			local entry = entryOf(doc, id)
			local takings = visitors * priceOf(doc, businesses[id]) * due + (entry.carry or 0)
			local whole = math.floor(takings)
			entry.carry = takings - whole
			local toOwner, toGame = BusinessRules.split(whole)
			entry.waiting = (entry.waiting or 0) + toOwner
			entry.earned = (entry.earned or 0) + toOwner
			doc.gameKept = (doc.gameKept or 0) + toGame
		end
		return nil
	end)
end

local function tooSoon(player: Player): boolean
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < 0.5 then
		return true
	end
	lastRequest[player] = now
	return false
end

function BusinessService.setPrice(player: Player, businessId: any, price: any): (boolean, string)
	local business = type(businessId) == "string" and current()[businessId]
	if not business or business.ownerUserId ~= player.UserId then
		return false, "You can only change your own business."
	end
	local kind = business.kind
	if not BusinessRules.validPrice(kind, price) then
		return false, `The price must be a whole number from {kind.minPrice} to {kind.maxPrice} KTs.`
	end
	local ok, reason = save(function(doc)
		entryOf(doc, businessId).price = price
		return nil
	end)
	if not ok then
		return false, reason or "Couldn't save that."
	end
	return true, `Your {kind.name} now charges {LandGrid.formatKTs(price)}.`
end

function BusinessService.collect(player: Player): (boolean, string)
	local mine = {}
	for id, business in current() do
		if business.ownerUserId == player.UserId then
			table.insert(mine, id)
		end
	end
	if #mine == 0 then
		return false, "You don't have a business yet."
	end
	local total = 0
	local ok = save(function(doc)
		total = 0
		for _, id in mine do
			local entry = doc.businesses[id]
			if entry and (entry.waiting or 0) > 0 then
				total += entry.waiting
				entry.waiting = 0
			end
		end
		return if total > 0 then nil else "nothing"
	end)
	if not ok then
		return false, if total == 0 then "Nothing to collect yet. Customers are on their way!" else "Try again."
	end
	if not WalletService.give(player.UserId, { kts = total, starter = 0 }, "business earnings") then
		-- Put it back so nothing is lost
		save(function(doc)
			entryOf(doc, mine[1]).waiting += total
			return nil
		end)
		return false, "Couldn't add it to your wallet. Try again."
	end
	return true, `Collected {LandGrid.formatKTs(total)} from your businesses!`
end

function BusinessService.buy(player: Player, businessId: any): (boolean, string)
	if tooSoon(player) then
		return false, "Slow down a little."
	end
	local business = type(businessId) == "string" and current()[businessId]
	if not business then
		return false, "That business is closed."
	end
	if business.ownerUserId == player.UserId then
		fire(player, "Notice", "This is your own business. Customers buy here.")
		return false, "Own business"
	end
	if
		not LandAccessRules.canEnter(business.claim, player.UserId)
		or (business.spot and not LandAccessRules.canEnterSpot(business.spot, player.UserId))
	then
		return false, "That place is private."
	end
	local price = priceOf(saved, business)
	local kind = business.kind
	if not WalletService.spend(player.UserId, price, `{kind.product} at {businessId}`) then
		fire(player, "Notice", `You need {LandGrid.formatKTs(price)} (starter KTs are only for land).`)
		return false, "Not enough KTs"
	end
	local toOwner, toGame = BusinessRules.split(price)
	local ok = save(function(doc)
		local entry = entryOf(doc, businessId)
		entry.waiting = (entry.waiting or 0) + toOwner
		entry.earned = (entry.earned or 0) + toOwner
		doc.gameKept = (doc.gameKept or 0) + toGame
		return nil
	end)
	if not ok then
		WalletService.give(player.UserId, { kts = price, starter = 0 }, "refund, sale didn't save")
		fire(player, "Notice", "Something went wrong, so you got your KTs back.")
		return false, "Not saved"
	end
	-- A snack from a shop goes in the food bag, to eat when hungry
	local extra = ""
	if kind.id == "Shop" and FoodService.addItem(player, "Snack", 1) > 0 then
		extra = " It's in your food bag 🥪"
	end
	fire(player, "Notice", `You bought a {kind.product} at {business.ownerName}'s {kind.name}!{extra}`)
	local owner = Players:GetPlayerByUserId(business.ownerUserId)
	if owner then
		fire(owner, "Notice", `{player.DisplayName} bought a {kind.product}! +{LandGrid.formatKTs(toOwner)} waiting`)
	end
	return true, "Bought"
end

function BusinessService.goTo(player: Player, businessId: any): (boolean, string)
	local business = type(businessId) == "string" and current()[businessId]
	if not business then
		return false, "That business is closed."
	end
	if
		not LandAccessRules.canEnter(business.claim, player.UserId)
		or (business.spot and not LandAccessRules.canEnterSpot(business.spot, player.UserId))
	then
		return false, "That place is private."
	end
	local character = player.Character
	if not character then
		return false, "Wait until you've spawned."
	end
	-- Stand a little in front of the counter, facing it
	local model = BuildService.modelOf(business.counterId)
	local pivot = if model then (model :: Model):GetPivot() else CFrame.new(business.position)
	local spot = pivot.Position + pivot.LookVector * 9 + Vector3.new(0, 4, 0)
	character:PivotTo(CFrame.lookAt(spot, Vector3.new(pivot.X, spot.Y, pivot.Z)))
	return true, `Welcome to {business.ownerName}'s {business.kind.name}!`
end

-- For testing in Studio
BusinessService.current = current
BusinessService.runRounds = runRounds
function BusinessService.getSaved(): any
	return saved
end

function BusinessService.start()
	folder = Instance.new("Folder")
	folder.Name = "Businesses"
	folder.Parent = ReplicatedStorage

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	event = Instance.new("RemoteEvent")
	event.Name = "BusinessEvent"
	event.Parent = remotes
	local function remote(name: string, action: (Player, ...any) -> (boolean, string))
		local r = Instance.new("RemoteFunction")
		r.Name = name
		r.OnServerInvoke = function(player, ...)
			if tooSoon(player) then
				return false, "Slow down a little."
			end
			return action(player, ...)
		end
		r.Parent = remotes
	end
	remote("SetBusinessPrice", BusinessService.setPrice)
	remote("CollectEarnings", BusinessService.collect)
	remote("GoToBusiness", BusinessService.goTo)

	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)
	CrossServer.subscribe(CHANGED_TOPIC, function(data)
		if data.block == BLOCK_KEY then
			reload()
		end
	end)

	-- Re-check whenever something is built or removed, or land changes hands
	local structures = workspace:WaitForChild("City"):WaitForChild("Land"):WaitForChild("Structures")
	local claimsFolder = workspace.City.Land:WaitForChild("Claims")
	local pending = false
	local function soon()
		if pending then
			return
		end
		pending = true
		task.delay(0.5, function()
			pending = false
			publish()
		end)
	end
	structures.ChildAdded:Connect(soon)
	structures.ChildRemoved:Connect(soon)
	claimsFolder.ChildAdded:Connect(soon)

	reload()
	task.spawn(function()
		while true do
			local ok, err = pcall(runRounds)
			if not ok then
				warn(`[Business] {err}`)
			end
			task.wait(CHECK_SECONDS)
		end
	end)
end

return BusinessService
