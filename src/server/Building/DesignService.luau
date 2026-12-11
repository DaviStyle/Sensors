--[[
	DesignService
	Your own saved designs (templates). Lives in ServerScriptService.Server.Building.DesignService.

	Build something from scratch pieces, then save the area it stands on as a named design. Later
	you can place that design again, turned any way, anywhere on land you own: every piece comes
	back with its own colours and material.

	Designs belong to the player and go with them to any land and any server. They're saved in
	"Designs_v1", key "player_<userId>", as { designs = { [name] = Design } }, with each piece's
	position measured from the north-west corner of the saved area.
	Design names are only ever shown to the player who typed them.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LandClaims = require(ReplicatedStorage.Shared.LandClaims)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local Store = require(script.Parent.Parent.Data.Store)
local BuildService = require(script.Parent.BuildService)

local DesignService = {}

local DESIGNS = "Designs_v1"
local MAX_DESIGNS = 12
local MAX_DESIGN_PIECES = 300
local MAX_NAME_LENGTH = 24
local REQUEST_COOLDOWN = 0.5

local lastRequest: { [number]: number } = {}

local function keyFor(userId: number): string
	return `player_{userId}`
end

local function tooSoon(userId: number): boolean
	local now = os.clock()
	if lastRequest[userId] and now - lastRequest[userId] < REQUEST_COOLDOWN then
		return true
	end
	lastRequest[userId] = now
	return false
end

-- A tidy design name, or nil if it isn't usable.
local function cleanName(name: any): string?
	if type(name) ~= "string" then
		return nil
	end
	name = name:gsub("[%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #name == 0 or utf8.len(name) == nil or (utf8.len(name) :: number) > MAX_NAME_LENGTH then
		return nil
	end
	return name
end

local function readRect(rect: any): LandClaims.Rect?
	if type(rect) ~= "table" then
		return nil
	end
	for _, field in { "minX", "minZ", "maxX", "maxZ" } do
		local value = rect[field]
		if type(value) ~= "number" or value ~= value or math.floor(value) ~= value then
			return nil
		end
	end
	if rect.minX > rect.maxX or rect.minZ > rect.maxZ then
		return nil
	end
	return { minX = rect.minX, minZ = rect.minZ, maxX = rect.maxX, maxZ = rect.maxZ }
end

local function loadDesigns(userId: number): { [string]: any }?
	local ok, doc = Store.get(DESIGNS, keyFor(userId))
	if not ok then
		return nil
	end
	return (doc and doc.designs) or {}
end

local function saveDesign(player: Player, name: any, rawRect: any): (boolean, string)
	local cleaned = cleanName(name)
	if not cleaned then
		return false, `Type a name for your design first (up to {MAX_NAME_LENGTH} letters).`
	end
	local rect = readRect(rawRect)
	if not rect then
		return false, "Something went wrong. Try again."
	end
	if not BuildService.ownedClaimFor(player.UserId, rect) then
		return false, "Drag over an area inside land you own."
	end
	local pieces = BuildService.piecesIn(player.UserId, rect)
	if #pieces == 0 then
		return false, "There are no scratch pieces of yours in that area."
	end
	if #pieces > MAX_DESIGN_PIECES then
		return false, `A design can have at most {MAX_DESIGN_PIECES} pieces.`
	end

	local box = BuildService.areaBox(rect)
	local saved = {}
	for _, piece in pieces do
		table.insert(saved, {
			kind = piece.kind,
			x = piece.x - box.minX,
			y = piece.y,
			z = piece.z - box.minZ,
			rot = piece.rot,
			color = piece.color,
			material = piece.material,
		})
	end
	local design = {
		w = rect.maxX - rect.minX + 1,
		d = rect.maxZ - rect.minZ + 1,
		pieces = saved,
		savedAt = os.time(),
	}

	local refusedFor: string? = nil
	local ok, doc = Store.update(DESIGNS, keyFor(player.UserId), function(old)
		local current = old or { designs = {} }
		current.designs = current.designs or {}
		local count = 0
		for _ in current.designs do
			count += 1
		end
		if not current.designs[cleaned] and count >= MAX_DESIGNS then
			refusedFor = `You can keep up to {MAX_DESIGNS} designs. Remove one first.`
			return nil
		end
		current.designs[cleaned] = design
		return current
	end)
	if not ok or not doc then
		return false, refusedFor or "Couldn't save your design. Try again."
	end
	return true, `Saved "{cleaned}" ({#saved} pieces).`
end

local function listDesigns(player: Player): { any }
	local designs = loadDesigns(player.UserId) or {}
	local list = {}
	for name, design in designs do
		table.insert(list, { name = name, w = design.w, d = design.d, count = #design.pieces })
	end
	table.sort(list, function(a, b)
		return a.name:lower() < b.name:lower()
	end)
	return list
end

local function deleteDesign(player: Player, name: any): (boolean, string)
	if type(name) ~= "string" then
		return false, "Something went wrong. Try again."
	end
	local found = false
	local ok = Store.update(DESIGNS, keyFor(player.UserId), function(old)
		found = old ~= nil and old.designs ~= nil and old.designs[name] ~= nil
		if not found then
			return nil
		end
		old.designs[name] = nil
		return old
	end)
	if not ok or not found then
		return false, "Couldn't find that design."
	end
	return true, `Removed the design "{name}".`
end

--[[
	Place design `name` with its north-west corner on square (x, z), turned `rot` quarter turns.
	Turning swaps the design's width and depth, and turns every piece with it.
]]
local function placeDesign(player: Player, name: any, x: any, z: any, rot: any): (boolean, string)
	if type(name) ~= "string" then
		return false, "Pick a design first."
	end
	for _, value in { x, z, rot } do
		if type(value) ~= "number" or value ~= value or math.floor(value) ~= value then
			return false, "Something went wrong. Try again."
		end
	end
	if rot < 0 or rot > 3 then
		return false, "Something went wrong. Try again."
	end
	local designs = loadDesigns(player.UserId)
	if not designs then
		return false, "Couldn't load your designs. Try again."
	end
	local design = designs[name]
	if not design then
		return false, "Couldn't find that design."
	end

	local w, d = design.w, design.d
	if rot % 2 == 1 then
		w, d = d, w
	end
	local rect = { minX = x, minZ = z, maxX = x + w - 1, maxZ = z + d - 1 }
	local claim = BuildService.ownedClaimFor(player.UserId, rect)
	if not claim then
		return false, "That design has to fit completely inside land you own."
	end

	local cell = LandGrid.CELL_SIZE
	local box = BuildService.areaBox(rect)
	local pieces = {}
	for _, piece in design.pieces do
		-- Measure from the centre of the saved area, turn, then measure from the new corner.
		local cx, cz = piece.x - design.w * cell / 2, piece.z - design.d * cell / 2
		for _ = 1, rot do
			cx, cz = -cz, cx
		end
		table.insert(pieces, {
			kind = piece.kind,
			x = box.minX + w * cell / 2 + cx,
			y = piece.y,
			z = box.minZ + d * cell / 2 + cz,
			rot = (piece.rot + rot) % 4,
			color = piece.color,
			material = piece.material,
		})
	end
	return BuildService.addPieces(player, claim, pieces)
end

local function makeRemote(name: string): RemoteFunction
	local remote = Instance.new("RemoteFunction")
	remote.Name = name
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	return remote
end

-- Exposed so the rules can be tested from Studio.
DesignService.saveDesign = saveDesign
DesignService.listDesigns = listDesigns
DesignService.deleteDesign = deleteDesign
DesignService.placeDesign = placeDesign
DesignService.LIMITS = { designs = MAX_DESIGNS, pieces = MAX_DESIGN_PIECES, name = MAX_NAME_LENGTH }

function DesignService.start()
	makeRemote("SaveDesign").OnServerInvoke = function(player, name, rect)
		if tooSoon(player.UserId) then
			return false, "Slow down a little."
		end
		return saveDesign(player, name, rect)
	end
	makeRemote("ListDesigns").OnServerInvoke = function(player)
		return listDesigns(player)
	end
	makeRemote("DeleteDesign").OnServerInvoke = function(player, name)
		if tooSoon(player.UserId) then
			return false, "Slow down a little."
		end
		return deleteDesign(player, name)
	end
	makeRemote("PlaceDesign").OnServerInvoke = function(player, name, x, z, rot)
		if tooSoon(player.UserId) then
			return false, "Slow down a little."
		end
		return placeDesign(player, name, x, z, rot)
	end
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastRequest[player.UserId] = nil
	end)
end

return DesignService
