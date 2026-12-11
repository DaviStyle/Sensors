--[[
	BuildCatalog
	Everything players can build on land they own. Lives in ReplicatedStorage.Shared.BuildCatalog.

	Three ways to build (from the blueprint):
		1. Ready-made: pick a building, or a road piece, from `items`.
		2. Customise: give anything your own colours and material (`COLORS`, `MATERIALS`).
		3. From scratch: stack basic `pieces` (blocks, walls, floors...) into your own design.

	Ready-made items sit on the land squares (10 x 10 studs each). Pieces sit on a finer
	5-stud grid and can be stacked up to MAX_BUILD_HEIGHT. Both can be turned in quarter turns
	(rotation 0 to 3). What things look like is built in ServerScriptService.Server.Building.
]]

local BuildCatalog = {}

export type Item = {
	id: string,
	name: string,
	category: string, -- "Buildings", "Roads" or "Business"
	size: Vector2, -- squares wide (east-west) x squares deep (north-south) before turning
	height: number, -- studs, for the placement preview
	color: number, -- default COLORS index for the main parts
	trim: number, -- default COLORS index for the roof and trim
	material: number, -- default MATERIALS index
}

export type Piece = {
	id: string,
	name: string,
	size: Vector3, -- studs, before turning
	shape: string, -- "Block" or "Wedge"
	glass: boolean?, -- see-through window piece
}

BuildCatalog.MAX_PER_PLOT = 120 -- ready-made items per piece of land (road squares count too)
BuildCatalog.MAX_PIECES_PER_PLOT = 600 -- scratch pieces per piece of land
BuildCatalog.MAX_BUILD_HEIGHT = 80 -- studs above the ground
BuildCatalog.PIECE_GRID = 5 -- pieces line up on a 5-stud grid
BuildCatalog.PIECE_HEIGHT_STEP = 0.5 -- and on half-stud steps going up

BuildCatalog.COLORS = {
	{ name = "White", color = Color3.fromRGB(240, 238, 230) },
	{ name = "Sand", color = Color3.fromRGB(225, 205, 160) },
	{ name = "Brick red", color = Color3.fromRGB(165, 70, 55) },
	{ name = "Orange", color = Color3.fromRGB(230, 130, 50) },
	{ name = "Yellow", color = Color3.fromRGB(240, 200, 70) },
	{ name = "Green", color = Color3.fromRGB(80, 150, 80) },
	{ name = "Teal", color = Color3.fromRGB(50, 150, 150) },
	{ name = "Blue", color = Color3.fromRGB(70, 110, 190) },
	{ name = "Purple", color = Color3.fromRGB(130, 90, 170) },
	{ name = "Grey", color = Color3.fromRGB(140, 142, 150) },
	{ name = "Dark", color = Color3.fromRGB(50, 52, 60) },
	{ name = "Brown", color = Color3.fromRGB(110, 75, 50) },
	{ name = "Sky blue", color = Color3.fromRGB(120, 180, 235) },
	{ name = "Mint", color = Color3.fromRGB(140, 215, 175) },
	{ name = "Pink", color = Color3.fromRGB(240, 150, 175) },
	{ name = "Cream", color = Color3.fromRGB(250, 235, 205) },
	{ name = "Navy", color = Color3.fromRGB(40, 60, 115) },
	{ name = "Terracotta", color = Color3.fromRGB(205, 105, 70) },
}

BuildCatalog.MATERIALS = {
	{ name = "Smooth", material = Enum.Material.SmoothPlastic },
	{ name = "Brick", material = Enum.Material.Brick },
	{ name = "Concrete", material = Enum.Material.Concrete },
	{ name = "Wood", material = Enum.Material.WoodPlanks },
	{ name = "Marble", material = Enum.Material.Marble },
	{ name = "Metal", material = Enum.Material.DiamondPlate },
}

local function item(
	id: string,
	name: string,
	category: string,
	w: number,
	d: number,
	height: number,
	color: number,
	trim: number,
	material: number
): Item
	return {
		id = id,
		name = name,
		category = category,
		size = Vector2.new(w, d),
		height = height,
		color = color,
		trim = trim,
		material = material,
	}
end

BuildCatalog.items = {
	-- Buildings
	House = item("House", "House", "Buildings", 3, 3, 21, 16, 18, 1),
	Mansion = item("Mansion", "Mansion", "Buildings", 4, 4, 26, 16, 17, 1),
	Shop = item("Shop", "Shop", "Buildings", 3, 2, 14, 13, 3, 1),
	Apartment = item("Apartment", "Apartments", "Buildings", 3, 3, 48, 18, 1, 2),
	Tower = item("Tower", "Office tower", "Buildings", 3, 3, 81, 13, 17, 1),
	Tree = item("Tree", "Tree", "Buildings", 1, 1, 15, 6, 12, 1),
	Paving = item("Paving", "Paving", "Buildings", 1, 1, 0.4, 10, 10, 3),
	-- Roads and the like
	Road = item("Road", "Road", "Roads", 1, 1, 0.4, 11, 5, 1),
	Crossing = item("Crossing", "Zebra crossing", "Roads", 1, 1, 0.4, 11, 1, 1),
	Sidewalk = item("Sidewalk", "Sidewalk", "Roads", 1, 1, 0.8, 10, 1, 3),
	StreetLight = item("StreetLight", "Street light", "Roads", 1, 1, 14, 11, 5, 6),
	Fence = item("Fence", "Fence", "Roads", 1, 1, 4, 12, 12, 4),
	Bench = item("Bench", "Bench", "Roads", 1, 1, 3, 12, 11, 4),
	-- Businesses (see BusinessRules): a counter starts one, the rest make it better
	TicketBooth = item("TicketBooth", "Ticket booth", "Business", 1, 1, 9, 3, 5, 1),
	FerrisWheel = item("FerrisWheel", "Ferris wheel", "Business", 3, 3, 30, 1, 3, 6),
	Carousel = item("Carousel", "Carousel", "Business", 2, 2, 10, 5, 3, 1),
	Slide = item("Slide", "Slide", "Business", 2, 1, 8, 7, 5, 1),
	ShopCounter = item("ShopCounter", "Shop counter", "Business", 1, 1, 5, 12, 6, 4),
	Workbench = item("Workbench", "Laptop workbench", "Business", 1, 1, 5, 10, 8, 6),
} :: { [string]: Item }

-- The order buttons appear in, per tab
BuildCatalog.CATEGORIES = {
	{ name = "Buildings", items = { "House", "Mansion", "Shop", "Apartment", "Tower", "Tree", "Paving" } },
	{ name = "Roads", items = { "Road", "Crossing", "Sidewalk", "StreetLight", "Fence", "Bench" } },
	{
		name = "Business",
		items = { "TicketBooth", "FerrisWheel", "Carousel", "Slide", "ShopCounter", "Workbench" },
	},
}

BuildCatalog.pieces = {
	Block = { id = "Block", name = "Block", size = Vector3.new(5, 5, 5), shape = "Block" },
	Wall = { id = "Wall", name = "Wall", size = Vector3.new(10, 10, 1), shape = "Block" },
	Window = { id = "Window", name = "Window", size = Vector3.new(10, 10, 1), shape = "Block", glass = true },
	Floor = { id = "Floor", name = "Floor", size = Vector3.new(10, 1, 10), shape = "Block" },
	Pillar = { id = "Pillar", name = "Pillar", size = Vector3.new(1, 10, 1), shape = "Block" },
	Slope = { id = "Slope", name = "Roof slope", size = Vector3.new(10, 5, 10), shape = "Wedge" },
} :: { [string]: Piece }

BuildCatalog.PIECE_ORDER = { "Block", "Wall", "Window", "Floor", "Pillar", "Slope" }

-- Size in squares once turned. A quarter turn swaps width and depth.
function BuildCatalog.footprint(itemId: string, rotation: number): (number, number)
	local size = BuildCatalog.items[itemId].size
	if rotation % 2 == 1 then
		return size.Y, size.X
	end
	return size.X, size.Y
end

-- A piece's size in studs once turned.
function BuildCatalog.pieceSize(pieceId: string, rotation: number): Vector3
	local size = BuildCatalog.pieces[pieceId].size
	if rotation % 2 == 1 then
		return Vector3.new(size.Z, size.Y, size.X)
	end
	return size
end

--[[
	Where a piece goes, lined up on the grid. `x`, `z` is roughly where its centre should be and
	`bottom` is how high its base is above the ground. Returns the exact centre x, z and bottom.
	The server runs this too, so a placed piece always sits exactly on the grid.
]]
function BuildCatalog.snapPiece(
	pieceId: string,
	rotation: number,
	x: number,
	z: number,
	bottom: number
): (number, number, number)
	local size = BuildCatalog.pieceSize(pieceId, rotation)
	local grid = BuildCatalog.PIECE_GRID
	local step = BuildCatalog.PIECE_HEIGHT_STEP
	local function snapAxis(center: number, length: number): number
		local start = math.floor((center - length / 2) / grid + 0.5) * grid
		return start + length / 2
	end
	return snapAxis(x, size.X), snapAxis(z, size.Z), math.max(0, math.floor(bottom / step + 0.5) * step)
end

-- The turn for something at `rotation` quarter turns (clockwise seen from above).
function BuildCatalog.turn(rotation: number): CFrame
	return CFrame.Angles(0, -rotation * math.pi / 2, 0)
end

function BuildCatalog.validColor(index: any): boolean
	return type(index) == "number" and BuildCatalog.COLORS[index] ~= nil
end

function BuildCatalog.validMaterial(index: any): boolean
	return type(index) == "number" and BuildCatalog.MATERIALS[index] ~= nil
end

return BuildCatalog
