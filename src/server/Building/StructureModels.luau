--[[
	StructureModels
	Builds what ready-made structures and scratch pieces look like, out of plain parts.
	Lives in ServerScriptService.Server.Building.StructureModels.

	Each structure is a Model centred on (0, 0, 0) with its base at y = 0 and its front facing
	north (-Z). BuildService then moves and turns it into place.

	Customising: every part has a role.
		"Main"  takes the player's main colour and material (walls)
		"Tint"  takes the main colour only (tower glass, tree leaves)
		"Trim"  takes the trim colour (roofs, awnings, bands)
		(none)  keeps its own look (doors, windows, signs)
	These are simple placeholder designs; swap in proper models later and keep the roles.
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

local builders: { [string]: (Model) -> () } = {
	House = function(model)
		part(model, "Walls", Vector3.new(16, 10, 14), Vector3.new(0, 5, 0), "Main")
		-- Gable roof: two wedges meeting along the middle
		wedge(model, "RoofFront", Vector3.new(17, 4, 7.5), CFrame.new(0, 12, -3.75), "Trim")
		wedge(
			model,
			"RoofBack",
			Vector3.new(17, 4, 7.5),
			CFrame.new(0, 12, 3.75) * CFrame.Angles(0, math.pi, 0),
			"Trim"
		)
		local door = part(model, "Door", Vector3.new(3, 6, 0.3), Vector3.new(0, 3, -7.1))
		fixed(door, Color3.fromRGB(110, 70, 40), Enum.Material.Wood)
		for _, x in { -5, 5 } do
			local window = part(model, "Window", Vector3.new(3, 3, 0.3), Vector3.new(x, 6, -7.1))
			fixed(window, GLASS, Enum.Material.Glass)
		end
	end,

	Shop = function(model)
		part(model, "Walls", Vector3.new(27, 9, 17), Vector3.new(0, 4.5, 0), "Main")
		local window = part(model, "ShopWindow", Vector3.new(20, 6, 0.3), Vector3.new(0, 3.5, -8.6))
		fixed(window, GLASS, Enum.Material.Glass)
		part(model, "Awning", Vector3.new(27, 0.5, 3), Vector3.new(0, 7.5, -10), "Trim")
		local board = part(model, "SignBoard", Vector3.new(16, 2.5, 0.4), Vector3.new(0, 10.5, -8.4))
		fixed(board, Color3.fromRGB(40, 45, 55), Enum.Material.SmoothPlastic)
		sign(board, "SHOP")
	end,

	Tower = function(model)
		part(model, "Base", Vector3.new(18, 2, 18), Vector3.new(0, 1, 0), "Main")
		local body = part(model, "Body", Vector3.new(15, 44, 15), Vector3.new(0, 24, 0), "Tint")
		body.Material = Enum.Material.Glass
		body.Reflectance = 0.15
		for floor = 1, 4 do
			part(model, `Band{floor}`, Vector3.new(15.4, 0.8, 15.4), Vector3.new(0, 2 + floor * 9, 0), "Trim")
		end
		part(model, "Roof", Vector3.new(16, 1, 16), Vector3.new(0, 46.5, 0), "Main")
	end,

	Tree = function(model)
		local trunk = part(model, "Trunk", Vector3.new(1.4, 7, 1.4), Vector3.new(0, 3.5, 0), "Trim")
		trunk.Material = Enum.Material.Wood
		local leaves = part(model, "Leaves", Vector3.new(8, 8, 8), Vector3.new(0, 9, 0), "Tint")
		leaves.Material = Enum.Material.Grass
		leaves.Shape = Enum.PartType.Ball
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
		local lamp = part(model, "Lamp", Vector3.new(1.2, 0.5, 1.6), Vector3.new(0, 12.4, -3), "Trim")
		lamp.Material = Enum.Material.Neon
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Bottom
		light.Range = 24
		light.Angle = 100
		light.Brightness = 2
		light.Parent = lamp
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
