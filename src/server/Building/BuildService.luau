--[[
	BuildService
	Building on land you own: ready-made items (buildings, roads...), your own colours, and
	scratch pieces you stack into your own designs.
	Lives in ServerScriptService.Server.Building.BuildService.

	Rules, all checked here on the server:
		- only the owner of a piece of land can build on it (share holders can't)
		- everything must fit completely inside that land
		- ready-made items can't overlap each other
		- scratch pieces can be stacked up to BuildCatalog.MAX_BUILD_HEIGHT, but not twice in the
		  exact same spot
		- at most MAX_PER_PLOT items and MAX_PIECES_PER_PLOT pieces per piece of land
		- you can only repaint or remove your own things
	Building is free for now; prices can be added once players earn KTs from businesses.

	Everything in a block is saved together ("Structures_v1", key "<region>/<block>") as
	{ items = {...}, pieces = {...} }, so every server shows the same city. It's drawn in
	Workspace.City.Land.Structures, and only the things that changed are redrawn.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local LandClaims = require(ReplicatedStorage.Shared.LandClaims)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local CrossServer = require(script.Parent.Parent.Data.CrossServer)
local Store = require(script.Parent.Parent.Data.Store)
local LandService = require(script.Parent.Parent.Land.LandService)
local StructureModels = require(ReplicatedStorage.Shared.StructureModels)

local BuildService = {}

local STRUCTURES = "Structures_v1"
local BLOCK_KEY = `{CityLayout.REGION_ID}/{CityLayout.BLOCK_ID}`
local CHANGED_TOPIC = "StructuresChanged"
local REQUEST_COOLDOWN = 0.15
local EPSILON = 0.01

type Doc = { items: { [string]: any }, pieces: { [string]: any } }

local saved: Doc = { items = {}, pieces = {} }
local drawn: { [string]: { instance: Instance, key: string } } = {}
local lastRequest: { [Player]: number } = {}

local function emptyDoc(): Doc
	return { items = {}, pieces = {} }
end

local function normalise(doc: any): Doc
	doc = doc or emptyDoc()
	doc.items = doc.items or {}
	doc.pieces = doc.pieces or {}
	return doc
end

local function lookOf(thing: any): StructureModels.Look
	return { color = thing.color, trim = thing.trim or thing.color, material = thing.material }
end

local function itemRect(item: any): LandClaims.Rect
	local sizeX, sizeZ = BuildCatalog.footprint(item.kind, item.rot)
	return { minX = item.x, minZ = item.z, maxX = item.x + sizeX - 1, maxZ = item.z + sizeZ - 1 }
end

-- Studs, on the ground plane
type Box = { minX: number, maxX: number, minZ: number, maxZ: number }

local function claimBox(claim: any): Box
	local origin = LandGrid.ORIGIN
	local cell = LandGrid.CELL_SIZE
	return {
		minX = origin.X + (claim.minX - 1) * cell,
		maxX = origin.X + claim.maxX * cell,
		minZ = origin.Z + (claim.minZ - 1) * cell,
		maxZ = origin.Z + claim.maxZ * cell,
	}
end

local function pieceBox(piece: any): Box
	local size = BuildCatalog.pieceSize(piece.kind, piece.rot)
	return {
		minX = piece.x - size.X / 2,
		maxX = piece.x + size.X / 2,
		minZ = piece.z - size.Z / 2,
		maxZ = piece.z + size.Z / 2,
	}
end

local function boxInside(inner: Box, outer: Box): boolean
	return inner.minX >= outer.minX - EPSILON
		and inner.maxX <= outer.maxX + EPSILON
		and inner.minZ >= outer.minZ - EPSILON
		and inner.maxZ <= outer.maxZ + EPSILON
end

local function cellsInside(inner: LandClaims.Rect, outer: LandClaims.Rect): boolean
	return inner.minX >= outer.minX
		and inner.maxX <= outer.maxX
		and inner.minZ >= outer.minZ
		and inner.maxZ <= outer.maxZ
end

-- Drawing ------------------------------------------------------------------------------------

local function getFolder(): Folder
	local land = workspace:WaitForChild("City"):WaitForChild("Land")
	local folder = land:FindFirstChild("Structures")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Structures"
		folder.Parent = land
	end
	return folder :: Folder
end

local function drawItem(id: string, item: any): Instance?
	if not BuildCatalog.items[item.kind] then
		return nil
	end
	local rect = itemRect(item)
	local center = LandGrid.selectionBounds(rect)
	local model = StructureModels.build(item.kind, lookOf(item))
	model.Name = `Structure_{id}`
	model:PivotTo(CFrame.new(center) * BuildCatalog.turn(item.rot))
	model:SetAttribute("StructureId", id)
	model:SetAttribute("Kind", item.kind)
	model:SetAttribute("MinX", rect.minX)
	model:SetAttribute("MinZ", rect.minZ)
	model:SetAttribute("MaxX", rect.maxX)
	model:SetAttribute("MaxZ", rect.maxZ)
	model:SetAttribute("OwnerUserId", item.ownerUserId)
	model:SetAttribute("ClaimId", item.claimId)
	return model
end

local function drawPiece(id: string, piece: any): Instance?
	local info = BuildCatalog.pieces[piece.kind]
	if not info then
		return nil
	end
	local position = Vector3.new(piece.x, LandGrid.TOP + piece.y + info.size.Y / 2, piece.z)
	local part =
		StructureModels.buildPiece(piece.kind, CFrame.new(position) * BuildCatalog.turn(piece.rot), lookOf(piece))
	part.Name = `Piece_{id}`
	part:SetAttribute("PieceId", id)
	part:SetAttribute("Kind", piece.kind)
	part:SetAttribute("OwnerUserId", piece.ownerUserId)
	part:SetAttribute("ClaimId", piece.claimId)
	return part
end

-- Redraw only what changed since last time.
local function render()
	local folder = getFolder()
	local wanted: { [string]: { draw: () -> Instance?, key: string } } = {}
	for id, item in saved.items do
		wanted[`i_{id}`] = {
			key = HttpService:JSONEncode(item),
			draw = function()
				return drawItem(id, item)
			end,
		}
	end
	for id, piece in saved.pieces do
		wanted[`p_{id}`] = {
			key = HttpService:JSONEncode(piece),
			draw = function()
				return drawPiece(id, piece)
			end,
		}
	end
	for drawId, entry in drawn do
		local want = wanted[drawId]
		if not want or want.key ~= entry.key then
			entry.instance:Destroy()
			drawn[drawId] = nil
		end
	end
	for drawId, want in wanted do
		if not drawn[drawId] then
			local instance = want.draw()
			if instance then
				instance.Parent = folder
				drawn[drawId] = { instance = instance, key = want.key }
			end
		end
	end
end

local function use(doc: any)
	saved = normalise(doc)
	render()
end

local function reload()
	local ok, doc = Store.get(STRUCTURES, BLOCK_KEY)
	if ok then
		use(doc)
	end
end

-- Checks ---------------------------------------------------------------------------------------

local function tooSoon(player: Player): boolean
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < REQUEST_COOLDOWN then
		return true
	end
	lastRequest[player] = now
	return false
end

local function isWholeNumber(value: any): boolean
	return type(value) == "number" and value == value and math.floor(value) == value
end

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < 1e6
end

local function validLook(look: any): boolean
	return type(look) == "table"
		and BuildCatalog.validColor(look.color)
		and BuildCatalog.validColor(look.trim)
		and BuildCatalog.validMaterial(look.material)
end

type Area = { claim: any, rect: LandClaims.Rect, isOwner: boolean }

--[[
	Where `userId` may build: land they own (except spots they've sold or are selling), and
	spots they bought on someone else's land.
]]
local function buildAreas(userId: number): { Area }
	local list = {}
	for _, claim in LandService.getClaims() do
		if claim.status == "Owned" then
			if claim.ownerUserId == userId then
				table.insert(list, { claim = claim, rect = claim, isOwner = true })
			end
			for _, spot in claim.spots or {} do
				if spot.status == "Sold" and spot.ownerUserId == userId then
					table.insert(list, { claim = claim, rect = spot, isOwner = false })
				end
			end
		end
	end
	return list
end

local function boxesOverlap(a: Box, b: Box): boolean
	return a.minX < b.maxX - EPSILON
		and b.minX < a.maxX - EPSILON
		and a.minZ < b.maxZ - EPSILON
		and b.minZ < a.maxZ - EPSILON
end

local function claimForItem(userId: number, rect: LandClaims.Rect): any
	for _, area in buildAreas(userId) do
		if cellsInside(rect, area.rect) then
			local blocked = false
			if area.isOwner then
				for _, spot in area.claim.spots or {} do
					blocked = blocked or LandClaims.overlaps(spot, rect)
				end
			end
			if not blocked then
				return area.claim
			end
		end
	end
	return nil
end

local function claimForPiece(userId: number, box: Box): any
	for _, area in buildAreas(userId) do
		if boxInside(box, claimBox(area.rect)) then
			local blocked = false
			if area.isOwner then
				for _, spot in area.claim.spots or {} do
					blocked = blocked or boxesOverlap(claimBox(spot), box)
				end
			end
			if not blocked then
				return area.claim
			end
		end
	end
	return nil
end

local function itemProblem(doc: Doc, item: any): string?
	local rect = itemRect(item)
	local count = 0
	for _, other in doc.items do
		if other.claimId == item.claimId then
			count += 1
		end
		if LandClaims.overlaps(itemRect(other), rect) then
			return "Something is already built there."
		end
	end
	if count >= BuildCatalog.MAX_PER_PLOT then
		return `Your land can hold at most {BuildCatalog.MAX_PER_PLOT} ready-made things.`
	end
	return nil
end

local function pieceProblem(doc: Doc, piece: any): string?
	local count = 0
	for _, other in doc.pieces do
		if other.claimId == piece.claimId then
			count += 1
		end
		if
			other.kind == piece.kind
			and other.rot % 2 == piece.rot % 2
			and math.abs(other.x - piece.x) < EPSILON
			and math.abs(other.z - piece.z) < EPSILON
			and math.abs(other.y - piece.y) < EPSILON
		then
			return "There's already one exactly there."
		end
	end
	if count >= BuildCatalog.MAX_PIECES_PER_PLOT then
		return `Your land can hold at most {BuildCatalog.MAX_PIECES_PER_PLOT} pieces.`
	end
	return nil
end

-- Saving ---------------------------------------------------------------------------------------

-- Change the saved block with `transform`, which returns nil plus a reason to refuse.
local function save(transform: (Doc) -> string?): (boolean, string?)
	local refusedFor: string? = nil
	local ok, doc = Store.update(STRUCTURES, BLOCK_KEY, function(old)
		local current = normalise(old)
		refusedFor = transform(current)
		if refusedFor then
			return nil
		end
		return current
	end)
	if not ok or not doc then
		reload()
		return false, refusedFor or "Couldn't save that. Try again."
	end
	use(doc)
	CrossServer.publish(CHANGED_TOPIC, { block = BLOCK_KEY })
	return true, nil
end

-- Actions --------------------------------------------------------------------------------------

local function placeStructure(player: Player, kind: any, x: any, z: any, rot: any, look: any): (boolean, string)
	if type(kind) ~= "string" or not BuildCatalog.items[kind] then
		return false, "Pick something to build first."
	end
	if not (isWholeNumber(x) and isWholeNumber(z) and isWholeNumber(rot)) or rot < 0 or rot > 3 then
		return false, "Something went wrong. Try again."
	end
	if look == nil then
		local info = BuildCatalog.items[kind]
		look = { color = info.color, trim = info.trim, material = info.material }
	end
	if not validLook(look) then
		return false, "Pick a colour and material."
	end
	local item = {
		kind = kind,
		x = x,
		z = z,
		rot = rot,
		color = look.color,
		trim = look.trim,
		material = look.material,
		ownerUserId = player.UserId,
		claimId = "",
	}
	local claim = claimForItem(player.UserId, itemRect(item))
	if not claim then
		return false, "That has to fit inside your land or spot, and not on a spot you're selling."
	end
	item.claimId = claim.id
	local problem = itemProblem(saved, item)
	if problem then
		return false, problem
	end
	local ok, reason = save(function(doc)
		local refused = itemProblem(doc, item)
		if not refused then
			doc.items[HttpService:GenerateGUID(false)] = item
		end
		return refused
	end)
	if not ok then
		return false, reason or "Couldn't save that."
	end
	return true, `Built: {BuildCatalog.items[kind].name}.`
end

local function placePiece(
	player: Player,
	kind: any,
	x: any,
	z: any,
	bottom: any,
	rot: any,
	look: any
): (boolean, string)
	if type(kind) ~= "string" or not BuildCatalog.pieces[kind] then
		return false, "Pick a piece first."
	end
	if not (isFiniteNumber(x) and isFiniteNumber(z) and isFiniteNumber(bottom) and isWholeNumber(rot)) then
		return false, "Something went wrong. Try again."
	end
	if rot < 0 or rot > 3 then
		return false, "Something went wrong. Try again."
	end
	if not validLook(look) then
		return false, "Pick a colour and material."
	end
	local px, pz, py = BuildCatalog.snapPiece(kind, rot, x, z, bottom)
	local height = BuildCatalog.pieceSize(kind, rot).Y
	if py + height > BuildCatalog.MAX_BUILD_HEIGHT + EPSILON then
		return false, `You can build up to {BuildCatalog.MAX_BUILD_HEIGHT} studs high.`
	end
	local piece = {
		kind = kind,
		x = px,
		y = py,
		z = pz,
		rot = rot,
		color = look.color,
		material = look.material,
		ownerUserId = player.UserId,
		claimId = "",
	}
	local claim = claimForPiece(player.UserId, pieceBox(piece))
	if not claim then
		return false, "That has to fit inside your land or spot, and not on a spot you're selling."
	end
	piece.claimId = claim.id
	local problem = pieceProblem(saved, piece)
	if problem then
		return false, problem
	end
	local ok, reason = save(function(doc)
		local refused = pieceProblem(doc, piece)
		if not refused then
			doc.pieces[HttpService:GenerateGUID(false)] = piece
		end
		return refused
	end)
	if not ok then
		return false, reason or "Couldn't save that."
	end
	return true, `Placed: {BuildCatalog.pieces[kind].name}.`
end

-- Finds your own item or piece by id. `which` is "item" or "piece".
local function findOwn(doc: Doc, player: Player, which: any, id: any): any
	if type(id) ~= "string" then
		return nil
	end
	local list = if which == "item" then doc.items elseif which == "piece" then doc.pieces else nil
	local thing = list and list[id]
	if thing and thing.ownerUserId == player.UserId then
		return thing
	end
	return nil
end

local function removeBuilt(player: Player, which: any, id: any): (boolean, string)
	if not findOwn(saved, player, which, id) then
		return false, "You can only remove your own things."
	end
	local ok = save(function(doc)
		if not findOwn(doc, player, which, id) then
			return "You can only remove your own things."
		end
		if which == "item" then
			doc.items[id] = nil
		else
			doc.pieces[id] = nil
		end
		return nil
	end)
	return ok, if ok then "Removed." else "Couldn't remove that. Try again."
end

local function paintBuilt(player: Player, which: any, id: any, look: any): (boolean, string)
	if not validLook(look) then
		return false, "Pick a colour and material."
	end
	if not findOwn(saved, player, which, id) then
		return false, "You can only paint your own things."
	end
	local ok = save(function(doc)
		local thing = findOwn(doc, player, which, id)
		if not thing then
			return "You can only paint your own things."
		end
		thing.color = look.color
		thing.material = look.material
		if which == "item" then
			thing.trim = look.trim
		end
		return nil
	end)
	return ok, if ok then "Painted." else "Couldn't paint that. Try again."
end

local function makeRemote(name: string): RemoteFunction
	local folder = ReplicatedStorage:WaitForChild("Remotes")
	local remote = Instance.new("RemoteFunction")
	remote.Name = name
	remote.Parent = folder
	return remote
end

local function guarded(action: (Player, ...any) -> (boolean, string)): (Player, ...any) -> (boolean, string)
	return function(player, ...)
		if tooSoon(player) then
			return false, "Slow down a little."
		end
		return action(player, ...)
	end
end

-- For saved designs (DesignService) -----------------------------------------------------------

-- Your land that fully contains `rect` (in squares), if any.
-- Every ready-made item built in this block, as last saved. Read-only.
function BuildService.getItems(): { [string]: any }
	return saved.items
end

-- The drawn Model of a ready-made item, if it's drawn right now.
function BuildService.modelOf(itemId: string): Instance?
	local entry = drawn[`i_{itemId}`]
	return entry and entry.instance
end

function BuildService.ownedClaimFor(userId: number, rect: LandClaims.Rect): any
	return claimForItem(userId, rect)
end

-- Every scratch piece on `claimId` that reaches into `box` (studs).
-- Land changed hands: everything the old owner built on it now belongs to the new owner.
-- (Things built in spots belong to the spot owners, so they stay theirs.)
function BuildService.handOver(claimId: string, fromUserId: number, toUserId: number): boolean
	local ok = save(function(doc)
		for _, list in { doc.items, doc.pieces } do
			for _, thing in list do
				if thing.claimId == claimId and thing.ownerUserId == fromUserId then
					thing.ownerUserId = toUserId
				end
			end
		end
		return nil
	end)
	return ok
end

function BuildService.piecesInBox(claimId: string, box: Box): { any }
	local list = {}
	for _, piece in saved.pieces do
		if piece.claimId == claimId and boxesOverlap(pieceBox(piece), box) then
			table.insert(list, piece)
		end
	end
	return list
end

-- The ground area of `rect` (in squares) in studs.
function BuildService.areaBox(rect: LandClaims.Rect): Box
	return claimBox(rect)
end

-- Copies of your own scratch pieces whose centres are inside `rect` (in squares).
function BuildService.piecesIn(userId: number, rect: LandClaims.Rect): { any }
	local box = claimBox(rect)
	local list = {}
	for _, piece in saved.pieces do
		if
			piece.ownerUserId == userId
			and piece.x > box.minX
			and piece.x < box.maxX
			and piece.z > box.minZ
			and piece.z < box.maxZ
		then
			table.insert(list, table.clone(piece))
		end
	end
	return list
end

--[[
	Adds many scratch pieces to `claim` at once, all or nothing. Each piece needs kind, x, y, z
	(world studs, y above the ground), rot, color and material. Pieces that would land exactly on
	an existing one are skipped.
	Positions are kept as given (designs are already on the grid; snapping again after a turn
	would push thin pieces like walls across a grid line), just tidied to avoid rounding noise.
]]
function BuildService.addPieces(player: Player, claim: any, pieces: { any }): (boolean, string)
	local ready = {}
	for _, raw in pieces do
		if
			not BuildCatalog.pieces[raw.kind]
			or not isWholeNumber(raw.rot)
			or not validLook({ color = raw.color, trim = raw.color, material = raw.material })
		then
			return false, "That design has a piece the game doesn't know."
		end
		if not (isFiniteNumber(raw.x) and isFiniteNumber(raw.z) and isFiniteNumber(raw.y)) then
			return false, "Something went wrong. Try again."
		end
		local rot = raw.rot % 4
		local step = BuildCatalog.PIECE_HEIGHT_STEP
		local px = math.floor(raw.x * 1000 + 0.5) / 1000
		local pz = math.floor(raw.z * 1000 + 0.5) / 1000
		local py = math.max(0, math.floor(raw.y / step + 0.5) * step)
		local piece = {
			kind = raw.kind,
			x = px,
			y = py,
			z = pz,
			rot = rot,
			color = raw.color,
			material = raw.material,
			ownerUserId = player.UserId,
			claimId = claim.id,
		}
		if py + BuildCatalog.pieceSize(raw.kind, rot).Y > BuildCatalog.MAX_BUILD_HEIGHT + EPSILON then
			return false, `That would go higher than {BuildCatalog.MAX_BUILD_HEIGHT} studs.`
		end
		if claimForPiece(player.UserId, pieceBox(piece)) ~= claim then
			return false, "That has to fit inside your land or spot, and not on a spot you're selling."
		end
		table.insert(ready, piece)
	end
	local added = 0
	local ok, reason = save(function(doc)
		added = 0
		local count = 0
		for _, other in doc.pieces do
			if other.claimId == claim.id then
				count += 1
			end
		end
		for _, piece in ready do
			local problem = pieceProblem(doc, piece)
			if problem == nil then
				doc.pieces[HttpService:GenerateGUID(false)] = piece
				added += 1
			elseif count + added >= BuildCatalog.MAX_PIECES_PER_PLOT then
				return problem
			end
		end
		if count + added > BuildCatalog.MAX_PIECES_PER_PLOT then
			return `Your land can hold at most {BuildCatalog.MAX_PIECES_PER_PLOT} pieces.`
		end
		return nil
	end)
	if not ok then
		return false, reason or "Couldn't save that."
	end
	if added == 0 then
		return false, "That design is already built there."
	end
	return true, `Placed {added} pieces.`
end

-- Exposed so the rules can be tested from Studio.
BuildService.placeStructure = placeStructure
BuildService.placePiece = placePiece
BuildService.removeBuilt = removeBuilt
BuildService.paintBuilt = paintBuilt

function BuildService.start()
	getFolder()
	reload()

	makeRemote("PlaceStructure").OnServerInvoke = guarded(placeStructure)
	makeRemote("PlacePiece").OnServerInvoke = guarded(placePiece)
	makeRemote("RemoveBuilt").OnServerInvoke = guarded(removeBuilt)
	makeRemote("PaintBuilt").OnServerInvoke = guarded(paintBuilt)

	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)

	CrossServer.subscribe(CHANGED_TOPIC, function(data)
		if data.block == BLOCK_KEY then
			reload()
		end
	end)

	task.spawn(function()
		while true do
			task.wait(30)
			reload()
		end
	end)
end

return BuildService
