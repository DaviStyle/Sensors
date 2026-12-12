--[[
	CityBuilder
	Builds the city (streets, sidewalks, the spawn plaza, street lights and the land) from the
	measurements in ReplicatedStorage.Shared.CityLayout.
	Lives in ServerScriptService.Server.City.CityBuilder.

	The server calls CityBuilder.build() when it starts, so this code is the one source of truth
	for the city: anything inside Workspace.City is deleted and rebuilt every time.
	Put things you build by hand in a different folder in Workspace, or they will be lost.

	The spawn plaza sits in the middle with a ring road around it; everything else is one joined
	stretch of grass marked out in 10 x 10 stud squares. Players choose their
	own rectangle of squares anywhere on the grass; see ReplicatedStorage.Shared.LandGrid.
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

-- The ring road around the spawn plaza, with a dashed centre line and a zebra crossing on each side.
local function buildRoads(city: Folder)
	local roads = makeFolder("Roads", city)
	local markings = makeFolder("RoadMarkings", city)

	local plaza = CityLayout.PLAZA_CENTER
	local outer = CityLayout.AREA_SIZE
	local width = CityLayout.ROAD_WIDTH
	local top = CityLayout.ROAD_TOP
	local midX, midZ = (outer.X - width) / 2, (outer.Y - width) / 2 -- centre line of each side

	for _, side in { -1, 1 } do
		-- North and south sides run the full width; east and west fit between them.
		local ns = makeSlab(`RingRoad_NS{side}`, plaza.X, plaza.Z + side * midZ, outer.X, width, top, 1)
		local ew = makeSlab(`RingRoad_EW{side}`, plaza.X + side * midX, plaza.Z, width, outer.Y - width * 2, top, 1)
		for _, road in { ns, ew } do
			road.Material = Enum.Material.Asphalt
			road.Color = COLORS.road
			road.Parent = roads
		end
		addDashes(markings, "X", plaza.X - midX, plaza.X + midX, plaza.Z + side * midZ, plaza.X)
		addDashes(markings, "Z", plaza.Z - midZ, plaza.Z + midZ, plaza.X + side * midX, plaza.Z)

		local roadZ = plaza.Z + side * midZ
		local stripe = roadZ - width / 2 + 3
		while stripe <= roadZ + width / 2 - 3 do
			makeMarking("Crosswalk", plaza.X, stripe, 12, 2, top + 0.06, COLORS.crosswalk).Parent = markings
			stripe += 4
		end
		local roadX = plaza.X + side * midX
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
	lamp:AddTag("NightLight")

	local light = Instance.new("PointLight")
	light.Color = COLORS.lamp
	light.Range = 40
	light.Brightness = 1.6
	light.Parent = lamp

	model.PrimaryPart = pole
	model.Parent = parent
end

-- A park bench players can sit on, facing `facing`.
local function buildBench(parent: Instance, position: Vector3, facing: Vector3)
	local model = Instance.new("Model")
	model.Name = "Bench"
	local look = CFrame.lookAt(position, position + facing)
	local wood = Color3.fromRGB(150, 100, 60)
	for _, x in { -2.6, 2.6 } do
		makePart({
			Name = "Leg",
			Size = Vector3.new(0.4, 1.8, 1.8),
			CFrame = look * CFrame.new(x, 0.9, 0),
			Material = Enum.Material.Metal,
			Color = COLORS.pole,
			Parent = model,
		})
	end
	local seat = Instance.new("Seat")
	seat.Name = "Seat"
	seat.Anchored = true
	seat.Size = Vector3.new(6, 0.4, 2)
	seat.CFrame = look * CFrame.new(0, 2, 0)
	seat.Material = Enum.Material.Wood
	seat.Color = wood
	seat.TopSurface = Enum.SurfaceType.Smooth
	seat.Parent = model
	makePart({
		Name = "Back",
		Size = Vector3.new(6, 1.6, 0.3),
		CFrame = look * CFrame.new(0, 3.2, 1) * CFrame.Angles(math.rad(-12), 0, 0),
		Material = Enum.Material.Wood,
		Color = wood,
		Parent = model,
	})
	model.PrimaryPart = seat
	model.Parent = parent
end

-- A round tree in a stone planter with flowers.
local function buildTree(parent: Instance, position: Vector3)
	local model = Instance.new("Model")
	model.Name = "Tree"
	makePart({
		Name = "Planter",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.2, 7, 7),
		CFrame = CFrame.new(position + Vector3.new(0, 0.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(150, 145, 140),
		Parent = model,
	})
	makePart({
		Name = "Soil",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 6.2, 6.2),
		CFrame = CFrame.new(position + Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Grass,
		Color = Color3.fromRGB(80, 120, 55),
		Parent = model,
	})
	for i, color in { Color3.fromRGB(240, 90, 120), Color3.fromRGB(250, 210, 80), Color3.fromRGB(170, 110, 230) } do
		local angle = i * math.pi * 2 / 3
		makePart({
			Name = "Flowers",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(1.4, 1.4, 1.4),
			Position = position + Vector3.new(math.cos(angle) * 2.2, 1.6, math.sin(angle) * 2.2),
			Material = Enum.Material.SmoothPlastic,
			Color = color,
			CanCollide = false,
			Parent = model,
		})
	end
	makePart({
		Name = "Trunk",
		Size = Vector3.new(1.2, 9, 1.2),
		Position = position + Vector3.new(0, 5.5, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(110, 75, 45),
		Parent = model,
	})
	for _, spot in
		{ Vector3.new(0, 11, 0), Vector3.new(-2.2, 9.5, 1), Vector3.new(2.2, 9.8, -1), Vector3.new(0.4, 13, 0.4) }
	do
		makePart({
			Name = "Leaves",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(6.5, 6.5, 6.5),
			Position = position + spot,
			Material = Enum.Material.Grass,
			Color = Color3.fromRGB(70, 140, 60),
			CanCollide = false,
			Parent = model,
		})
	end
	model.Parent = parent
end

-- Benches around the spawn, and trees in planters further out.
local function buildPlazaPark(parent: Instance)
	local park = makeFolder("Park", parent)
	local center = CityLayout.PLAZA_CENTER
	local top = CityLayout.SIDEWALK_TOP
	for _, dir in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
		local side = Vector3.new(dir.Z, 0, dir.X)
		for _, along in { -9, 9 } do
			local at = center + dir * 24 + side * along
			buildBench(park, Vector3.new(at.X, top, at.Z), -dir)
		end
	end
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		for _, spot in { Vector2.new(36, 36), Vector2.new(20, 40), Vector2.new(40, 20) } do
			local x = center.X + corner.X * spot.X
			local z = center.Z + corner.Y * spot.Y
			buildTree(park, Vector3.new(x, top, z))
		end
	end
end

-- The paved spawn plaza inside the ring road, with street lights at its corners.
local function buildSidewalksAndPlaza(city: Folder)
	local walks = makeFolder("Sidewalks", city)
	local lights = makeFolder("StreetLights", city)
	local size = CityLayout.PLAZA_SIZE
	local base = CityLayout.SIDEWALK_TOP
	local center = CityLayout.PLAZA_CENTER

	local pad = makeSlab("ArrivalPlaza", center.X, center.Z, size.X, size.Y, base, base)
	pad.Material = Enum.Material.Pavement
	pad.Color = COLORS.plaza
	pad.Parent = walks

	local halfX, halfZ = size.X / 2 - 3, size.Y / 2 - 3
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		local position = Vector3.new(center.X + corner.X * halfX, base, center.Z + corner.Y * halfZ)
		buildStreetLight(lights, position, Vector3.new(0, 0, corner.Y))
		local sideways = Vector3.new(center.X + corner.X * halfX, base, center.Z + corner.Y * (halfZ - 30))
		buildStreetLight(lights, sideways, Vector3.new(corner.X, 0, 0))
	end
	buildPlazaPark(walks)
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

-- All the land: one joined stretch of grass marked out in 10 x 10 squares, drawn area by area.
-- "Land for sale" signs stand just outside the ring road, facing the plaza.
local function buildLand(city: Folder)
	local land = makeFolder("Land", city)
	local grounds = makeFolder("Ground", land)
	local lines = makeFolder("GridLines", land)
	local signs = makeFolder("Signs", land)
	local cell = LandGrid.CELL_SIZE
	local top = LandGrid.TOP

	local cheapest = LandGrid.priceRange()
	local minSide = Config.Land.MIN_SQUARES_PER_SIDE * cell
	local signLines = {
		{ "LAND FOR SALE", 0.26, Color3.fromRGB(30, 150, 70) },
		{ "All the grass is for sale", 0.2, Color3.fromRGB(30, 30, 35) },
		{ `From {LandGrid.formatKTs(cheapest)} per 10 x 10 square`, 0.16, Color3.fromRGB(30, 30, 35) },
		{ `Smallest area: {minSide} x {minSide} studs`, 0.13, Color3.fromRGB(100, 100, 105) },
		{ "Open the menu, then Buy land", 0.13, Color3.fromRGB(100, 100, 105) },
	}

	-- Build the land in big tiles of TILE x TILE areas, so a large map doesn't need thousands of parts.
	-- The tile with the spawn in it is built area by area, leaving a hole for the plaza.
	local function landPiece(name: string, minX: number, minZ: number, maxX: number, maxZ: number)
		local rect = { minX = minX, minZ = minZ, maxX = maxX, maxZ = maxZ }
		local center, size = LandGrid.selectionBounds(rect)
		local corner = center - Vector3.new(size.X / 2, 0, size.Y / 2)
		local ground = makeSlab(name, center.X, center.Z, size.X, size.Y, top, 0.4)
		ground.Material = Enum.Material.Grass
		ground.Color = COLORS.grass
		ground.Parent = grounds
		-- Grid lines on the west and north edge of every square (the next piece draws its own).
		for i = 0, maxX - minX do
			makeMarking("GridLine", corner.X + i * cell, center.Z, 0.4, size.Y, top + 0.02, COLORS.gridLine).Parent =
				lines
		end
		for i = 0, maxZ - minZ do
			makeMarking("GridLine", center.X, corner.Z + i * cell, size.X, 0.4, top + 0.02, COLORS.gridLine).Parent =
				lines
		end
	end
	local TILE = 5 -- areas per tile side (1,000 studs; parts can't be longer than 2,048)
	local plazaArea = CityLayout.PLAZA_AREA
	for tileX = 1, CityLayout.AREAS.X, TILE do
		for tileZ = 1, CityLayout.AREAS.Y, TILE do
			local lastX = math.min(tileX + TILE - 1, CityLayout.AREAS.X)
			local lastZ = math.min(tileZ + TILE - 1, CityLayout.AREAS.Y)
			local hasPlaza = plazaArea.X >= tileX
				and plazaArea.X <= lastX
				and plazaArea.Y >= tileZ
				and plazaArea.Y <= lastZ
			if hasPlaza then
				for areaX = tileX, lastX do
					for areaZ = tileZ, lastZ do
						if not CityLayout.isPlaza(areaX, areaZ) then
							local rect = LandGrid.blockLand(areaX, areaZ)
							landPiece(`LandGround_{areaX}_{areaZ}`, rect.minX, rect.minZ, rect.maxX, rect.maxZ)
						end
					end
				end
			else
				local first = LandGrid.blockLand(tileX, tileZ)
				local last = LandGrid.blockLand(lastX, lastZ)
				landPiece(`LandGround_{tileX}_{tileZ}`, first.minX, first.minZ, last.maxX, last.maxZ)
			end
		end
	end

	-- Two signs on each side of the spawn, just past the ring road, facing the plaza.
	local plaza = CityLayout.PLAZA_CENTER
	local reach = CityLayout.AREA_SIZE / 2 + Vector2.new(4, 4)
	for _, direction in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
		local out = if direction.X ~= 0 then reach.X else reach.Y
		local sideways = Vector3.new(direction.Z, 0, direction.X)
		for _, along in { -1, 1 } do
			local position = plaza + direction * out + sideways * along * 45
			buildSign(signs, "LandSign", Vector3.new(position.X, top, position.Z), -direction, signLines)
		end
	end
end

-- A highway all the way round the outside of the land, with a wall past it so nothing drives
-- (or falls) off the edge of the world.
local function buildHighway(city: Folder)
	local folder = makeFolder("Highway", city)
	local width = CityLayout.HIGHWAY_WIDTH
	local world = CityLayout.WORLD_SIZE
	local center = CityLayout.PLAZA_CENTER
	local halfX, halfZ = world.X / 2, world.Y / 2
	local outerX, outerZ = halfX + width, halfZ + width
	local MAX_PIECE = 2000

	-- Long strips are cut into pieces no longer than MAX_PIECE
	local function strip(
		name: string,
		x: number,
		z: number,
		sizeX: number,
		sizeZ: number,
		build: (string, number, number, number, number) -> ()
	)
		local long = math.max(sizeX, sizeZ)
		local pieces = math.ceil(long / MAX_PIECE)
		local step = long / pieces
		for i = 1, pieces do
			local offset = -long / 2 + (i - 0.5) * step
			if sizeX >= sizeZ then
				build(name, x + offset, z, step, sizeZ)
			else
				build(name, x, z + offset, sizeX, step)
			end
		end
	end
	local function road(name: string, x: number, z: number, sizeX: number, sizeZ: number)
		local slab = makeSlab(name, x, z, sizeX, sizeZ, CityLayout.ROAD_TOP, 1)
		slab.Material = Enum.Material.Asphalt
		slab.Color = COLORS.road
		slab.Parent = folder
	end
	local function wall(name: string, x: number, z: number, sizeX: number, sizeZ: number)
		local part = makePart({
			Name = name,
			Size = Vector3.new(sizeX, 60, sizeZ),
			Position = Vector3.new(x, 30, z),
			Transparency = 1,
			CanQuery = false,
		})
		part.Parent = folder
	end
	local function kerb(name: string, x: number, z: number, sizeX: number, sizeZ: number)
		local part = makeSlab(name, x, z, sizeX, sizeZ, CityLayout.LAND_TOP + 1.4, 1.4)
		part.Material = Enum.Material.Concrete
		part.Color = COLORS.sidewalk
		part.Parent = folder
	end

	-- North and south (full length, corners included), then east and west between them
	for _, side in { -1, 1 } do
		local z = center.Z + side * (halfZ + width / 2)
		strip("HighwayRoad", center.X, z, outerX * 2, width, road)
		strip("EdgeKerb", center.X, center.Z + side * (outerZ + 1), outerX * 2 + 4, 2, kerb)
		strip("EdgeWall", center.X, center.Z + side * (outerZ + 3), outerX * 2 + 8, 2, wall)
		local x = center.X + side * (halfX + width / 2)
		strip("HighwayRoad", x, center.Z, width, halfZ * 2, road)
		strip("EdgeKerb", center.X + side * (outerX + 1), center.Z, 2, outerZ * 2 + 4, kerb)
		strip("EdgeWall", center.X + side * (outerX + 3), center.Z, 2, outerZ * 2 + 8, wall)
	end
	-- Dashed middle lines
	for _, side in { -1, 1 } do
		addDashes(folder, "X", center.X - outerX, center.X + outerX, center.Z + side * (halfZ + width / 2))
		addDashes(folder, "Z", center.Z - halfZ, center.Z + halfZ, center.X + side * (halfX + width / 2))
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
	buildHighway(city)

	city.Parent = workspace
	return city
end

return CityBuilder
