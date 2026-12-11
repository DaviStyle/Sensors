--[[
	CityBuilder
	Builds the city (streets, sidewalks, the spawn plaza, street lights and the land) from the
	measurements in ReplicatedStorage.Shared.CityLayout.
	Lives in ServerScriptService.Server.City.CityBuilder.

	The server calls CityBuilder.build() when it starts, so this code is the one source of truth
	for the city: anything inside Workspace.City is deleted and rebuilt every time.
	Put things you build by hand in a different folder in Workspace, or they will be lost.

	The world is a grid of blocks with streets between them; the middle block is the spawn plaza
	and every other block is grass land marked out in 10 x 10 stud squares. Players choose their
	own rectangle of squares inside a block; see ReplicatedStorage.Shared.LandGrid.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local CityBuilder = {}

local COLORS = {
	road = Color3.fromRGB(52, 54, 58),
	laneLine = Color3.fromRGB(240, 196, 60),
	crosswalk = Color3.fromRGB(235, 235, 235),
	sidewalk = Color3.fromRGB(176, 172, 165),
	plaza = Color3.fromRGB(205, 190, 165),
	grass = Color3.fromRGB(106, 150, 80),
	gridLine = Color3.fromRGB(70, 105, 52),
	available = Color3.fromRGB(80, 220, 120),
	pole = Color3.fromRGB(45, 47, 52),
	lamp = Color3.fromRGB(255, 226, 170),
	signBoard = Color3.fromRGB(250, 250, 245),
}

local function makePart(props: { [string]: any }): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(part :: any)[key] = value
	end
	return part
end

-- A flat slab whose top surface is at `top`, centred on (x, z).
local function makeSlab(
	name: string,
	x: number,
	z: number,
	sizeX: number,
	sizeZ: number,
	top: number,
	thickness: number
)
	return makePart({
		Name = name,
		Size = Vector3.new(sizeX, thickness, sizeZ),
		Position = Vector3.new(x, top - thickness / 2, z),
	})
end

local function makeFolder(name: string, parent: Instance): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

-- Painted markings never block players and are skipped by touch and raycast checks.
local function makeMarking(name: string, x: number, z: number, sizeX: number, sizeZ: number, top: number, color: Color3)
	local part = makeSlab(name, x, z, sizeX, sizeZ, top, 0.1)
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	return part
end

-- Dashed centre line between two points along one axis.
-- `gapAt` (optional) leaves the line clear where a zebra crossing goes.
local function addDashes(parent: Instance, axis: "X" | "Z", from: number, to: number, fixed: number, gapAt: number?)
	local DASH, SPACING, GAP_HALF_WIDTH = 8, 24, 12
	local position = from + SPACING / 2
	while position + DASH / 2 <= to do
		if gapAt and math.abs(position - gapAt) < GAP_HALF_WIDTH then
			position += SPACING
			continue
		end
		local x, z = position, fixed
		local sizeX, sizeZ = DASH, 0.6
		if axis == "Z" then
			x, z = fixed, position
			sizeX, sizeZ = 0.6, DASH
		end
		makeMarking("LaneDash", x, z, sizeX, sizeZ, CityLayout.ROAD_TOP + 0.05, COLORS.laneLine).Parent = parent
		position += SPACING
	end
end

-- Streets run along every edge between blocks, and around the outside of the world.
local function buildRoads(city: Folder)
	local roads = makeFolder("Roads", city)
	local markings = makeFolder("RoadMarkings", city)

	local origin = CityLayout.WORLD_ORIGIN
	local slot = CityLayout.SLOT_SIZE
	local world = CityLayout.WORLD_SIZE
	local width = CityLayout.ROAD_WIDTH
	local top = CityLayout.ROAD_TOP
	local minX, maxX = origin.X - width / 2, origin.X + world.X + width / 2

	-- Leave the centre line clear where the plaza's zebra crossings go.
	local plaza = CityLayout.PLAZA_CENTER
	local function crossingOn(roadAt: number, plazaAt: number, half: number): boolean
		return math.abs(math.abs(roadAt - plazaAt) - half) < 1
	end

	-- East-west streets run the full width, including the crossings.
	local streetZs = {}
	for i = 0, CityLayout.BLOCKS.Y do
		local z = origin.Z + i * slot.Y
		table.insert(streetZs, z)
		local road = makeSlab(`Street_{i}`, (minX + maxX) / 2, z, maxX - minX, width, top, 1)
		road.Material = Enum.Material.Asphalt
		road.Color = COLORS.road
		road.Parent = roads
		for j = 0, CityLayout.BLOCKS.X - 1 do
			local fromX = origin.X + j * slot.X + width / 2
			local gap = if crossingOn(z, plaza.Z, slot.Y / 2) then plaza.X else nil
			addDashes(markings, "X", fromX, fromX + slot.X - width, z, gap)
		end
	end

	-- North-south avenues are split into pieces between the streets, so they don't overlap.
	for i = 0, CityLayout.BLOCKS.X do
		local x = origin.X + i * slot.X
		for j = 1, #streetZs - 1 do
			local fromZ, toZ = streetZs[j] + width / 2, streetZs[j + 1] - width / 2
			local road = makeSlab(`Avenue_{i}_{j}`, x, (fromZ + toZ) / 2, width, toZ - fromZ, top, 1)
			road.Material = Enum.Material.Asphalt
			road.Color = COLORS.road
			road.Parent = roads
			local gap = if crossingOn(x, plaza.X, slot.X / 2) then plaza.Z else nil
			addDashes(markings, "Z", fromZ, toZ, x, gap)
		end
	end

	-- Zebra crossings from each side of the spawn plaza over to the land around it.
	local reachX = CityLayout.SLOT_SIZE.X / 2
	local reachZ = CityLayout.SLOT_SIZE.Y / 2
	for _, side in { -1, 1 } do
		local roadZ = plaza.Z + side * reachZ
		local stripe = roadZ - width / 2 + 3
		while stripe <= roadZ + width / 2 - 3 do
			makeMarking("Crosswalk", plaza.X, stripe, 12, 2, top + 0.06, COLORS.crosswalk).Parent = markings
			stripe += 4
		end
		local roadX = plaza.X + side * reachX
		stripe = roadX - width / 2 + 3
		while stripe <= roadX + width / 2 - 3 do
			makeMarking("Crosswalk", stripe, plaza.Z, 2, 12, top + 0.06, COLORS.crosswalk).Parent = markings
			stripe += 4
		end
	end
end

local function buildStreetLight(parent: Instance, position: Vector3, facing: Vector3)
	local model = Instance.new("Model")
	model.Name = "StreetLight"

	local poleHeight = 14
	local pole = makePart({
		Name = "Pole",
		Size = Vector3.new(0.8, poleHeight, 0.8),
		Position = position + Vector3.new(0, poleHeight / 2, 0),
		Material = Enum.Material.Metal,
		Color = COLORS.pole,
	})
	pole.Parent = model

	local armLength = 4
	local armCenter = position + Vector3.new(0, poleHeight - 0.3, 0) + facing * (armLength / 2)
	local arm = makePart({
		Name = "Arm",
		Size = Vector3.new(0.5, 0.5, armLength),
		CFrame = CFrame.lookAt(armCenter, armCenter + facing),
		Material = Enum.Material.Metal,
		Color = COLORS.pole,
	})
	arm.Parent = model

	local lampPosition = position + Vector3.new(0, poleHeight - 0.8, 0) + facing * armLength
	local lamp = makePart({
		Name = "Lamp",
		Size = Vector3.new(1.6, 0.6, 2.4),
		CFrame = CFrame.lookAt(lampPosition, lampPosition + facing),
		Material = Enum.Material.Neon,
		Color = COLORS.lamp,
	})
	lamp.Parent = model

	local light = Instance.new("PointLight")
	light.Color = COLORS.lamp
	light.Range = 32
	light.Brightness = 1.2
	light.Parent = lamp

	model.PrimaryPart = pole
	model.Parent = parent
end

-- A raised concrete pad under every block (what shows around the land is the sidewalk), and the
-- paved spawn plaza in the middle block.
local function buildSidewalksAndPlaza(city: Folder)
	local walks = makeFolder("Sidewalks", city)
	local lights = makeFolder("StreetLights", city)
	local size = CityLayout.BLOCK_SIZE
	local base = CityLayout.SIDEWALK_TOP
	local plazaSlot = CityLayout.PLAZA_SLOT

	for blockX = 1, CityLayout.BLOCKS.X do
		for blockZ = 1, CityLayout.BLOCKS.Y do
			local center = CityLayout.blockCenter(blockX, blockZ)
			local isPlaza = CityLayout.isPlaza(blockX, blockZ)
			local pad = makeSlab(
				if isPlaza then "ArrivalPlaza" else `BlockPad_{blockX}_{blockZ}`,
				center.X,
				center.Z,
				size.X,
				size.Y,
				base,
				base
			)
			pad.Material = if isPlaza then Enum.Material.Pavement else Enum.Material.Concrete
			pad.Color = if isPlaza then COLORS.plaza else COLORS.sidewalk
			pad.Parent = walks

			-- Street lights at the corners of the plaza and the blocks around it (lights are
			-- costly, so the far blocks go without).
			local near = math.abs(blockX - plazaSlot.X) <= 1 and math.abs(blockZ - plazaSlot.Y) <= 1
			if near then
				local halfX, halfZ = size.X / 2 - 3, size.Y / 2 - 3
				for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
					local position = Vector3.new(center.X + corner.X * halfX, base, center.Z + corner.Y * halfZ)
					buildStreetLight(lights, position, Vector3.new(0, 0, corner.Y))
				end
			end
		end
	end
end

-- A sign on a post. `lines` is a list of { text, height (share of the board), colour }.
local function buildSign(parent: Instance, name: string, position: Vector3, facing: Vector3, lines: { { any } })
	local model = Instance.new("Model")
	model.Name = name

	local postHeight = 5
	local post = makePart({
		Name = "SignPost",
		Size = Vector3.new(0.6, postHeight, 0.6),
		Position = position + Vector3.new(0, postHeight / 2, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(120, 90, 60),
	})
	post.Parent = model

	local boardPosition = position + Vector3.new(0, postHeight + 3, 0)
	local board = makePart({
		Name = "SignBoard",
		Size = Vector3.new(14, 7, 0.3),
		CFrame = CFrame.lookAt(boardPosition, boardPosition + facing),
		Material = Enum.Material.SmoothPlastic,
		Color = COLORS.signBoard,
	})
	board.Parent = model

	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = board

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = gui

	for order, line in lines do
		local label = Instance.new("TextLabel")
		label.Name = `Line{order}`
		label.LayoutOrder = order
		label.Size = UDim2.fromScale(0.92, line[2])
		label.BackgroundTransparency = 1
		label.Text = line[1]
		label.TextColor3 = line[3]
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.Parent = gui
	end

	model.PrimaryPart = post
	model.Parent = parent
end

-- Every block of land: grass marked out in 10 x 10 squares, with a glowing green edge that means
-- "for sale". The blocks next to the plaza get "Land for sale" signs facing it.
local function buildLand(city: Folder)
	local land = makeFolder("Land", city)
	local grounds = makeFolder("Ground", land)
	local lines = makeFolder("GridLines", land)
	local border = makeFolder("Border", land)
	local signs = makeFolder("Signs", land)
	local cell = LandGrid.CELL_SIZE
	local top = LandGrid.TOP

	local cheapest = LandGrid.priceRange()
	local minSide = Config.Land.MIN_SQUARES_PER_SIDE * cell
	local signLines = {
		{ "LAND FOR SALE", 0.26, Color3.fromRGB(30, 150, 70) },
		{ "Every block is for sale", 0.2, Color3.fromRGB(30, 30, 35) },
		{ `From {LandGrid.formatKTs(cheapest)} per 10 x 10 square`, 0.16, Color3.fromRGB(30, 30, 35) },
		{ `Smallest area: {minSide} x {minSide} studs`, 0.13, Color3.fromRGB(100, 100, 105) },
		{ "Press 'Pick land' to see prices", 0.13, Color3.fromRGB(100, 100, 105) },
	}
	local plazaSlot = CityLayout.PLAZA_SLOT

	for _, block in LandGrid.landBlocks() do
		local center, size = LandGrid.selectionBounds(block.land)
		local corner = center - Vector3.new(size.X / 2, 0, size.Y / 2)
		local ground =
			makeSlab(`LandGround_{block.blockX}_{block.blockZ}`, center.X, center.Z, size.X, size.Y, top, 0.4)
		ground.Material = Enum.Material.Grass
		ground.Color = COLORS.grass
		ground.Parent = grounds

		for i = 1, CityLayout.BLOCK_CELLS.X - 1 do
			makeMarking("GridLine", corner.X + i * cell, center.Z, 0.4, size.Y, top + 0.02, COLORS.gridLine).Parent =
				lines
		end
		for i = 1, CityLayout.BLOCK_CELLS.Y - 1 do
			makeMarking("GridLine", center.X, corner.Z + i * cell, size.X, 0.4, top + 0.02, COLORS.gridLine).Parent =
				lines
		end

		local edge = 0.6
		for _, piece in
			{
				{ center.X, corner.Z + edge / 2, size.X, edge },
				{ center.X, corner.Z + size.Y - edge / 2, size.X, edge },
				{ corner.X + edge / 2, center.Z, edge, size.Y - edge * 2 },
				{ corner.X + size.X - edge / 2, center.Z, edge, size.Y - edge * 2 },
			}
		do
			local line = makeMarking("Edge", piece[1], piece[2], piece[3], piece[4], top + 0.1, COLORS.available)
			line.Material = Enum.Material.Neon
			line.Parent = border
		end

		-- A sign on the edge facing the plaza, for the four blocks right next to it.
		local dx, dz = plazaSlot.X - block.blockX, plazaSlot.Y - block.blockZ
		if math.abs(dx) + math.abs(dz) == 1 then
			local facing = Vector3.new(dx, 0, dz)
			for _, along in { -1, 1 } do
				local sideways = Vector3.new(dz, 0, dx) * along
				local position = center
					+ facing * ((if dx ~= 0 then size.X else size.Y) / 2 - 3)
					+ sideways * ((if dx ~= 0 then size.Y else size.X) / 4)
				buildSign(signs, "LandSign", Vector3.new(position.X, top, position.Z), facing, signLines)
			end
		end
	end
end

-- Make the baseplate big enough to hold the whole world, with a margin.
local function fitBaseplate()
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		local world = CityLayout.WORLD_SIZE + Vector2.new(400, 400)
		local plaza = CityLayout.PLAZA_CENTER
		baseplate.Size = Vector3.new(world.X, baseplate.Size.Y, world.Y)
		baseplate.Position = Vector3.new(plaza.X, baseplate.Position.Y, plaza.Z)
	end
end

-- Deletes any old Workspace.City and builds a fresh one. Returns the new City folder.
function CityBuilder.build(): Folder
	local old = workspace:FindFirstChild("City")
	if old then
		old:Destroy()
	end

	-- Build everything while it's outside Workspace, then drop it in at once.
	local city = Instance.new("Folder")
	city.Name = "City"

	fitBaseplate()
	buildRoads(city)
	buildSidewalksAndPlaza(city)
	buildLand(city)

	city.Parent = workspace
	return city
end

return CityBuilder
