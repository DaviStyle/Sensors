--[[
	LandGrid
	All the land in the world is one big grid of 10 x 10 stud squares. Players pick a rectangle
	of squares of whatever size they like inside one block, and its price is the sum of the squares
	inside it. Lives in ReplicatedStorage.Shared.LandGrid, so the server and players' devices agree.

	Squares are numbered from 1 at the world's north-west corner: x goes west to east, z goes north
	to south. Squares under streets, sidewalks and the spawn plaza are not land (isLand is false),
	so they can never be bought.

	A square's price depends on where it is:
		- squares along a street cost more (STREET_FRONT_BONUS)
		- corner squares cost a bit more again (CORNER_BONUS)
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
local SLOT_CELLS_X = CityLayout.SLOT_SIZE.X // CELL
local SLOT_CELLS_Z = CityLayout.SLOT_SIZE.Y // CELL
-- Squares from a slot's edge to its first square of land: half a street, then the sidewalk.
local LAND_START = (CityLayout.ROAD_WIDTH / 2 + CityLayout.SIDEWALK_WIDTH) // CELL + 1
local BLOCK_CELLS_X = CityLayout.BLOCK_CELLS.X
local BLOCK_CELLS_Z = CityLayout.BLOCK_CELLS.Y
local CELLS_X = CityLayout.BLOCKS.X * SLOT_CELLS_X
local CELLS_Z = CityLayout.BLOCKS.Y * SLOT_CELLS_Z
local TOP = CityLayout.LAND_TOP

LandGrid.CELL_SIZE = CELL
LandGrid.CELLS_X = CELLS_X
LandGrid.CELLS_Z = CELLS_Z
LandGrid.TOP = TOP

-- North-west corner of the world, at the height of the land's top surface
local ORIGIN = Vector3.new(CityLayout.WORLD_ORIGIN.X, TOP, CityLayout.WORLD_ORIGIN.Z)
LandGrid.ORIGIN = ORIGIN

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

-- The block a square is in, and where it sits inside that block's land (1 = first row of land;
-- 0 or less, or past the end, means it's under the sidewalk or street).
function LandGrid.blockOf(cellX: number, cellZ: number): (number, number, number, number)
	local blockX = (cellX - 1) // SLOT_CELLS_X + 1
	local blockZ = (cellZ - 1) // SLOT_CELLS_Z + 1
	local localX = (cellX - 1) % SLOT_CELLS_X + 1 - LAND_START + 1
	local localZ = (cellZ - 1) % SLOT_CELLS_Z + 1 - LAND_START + 1
	return blockX, blockZ, localX, localZ
end

-- Can this square be bought? (Not a street, sidewalk or the plaza, and inside the world.)
function LandGrid.isLand(cellX: number, cellZ: number): boolean
	if cellX < 1 or cellX > CELLS_X or cellZ < 1 or cellZ > CELLS_Z then
		return false
	end
	local blockX, blockZ, localX, localZ = LandGrid.blockOf(cellX, cellZ)
	return localX >= 1
		and localX <= BLOCK_CELLS_X
		and localZ >= 1
		and localZ <= BLOCK_CELLS_Z
		and not CityLayout.isPlaza(blockX, blockZ)
end

-- All the land squares of one block, as a selection.
function LandGrid.blockLand(blockX: number, blockZ: number): Selection
	local minX = (blockX - 1) * SLOT_CELLS_X + LAND_START
	local minZ = (blockZ - 1) * SLOT_CELLS_Z + LAND_START
	return { minX = minX, minZ = minZ, maxX = minX + BLOCK_CELLS_X - 1, maxZ = minZ + BLOCK_CELLS_Z - 1 }
end

-- Every block of land in the world: { blockX, blockZ, land }
function LandGrid.landBlocks(): { { blockX: number, blockZ: number, land: Selection } }
	local list = {}
	for blockX = 1, CityLayout.BLOCKS.X do
		for blockZ = 1, CityLayout.BLOCKS.Y do
			if not CityLayout.isPlaza(blockX, blockZ) then
				table.insert(list, { blockX = blockX, blockZ = blockZ, land = LandGrid.blockLand(blockX, blockZ) })
			end
		end
	end
	return list
end

local function computeCellPrice(cellX: number, cellZ: number): number
	local land = Config.Land
	local multiplier = 1

	local _, _, localX, localZ = LandGrid.blockOf(cellX, cellZ)
	local onStreetX = localX == 1 or localX == BLOCK_CELLS_X
	local onStreetZ = localZ == 1 or localZ == BLOCK_CELLS_Z
	if onStreetX or onStreetZ then
		multiplier *= land.STREET_FRONT_BONUS
	end
	if onStreetX and onStreetZ then
		multiplier *= land.CORNER_BONUS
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
	-- Both corners on land in the same block means the whole rectangle is land.
	local blockA, blockAZ = LandGrid.blockOf(selection.minX, selection.minZ)
	local blockB, blockBZ = LandGrid.blockOf(selection.maxX, selection.maxZ)
	if
		not LandGrid.isLand(selection.minX, selection.minZ)
		or not LandGrid.isLand(selection.maxX, selection.maxZ)
		or blockA ~= blockB
		or blockAZ ~= blockBZ
	then
		return false, "Pick land inside one block. Streets, sidewalks and the plaza can't be bought."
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
