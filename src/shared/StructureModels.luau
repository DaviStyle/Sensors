--[[
	StructureModels
	Builds what ready-made structures and scratch pieces look like, out of plain parts.
	Lives in ReplicatedStorage.Shared.StructureModels.

	Each structure is a Model centred on (0, 0, 0) with its base at y = 0 and its front facing
	north (-Z). BuildService then moves and turns it into place.

	Customising: every part has a role.
		"Main"  takes the player's main colour and material (walls)
		"Tint"  takes the main colour only (tower glass, tree leaves)
		"Trim"  takes the trim colour (roofs, awnings, bands)
		(none)  keeps its own look (doors, windows, signs)
	Shared with players' devices, so the build menu can show little 3D previews of each item.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)

local StructureModels = {}

export type Look = { color: number, trim: number, material: number }

local GLASS = Color3.fromRGB(120, 170, 210)

local function part(model: Model, name: string, size: Vector3, position: Vector3, role: string?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.Position = position
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if role then
		p:SetAttribute("Role", role)
	end
	p.Parent = model
	return p
end

local function fixed(p: BasePart, color: Color3, material: Enum.Material): BasePart
	p.Color = color
	p.Material = material
	return p
end

local function wedge(model: Model, name: string, size: Vector3, cframe: CFrame, role: string)
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Anchored = true
	w.Size = size
	w.CFrame = cframe
	w:SetAttribute("Role", role)
	w.Parent = model
end

local function sign(board: BasePart, text: string)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = text
	label.Parent = gui
end

local WHITE = Color3.fromRGB(245, 245, 240)
local STONE = Color3.fromRGB(150, 150, 155)
local WOOD = Color3.fromRGB(120, 75, 45)
local BRICK = Color3.fromRGB(150, 70, 55)
local LEAF = Color3.fromRGB(70, 150, 70)

-- A window: glass with a white frame and sill, set into a wall. `face` is which wall it's on.
local function window(model: Model, center: Vector3, width: number, height: number, face: string)
	local out = if face == "Front"
		then Vector3.new(0, 0, -1)
		elseif face == "Left" then Vector3.new(-1, 0, 0)
		else Vector3.new(1, 0, 0)
	local across = if face == "Front" then Vector3.new(1, 0, 0) else Vector3.new(0, 0, 1)
	local function slab(
		name: string,
		w: number,
		h: number,
		depth: number,
		offset: Vector3,
		color: Color3,
		material: Enum.Material
	)
		local size = across * w
			+ Vector3.new(0, h, 0)
			+ (if face == "Front" then Vector3.new(0, 0, depth) else Vector3.new(depth, 0, 0))
		local p = part(model, name, size, center + offset)
		fixed(p, color, material)
		return p
	end
	slab("WindowFrame", width + 0.8, height + 0.8, 0.3, out * 0.1, WHITE, Enum.Material.SmoothPlastic)
	slab("Window", width, height, 0.3, out * 0.25, GLASS, Enum.Material.Glass).Reflectance = 0.15
	slab(
		"Sill",
		width + 1.2,
		0.4,
		0.8,
		out * 0.4 - Vector3.new(0, height / 2 + 0.4, 0),
		WHITE,
		Enum.Material.SmoothPlastic
	)
end

-- A small warm wall lamp.
local function lamp(model: Model, position: Vector3)
	local p = part(model, "Lamp", Vector3.new(0.6, 0.9, 0.4), position)
	fixed(p, Color3.fromRGB(255, 220, 150), Enum.Material.Neon)
	p:AddTag("NightLight")
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 150)
	light.Range = 12
	light.Brightness = 1
	light.Parent = p
end

-- A round bush.
local function bush(model: Model, position: Vector3, size: number)
	local p = part(model, "Bush", Vector3.new(size, size, size), position)
	fixed(p, LEAF, Enum.Material.Grass)
	p.Shape = Enum.PartType.Ball
end

local FLOOR_WOOD = Color3.fromRGB(165, 120, 80)
local WALL_THICK = 0.8

--[[
	A hollow room you can walk into: four walls (the front one with a doorway), a ceiling and a
	wooden floor, with a ceiling light. `center` and `size` are the outside of the box. The doorway
	is on the front (north, -Z) wall at `doorX`. Walls take the player's main colour ("Main").
]]
local function room(model: Model, center: Vector3, size: Vector3, doorX: number, doorWidth: number, doorHeight: number)
	local half = size / 2
	local bottom = center.Y - half.Y
	local t = WALL_THICK
	part(model, "Wall", Vector3.new(size.X, size.Y, t), center + Vector3.new(0, 0, half.Z - t / 2), "Main")
	for _, side in { -1, 1 } do
		part(
			model,
			"Wall",
			Vector3.new(t, size.Y, size.Z - t * 2),
			center + Vector3.new(side * (half.X - t / 2), 0, 0),
			"Main"
		)
	end
	local frontZ = center.Z - half.Z + t / 2
	local leftEdge, rightEdge = center.X - half.X, center.X + half.X
	local doorLeft, doorRight = doorX - doorWidth / 2, doorX + doorWidth / 2
	part(
		model,
		"Wall",
		Vector3.new(doorLeft - leftEdge, size.Y, t),
		Vector3.new((leftEdge + doorLeft) / 2, center.Y, frontZ),
		"Main"
	)
	part(
		model,
		"Wall",
		Vector3.new(rightEdge - doorRight, size.Y, t),
		Vector3.new((doorRight + rightEdge) / 2, center.Y, frontZ),
		"Main"
	)
	local above = size.Y - doorHeight
	part(
		model,
		"Wall",
		Vector3.new(doorWidth, above, t),
		Vector3.new(doorX, bottom + doorHeight + above / 2, frontZ),
		"Main"
	)
	part(
		model,
		"Ceiling",
		Vector3.new(size.X, t, size.Z),
		Vector3.new(center.X, bottom + size.Y - t / 2, center.Z),
		"Main"
	)
	local floor = part(
		model,
		"Floor",
		Vector3.new(size.X - t * 2, 0.2, size.Z - t * 2),
		Vector3.new(center.X, bottom + 0.1, center.Z)
	)
	fixed(floor, FLOOR_WOOD, Enum.Material.WoodPlanks)

	-- Door frame strips around the doorway, on the outside
	local outZ = frontZ - t / 2 - 0.15
	fixed(
		part(
			model,
			"DoorFrame",
			Vector3.new(0.5, doorHeight + 0.5, 0.3),
			Vector3.new(doorLeft - 0.25, bottom + doorHeight / 2, outZ)
		),
		WHITE,
		Enum.Material.SmoothPlastic
	)
	fixed(
		part(
			model,
			"DoorFrame",
			Vector3.new(0.5, doorHeight + 0.5, 0.3),
			Vector3.new(doorRight + 0.25, bottom + doorHeight / 2, outZ)
		),
		WHITE,
		Enum.Material.SmoothPlastic
	)
	fixed(
		part(
			model,
			"DoorFrame",
			Vector3.new(doorWidth + 1, 0.5, 0.3),
			Vector3.new(doorX, bottom + doorHeight + 0.25, outZ)
		),
		WHITE,
		Enum.Material.SmoothPlastic
	)

	local lightPart =
		part(model, "CeilingLight", Vector3.new(2, 0.3, 2), Vector3.new(center.X, bottom + size.Y - t - 0.15, center.Z))
	fixed(lightPart, Color3.fromRGB(255, 240, 210), Enum.Material.Neon)
	local glow = Instance.new("PointLight")
	glow.Range = math.max(size.X, size.Z) * 0.7
	glow.Brightness = 1.2
	glow.Color = Color3.fromRGB(255, 230, 190)
	glow.Parent = lightPart
end

-- Simple furniture, placed by its bottom-centre.
local function furniture(model: Model, kind: string, at: Vector3, color: Color3?)
	local c = color or Color3.fromRGB(90, 110, 160)
	if kind == "Sofa" then
		fixed(part(model, "Sofa", Vector3.new(6, 1.4, 2.4), at + Vector3.new(0, 0.7, 0)), c, Enum.Material.Fabric)
		fixed(part(model, "SofaBack", Vector3.new(6, 1.6, 0.6), at + Vector3.new(0, 2, 0.9)), c, Enum.Material.Fabric)
	elseif kind == "Table" then
		fixed(part(model, "TableTop", Vector3.new(4, 0.3, 2.6), at + Vector3.new(0, 2.6, 0)), WOOD, Enum.Material.Wood)
		for _, x in { -1.7, 1.7 } do
			for _, z in { -1, 1 } do
				fixed(
					part(model, "TableLeg", Vector3.new(0.3, 2.5, 0.3), at + Vector3.new(x, 1.25, z)),
					WOOD,
					Enum.Material.Wood
				)
			end
		end
	elseif kind == "Bed" then
		fixed(part(model, "BedFrame", Vector3.new(4.5, 1.2, 7), at + Vector3.new(0, 0.6, 0)), WOOD, Enum.Material.Wood)
		fixed(
			part(model, "Mattress", Vector3.new(4.2, 0.6, 6.6), at + Vector3.new(0, 1.5, 0)),
			WHITE,
			Enum.Material.Fabric
		)
		fixed(
			part(model, "Blanket", Vector3.new(4.3, 0.2, 4), at + Vector3.new(0, 1.85, -1.2)),
			c,
			Enum.Material.Fabric
		)
		fixed(part(model, "Pillow", Vector3.new(3, 0.5, 1.2), at + Vector3.new(0, 2, 2.4)), WHITE, Enum.Material.Fabric)
	elseif kind == "Rug" then
		fixed(part(model, "Rug", Vector3.new(7, 0.1, 5), at + Vector3.new(0, 0.05, 0)), c, Enum.Material.Fabric)
	elseif kind == "Shelf" then
		fixed(part(model, "Shelf", Vector3.new(6, 6, 1.4), at + Vector3.new(0, 3, 0)), WOOD, Enum.Material.WoodPlanks)
		for i = -2, 2 do
			local item = part(model, "Goods", Vector3.new(0.9, 0.9, 0.9), at + Vector3.new(i * 1.1, 4.2, -0.4))
			fixed(item, Color3.fromHSV((i + 2) / 5, 0.65, 0.95), Enum.Material.SmoothPlastic)
		end
	elseif kind == "Counter" then
		fixed(
			part(model, "ShopTill", Vector3.new(6, 3.4, 2), at + Vector3.new(0, 1.7, 0)),
			WOOD,
			Enum.Material.WoodPlanks
		)
		fixed(
			part(model, "TillTop", Vector3.new(6.4, 0.3, 2.4), at + Vector3.new(0, 3.55, 0)),
			WHITE,
			Enum.Material.Marble
		)
	elseif kind == "Plant" then
		fixed(part(model, "Pot", Vector3.new(1.4, 1.4, 1.4), at + Vector3.new(0, 0.7, 0)), BRICK, Enum.Material.Slate)
		bush(model, at + Vector3.new(0, 2.2, 0), 2.2)
	end
end

local builders: { [string]: (Model) -> () } = {
	House = function(model)
		-- 30 x 30: a family house on a low foundation, with a porch, chimney and garden.
		fixed(part(model, "Foundation", Vector3.new(26, 1, 22), Vector3.new(0, 0.5, 1)), STONE, Enum.Material.Concrete)
		room(model, Vector3.new(0, 6.5, 1), Vector3.new(24, 11, 20), 0, 4, 7.5)
		for _, x in { -12, 12 } do
			for _, z in { -9, 11 } do
				fixed(
					part(model, "Corner", Vector3.new(1.2, 11, 1.2), Vector3.new(x, 6.5, z)),
					WHITE,
					Enum.Material.SmoothPlastic
				)
			end
		end
		-- Gable roof with an overhang
		wedge(model, "RoofFront", Vector3.new(27, 6, 12), CFrame.new(0, 15, -5), "Trim")
		wedge(model, "RoofBack", Vector3.new(27, 6, 12), CFrame.new(0, 15, 7) * CFrame.Angles(0, math.pi, 0), "Trim")
		fixed(part(model, "Chimney", Vector3.new(2.5, 7, 2.5), Vector3.new(7, 17, 5)), BRICK, Enum.Material.Brick)
		-- Front door with a frame, steps and a little porch roof
		-- The door stands open against the inside wall
		local door = part(model, "Door", Vector3.new(4, 7, 0.3), Vector3.zero)
		fixed(door, WOOD, Enum.Material.Wood)
		door.CFrame = CFrame.new(2.2, 4.5, -6.6) * CFrame.Angles(0, math.pi / 2, 0)
		door.CanCollide = false
		-- Inside: a living room at the front, a bedroom corner at the back
		furniture(model, "Rug", Vector3.new(-5, 1.2, -2), Color3.fromRGB(180, 70, 70))
		furniture(model, "Sofa", Vector3.new(-5, 1.2, 1.5))
		furniture(model, "Table", Vector3.new(-5, 1.2, -3))
		furniture(model, "Bed", Vector3.new(7, 1.2, 6), Color3.fromRGB(80, 130, 200))
		furniture(model, "Plant", Vector3.new(10, 1.2, -6.5))
		fixed(part(model, "Step", Vector3.new(7, 0.6, 3), Vector3.new(0, 0.3, -11)), STONE, Enum.Material.Concrete)
		part(model, "Porch", Vector3.new(8, 0.5, 3.5), Vector3.new(0, 10, -10.6), "Trim")
		lamp(model, Vector3.new(3.2, 7, -9.4))
		-- Windows on the front and sides
		for _, x in { -7, 7 } do
			window(model, Vector3.new(x, 6.5, -9), 4.5, 4.5, "Front")
		end
		for _, side in { -1, 1 } do
			window(model, Vector3.new(side * 12, 6.5, 1), 4.5, 4.5, if side < 0 then "Left" else "Right")
		end
		-- Garden: bushes and a path
		for _, x in { -9, 9 } do
			bush(model, Vector3.new(x, 1.6, -12), 3.2)
		end
		fixed(part(model, "Path", Vector3.new(4, 0.2, 3), Vector3.new(0, 0.1, -13.5)), STONE, Enum.Material.Slate)
	end,

	Mansion = function(model)
		-- 40 x 40: two floors, a columned entrance, a flat roof with a railing and a fountain.
		fixed(
			part(model, "Foundation", Vector3.new(36, 1.2, 28), Vector3.new(0, 0.6, 4)),
			STONE,
			Enum.Material.Concrete
		)
		room(model, Vector3.new(0, 12.2, 4), Vector3.new(34, 22, 26), 0, 6, 9)
		-- The upper floor (seen through the windows) is the ground floor's ceiling
		fixed(
			part(model, "UpperFloor", Vector3.new(32.4, 0.8, 24.4), Vector3.new(0, 12.2, 4)),
			FLOOR_WOOD,
			Enum.Material.WoodPlanks
		)
		furniture(model, "Rug", Vector3.new(0, 1.4, 2), Color3.fromRGB(150, 40, 60))
		furniture(model, "Sofa", Vector3.new(-9, 1.4, 10), Color3.fromRGB(60, 60, 110))
		furniture(model, "Sofa", Vector3.new(9, 1.4, 10), Color3.fromRGB(60, 60, 110))
		furniture(model, "Table", Vector3.new(0, 1.4, 6))
		furniture(model, "Plant", Vector3.new(-14, 1.4, -6))
		furniture(model, "Plant", Vector3.new(14, 1.4, -6))
		part(model, "FloorBand", Vector3.new(34.6, 0.8, 26.6), Vector3.new(0, 12.2, 4), "Trim")
		part(model, "Roof", Vector3.new(36, 1.2, 28), Vector3.new(0, 23.8, 4), "Trim")
		fixed(
			part(model, "Railing", Vector3.new(36, 1.5, 0.4), Vector3.new(0, 25.1, -9.8)),
			WHITE,
			Enum.Material.Marble
		)
		-- Entrance: four columns holding a balcony
		for _, x in { -6, -2, 2, 6 } do
			local column = part(model, "Column", Vector3.new(11, 1.4, 1.4), Vector3.new(x, 6.7, -13))
			fixed(column, WHITE, Enum.Material.Marble)
			column.Shape = Enum.PartType.Cylinder
			column.CFrame = CFrame.new(x, 6.7, -13) * CFrame.Angles(0, 0, math.pi / 2)
		end
		fixed(part(model, "Balcony", Vector3.new(15, 1, 5), Vector3.new(0, 12.7, -12)), WHITE, Enum.Material.Marble)
		fixed(
			part(model, "BalconyRail", Vector3.new(15, 1.6, 0.3), Vector3.new(0, 14, -14.4)),
			WHITE,
			Enum.Material.Marble
		)
		fixed(part(model, "Steps", Vector3.new(14, 0.8, 4), Vector3.new(0, 0.4, -16)), STONE, Enum.Material.Marble)
		lamp(model, Vector3.new(-4, 8, -9.4))
		lamp(model, Vector3.new(4, 8, -9.4))
		-- Two rows of windows on the front, and the sides
		for _, y in { 7, 18 } do
			for _, x in { -13, -8, 8, 13 } do
				window(model, Vector3.new(x, y, -9), 3.5, 5, "Front")
			end
			for _, z in { -2, 6, 13 } do
				window(model, Vector3.new(-17, y, z), 3.5, 5, "Left")
				window(model, Vector3.new(17, y, z), 3.5, 5, "Right")
			end
		end
		-- Fountain in the front garden
		local basin = part(model, "Fountain", Vector3.new(1, 6, 6), Vector3.new(-13, 0.5, -16))
		fixed(basin, WHITE, Enum.Material.Marble)
		basin.Shape = Enum.PartType.Cylinder
		basin.CFrame = CFrame.new(-13, 0.5, -16) * CFrame.Angles(0, 0, math.pi / 2)
		local water = part(model, "Water", Vector3.new(0.2, 5, 5), Vector3.zero)
		fixed(water, Color3.fromRGB(90, 170, 230), Enum.Material.Glass)
		water.Shape = Enum.PartType.Cylinder
		water.Transparency = 0.2
		water.CFrame = CFrame.new(-13, 1.05, -16) * CFrame.Angles(0, 0, math.pi / 2)
		for _, x in { 10, 15 } do
			bush(model, Vector3.new(x, 2, -16), 3.5)
		end
	end,

	Shop = function(model)
		-- 30 x 20: a corner shop with a big window, striped awning and a sign.
		fixed(
			part(model, "Foundation", Vector3.new(29, 0.6, 19), Vector3.new(0, 0.3, 0)),
			STONE,
			Enum.Material.Concrete
		)
		room(model, Vector3.new(0, 7.1, 0.5), Vector3.new(28, 13, 17), 8, 4.5, 7.5)
		furniture(model, "Counter", Vector3.new(6, 0.6, 3))
		furniture(model, "Shelf", Vector3.new(-6, 0.6, 7.6))
		furniture(model, "Shelf", Vector3.new(1, 0.6, 7.6))
		furniture(model, "Plant", Vector3.new(-12, 0.6, -6))
		part(model, "Cornice", Vector3.new(28.8, 1, 17.8), Vector3.new(0, 13.6, 0.5), "Trim")
		window(model, Vector3.new(-5, 5, -8), 15, 6.5, "Front")
		-- Striped awning, leaning out over the pavement
		for i = 0, 6 do
			local stripe =
				part(model, "Awning", Vector3.new(4, 0.3, 4), Vector3.zero, if i % 2 == 0 then "Trim" else nil)
			if i % 2 == 1 then
				fixed(stripe, WHITE, Enum.Material.Fabric)
			else
				stripe.Material = Enum.Material.Fabric
			end
			stripe.CFrame = CFrame.new(-12 + i * 4, 9.4, -10) * CFrame.Angles(math.rad(20), 0, 0)
		end
		local board = part(model, "SignBoard", Vector3.new(18, 3, 0.4), Vector3.new(0, 11.6, -8.1))
		fixed(board, Color3.fromRGB(35, 40, 52), Enum.Material.SmoothPlastic)
		sign(board, "SHOP")
		for _, x in { -12.5, 12.5 } do
			fixed(
				part(model, "Planter", Vector3.new(2.4, 1.6, 2.4), Vector3.new(x, 1.4, -10)),
				WOOD,
				Enum.Material.WoodPlanks
			)
			bush(model, Vector3.new(x, 3, -10), 2.4)
		end
	end,

	Apartment = function(model)
		-- 30 x 30: six floors of flats with balconies.
		fixed(part(model, "Foundation", Vector3.new(28, 1, 28), Vector3.zero), STONE, Enum.Material.Concrete).Position =
			Vector3.new(0, 0.5, 0)
		-- A lobby you can walk into, with the flats stacked above it
		room(model, Vector3.new(0, 5, 0), Vector3.new(26, 8, 26), 0, 6, 6)
		part(model, "Body", Vector3.new(26, 34, 26), Vector3.new(0, 26, 0), "Main")
		furniture(model, "Sofa", Vector3.new(-7, 1, 9))
		furniture(model, "Plant", Vector3.new(10, 1, -9))
		furniture(model, "Counter", Vector3.new(6, 1, 6))
		part(model, "Roof", Vector3.new(27, 1.5, 27), Vector3.new(0, 43.6, 0), "Trim")
		fixed(part(model, "RoofBox", Vector3.new(8, 4, 6), Vector3.new(4, 46.3, 4)), STONE, Enum.Material.Concrete)
		part(model, "Canopy", Vector3.new(10, 0.5, 4), Vector3.new(0, 7.5, -14.5), "Trim")
		for floor = 1, 6 do
			local y = 1 + floor * 6.8
			for _, x in { -8, 8 } do
				window(model, Vector3.new(x, y + 1, -13), 6, 4, "Front")
				part(model, "Balcony", Vector3.new(7, 0.5, 2.5), Vector3.new(x, y - 1.3, -14.2), "Trim")
				local rail = part(model, "Rail", Vector3.new(7, 1.4, 0.2), Vector3.new(x, y - 0.4, -15.4))
				fixed(rail, GLASS, Enum.Material.Glass).Transparency = 0.4
			end
			for _, side in { -1, 1 } do
				for _, z in { -6, 6 } do
					window(model, Vector3.new(side * 13, y + 1, z), 4, 4, if side < 0 then "Left" else "Right")
				end
			end
		end
	end,

	Tower = function(model)
		-- 30 x 30: a glass office tower with a lobby, frame lines and a rooftop mast.
		room(model, Vector3.new(0, 3.5, 0), Vector3.new(28, 7, 28), 0, 6, 5.5)
		furniture(model, "Counter", Vector3.new(0, 0, 6))
		furniture(model, "Sofa", Vector3.new(-8, 0, 9))
		furniture(model, "Plant", Vector3.new(11, 0, -10))
		for _, x in { -6, 6 } do
			local pane = part(model, "LobbyGlass", Vector3.new(5.5, 5, 0.3), Vector3.new(x, 2.8, -14.3))
			fixed(pane, GLASS, Enum.Material.Glass).Transparency = 0.2
		end
		part(model, "Canopy", Vector3.new(18, 0.6, 4), Vector3.new(0, 6.5, -15.5), "Trim")
		local body = part(model, "Body", Vector3.new(24, 62, 24), Vector3.new(0, 38, 0), "Tint")
		body.Material = Enum.Material.Glass
		body.Reflectance = 0.2
		for floor = 1, 10 do
			part(model, "Band", Vector3.new(24.4, 0.6, 24.4), Vector3.new(0, 7 + floor * 6, 0), "Trim")
		end
		for _, x in { -12, 12 } do
			for _, z in { -12, 12 } do
				part(model, "Edge", Vector3.new(1.2, 62, 1.2), Vector3.new(x, 38, z), "Trim")
			end
		end
		for _, x in { -6, 0, 6 } do
			part(model, "Mullion", Vector3.new(0.4, 62, 0.4), Vector3.new(x, 38, -12.1), "Trim")
		end
		part(model, "Roof", Vector3.new(25, 1.5, 25), Vector3.new(0, 69.7, 0), "Main")
		fixed(part(model, "Mast", Vector3.new(0.6, 10, 0.6), Vector3.new(6, 75.4, 6)), STONE, Enum.Material.Metal)
		local beacon = part(model, "Beacon", Vector3.new(1, 1, 1), Vector3.new(6, 80.9, 6))
		fixed(beacon, Color3.fromRGB(255, 70, 70), Enum.Material.Neon)
	end,

	Tree = function(model)
		local trunk = part(model, "Trunk", Vector3.new(1.4, 8, 1.4), Vector3.new(0, 4, 0), "Trim")
		trunk.Material = Enum.Material.Wood
		for _, spot in
			{ Vector3.new(0, 10, 0), Vector3.new(-2, 8.5, 1), Vector3.new(2, 8.8, -1), Vector3.new(0.5, 12, 0.5) }
		do
			local leaves = part(model, "Leaves", Vector3.new(6, 6, 6), spot, "Tint")
			leaves.Material = Enum.Material.Grass
			leaves.Shape = Enum.PartType.Ball
		end
	end,

	Paving = function(model)
		part(model, "Slab", Vector3.new(10, 0.3, 10), Vector3.new(0, 0.15, 0), "Main")
	end,

	-- Roads and the like. Road squares join up when placed next to each other.
	Road = function(model)
		part(model, "Asphalt", Vector3.new(10, 0.3, 10), Vector3.new(0, 0.15, 0), "Main")
		for _, z in { -2.5, 2.5 } do
			local dash = part(model, "Dash", Vector3.new(0.4, 0.05, 3), Vector3.new(0, 0.32, z), "Trim")
			dash.Material = Enum.Material.Neon
		end
	end,

	Crossing = function(model)
		part(model, "Asphalt", Vector3.new(10, 0.3, 10), Vector3.new(0, 0.15, 0), "Main")
		for i = -2, 2 do
			part(model, "Stripe", Vector3.new(1.2, 0.05, 8), Vector3.new(i * 2, 0.32, 0), "Trim")
		end
	end,

	Sidewalk = function(model)
		part(model, "Slab", Vector3.new(10, 0.6, 10), Vector3.new(0, 0.3, 0), "Main")
		part(model, "Curb", Vector3.new(10, 0.7, 0.5), Vector3.new(0, 0.35, -4.75), "Trim")
	end,

	StreetLight = function(model)
		part(model, "Foot", Vector3.new(1.4, 0.6, 1.4), Vector3.new(0, 0.3, 0), "Main")
		part(model, "Pole", Vector3.new(0.6, 13, 0.6), Vector3.new(0, 6.5, 0), "Main")
		part(model, "Arm", Vector3.new(0.4, 0.4, 3), Vector3.new(0, 12.8, -1.5), "Main")
		local bulb = part(model, "Lamp", Vector3.new(1.2, 0.5, 1.6), Vector3.new(0, 12.4, -3), "Trim")
		bulb.Material = Enum.Material.Neon
		bulb:AddTag("NightLight")
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Bottom
		light.Range = 24
		light.Angle = 100
		light.Brightness = 2
		light.Parent = bulb
	end,

	Fence = function(model)
		-- Runs along the north edge of the square; turn it for the other edges.
		for _, x in { -4.6, 0, 4.6 } do
			part(model, "Post", Vector3.new(0.6, 4, 0.6), Vector3.new(x, 2, -4.6), "Main")
		end
		for _, y in { 1.4, 3.2 } do
			part(model, "Rail", Vector3.new(10, 0.4, 0.3), Vector3.new(0, y, -4.6), "Trim")
		end
	end,

	Bench = function(model)
		part(model, "Seat", Vector3.new(6, 0.4, 2), Vector3.new(0, 1.8, 0), "Main")
		part(model, "Back", Vector3.new(6, 1.6, 0.3), Vector3.new(0, 2.8, 0.9), "Main")
		for _, x in { -2.6, 2.6 } do
			part(model, "Leg", Vector3.new(0.4, 1.6, 1.8), Vector3.new(x, 0.8, 0), "Trim")
		end
	end,

	-- Businesses. The counter part of each business is named "Counter": customers buy there.
	TicketBooth = function(model)
		part(model, "Booth", Vector3.new(6, 7, 6), Vector3.new(0, 3.5, 0.5), "Main")
		local counter = part(model, "Counter", Vector3.new(6.4, 1, 1.6), Vector3.new(0, 3.5, -3.1), "Trim")
		counter.Material = Enum.Material.Wood
		local hatch = part(model, "Hatch", Vector3.new(4, 2.5, 0.3), Vector3.new(0, 5.3, -2.55))
		fixed(hatch, Color3.fromRGB(30, 30, 35), Enum.Material.SmoothPlastic)
		part(model, "Roof", Vector3.new(7.5, 0.6, 7.5), Vector3.new(0, 7.3, 0.25), "Trim")
		local board = part(model, "SignBoard", Vector3.new(6, 1.6, 0.4), Vector3.new(0, 8.4, -2.8))
		fixed(board, Color3.fromRGB(40, 45, 55), Enum.Material.SmoothPlastic)
		sign(board, "TICKETS")
	end,

	FerrisWheel = function(model)
		part(model, "Platform", Vector3.new(26, 0.6, 12), Vector3.new(0, 0.3, 0), "Trim")
		for _, z in { -2.5, 2.5 } do
			for _, side in { -1, 1 } do
				local leg = part(model, "Leg", Vector3.new(1, 16, 1), Vector3.new(side * 5, 8, z), "Main")
				leg.CFrame = CFrame.new(side * 3, 8, z) * CFrame.Angles(0, 0, side * math.rad(-20))
			end
		end
		local hub = part(model, "Hub", Vector3.new(2, 2, 6), Vector3.new(0, 15, 0), "Main")
		hub.Material = Enum.Material.Metal
		local radius = 12
		for i = 0, 7 do
			local angle = i * math.pi / 4
			local spoke = part(model, "Spoke", Vector3.new(0.5, radius, 0.5), Vector3.zero, "Main")
			spoke.CFrame = CFrame.new(0, 15, -2) * CFrame.Angles(0, 0, angle) * CFrame.new(0, radius / 2, 0)
			local cabin = part(model, "Cabin", Vector3.new(2.4, 2.4, 2.4), Vector3.zero, "Trim")
			cabin.Position = Vector3.new(-math.sin(angle) * radius, 15 + math.cos(angle) * radius, -2)
		end
		local rim = part(model, "Rim", Vector3.new(1, radius * 2 + 1, radius * 2 + 1), Vector3.new(0, 15, -2), "Main")
		rim.Shape = Enum.PartType.Cylinder
		rim.Transparency = 0.6
		rim.CFrame = CFrame.new(0, 15, -2) * CFrame.Angles(0, math.pi / 2, 0)
	end,

	Carousel = function(model)
		local base = part(model, "Base", Vector3.new(1, 17, 17), Vector3.new(0, 0.5, 0), "Trim")
		base.Shape = Enum.PartType.Cylinder
		base.CFrame = CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.pi / 2)
		part(model, "Pole", Vector3.new(1.2, 8, 1.2), Vector3.new(0, 5, 0), "Main")
		local roof = part(model, "Roof", Vector3.new(1, 18, 18), Vector3.new(0, 9, 0), "Main")
		roof.Shape = Enum.PartType.Cylinder
		roof.CFrame = CFrame.new(0, 9, 0) * CFrame.Angles(0, 0, math.pi / 2)
		for i = 0, 5 do
			local angle = i * math.pi / 3
			local x, z = math.cos(angle) * 6, math.sin(angle) * 6
			part(model, "HorsePole", Vector3.new(0.3, 8, 0.3), Vector3.new(x, 5, z), "Trim")
			part(model, "Horse", Vector3.new(1, 1.6, 2.6), Vector3.new(x, 3, z), "Trim").CFrame = CFrame.new(x, 3, z)
				* CFrame.Angles(0, -angle, 0)
		end
	end,

	Slide = function(model)
		part(model, "Tower", Vector3.new(4, 6, 4), Vector3.new(-6, 3, 0), "Main")
		part(model, "Ladder", Vector3.new(0.4, 6, 3), Vector3.new(-8.2, 3, 0), "Trim")
		local chute = part(model, "Chute", Vector3.new(11, 0.5, 3), Vector3.zero, "Trim")
		chute.CFrame = CFrame.new(1.5, 3, 0) * CFrame.Angles(0, 0, math.rad(-28))
	end,

	ShopCounter = function(model)
		local counter = part(model, "Counter", Vector3.new(7, 3.4, 2.5), Vector3.new(0, 1.7, -1.5), "Main")
		counter.Material = Enum.Material.WoodPlanks
		part(model, "Top", Vector3.new(7.4, 0.3, 2.9), Vector3.new(0, 3.55, -1.5), "Trim")
		part(model, "Shelf", Vector3.new(7, 5, 1.5), Vector3.new(0, 2.5, 3.5), "Main")
		for i = -2, 2 do
			local snack = part(model, "Snack", Vector3.new(0.8, 0.8, 0.8), Vector3.new(i * 1.3, 3.8, 3.1))
			fixed(snack, Color3.fromHSV((i + 2) / 5, 0.7, 0.95), Enum.Material.SmoothPlastic)
		end
	end,

	Workbench = function(model)
		local counter = part(model, "Counter", Vector3.new(7, 0.6, 3.5), Vector3.new(0, 3, 0), "Main")
		counter.Material = Enum.Material.Wood
		for _, x in { -3, 3 } do
			for _, z in { -1.4, 1.4 } do
				part(model, "Leg", Vector3.new(0.5, 2.7, 0.5), Vector3.new(x, 1.35, z), "Trim")
			end
		end
		local base = part(model, "LaptopBase", Vector3.new(2.6, 0.2, 1.8), Vector3.new(-1, 3.4, -0.2))
		fixed(base, Color3.fromRGB(180, 185, 195), Enum.Material.Metal)
		local screen = part(model, "LaptopScreen", Vector3.new(2.6, 1.7, 0.15), Vector3.zero)
		fixed(screen, Color3.fromRGB(40, 120, 220), Enum.Material.Neon)
		screen.CFrame = CFrame.new(-1, 4.25, 0.7) * CFrame.Angles(math.rad(-12), 0, 0)
		for i = 0, 2 do
			local box = part(model, "Box", Vector3.new(1.6, 1, 1.6), Vector3.new(2 + (i % 2) * 0.3, 3.8 + i, 0))
			fixed(box, Color3.fromRGB(170, 130, 90), Enum.Material.Cardboard)
		end
	end,
}

-- Apply a player's colours and material to every part with a role.
function StructureModels.applyLook(model: Instance, look: Look)
	local main = BuildCatalog.COLORS[look.color].color
	local trim = BuildCatalog.COLORS[look.trim].color
	local material = BuildCatalog.MATERIALS[look.material].material
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			local role = p:GetAttribute("Role")
			if role == "Main" then
				p.Color = main
				p.Material = material
			elseif role == "Tint" then
				p.Color = main
			elseif role == "Trim" then
				p.Color = trim
			end
		end
	end
end

-- A new Model for `itemId` with `look`, at the origin, facing north. Not parented anywhere yet.
function StructureModels.build(itemId: string, look: Look): Model
	local model = Instance.new("Model")
	model.Name = itemId
	builders[itemId](model)
	StructureModels.applyLook(model, look)
	model.WorldPivot = CFrame.new()
	return model
end

-- A new scratch piece part, placed at `cframe`. Not parented anywhere yet.
function StructureModels.buildPiece(pieceId: string, cframe: CFrame, look: Look): BasePart
	local info = BuildCatalog.pieces[pieceId]
	local p: BasePart = if info.shape == "Wedge" then Instance.new("WedgePart") else Instance.new("Part")
	p.Name = pieceId
	p.Anchored = true
	p.Size = info.size
	p.CFrame = cframe
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if info.glass then
		-- Glass tinted a little by the chosen colour
		p.Color = GLASS:Lerp(BuildCatalog.COLORS[look.color].color, 0.35)
		p.Material = Enum.Material.Glass
		p.Transparency = 0.35
	else
		p.Color = BuildCatalog.COLORS[look.color].color
		p.Material = BuildCatalog.MATERIALS[look.material].material
	end
	return p
end

return StructureModels
