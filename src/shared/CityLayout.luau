--[[
	CityLayout
	The measurements of the city, in studs (1 stud is roughly a quarter of a player's height).
	Lives in ReplicatedStorage.Shared.CityLayout, so both the server and players' devices can read it.

	Change a number here, save, and the city is rebuilt with the new size the next time you press Play.

	The world is a grid of city blocks with streets between them. The block in the middle is the
	spawn plaza, where players arrive. Every other block is land that players can buy, any size
	they like. Streets, sidewalks and the plaza can't be bought.

	Seen from above (north is up), with BLOCKS = 5 x 3:

	    ════╬════╬════╬════╬════╬════
	        ║land║land║land║land║
	    ════╬════╬════╬════╬════╬════
	        ║land║land║PLAZ║land║land
	    ════╬════╬════╬════╬════╬════
	        ║land║land║land║land║
	    ════╬════╬════╬════╬════╬════

	Each block is BLOCK_CELLS squares of land (10 x 10 studs each) with a sidewalk around it, and
	the streets run between the blocks.
]]

local CityLayout = {}

-- Where this world sits. The full game is split into regions (each its own place). Land
-- ownership is saved under "<region>/<map>", shared by every server of the region.
CityLayout.REGION_ID = "Genesis-1"
-- Bump this when the shape of the map changes, so old saves from a different map aren't loaded
-- onto the wrong squares. ("0_0" was the single block the game started with.)
CityLayout.BLOCK_ID = "world-1"

-- Heights of the top surfaces. The baseplate's top is at 0.
CityLayout.ROAD_TOP = 0.2
CityLayout.SIDEWALK_TOP = 0.8
CityLayout.LAND_TOP = 1.0

CityLayout.ROAD_WIDTH = 40 -- two lanes; must be a multiple of 2 x LAND_CELL_SIZE
CityLayout.SIDEWALK_WIDTH = 10 -- the pavement ring around each block; a multiple of LAND_CELL_SIZE

CityLayout.LAND_CELL_SIZE = 10 -- each square of land is 10 x 10 studs
CityLayout.BLOCK_CELLS = Vector2.new(24, 14) -- squares of land in one block, east-west and north-south

-- How many blocks the world has, east-west and north-south. Use odd numbers so the plaza sits in
-- the middle. 7 x 9 is 62 blocks of land (about 2,100 x 1,800 studs).
CityLayout.BLOCKS = Vector2.new(7, 9)

-- The plaza block's centre, where the SpawnLocation stands.
CityLayout.PLAZA_CENTER = Vector3.new(0, 0, 0)

-- Derived sizes (worked out from the numbers above, no need to edit) ----------------------------

-- A block's land, plus its sidewalk
CityLayout.INNER_SIZE = CityLayout.BLOCK_CELLS * CityLayout.LAND_CELL_SIZE
CityLayout.BLOCK_SIZE = CityLayout.INNER_SIZE + Vector2.new(2, 2) * CityLayout.SIDEWALK_WIDTH
-- A block plus half the street on every side: the world is a grid of these "slots"
CityLayout.SLOT_SIZE = CityLayout.BLOCK_SIZE + Vector2.new(1, 1) * CityLayout.ROAD_WIDTH
CityLayout.WORLD_SIZE = CityLayout.BLOCKS * CityLayout.SLOT_SIZE
CityLayout.PLAZA_SLOT = Vector2.new(math.ceil(CityLayout.BLOCKS.X / 2), math.ceil(CityLayout.BLOCKS.Y / 2))
CityLayout.PLAZA_SIZE = CityLayout.BLOCK_SIZE

-- North-west corner of the whole world (at height 0)
CityLayout.WORLD_ORIGIN = Vector3.new(
	CityLayout.PLAZA_CENTER.X - (CityLayout.PLAZA_SLOT.X - 0.5) * CityLayout.SLOT_SIZE.X,
	0,
	CityLayout.PLAZA_CENTER.Z - (CityLayout.PLAZA_SLOT.Y - 0.5) * CityLayout.SLOT_SIZE.Y
)

-- Centre of the block in slot (blockX, blockZ), counting from 1 at the north-west.
function CityLayout.blockCenter(blockX: number, blockZ: number): Vector3
	return CityLayout.WORLD_ORIGIN
		+ Vector3.new((blockX - 0.5) * CityLayout.SLOT_SIZE.X, 0, (blockZ - 0.5) * CityLayout.SLOT_SIZE.Y)
end

function CityLayout.isPlaza(blockX: number, blockZ: number): boolean
	return blockX == CityLayout.PLAZA_SLOT.X and blockZ == CityLayout.PLAZA_SLOT.Y
end

return table.freeze(CityLayout)
