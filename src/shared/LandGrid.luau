--[[
	LandGrid
	The land inside a city block is a grid of 10 x 10 stud squares. Players pick a rectangle of
	squares of whatever size they like, and its price is the sum of the squares inside it.
	Lives in ReplicatedStorage.Shared.LandGrid, so the server and players' devices agree on prices.

	Squares are numbered from 1: x goes west to east, z goes north to south.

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
local CELLS_X = CityLayout.LAND_CELLS.X
local CELLS_Z = CityLayout.LAND_CELLS.Y
local TOP = CityLayout.LAND_TOP

LandGrid.CELL_SIZE = CELL
LandGrid.CELLS_X = CELLS_X
LandGrid.CELLS_Z = CELLS_Z
LandGrid.TOP = TOP

-- North-west corner of the land, on its top surface
local ORIGIN = Vector3.new(
	CityLayout.BLOCK_CENTER.X - CityLayout.INNER_SIZE.X / 2,
	TOP,
	CityLayout.BLOCK_CENTER.Z - CityLayout.INNER_SIZE.Y / 2
)
LandGrid.ORIGIN = ORIGIN

function LandGrid.cellCenter(cellX: number, cellZ: number): Vector3
	return ORIGIN + Vector3.new((cellX - 0.5) * CELL, 0, (cellZ - 0.5) * CELL)
end

-- Which square a point is over. Returns nil when the point is off the land,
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

local function computeCellPrice(cellX: number, cellZ: number): number
	local land = Config.Land
	local multiplier = 1

	local onStreetX = cellX == 1 or cellX == CELLS_X
	local onStreetZ = cellZ == 1 or cellZ == CELLS_Z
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

-- Prices never change at runtime yet, so work them all out once.
local priceTable: { { number } } = {}
local cheapest, priciest = math.huge, 0
for cellX = 1, CELLS_X do
	priceTable[cellX] = {}
	for cellZ = 1, CELLS_Z do
		local price = computeCellPrice(cellX, cellZ)
		priceTable[cellX][cellZ] = price
		cheapest = math.min(cheapest, price)
		priciest = math.max(priciest, price)
	end
end

function LandGrid.cellPrice(cellX: number, cellZ: number): number
	return priceTable[cellX][cellZ]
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
			total += priceTable[cellX][cellZ]
		end
	end
	return total
end

-- Is this a size a player is allowed to pick? Returns false and a reason if not.
function LandGrid.validateSelection(selection: Selection): (boolean, string?)
	local land = Config.Land
	if selection.minX < 1 or selection.minZ < 1 or selection.maxX > CELLS_X or selection.maxZ > CELLS_Z then
		return false, "That goes off the land."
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
