--[[
	LandGrid
	All the land in the world is one big grid of 10 x 10 stud squares, joined together with no
	streets in between: players buy rectangles of any size and design their own roads. Lives in
	ReplicatedStorage.Shared.LandGrid, so the server and players' devices agree.

	Squares are numbered from 1 at the world's north-west corner: x goes west to east, z goes north
	to south. Only the spawn area (the plaza and the ring road around it) is not land, so it can
	never be bought.

	For drawing, the land is cut into "areas" the size of CityLayout.AREA_CELLS. Areas are only a
	way to draw and colour the land in pieces: a player's land can cross from one area into the next.

	A square's price depends on where it is:
		- squares facing the ring road around the spawn cost more (STREET_FRONT_BONUS)
		- squares near the spawn plaza cost more, fading with distance (PLAZA_BONUS_*)
	All the numbers live in Config.Land.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)

local LandGrid = {}

export type Selection = {
	minX: number,
	minZ: number,
	maxX: number,
	maxZ: number,
}

local CELL = CityLayout.LAND_CELL_SIZE
local AREA_X = CityLayout.AREA_CELLS.X
local AREA_Z = CityLayout.AREA_CELLS.Y
local CELLS_X = CityLayout.AREAS.X * AREA_X
local CELLS_Z = CityLayout.AREAS.Y * AREA_Z
local TOP = CityLayout.LAND_TOP

LandGrid.CELL_SIZE = CELL
LandGrid.CELLS_X = CELLS_X
LandGrid.CELLS_Z = CELLS_Z
LandGrid.TOP = TOP

-- North-west corner of the world, at the height of the land's top surface
local ORIGIN = Vector3.new(CityLayout.WORLD_ORIGIN.X, TOP, CityLayout.WORLD_ORIGIN.Z)
LandGrid.ORIGIN = ORIGIN

-- The spawn area (plaza plus its ring road), in squares. Nothing here can be bought.
local SPAWN: Selection = {
	minX = (CityLayout.PLAZA_AREA.X - 1) * AREA_X + 1,
	minZ = (CityLayout.PLAZA_AREA.Y - 1) * AREA_Z + 1,
	maxX = CityLayout.PLAZA_AREA.X * AREA_X,
	maxZ = CityLayout.PLAZA_AREA.Y * AREA_Z,
}
LandGrid.SPAWN = table.freeze(SPAWN)

function LandGrid.cellCenter(cellX: number, cellZ: number): Vector3
	return ORIGIN + Vector3.new((cellX - 0.5) * CELL, 0, (cellZ - 0.5) * CELL)
end

-- Which square a point is over (land or not). Returns nil when the point is outside the world,
-- unless `clamp` is true, in which case it snaps to the nearest square.
function LandGrid.worldToCell(position: Vector3, clamp: boolean?): (number?, number?)
	local cellX = math.floor((position.X - ORIGIN.X) / CELL) + 1
	local cellZ = math.floor((position.Z - ORIGIN.Z) / CELL) + 1
	if clamp then
		return math.clamp(cellX, 1, CELLS_X), math.clamp(cellZ, 1, CELLS_Z)
	end
	if cellX < 1 or cellX > CELLS_X or cellZ < 1 or cellZ > CELLS_Z then
		return nil, nil
	end
	return cellX, cellZ
end

local function inSpawn(cellX: number, cellZ: number): boolean
	return cellX >= SPAWN.minX and cellX <= SPAWN.maxX and cellZ >= SPAWN.minZ and cellZ <= SPAWN.maxZ
end

-- Can this square be bought? (Inside the world and not in the spawn area.)
function LandGrid.isLand(cellX: number, cellZ: number): boolean
	return cellX >= 1 and cellX <= CELLS_X and cellZ >= 1 and cellZ <= CELLS_Z and not inSpawn(cellX, cellZ)
end

-- All the squares of one drawing area, as a selection.
function LandGrid.blockLand(areaX: number, areaZ: number): Selection
	local minX = (areaX - 1) * AREA_X + 1
	local minZ = (areaZ - 1) * AREA_Z + 1
	return { minX = minX, minZ = minZ, maxX = minX + AREA_X - 1, maxZ = minZ + AREA_Z - 1 }
end

-- Every area of land in the world (all but the spawn): { blockX, blockZ, land }
function LandGrid.landBlocks(): { { blockX: number, blockZ: number, land: Selection } }
	local list = {}
	for areaX = 1, CityLayout.AREAS.X do
		for areaZ = 1, CityLayout.AREAS.Y do
			if not CityLayout.isPlaza(areaX, areaZ) then
				table.insert(list, { blockX = areaX, blockZ = areaZ, land = LandGrid.blockLand(areaX, areaZ) })
			end
		end
	end
	return list
end

local function computeCellPrice(cellX: number, cellZ: number): number
	local land = Config.Land
	local multiplier = 1

	-- Facing the ring road around the spawn
	local besideX = (cellX == SPAWN.minX - 1 or cellX == SPAWN.maxX + 1) and cellZ >= SPAWN.minZ and cellZ <= SPAWN.maxZ
	local besideZ = (cellZ == SPAWN.minZ - 1 or cellZ == SPAWN.maxZ + 1) and cellX >= SPAWN.minX and cellX <= SPAWN.maxX
	if besideX or besideZ then
		multiplier *= land.STREET_FRONT_BONUS
	end

	local offset = LandGrid.cellCenter(cellX, cellZ) - CityLayout.PLAZA_CENTER
	local distance = Vector2.new(offset.X, offset.Z).Magnitude
	multiplier *= 1 + land.PLAZA_BONUS_MAX * math.max(0, 1 - distance / land.PLAZA_BONUS_RADIUS)

	return math.floor(land.SQUARE_BASE_PRICE * multiplier + 0.5)
end

-- Prices never change at runtime yet, so work them all out once (land squares only).
local priceTable: { [number]: number } = {}
local cheapest, priciest = math.huge, 0
for _, block in LandGrid.landBlocks() do
	local rect = block.land
	for cellX = rect.minX, rect.maxX do
		for cellZ = rect.minZ, rect.maxZ do
			local price = computeCellPrice(cellX, cellZ)
			priceTable[(cellX - 1) * CELLS_Z + cellZ] = price
			cheapest = math.min(cheapest, price)
			priciest = math.max(priciest, price)
		end
	end
end

-- Price of one square of land (0 for squares that aren't land).
function LandGrid.cellPrice(cellX: number, cellZ: number): number
	return priceTable[(cellX - 1) * CELLS_Z + cellZ] or 0
end

-- Cheapest and most expensive single square, for colouring the price map.
function LandGrid.priceRange(): (number, number)
	return cheapest, priciest
end

-- A rectangle from any two opposite corner squares.
function LandGrid.selectionFromCorners(ax: number, az: number, bx: number, bz: number): Selection
	return {
		minX = math.min(ax, bx),
		minZ = math.min(az, bz),
		maxX = math.max(ax, bx),
		maxZ = math.max(az, bz),
	}
end

-- Size in squares (east-west, north-south)
function LandGrid.selectionSquares(selection: Selection): (number, number)
	return selection.maxX - selection.minX + 1, selection.maxZ - selection.minZ + 1
end

function LandGrid.selectionPrice(selection: Selection): number
	local total = 0
	for cellX = selection.minX, selection.maxX do
		for cellZ = selection.minZ, selection.maxZ do
			total += LandGrid.cellPrice(cellX, cellZ)
		end
	end
	return total
end

-- Is this a size a player is allowed to pick? Returns false and a reason if not.
function LandGrid.validateSelection(selection: Selection): (boolean, string?)
	local land = Config.Land
	if selection.minX < 1 or selection.minZ < 1 or selection.maxX > CELLS_X or selection.maxZ > CELLS_Z then
		return false, "That goes off the edge of the world."
	end
	local touchesSpawn = selection.minX <= SPAWN.maxX
		and SPAWN.minX <= selection.maxX
		and selection.minZ <= SPAWN.maxZ
		and SPAWN.minZ <= selection.maxZ
	if touchesSpawn then
		return false, "The spawn plaza and the road around it can't be bought."
	end
	local squaresX, squaresZ = LandGrid.selectionSquares(selection)
	local smallest, largest = land.MIN_SQUARES_PER_SIDE, land.MAX_SQUARES_PER_SIDE
	if squaresX < smallest or squaresZ < smallest then
		return false, `Too small. Each side needs at least {smallest * CELL} studs.`
	end
	if squaresX > largest or squaresZ > largest then
		return false, `Too big. Each side can be at most {largest * CELL} studs.`
	end
	return true, nil
end

-- Centre point and size of a selection, for drawing it.
function LandGrid.selectionBounds(selection: Selection): (Vector3, Vector2)
	local squaresX, squaresZ = LandGrid.selectionSquares(selection)
	local size = Vector2.new(squaresX, squaresZ) * CELL
	local corner = ORIGIN + Vector3.new((selection.minX - 1) * CELL, 0, (selection.minZ - 1) * CELL)
	return corner + Vector3.new(size.X / 2, 0, size.Y / 2), size
end

-- 12345 -> "12,345 KTs"
function LandGrid.formatKTs(amount: number): string
	local text = tostring(math.floor(amount))
	local withCommas = text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return `{withCommas} {Config.Currency.SHORT}`
end

return LandGrid
