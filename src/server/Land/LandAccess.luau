--[[
	LandAccess
	Keeps people out of places they aren't allowed in. Lives in ServerScriptService.Server.Land.LandAccess.
	The rules themselves are in ReplicatedStorage.Shared.LandAccessRules.

	- The owner picks Open, Visit only or Private for each piece of land.
	- Private land: players who aren't allowed are moved back out. Their device also shows them a
	  see-through wall (LandAccessUI), so this is just the server making sure.
	- Visit only land: anyone can walk around, but players are moved back if they go into a building
	  (under its roof) or climb onto one, unless they have a pass for that building.
	- Asking: a player can ask to come onto private land, or into one building on Visit only land.
	  If the owner is in the same server they get a pop-up: Just this visit, Always, or Refuse.
	  "Just this visit" passes are kept here in memory and end when the guest leaves the game.
	  "Always" passes are saved on the land (guest list, or building passes).
	- Spots: an owner can sell an area of their land at a price they choose. The buyer pays the
	  owner directly (sales between players are theirs alone: the game takes nothing), owns it for
	  good, and is the only one who may go into it.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local LandAccessRules = require(ReplicatedStorage.Shared.LandAccessRules)
local LandClaims = require(ReplicatedStorage.Shared.LandClaims)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local BuildService = require(script.Parent.Parent.Building.BuildService)
local WalletService = require(script.Parent.Parent.Economy.WalletService)
local LandOffers = require(script.Parent.LandOffers)
local LandService = require(script.Parent.LandService)

local LandAccess = {}

local CHECK_EVERY = 0.25 -- seconds between position checks
local REQUEST_COOLDOWN = 20 -- seconds before asking for the same thing again
local NOTICE_COOLDOWN = 3
local ROOF_CHECK_HEIGHT = 60
-- Things you can stand on or under without being "in a building"
local NOT_BUILDINGS = {
	Road = true,
	Crossing = true,
	Sidewalk = true,
	Paving = true,
	Tree = true,
	StreetLight = true,
	Bench = true,
	Fence = true,
}

type Box = { minX: number, maxX: number, minZ: number, maxZ: number }
type Building = { key: string, name: string }
type Request = { name: string, buildingKey: string?, buildingName: string? }

local event: RemoteEvent
local lastGood: { [Player]: CFrame } = {}
local lastNotice: { [Player]: number } = {}
local lastRequest: { [string]: number } = {} -- request key -> time asked
local pending: { [string]: Request } = {} -- requests waiting for the owner
local visitPasses: { [number]: LandAccessRules.Extra } = {} -- userId -> passes for this visit only

local function boxOf(rect: any): Box
	local origin = LandGrid.ORIGIN
	local cell = LandGrid.CELL_SIZE
	return {
		minX = origin.X + (rect.minX - 1) * cell,
		maxX = origin.X + rect.maxX * cell,
		minZ = origin.Z + (rect.minZ - 1) * cell,
		maxZ = origin.Z + rect.maxZ * cell,
	}
end

local function isInside(position: Vector3, box: Box): boolean
	return position.X > box.minX and position.X < box.maxX and position.Z > box.minZ and position.Z < box.maxZ
end

local function passesOf(userId: number): LandAccessRules.Extra
	local passes = visitPasses[userId]
	if not passes then
		passes = { land = {}, building = {} }
		visitPasses[userId] = passes
	end
	return passes
end

-- Send something to one player's device (LandAccessUI).
local function fire(player: Player, kind: string, data: any)
	if event then
		event:FireClient(player, kind, data)
	end
end

local function notice(player: Player, text: string)
	local now = os.clock()
	if lastNotice[player] and now - lastNotice[player] < NOTICE_COOLDOWN then
		return
	end
	lastNotice[player] = now
	fire(player, "Notice", text)
end

-- Which building a part belongs to: one ready-made building, or "your scratch builds".
local function buildingOf(instance: Instance?, claimId: string): Building?
	local structures = workspace.City.Land.Structures
	while instance and instance ~= structures do
		if instance:GetAttribute("ClaimId") then
			local kind = instance:GetAttribute("Kind")
			if instance:GetAttribute("ClaimId") ~= claimId or NOT_BUILDINGS[kind] then
				return nil
			end
			if instance:GetAttribute("StructureId") then
				local item = BuildCatalog.items[kind]
				return {
					key = `item:{instance:GetAttribute("StructureId")}`,
					name = if item then item.name else "building",
				}
			end
			return { key = LandAccessRules.SCRATCH_KEY, name = "custom builds" }
		end
		instance = instance.Parent
	end
	return nil
end

-- The building a ray hits on `claimId`, ignoring roads, trees and the like.
local function buildingHit(origin: Vector3, direction: Vector3, claimId: string): (Building?, BasePart?)
	local structures = workspace:FindFirstChild("City")
		and workspace.City:FindFirstChild("Land")
		and workspace.City.Land:FindFirstChild("Structures")
	if not structures then
		return nil, nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { structures }
	local hit = workspace:Raycast(origin, direction, params)
	if not hit then
		return nil, nil
	end
	return buildingOf(hit.Instance, claimId), hit.Instance :: BasePart
end

-- The building over someone's head on `claimId`: anything built in a thin column above them.
-- (A ray could slip through the gap where two roof pieces meet; a column can't.)
local function buildingAbove(position: Vector3, claimId: string): Building?
	local structures = workspace.City.Land:FindFirstChild("Structures")
	if not structures then
		return nil
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { structures }
	local bottom = 3 -- just above the head
	local center = position + Vector3.new(0, bottom + ROOF_CHECK_HEIGHT / 2, 0)
	for _, part in workspace:GetPartBoundsInBox(CFrame.new(center), Vector3.new(1, ROOF_CHECK_HEIGHT, 1), params) do
		local building = buildingOf(part, claimId)
		if building then
			return building
		end
	end
	return nil
end

--[[
	Why `userId` may not be at `position`, or nil if they may.
	Also returns the land involved, and what kind of place it is:
		{ kind = "land" } / { kind = "building", key, name } / { kind = "spot", box }
]]
local function problemAt(userId: number, position: Vector3): (string?, any, any)
	local extra = visitPasses[userId]
	for _, claim in LandService.getClaims() do
		if claim.status == "Owned" and isInside(position, boxOf(claim)) then
			local cellX, cellZ = LandGrid.worldToCell(position)
			local spot = if cellX and cellZ then LandAccessRules.spotAt(claim, cellX, cellZ) else nil
			if spot and not LandAccessRules.canEnterSpot(spot, userId) then
				return `This spot belongs to {spot.ownerName}. Only they can go in.`,
					claim,
					{ kind = "spot", box = boxOf(spot) }
			end
			if spot and spot.status == "Sold" then
				return nil, nil, nil -- your own spot: the land's rules don't apply inside it
			end
			local level = LandAccessRules.levelOf(claim)
			if not LandAccessRules.canEnter(claim, userId, extra) then
				return `This land is private. Ask {claim.ownerName} to let you in.`, claim, { kind = "land" }
			end
			if level == "Visit" then
				local below, belowPart = buildingHit(position, Vector3.new(0, -5, 0), claim.id)
				local onTop = belowPart ~= nil and belowPart.Position.Y + belowPart.Size.Y / 2 > LandGrid.TOP + 1.5
				local building = if below and onTop then below else buildingAbove(position, claim.id)
				if building and not LandAccessRules.canUseBuilding(claim, userId, building.key, extra) then
					return `Visitors need a pass to go into the {building.name}.`,
						claim,
						{ kind = "building", key = building.key, name = building.name }
				end
			end
		end
	end
	return nil, nil, nil
end

-- The closest point just outside `box`, on the ground.
local function pointOutside(position: Vector3, box: Box): Vector3
	local margin = 4
	local options = {
		{ distance = position.X - box.minX, point = Vector3.new(box.minX - margin, 0, position.Z) },
		{ distance = box.maxX - position.X, point = Vector3.new(box.maxX + margin, 0, position.Z) },
		{ distance = position.Z - box.minZ, point = Vector3.new(position.X, 0, box.minZ - margin) },
		{ distance = box.maxZ - position.Z, point = Vector3.new(position.X, 0, box.maxZ + margin) },
	}
	table.sort(options, function(a, b)
		return a.distance < b.distance
	end)
	local point = options[1].point
	return Vector3.new(point.X, LandGrid.TOP + 3, point.Z)
end

local function checkPlayer(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not root then
		return
	end
	local problem, claim, place = problemAt(player.UserId, root.Position)
	if not problem then
		lastGood[player] = root.CFrame
		return
	end
	-- Go back to the last allowed spot, unless that's not allowed any more either.
	local back = lastGood[player]
	if not back or problemAt(player.UserId, back.Position) then
		local box = if place.kind == "spot" then place.box else boxOf(claim)
		back = CFrame.new(pointOutside(root.Position, box))
		if problemAt(player.UserId, back.Position) then
			back = CFrame.new(pointOutside(root.Position, boxOf(claim)))
		end
	end
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(back)
	notice(player, problem)
	if place.kind == "building" and claim.ownerUserId ~= player.UserId then
		fire(player, "Blocked", {
			claimId = claim.id,
			buildingKey = place.key,
			buildingName = place.name,
			ownerName = claim.ownerName,
		})
	end
end

local function findClaim(claimId: any): any
	if type(claimId) ~= "string" then
		return nil
	end
	return LandService.getClaims()[claimId]
end

local function count(list: { [any]: any }?): number
	local n = 0
	for _ in list or {} do
		n += 1
	end
	return n
end

-- Owner settings ---------------------------------------------------------------------------------

local function setAccess(player: Player, claimId: any, level: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.ownerUserId ~= player.UserId or claim.status ~= "Owned" then
		return false, "You can only change land you own."
	end
	if not LandAccessRules.isLevel(level) then
		return false, "Something went wrong. Try again."
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		if latest.ownerUserId ~= player.UserId then
			return "You can only change land you own."
		end
		latest.access = level
		latest.guests = latest.guests or {}
		return nil
	end)
	if not ok then
		return false, result
	end
	return true, `Your land is now: {LandAccessRules.NAMES[level]}.`
end

-- Take someone off the guest list (no building key) or off one building's passes.
local function removeGuest(player: Player, claimId: any, guestId: any, buildingKey: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.ownerUserId ~= player.UserId then
		return false, "You can only change land you own."
	end
	if type(guestId) ~= "number" or (buildingKey ~= nil and type(buildingKey) ~= "string") then
		return false, "Something went wrong. Try again."
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		if latest.ownerUserId ~= player.UserId then
			return "You can only change land you own."
		end
		if buildingKey then
			local passes = latest.buildingGuests and latest.buildingGuests[buildingKey]
			if passes then
				passes.guests[tostring(guestId)] = nil
				if count(passes.guests) == 0 then
					latest.buildingGuests[buildingKey] = nil
				end
			end
		else
			latest.guests = latest.guests or {}
			latest.guests[tostring(guestId)] = nil
		end
		return nil
	end)
	if not ok then
		return false, result
	end
	local passes = visitPasses[guestId]
	if passes then
		if buildingKey then
			(passes.building :: any)[`{claimId}|{buildingKey}`] = nil
		else
			(passes.land :: any)[claimId] = nil
		end
	end
	return true, if buildingKey then "Building pass removed." else "Removed from your guest list."
end

-- The owner adds someone to the guest list by their Roblox username, without being asked.
local function addGuest(player: Player, claimId: any, username: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.ownerUserId ~= player.UserId then
		return false, "You can only change land you own."
	end
	if type(username) ~= "string" or not string.match(username, "^[%w_]+$") or #username < 3 or #username > 20 then
		return false, "Type their Roblox username."
	end
	local found, userId = pcall(Players.GetUserIdFromNameAsync, Players, username)
	if not found or type(userId) ~= "number" then
		return false, `Couldn't find a player called {username}.`
	end
	if userId == player.UserId then
		return false, "That's you! You can always come in."
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		if latest.ownerUserId ~= player.UserId then
			return "You can only change land you own."
		end
		latest.guests = latest.guests or {}
		if count(latest.guests) >= LandAccessRules.MAX_GUESTS then
			return `Your guest list is full ({LandAccessRules.MAX_GUESTS}). Remove someone first.`
		end
		latest.guests[tostring(userId)] = username
		return nil
	end)
	if not ok then
		return false, result
	end
	return true, `{username} is on your guest list.`
end

-- Asking to come in ------------------------------------------------------------------------------

local function requestKey(userId: number, claimId: string, buildingKey: string?): string
	return `{userId}/{claimId}/{buildingKey or "land"}`
end

-- A building on this claim that a pass can be for, with its name.
local function buildingNamed(claim: any, buildingKey: string): string?
	if buildingKey == LandAccessRules.SCRATCH_KEY then
		return "custom builds"
	end
	local itemId = string.match(buildingKey, "^item:(.+)$")
	local item = itemId and BuildService.getItems()[itemId]
	if item and item.claimId == claim.id and not NOT_BUILDINGS[item.kind] then
		return BuildCatalog.items[item.kind].name
	end
	return nil
end

local function requestEntry(player: Player, claimId: any, buildingKey: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.status ~= "Owned" then
		return false, "That land isn't owned by anyone."
	end
	if buildingKey ~= nil and type(buildingKey) ~= "string" then
		return false, "Something went wrong. Try again."
	end
	local extra = visitPasses[player.UserId]
	local buildingName: string? = nil
	if buildingKey then
		buildingName = buildingNamed(claim, buildingKey)
		if not buildingName then
			return false, "That building isn't there any more."
		end
		if LandAccessRules.canUseBuilding(claim, player.UserId, buildingKey, extra) then
			return false, "You can already go in."
		end
	elseif LandAccessRules.canEnter(claim, player.UserId, extra) then
		return false, "You can already go in."
	end
	local key = requestKey(player.UserId, claimId, buildingKey)
	local now = os.clock()
	if lastRequest[key] and now - lastRequest[key] < REQUEST_COOLDOWN then
		return false, "You just asked. Give the owner a moment."
	end
	local owner = Players:GetPlayerByUserId(claim.ownerUserId)
	if not owner then
		return false, `{claim.ownerName} isn't in this server right now. Try again later.`
	end
	lastRequest[key] = now
	pending[key] = { name = player.DisplayName, buildingKey = buildingKey, buildingName = buildingName }
	fire(owner, "Request", {
		claimId = claimId,
		userId = player.UserId,
		name = player.DisplayName,
		buildingKey = buildingKey,
		buildingName = buildingName,
	})
	return true, `Asked {claim.ownerName}. You'll hear back here.`
end

--[[
	The owner answers a request: "Visit" (just this visit), "Always", or "Refuse".
]]
local function answerEntry(player: Player, claimId: any, guestId: any, answer: any, buildingKey: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.ownerUserId ~= player.UserId then
		return false, "You can only answer for land you own."
	end
	if
		type(guestId) ~= "number"
		or (answer ~= "Visit" and answer ~= "Always" and answer ~= "Refuse")
		or (buildingKey ~= nil and type(buildingKey) ~= "string")
	then
		return false, "Something went wrong. Try again."
	end
	local key = requestKey(guestId, claimId, buildingKey)
	local request = pending[key]
	if not request then
		return false, "That request has already been answered."
	end
	pending[key] = nil
	local guest = Players:GetPlayerByUserId(guestId)
	local place = if buildingKey then `the {request.buildingName}` else "their land"

	if answer == "Refuse" then
		if guest then
			fire(guest, "Notice", `{player.DisplayName} said no this time.`)
		end
		return true, "OK, they stay out."
	end

	if answer == "Visit" then
		if not guest then
			return false, `{request.name} has left the game.`
		end
		local passes = passesOf(guestId)
		if buildingKey then
			(passes.building :: any)[`{claimId}|{buildingKey}`] = true
		else
			(passes.land :: any)[claimId] = true
		end
		fire(guest, "Pass", { claimId = claimId, buildingKey = buildingKey })
		fire(guest, "Notice", `{player.DisplayName} let you into {place} for this visit!`)
		return true, `{request.name} can come into {place} until they leave the game.`
	end

	local ok, result = LandService.changeClaim(claimId, function(latest)
		if latest.ownerUserId ~= player.UserId then
			return "You can only answer for land you own."
		end
		if buildingKey then
			latest.buildingGuests = latest.buildingGuests or {}
			local total = 0
			for _, passes in latest.buildingGuests do
				total += count(passes.guests)
			end
			if total >= LandAccessRules.MAX_BUILDING_PASSES then
				return `You have {LandAccessRules.MAX_BUILDING_PASSES} building passes already. Remove some first.`
			end
			local passes = latest.buildingGuests[buildingKey] or { name = request.buildingName, guests = {} }
			passes.guests[tostring(guestId)] = request.name
			latest.buildingGuests[buildingKey] = passes
		else
			latest.guests = latest.guests or {}
			if count(latest.guests) >= LandAccessRules.MAX_GUESTS then
				return `Your guest list is full ({LandAccessRules.MAX_GUESTS}). Remove someone first.`
			end
			latest.guests[tostring(guestId)] = request.name
		end
		return nil
	end)
	if not ok then
		return false, result
	end
	if guest then
		fire(guest, "Notice", `{player.DisplayName} let you into {place} for good!`)
	end
	return true, `{request.name} can always come into {place}.`
end

-- Spots ------------------------------------------------------------------------------------------

local function isWholeNumber(value: any): boolean
	return type(value) == "number" and value == math.floor(value) and value == value
end

-- Mark an area of your land as a spot for sale.
local function sellSpot(player: Player, rect: any, price: any): (boolean, string)
	if
		type(rect) ~= "table"
		or not (isWholeNumber(rect.minX) and isWholeNumber(rect.maxX))
		or not (isWholeNumber(rect.minZ) and isWholeNumber(rect.maxZ))
		or rect.minX > rect.maxX
		or rect.minZ > rect.maxZ
	then
		return false, "Drag over the area you want to sell."
	end
	if not isWholeNumber(price) or price < 1 or price > LandAccessRules.MAX_SPOT_PRICE then
		return false, `Type a price from 1 to {LandGrid.formatKTs(LandAccessRules.MAX_SPOT_PRICE)}.`
	end
	local spotRect = { minX = rect.minX, minZ = rect.minZ, maxX = rect.maxX, maxZ = rect.maxZ }
	local claim
	for _, candidate in LandService.getClaims() do
		if
			candidate.status == "Owned"
			and candidate.ownerUserId == player.UserId
			and spotRect.minX >= candidate.minX
			and spotRect.maxX <= candidate.maxX
			and spotRect.minZ >= candidate.minZ
			and spotRect.maxZ <= candidate.maxZ
		then
			claim = candidate
		end
	end
	if not claim then
		return false, "A spot has to be inside land you own."
	end
	if
		spotRect.minX == claim.minX
		and spotRect.maxX == claim.maxX
		and spotRect.minZ == claim.minZ
		and spotRect.maxZ == claim.maxZ
	then
		return false, "That's all of your land. Pick a smaller area."
	end
	-- Must be empty: the buyer gets the ground, not your buildings.
	for _, item in BuildService.getItems() do
		if item.claimId == claim.id then
			local w, d = BuildCatalog.footprint(item.kind, item.rot)
			if
				LandClaims.overlaps(
					{ minX = item.x, minZ = item.z, maxX = item.x + w - 1, maxZ = item.z + d - 1 },
					spotRect
				)
			then
				return false, "Clear that area first: something is built there."
			end
		end
	end
	local box = boxOf(spotRect)
	if #BuildService.piecesInBox(claim.id, box) > 0 then
		return false, "Clear that area first: something is built there."
	end
	local ok, result = LandService.changeClaim(claim.id, function(latest)
		if latest.ownerUserId ~= player.UserId then
			return "A spot has to be inside land you own."
		end
		latest.spots = latest.spots or {}
		if count(latest.spots) >= LandAccessRules.MAX_SPOTS then
			return `A piece of land can have at most {LandAccessRules.MAX_SPOTS} spots.`
		end
		for _, other in latest.spots do
			if LandClaims.overlaps(other, spotRect) then
				return "That overlaps another spot."
			end
		end
		latest.spots[HttpService:GenerateGUID(false)] = {
			minX = spotRect.minX,
			minZ = spotRect.minZ,
			maxX = spotRect.maxX,
			maxZ = spotRect.maxZ,
			price = price,
			status = "ForSale",
		}
		return nil
	end)
	if not ok then
		return false, result
	end
	return true, `Spot for sale at {LandGrid.formatKTs(price)}. Buyers walk onto it to buy.`
end

local function cancelSpot(player: Player, claimId: any, spotId: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.ownerUserId ~= player.UserId or type(spotId) ~= "string" then
		return false, "You can only change land you own."
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		local spot = latest.spots and latest.spots[spotId]
		if latest.ownerUserId ~= player.UserId or not spot then
			return "That spot isn't there any more."
		end
		if spot.status == "Sold" then
			return "That spot is sold. It belongs to the buyer now."
		end
		latest.spots[spotId] = nil
		return nil
	end)
	if not ok then
		return false, result
	end
	return true, "Spot taken off sale."
end

-- The buyer of a spot opens it to everyone ("Open") or keeps it to themself ("Private").
local function setSpotAccess(player: Player, claimId: any, spotId: any, level: any): (boolean, string)
	if level ~= "Open" and level ~= "Private" then
		return false, "Something went wrong. Try again."
	end
	local claim = findClaim(claimId)
	local spot = claim and type(spotId) == "string" and claim.spots and claim.spots[spotId]
	if not spot or spot.status ~= "Sold" or spot.ownerUserId ~= player.UserId then
		return false, "You can only change your own spot."
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		local latestSpot = latest.spots and latest.spots[spotId]
		if not latestSpot or latestSpot.ownerUserId ~= player.UserId then
			return "You can only change your own spot."
		end
		latestSpot.access = level
		return nil
	end)
	if not ok then
		return false, result
	end
	return true, if level == "Open" then "Your spot is open to everyone." else "Only you can go into your spot."
end

local function buySpot(player: Player, claimId: any, spotId: any): (boolean, string)
	local claim = findClaim(claimId)
	local spot = claim and type(spotId) == "string" and claim.spots and claim.spots[spotId]
	if not spot or spot.status ~= "ForSale" then
		return false, "That spot isn't for sale."
	end
	if claim.ownerUserId == player.UserId then
		return false, "This is your own land."
	end
	if not LandAccessRules.canEnter(claim, player.UserId, visitPasses[player.UserId]) then
		return false, "That land is private."
	end
	local price = spot.price
	if not WalletService.spend(player.UserId, price, `spot {spotId}`) then
		return false, `You need {LandGrid.formatKTs(price)} (starter KTs are only for new land).`
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		local latestSpot = latest.spots and latest.spots[spotId]
		if not latestSpot or latestSpot.status ~= "ForSale" or latestSpot.price ~= price then
			return "Someone else just bought it."
		end
		latestSpot.status = "Sold"
		latestSpot.ownerUserId = player.UserId
		latestSpot.ownerName = player.DisplayName
		latestSpot.boughtAt = os.time()
		return nil
	end)
	if not ok then
		WalletService.give(player.UserId, { kts = price, starter = 0 }, "refund, spot not bought")
		return false, result
	end
	-- A sale between players: the seller gets the full price.
	local toOwner = price
	WalletService.give(claim.ownerUserId, { kts = toOwner, starter = 0 }, `sold spot {spotId}`)
	local owner = Players:GetPlayerByUserId(claim.ownerUserId)
	if owner then
		fire(owner, "Notice", `{player.DisplayName} bought your spot! +{LandGrid.formatKTs(toOwner)}`)
	end
	return true, "The spot is yours! Only you can go in, and you can build there."
end

-- Buy prompts on spots that are for sale (the signs are drawn by ClaimVisuals).
local function updateSpotPrompts()
	local claimsFolder = workspace.City.Land:FindFirstChild("Claims")
	if not claimsFolder then
		return
	end
	for _, sign in claimsFolder:GetDescendants() do
		if sign:IsA("BasePart") and sign:GetAttribute("SpotId") and not sign:FindFirstChild("BuyPrompt") then
			local claimId = sign:GetAttribute("ClaimId")
			local spotId = sign:GetAttribute("SpotId")
			local claim = findClaim(claimId)
			local spot = claim and claim.spots and claim.spots[spotId]
			if spot and spot.status == "ForSale" then
				local prompt = Instance.new("ProximityPrompt")
				prompt.Name = "BuyPrompt"
				prompt.ActionText = `Buy this spot ({LandGrid.formatKTs(spot.price)})`
				prompt.ObjectText = `{claim.ownerName}'s land`
				prompt.HoldDuration = 1
				prompt.MaxActivationDistance = 14
				prompt.RequiresLineOfSight = false
				prompt.Parent = sign
				prompt.Triggered:Connect(function(player)
					local _, message = buySpot(player, claimId, spotId)
					fire(player, "Notice", message)
				end)
			end
		end
	end
end

local function makeRemote(name: string): RemoteFunction
	local remote = Instance.new("RemoteFunction")
	remote.Name = name
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	return remote
end

-- Exposed so the rules can be tested from Studio.
LandAccess.problemAt = problemAt
LandAccess.setAccess = setAccess
LandAccess.removeGuest = removeGuest
LandAccess.addGuest = addGuest
LandAccess.requestEntry = requestEntry
LandAccess.answerEntry = answerEntry
LandAccess.sellSpot = sellSpot
LandAccess.cancelSpot = cancelSpot
LandAccess.buySpot = buySpot
LandAccess.setSpotAccess = setSpotAccess
function LandAccess.forgetVisit(userId: number)
	visitPasses[userId] = nil
end

function LandAccess.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	event = Instance.new("RemoteEvent")
	event.Name = "LandAccessEvent"
	event.Parent = remotes

	local busy: { [Player]: number } = {}
	local function guarded(action: (Player, ...any) -> (boolean, string)): (Player, ...any) -> (boolean, string)
		return function(player, ...)
			local now = os.clock()
			if busy[player] and now - busy[player] < 0.5 then
				return false, "Slow down a little."
			end
			busy[player] = now
			return action(player, ...)
		end
	end
	makeRemote("SetLandAccess").OnServerInvoke = guarded(setAccess)
	makeRemote("RemoveGuest").OnServerInvoke = guarded(removeGuest)
	makeRemote("AddGuest").OnServerInvoke = guarded(addGuest)
	makeRemote("RequestEntry").OnServerInvoke = guarded(requestEntry)
	makeRemote("AnswerEntry").OnServerInvoke = guarded(answerEntry)
	makeRemote("SellSpot").OnServerInvoke = guarded(sellSpot)
	makeRemote("CancelSpot").OnServerInvoke = guarded(cancelSpot)
	makeRemote("SetSpotAccess").OnServerInvoke = guarded(setSpotAccess)
	LandOffers.start(guarded)

	-- Passes for this visit end when the guest leaves the game.
	Players.PlayerRemoving:Connect(function(player)
		lastGood[player] = nil
		lastNotice[player] = nil
		busy[player] = nil
		visitPasses[player.UserId] = nil
	end)

	local claimsFolder = workspace:WaitForChild("City"):WaitForChild("Land"):WaitForChild("Claims")
	claimsFolder.ChildAdded:Connect(function()
		task.defer(updateSpotPrompts)
	end)
	updateSpotPrompts()

	task.spawn(function()
		while true do
			task.wait(CHECK_EVERY)
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(checkPlayer, player)
				if not ok then
					warn(`[LandAccess] {err}`)
				end
			end
		end
	end)
end

return LandAccess
