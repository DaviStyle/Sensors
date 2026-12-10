--[[
	CityLayout
	The measurements of the city, in studs (1 stud is roughly a quarter of a player's height).
	Lives in ReplicatedStorage.Shared.CityLayout, so both the server and players' devices can read it.

	Change a number here, save, and the city is rebuilt with the new size the next time you press Play.

	Picture of the first block, seen from above (north is up, the spawn plaza is at the bottom):

	        ║        ║
	    ════╬════════╬════   <- north street
	        ║ B1..B4 ║
	        ║ A1..A4 ║       <- 8 land plots, every plot touches a street
	    ════╬════════╬════   <- south street
	        ║ plaza  ║       <- players spawn here, facing the plots
]]

local CityLayout = {}

-- Heights of the top surfaces. The baseplate's top is at 0.
CityLayout.ROAD_TOP = 0.2
CityLayout.SIDEWALK_TOP = 0.8
CityLayout.PLOT_TOP = 1.0

-- Streets
CityLayout.ROAD_WIDTH = 40 -- two lanes
CityLayout.ROAD_EXTENSION = 120 -- how far streets carry on past the block, where future blocks will go

-- Land plots inside the block
CityLayout.PLOT_WIDTH = 60 -- along the street (east-west)
CityLayout.PLOT_DEPTH = 70 -- away from the street (north-south)
CityLayout.PLOT_GAP = 4 -- concrete path between neighbouring plots
CityLayout.PLOT_COLUMNS = 4
CityLayout.PLOT_ROWS = 2 -- row A faces the south street, row B faces the north street

CityLayout.SIDEWALK_WIDTH = 10 -- the pavement ring around the block

-- Arrival plaza where players spawn, across the south street from the plots
CityLayout.PLAZA_SIZE = Vector2.new(80, 40)
CityLayout.PLAZA_CENTER = Vector3.new(0, 0, 0) -- the existing SpawnLocation sits here

-- Derived sizes (worked out from the numbers above, no need to edit)
CityLayout.INNER_SIZE = Vector2.new(
	CityLayout.PLOT_COLUMNS * CityLayout.PLOT_WIDTH + (CityLayout.PLOT_COLUMNS - 1) * CityLayout.PLOT_GAP,
	CityLayout.PLOT_ROWS * CityLayout.PLOT_DEPTH + (CityLayout.PLOT_ROWS - 1) * CityLayout.PLOT_GAP
)
CityLayout.BLOCK_SIZE = CityLayout.INNER_SIZE + Vector2.new(2, 2) * CityLayout.SIDEWALK_WIDTH

-- The block sits north of the plaza, with the south street in between.
CityLayout.BLOCK_CENTER = Vector3.new(
	CityLayout.PLAZA_CENTER.X,
	0,
	CityLayout.PLAZA_CENTER.Z - CityLayout.PLAZA_SIZE.Y / 2 - CityLayout.ROAD_WIDTH - CityLayout.BLOCK_SIZE.Y / 2
)

return table.freeze(CityLayout)
