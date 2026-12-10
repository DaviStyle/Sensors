--[[
	CityBuilder
	Builds the city (streets, sidewalks, the spawn plaza, street lights and land plots) from the
	measurements in ReplicatedStorage.Shared.CityLayout.
	Lives in ServerScriptService.Server.City.CityBuilder.

	The server calls CityBuilder.build() when it starts, so this code is the one source of truth
	for the city: anything inside Workspace.City is deleted and rebuilt every time.
	Put things you build by hand in a different folder in Workspace, or they will be lost.

	Every land plot is a Model tagged "LandPlot" with these attributes, ready for the land system:
		PlotId        "A1", "B3", ...
		Width, Depth  size in studs
		BasePrice     starting offer, from LandPricing
		IsCorner      true if the plot touches two streets
		Status        "Available" for now; later "Marked", "Auction", "Owned"
		OwnerUserId   0 while nobody owns it
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local LandPricing = require(ReplicatedStorage.Shared.LandPricing)

local CityBuilder = {}

CityBuilder.PLOT_TAG = "LandPlot"

local COLORS = {
	road = Color3.fromRGB(52, 54, 58),
	laneLine = Color3.fromRGB(240, 196, 60),
	crosswalk = Color3.fromRGB(235, 235, 235),
	sidewalk = Color3.fromRGB(176, 172, 165),
	plaza = Color3.fromRGB(205, 190, 165),
	grass = Color3.fromRGB(106, 150, 80),
	available = Color3.fromRGB(80, 220, 120),
	pole = Color3.fromRGB(45, 47, 52),
	lamp = Color3.fromRGB(255, 226, 170),
	signBoard = Color3.fromRGB(250, 250, 245),
}

local ROW_LETTERS = { "A", "B", "C", "D", "E", "F" }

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
	local DASH, SPACING, GAP_HALF_WIDTH = 8, 16, 12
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

local function buildRoads(city: Folder)
	local roads = makeFolder("Roads", city)
	local markings = makeFolder("RoadMarkings", city)

	local center = CityLayout.BLOCK_CENTER
	local halfBlockX, halfBlockZ = CityLayout.BLOCK_SIZE.X / 2, CityLayout.BLOCK_SIZE.Y / 2
	local width, extension = CityLayout.ROAD_WIDTH, CityLayout.ROAD_EXTENSION
	local top = CityLayout.ROAD_TOP

	local westX = center.X - halfBlockX - width / 2
	local eastX = center.X + halfBlockX + width / 2
	local northZ = center.Z - halfBlockZ - width / 2
	local southZ = center.Z + halfBlockZ + width / 2

	local minX, maxX = westX - width / 2 - extension, eastX + width / 2 + extension
	local minZ, maxZ = northZ - width / 2 - extension, southZ + width / 2 + extension

	local crossingX = CityLayout.PLAZA_CENTER.X

	-- East-west streets run the full length, including the crossings.
	for _, street in { { "NorthStreet", northZ }, { "SouthStreet", southZ } } do
		local road = makeSlab(street[1], center.X, street[2], maxX - minX, width, top, 1)
		road.Material = Enum.Material.Asphalt
		road.Color = COLORS.road
		road.Parent = roads

		local gapAt = if street[1] == "SouthStreet" then crossingX else nil
		addDashes(markings, "X", minX, westX - width / 2, street[2])
		addDashes(markings, "X", westX + width / 2, eastX - width / 2, street[2], gapAt)
		addDashes(markings, "X", eastX + width / 2, maxX, street[2])
	end

	-- North-south avenues are split into pieces so they don't overlap the crossings.
	local avenueSpans = {
		{ minZ, northZ - width / 2 },
		{ northZ + width / 2, southZ - width / 2 },
		{ southZ + width / 2, maxZ },
	}
	for _, avenue in { { "WestAvenue", westX }, { "EastAvenue", eastX } } do
		for index, span in avenueSpans do
			local length = span[2] - span[1]
			local road = makeSlab(`{avenue[1]}_{index}`, avenue[2], (span[1] + span[2]) / 2, width, length, top, 1)
			road.Material = Enum.Material.Asphalt
			road.Color = COLORS.road
			road.Parent = roads
			addDashes(markings, "Z", span[1], span[2], avenue[2])
		end
	end

	-- Zebra crossing from the spawn plaza over the south street to the plots.
	local stripeZ = southZ - width / 2 + 3
	while stripeZ <= southZ + width / 2 - 3 do
		makeMarking("Crosswalk", crossingX, stripeZ, 12, 2, top + 0.06, COLORS.crosswalk).Parent = markings
		stripeZ += 4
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

local function buildSidewalksAndPlaza(city: Folder)
	local walks = makeFolder("Sidewalks", city)
	local center = CityLayout.BLOCK_CENTER

	-- One raised concrete pad under the whole block. Plots sit on top; what shows around
	-- and between them is the sidewalk.
	local pad = makeSlab(
		"BlockPad",
		center.X,
		center.Z,
		CityLayout.BLOCK_SIZE.X,
		CityLayout.BLOCK_SIZE.Y,
		CityLayout.SIDEWALK_TOP,
		CityLayout.SIDEWALK_TOP
	)
	pad.Material = Enum.Material.Concrete
	pad.Color = COLORS.sidewalk
	pad.Parent = walks

	local plazaCenter = CityLayout.PLAZA_CENTER
	local plaza = makeSlab(
		"ArrivalPlaza",
		plazaCenter.X,
		plazaCenter.Z,
		CityLayout.PLAZA_SIZE.X,
		CityLayout.PLAZA_SIZE.Y,
		CityLayout.SIDEWALK_TOP,
		CityLayout.SIDEWALK_TOP
	)
	plaza.Material = Enum.Material.Pavement
	plaza.Color = COLORS.plaza
	plaza.Parent = walks

	local lights = makeFolder("StreetLights", city)
	local halfX, halfZ = CityLayout.BLOCK_SIZE.X / 2 - 3, CityLayout.BLOCK_SIZE.Y / 2 - 3
	local base = CityLayout.SIDEWALK_TOP
	-- A light at each corner of the block, leaning out over the street.
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		local position = Vector3.new(center.X + corner.X * halfX, base, center.Z + corner.Y * halfZ)
		buildStreetLight(lights, position, Vector3.new(0, 0, corner.Y))
	end
	-- Two lights at the front corners of the plaza.
	local plazaHalfX = CityLayout.PLAZA_SIZE.X / 2 - 3
	local plazaFrontZ = plazaCenter.Z - CityLayout.PLAZA_SIZE.Y / 2 + 3
	for _, side in { -1, 1 } do
		buildStreetLight(lights, Vector3.new(plazaCenter.X + side * plazaHalfX, base, plazaFrontZ), -Vector3.zAxis)
	end
end

local function buildSign(
	model: Model,
	position: Vector3,
	facing: Vector3,
	plotId: string,
	price: number,
	width: number,
	depth: number
)
	local postHeight = 5
	local post = makePart({
		Name = "SignPost",
		Size = Vector3.new(0.5, postHeight, 0.5),
		Position = position + Vector3.new(0, postHeight / 2, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(120, 90, 60),
	})
	post.Parent = model

	local boardPosition = position + Vector3.new(0, postHeight + 2.5, 0)
	local board = makePart({
		Name = "SignBoard",
		Size = Vector3.new(10, 5.5, 0.3),
		CFrame = CFrame.lookAt(boardPosition, boardPosition + facing),
		Material = Enum.Material.SmoothPlastic,
		Color = COLORS.signBoard,
	})
	board.Parent = model

	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0
	gui.Parent = board

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = gui

	local lines = {
		{ "StatusLabel", "FOR SALE", 0.22, Color3.fromRGB(30, 150, 70) },
		{ "PlotLabel", `PLOT {plotId}`, 0.3, Color3.fromRGB(30, 30, 35) },
		{ "PriceLabel", `Starting offer: {LandPricing.format(price)}`, 0.2, Color3.fromRGB(30, 30, 35) },
		{ "SizeLabel", `{width} x {depth} studs`, 0.16, Color3.fromRGB(100, 100, 105) },
	}
	for order, line in lines do
		local label = Instance.new("TextLabel")
		label.Name = line[1]
		label.LayoutOrder = order
		label.Size = UDim2.fromScale(0.92, line[3])
		label.BackgroundTransparency = 1
		label.Text = line[2]
		label.TextColor3 = line[4]
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.Parent = gui
	end
end

local function buildPlot(parent: Instance, row: number, column: number)
	local center = CityLayout.BLOCK_CENTER
	local width, depth, gap = CityLayout.PLOT_WIDTH, CityLayout.PLOT_DEPTH, CityLayout.PLOT_GAP
	local inner = CityLayout.INNER_SIZE

	local x = center.X - inner.X / 2 + width / 2 + (column - 1) * (width + gap)
	local z = center.Z + inner.Y / 2 - depth / 2 - (row - 1) * (depth + gap)
	-- Row A (the first row) faces the south street (+Z). The last row faces the north street.
	local facing = if row == 1 then Vector3.zAxis else -Vector3.zAxis

	local plotId = `{ROW_LETTERS[row]}{column}`
	local isCorner = column == 1 or column == CityLayout.PLOT_COLUMNS
	local plazaHalf = CityLayout.PLAZA_SIZE.X / 2
	local facesPlaza = row == 1
		and x + width / 2 > CityLayout.PLAZA_CENTER.X - plazaHalf
		and x - width / 2 < CityLayout.PLAZA_CENTER.X + plazaHalf
	local price = LandPricing.startingOffer({
		width = width,
		depth = depth,
		isCorner = isCorner,
		facesPlaza = facesPlaza,
	})

	local model = Instance.new("Model")
	model.Name = `Plot_{plotId}`

	local top = CityLayout.PLOT_TOP
	local ground = makeSlab("Ground", x, z, width, depth, top, 0.4)
	ground.Material = Enum.Material.Grass
	ground.Color = COLORS.grass
	ground.Parent = model
	model.PrimaryPart = ground

	-- Glowing green outline means "for sale".
	local border = Instance.new("Folder")
	border.Name = "Border"
	border.Parent = model
	local edge = 0.6
	for _, piece in
		{
			{ x, z - depth / 2 + edge / 2, width, edge },
			{ x, z + depth / 2 - edge / 2, width, edge },
			{ x - width / 2 + edge / 2, z, edge, depth - edge * 2 },
			{ x + width / 2 - edge / 2, z, edge, depth - edge * 2 },
		}
	do
		local line = makeMarking("Edge", piece[1], piece[2], piece[3], piece[4], top + 0.1, COLORS.available)
		line.Material = Enum.Material.Neon
		line.Parent = border
	end

	local signPosition = Vector3.new(x + width / 2 - 6, top, z + facing.Z * (depth / 2 - 3))
	buildSign(model, signPosition, facing, plotId, price, width, depth)

	model:SetAttribute("PlotId", plotId)
	model:SetAttribute("Width", width)
	model:SetAttribute("Depth", depth)
	model:SetAttribute("BasePrice", price)
	model:SetAttribute("IsCorner", isCorner)
	model:SetAttribute("Status", "Available")
	model:SetAttribute("OwnerUserId", 0)
	CollectionService:AddTag(model, CityBuilder.PLOT_TAG)

	model.Parent = parent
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

	buildRoads(city)
	buildSidewalksAndPlaza(city)

	local plots = makeFolder("Plots", city)
	for row = 1, CityLayout.PLOT_ROWS do
		for column = 1, CityLayout.PLOT_COLUMNS do
			buildPlot(plots, row, column)
		end
	end

	city.Parent = workspace
	return city
end

return CityBuilder
