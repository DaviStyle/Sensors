--[[
	CityLayout
	The measurements of the world, in studs (1 stud is roughly a quarter of a player's height).
	Lives in ReplicatedStorage.Shared.CityLayout, so both the server and players' devices can read it.

	Change a number here, save, and the world is rebuilt with the new size the next time you press Play.

	All the land in the world is joined together, with no streets cutting it up. Players buy as
	much as they like and design their own roads. The only part that isn't land is the spawn area
	in the middle: the plaza where players arrive, with a ring road around it.

	Seen from above (north is up), with AREAS = 5 x 3:

	    ┌────┬────┬────┬────┬────┐
	    │land│land│land│land│land│
	    ├────┼────╔════╗────┼────┤
	    │land│land║PLAZ║land│land│
	    ├────┼────╚════╝────┼────┤
	    │land│land│land│land│land│
	    └────┴────┴────┴────┴────┘

	The "areas" are only for drawing the land in pieces; you can buy across them.
]]

local CityLayout = {}

-- Where this world sits. The full game is split into regions (each its own place). Land
-- ownership is saved under "<region>/<map>", shared by every server of the region.
CityLayout.REGION_ID = "Genesis-1"
-- Bump this when the shape of the map changes, so old saves from a different map aren't loaded
-- onto the wrong squares. ("0_0" was the first single block, "world-1" the grid of blocks.)
CityLayout.BLOCK_ID = "open-2" -- "open-1" was the smaller 11 x 11 map; its saved land no longer lines up

-- Heights of the top surfaces. The baseplate's top is at 0.
CityLayout.ROAD_TOP = 0.2
CityLayout.SIDEWALK_TOP = 0.8
CityLayout.LAND_TOP = 1.0

CityLayout.ROAD_WIDTH = 40 -- the ring road around the plaza
CityLayout.LAND_CELL_SIZE = 10 -- each square of land is 10 x 10 studs

-- One drawing area, in squares. The spawn area is one of these: the plaza in the middle and the
-- ring road around it fill it exactly.
CityLayout.AREA_CELLS = Vector2.new(20, 20)

-- How many areas the world has, east-west and north-south. Use odd numbers so the spawn sits in
-- the middle. 25 x 25 is about 5,000 x 5,000 studs of land (a minute's drive across by car).
CityLayout.AREAS = Vector2.new(25, 25)

-- The highway that runs all the way round the outside of the land, and the wall past it that
-- stops vehicles falling off the edge of the world.
CityLayout.HIGHWAY_WIDTH = 50

-- The plaza's centre, where the SpawnLocation stands.
CityLayout.PLAZA_CENTER = Vector3.new(0, 0, 0)

-- Derived sizes (worked out from the numbers above, no need to edit) ----------------------------

CityLayout.AREA_SIZE = CityLayout.AREA_CELLS * CityLayout.LAND_CELL_SIZE
CityLayout.WORLD_SIZE = CityLayout.AREAS * CityLayout.AREA_SIZE
CityLayout.PLAZA_AREA = Vector2.new(math.ceil(CityLayout.AREAS.X / 2), math.ceil(CityLayout.AREAS.Y / 2))
-- The paved plaza inside the ring road
CityLayout.PLAZA_SIZE = CityLayout.AREA_SIZE - Vector2.new(2, 2) * CityLayout.ROAD_WIDTH

-- North-west corner of the whole world (at height 0)
CityLayout.WORLD_ORIGIN = Vector3.new(
	CityLayout.PLAZA_CENTER.X - (CityLayout.PLAZA_AREA.X - 0.5) * CityLayout.AREA_SIZE.X,
	0,
	CityLayout.PLAZA_CENTER.Z - (CityLayout.PLAZA_AREA.Y - 0.5) * CityLayout.AREA_SIZE.Y
)

-- Centre of area (areaX, areaZ), counting from 1 at the north-west.
function CityLayout.blockCenter(areaX: number, areaZ: number): Vector3
	return CityLayout.WORLD_ORIGIN
		+ Vector3.new((areaX - 0.5) * CityLayout.AREA_SIZE.X, 0, (areaZ - 0.5) * CityLayout.AREA_SIZE.Y)
end

function CityLayout.isPlaza(areaX: number, areaZ: number): boolean
	return areaX == CityLayout.PLAZA_AREA.X and areaZ == CityLayout.PLAZA_AREA.Y
end

return table.freeze(CityLayout)
