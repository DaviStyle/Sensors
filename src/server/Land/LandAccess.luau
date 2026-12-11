--[[
	LandAccess
	Keeps people out of land they aren't allowed on. Lives in ServerScriptService.Server.Land.LandAccess.
	The rules themselves are in ReplicatedStorage.Shared.LandAccessRules.

	- The owner picks Open, Visit only or Private for each piece of land, and can remove guests.
	- Private land: players who aren't allowed are moved back out. Their device also shows them a
	  see-through wall (LandAccessUI), so this is just the server making sure.
	- Visit only land: anyone can walk around, but players who aren't allowed are moved back if they
	  go into a building (under its roof) or climb onto one.
	- Asking to enter: a player near private land can ask. If the owner is in the same server they
	  get a pop-up to allow or refuse; allowing puts the player on the land's saved guest list.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LandAccessRules = require(ReplicatedStorage.Shared.LandAccessRules)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local LandService = require(script.Parent.LandService)

local LandAccess = {}

local CHECK_EVERY = 0.25 -- seconds between position checks
local REQUEST_COOLDOWN = 20 -- seconds before asking the same land again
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

local event: RemoteEvent
local lastGood: { [Player]: CFrame } = {}
local lastNotice: { [Player]: number } = {}
local lastRequest: { [string]: number } = {} -- "<userId>/<claimId>" -> time
local pending: { [string]: string } = {} -- requests waiting for the owner: key -> asker's name

type Box = { minX: number, maxX: number, minZ: number, maxZ: number }

local function boxOf(claim: any): Box
	local origin = LandGrid.ORIGIN
	local cell = LandGrid.CELL_SIZE
	return {
		minX = origin.X + (claim.minX - 1) * cell,
		maxX = origin.X + claim.maxX * cell,
		minZ = origin.Z + (claim.minZ - 1) * cell,
		maxZ = origin.Z + claim.maxZ * cell,
	}
end

local function isInside(position: Vector3, box: Box): boolean
	return position.X > box.minX and position.X < box.maxX and position.Z > box.minZ and position.Z < box.maxZ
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

-- The built thing a ray hits, with its kind and claim, ignoring roads, trees and the like.
local function buildingHit(origin: Vector3, direction: Vector3, claimId: string): BasePart?
	local structures = workspace:FindFirstChild("City")
		and workspace.City:FindFirstChild("Land")
		and workspace.City.Land:FindFirstChild("Structures")
	if not structures then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { structures }
	local hit = workspace:Raycast(origin, direction, params)
	if not hit then
		return nil
	end
	local instance: Instance? = hit.Instance
	while instance and instance ~= structures do
		if instance:GetAttribute("ClaimId") then
			if instance:GetAttribute("ClaimId") ~= claimId or NOT_BUILDINGS[instance:GetAttribute("Kind")] then
				return nil
			end
			return hit.Instance :: BasePart
		end
		instance = instance.Parent
	end
	return nil
end

--[[
	Why `userId` may not be at `position`, or nil if they may. Also returns the land involved.
]]
local function problemAt(userId: number, position: Vector3): (string?, any)
	for _, claim in LandService.getClaims() do
		local level = LandAccessRules.levelOf(claim)
		if level ~= "Open" and isInside(position, boxOf(claim)) then
			if not LandAccessRules.canEnter(claim, userId) then
				return `This land is private. Ask {claim.ownerName} to let you in.`, claim
			end
			if not LandAccessRules.canUse(claim, userId) then
				local standingOn = buildingHit(position, Vector3.new(0, -5, 0), claim.id)
				local onTop = standingOn and standingOn.Position.Y + standingOn.Size.Y / 2 > LandGrid.TOP + 1.5
				if onTop or buildingHit(position, Vector3.new(0, ROOF_CHECK_HEIGHT, 0), claim.id) then
					return `Visitors can't go into buildings on {claim.ownerName}'s land.`, claim
				end
			end
		end
	end
	return nil, nil
end

-- The closest spot just outside `claim`, on the ground.
local function pointOutside(position: Vector3, claim: any): Vector3
	local box = boxOf(claim)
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
	local problem, claim = problemAt(player.UserId, root.Position)
	if not problem then
		lastGood[player] = root.CFrame
		return
	end
	-- Go back to the last allowed spot, unless that's not allowed any more either.
	local back = lastGood[player]
	if not back or problemAt(player.UserId, back.Position) then
		back = CFrame.new(pointOutside(root.Position, claim))
	end
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(back)
	notice(player, problem)
end

local function findClaim(claimId: any): any
	if type(claimId) ~= "string" then
		return nil
	end
	return LandService.getClaims()[claimId]
end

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

local function removeGuest(player: Player, claimId: any, guestId: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.ownerUserId ~= player.UserId then
		return false, "You can only change land you own."
	end
	if type(guestId) ~= "number" then
		return false, "Something went wrong. Try again."
	end
	local ok, result = LandService.changeClaim(claimId, function(latest)
		if latest.ownerUserId ~= player.UserId then
			return "You can only change land you own."
		end
		latest.guests = latest.guests or {}
		latest.guests[tostring(guestId)] = nil
		return nil
	end)
	if not ok then
		return false, result
	end
	return true, "Removed from your guest list."
end

local function requestEntry(player: Player, claimId: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.status ~= "Owned" then
		return false, "That land isn't owned by anyone."
	end
	if LandAccessRules.canEnter(claim, player.UserId) then
		return false, "You can already go in."
	end
	local key = `{player.UserId}/{claimId}`
	local now = os.clock()
	if lastRequest[key] and now - lastRequest[key] < REQUEST_COOLDOWN then
		return false, "You just asked. Give the owner a moment."
	end
	local owner = Players:GetPlayerByUserId(claim.ownerUserId)
	if not owner then
		return false, `{claim.ownerName} isn't in this server right now. Try again later.`
	end
	lastRequest[key] = now
	pending[key] = player.DisplayName
	fire(owner, "Request", { claimId = claimId, userId = player.UserId, name = player.DisplayName })
	return true, `Asked {claim.ownerName}. You'll hear back here.`
end

local function answerEntry(player: Player, claimId: any, guestId: any, allow: any): (boolean, string)
	local claim = findClaim(claimId)
	if not claim or claim.ownerUserId ~= player.UserId then
		return false, "You can only answer for land you own."
	end
	if type(guestId) ~= "number" then
		return false, "Something went wrong. Try again."
	end
	local key = `{guestId}/{claimId}`
	local askerName = pending[key]
	if not askerName then
		return false, "That request has already been answered."
	end
	pending[key] = nil
	local guest = Players:GetPlayerByUserId(guestId)
	if allow ~= true then
		if guest then
			fire(guest, "Notice", `{player.DisplayName} said no this time.`)
		end
		return true, "OK, they stay out."
	end
	local guestName = askerName
	local ok, result = LandService.changeClaim(claimId, function(latest)
		if latest.ownerUserId ~= player.UserId then
			return "You can only answer for land you own."
		end
		latest.guests = latest.guests or {}
		local count = 0
		for _ in latest.guests do
			count += 1
		end
		if count >= LandAccessRules.MAX_GUESTS then
			return `Your guest list is full ({LandAccessRules.MAX_GUESTS}). Remove someone first.`
		end
		latest.guests[tostring(guestId)] = guestName
		return nil
	end)
	if not ok then
		return false, result
	end
	if guest then
		fire(guest, "Notice", `{player.DisplayName} let you in! You're on their guest list.`)
	end
	return true, `{guestName} is now on your guest list.`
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
LandAccess.requestEntry = requestEntry
LandAccess.answerEntry = answerEntry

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
	makeRemote("RequestEntry").OnServerInvoke = guarded(requestEntry)
	makeRemote("AnswerEntry").OnServerInvoke = guarded(answerEntry)

	Players.PlayerRemoving:Connect(function(player)
		lastGood[player] = nil
		lastNotice[player] = nil
		busy[player] = nil
	end)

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
