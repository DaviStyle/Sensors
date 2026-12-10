--[[
	CityLayout
	The measurements of the city, in studs (1 stud is roughly a quarter of a player's height).
	Lives in ReplicatedStorage.Shared.CityLayout, so both the server and players' devices can read it.

	Change a number here, save, and the city is rebuilt with the new size the next time you press Play.

	Picture of the first block, seen from above (north is up, the spawn plaza is at the bottom):

	        ║            ║
	    ════╬════════════╬════   <- north street
	        ║ land grid  ║       <- 24 x 14 squares of land; players pick any rectangle they like
	        ║            ║
	    ════╬════════════╬════   <- south street
	        ║   plaza    ║       <- players spawn here, facing the land
]]

local CityLayout = {}

-- Where this block sits in the world. The world is split into regions (each its own place), and
-- each region into blocks. Land ownership is saved under "<region>/<block>", shared by every server.
CityLayout.REGION_ID = "Genesis-1"
CityLayout.BLOCK_ID = "0_0"

-- Heights of the top surfaces. The baseplate's top is at 0.
CityLayout.ROAD_TOP = 0.2
CityLayout.SIDEWALK_TOP = 0.8
CityLayout.LAND_TOP = 1.0

-- Streets
CityLayout.ROAD_WIDTH = 40 -- two lanes
CityLayout.ROAD_EXTENSION = 120 -- how far streets carry on past the block, where future blocks will go

-- Land inside the block is a grid of squares. Players choose how many squares they want.
CityLayout.LAND_CELL_SIZE = 10 -- each square is 10 x 10 studs
CityLayout.LAND_CELLS = Vector2.new(24, 14) -- squares east-west, squares north-south

CityLayout.SIDEWALK_WIDTH = 10 -- the pavement ring around the block

-- Arrival plaza where players spawn, across the south street from the land
CityLayout.PLAZA_SIZE = Vector2.new(80, 40)
CityLayout.PLAZA_CENTER = Vector3.new(0, 0, 0) -- the existing SpawnLocation sits here

-- Derived sizes (worked out from the numbers above, no need to edit)
CityLayout.INNER_SIZE = CityLayout.LAND_CELLS * CityLayout.LAND_CELL_SIZE
CityLayout.BLOCK_SIZE = CityLayout.INNER_SIZE + Vector2.new(2, 2) * CityLayout.SIDEWALK_WIDTH

-- The block sits north of the plaza, with the south street in between.
CityLayout.BLOCK_CENTER = Vector3.new(
	CityLayout.PLAZA_CENTER.X,
	0,
	CityLayout.PLAZA_CENTER.Z - CityLayout.PLAZA_SIZE.Y / 2 - CityLayout.ROAD_WIDTH - CityLayout.BLOCK_SIZE.Y / 2
)

return table.freeze(CityLayout)
