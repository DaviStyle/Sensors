--[[
	AnimalModels
	Builds the animals out of simple parts: farm animals (chicken, sheep, cow) and wild ones
	(rabbit, deer, boar). Lives in ServerScriptService.Server.Food.AnimalModels.

	Every model faces -Z, has its pivot on the ground between its feet, and a part named "Body"
	that holds its prompts. Only an invisible "Root" part is anchored; the rest is welded to it.
	Animals never block players or cars: no part collides or is hit by raycasts.
]]

local AnimalModels = {}

local function part(
	model: Model,
	name: string,
	size: Vector3,
	position: Vector3,
	color: Color3,
	shape: Enum.PartType?,
	material: Enum.Material?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Size = size
	p.Position = position
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Shape = shape or Enum.PartType.Block
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

local function legs(model: Model, x: number, z: number, height: number, thick: number, color: Color3)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part(model, "Leg", Vector3.new(thick, height, thick), Vector3.new(sx * x, height / 2, sz * z), color)
		end
	end
end

local function eyes(model: Model, x: number, y: number, z: number, size: number)
	for _, sx in { -1, 1 } do
		part(
			model,
			"Eye",
			Vector3.new(size, size, size),
			Vector3.new(sx * x, y, z),
			Color3.fromRGB(20, 20, 22),
			Enum.PartType.Ball
		)
	end
end

local WHITE = Color3.fromRGB(245, 245, 240)
local BLACK = Color3.fromRGB(35, 35, 38)
local PINK = Color3.fromRGB(240, 170, 170)

local builders: { [string]: (Model) -> () } = {}

function builders.Chicken(m: Model)
	part(m, "Body", Vector3.new(1.1, 1.1, 1.4), Vector3.new(0, 1.1, 0), WHITE, Enum.PartType.Ball)
	part(m, "Head", Vector3.new(0.7, 0.7, 0.7), Vector3.new(0, 1.8, -0.55), WHITE, Enum.PartType.Ball)
	part(m, "Beak", Vector3.new(0.25, 0.2, 0.35), Vector3.new(0, 1.75, -1), Color3.fromRGB(240, 170, 40))
	part(m, "Comb", Vector3.new(0.12, 0.3, 0.4), Vector3.new(0, 2.2, -0.55), Color3.fromRGB(220, 40, 40))
	part(m, "Tail", Vector3.new(0.6, 0.6, 0.3), Vector3.new(0, 1.5, 0.7), WHITE)
	eyes(m, 0.25, 1.9, -0.8, 0.12)
	for _, sx in { -0.25, 0.25 } do
		part(m, "Leg", Vector3.new(0.12, 0.6, 0.12), Vector3.new(sx, 0.3, 0), Color3.fromRGB(240, 170, 40))
	end
end

function builders.Sheep(m: Model)
	local wool = Color3.fromRGB(238, 236, 228)
	local face = Color3.fromRGB(60, 56, 52)
	part(m, "Body", Vector3.new(2.3, 2, 3.1), Vector3.new(0, 2.1, 0), wool, nil, Enum.Material.Fabric)
	part(
		m,
		"Fluff",
		Vector3.new(1.8, 1.8, 1.8),
		Vector3.new(0, 2.6, -0.6),
		wool,
		Enum.PartType.Ball,
		Enum.Material.Fabric
	)
	part(
		m,
		"Fluff",
		Vector3.new(1.8, 1.8, 1.8),
		Vector3.new(0, 2.6, 0.7),
		wool,
		Enum.PartType.Ball,
		Enum.Material.Fabric
	)
	part(m, "Head", Vector3.new(0.9, 1.1, 1.2), Vector3.new(0, 2.5, -2), face)
	for _, sx in { -1, 1 } do
		part(m, "Ear", Vector3.new(0.5, 0.15, 0.25), Vector3.new(sx * 0.65, 2.8, -1.9), face)
	end
	eyes(m, 0.3, 2.75, -2.6, 0.14)
	legs(m, 0.7, 1, 1.1, 0.35, face)
end

function builders.Cow(m: Model)
	part(m, "Body", Vector3.new(2.6, 2.4, 5), Vector3.new(0, 2.9, 0), WHITE)
	part(m, "Patch", Vector3.new(2.65, 1.2, 1.4), Vector3.new(0, 3.3, -0.8), BLACK)
	part(m, "Patch", Vector3.new(2.65, 1, 1.1), Vector3.new(0, 2.6, 1.4), BLACK)
	part(m, "Head", Vector3.new(1.5, 1.6, 1.6), Vector3.new(0, 3.5, -3.1), WHITE)
	part(m, "Snout", Vector3.new(1.3, 0.8, 0.5), Vector3.new(0, 3.0, -4.05), PINK)
	for _, sx in { -1, 1 } do
		part(m, "Horn", Vector3.new(0.5, 0.2, 0.2), Vector3.new(sx * 0.95, 4.4, -3), Color3.fromRGB(230, 220, 190))
		part(m, "Ear", Vector3.new(0.5, 0.2, 0.35), Vector3.new(sx * 1, 3.9, -2.7), BLACK)
	end
	eyes(m, 0.45, 3.8, -3.9, 0.2)
	part(m, "Udder", Vector3.new(1, 0.5, 1), Vector3.new(0, 1.55, 1), PINK)
	part(m, "Tail", Vector3.new(0.15, 1.5, 0.15), Vector3.new(0, 3, 2.55), BLACK)
	legs(m, 0.9, 1.8, 1.7, 0.55, WHITE)
end

function builders.Rabbit(m: Model)
	local fur = Color3.fromRGB(150, 140, 130)
	part(m, "Body", Vector3.new(1, 1, 1.5), Vector3.new(0, 0.6, 0), fur, Enum.PartType.Ball)
	part(m, "Head", Vector3.new(0.8, 0.8, 0.8), Vector3.new(0, 1.1, -0.75), fur, Enum.PartType.Ball)
	for _, sx in { -1, 1 } do
		part(m, "Ear", Vector3.new(0.2, 0.9, 0.3), Vector3.new(sx * 0.18, 1.85, -0.7), fur)
	end
	part(m, "Tail", Vector3.new(0.4, 0.4, 0.4), Vector3.new(0, 0.8, 0.8), WHITE, Enum.PartType.Ball)
	eyes(m, 0.25, 1.2, -1.08, 0.12)
end

function builders.Deer(m: Model)
	local fur = Color3.fromRGB(160, 105, 60)
	local antler = Color3.fromRGB(225, 205, 165)
	part(m, "Body", Vector3.new(1.6, 1.6, 3.6), Vector3.new(0, 3.1, 0), fur)
	part(m, "Neck", Vector3.new(0.7, 1.6, 0.7), Vector3.new(0, 4.2, -1.6), fur)
	part(m, "Head", Vector3.new(0.9, 0.9, 1.4), Vector3.new(0, 4.9, -2.1), fur)
	part(m, "Nose", Vector3.new(0.5, 0.4, 0.2), Vector3.new(0, 4.8, -2.85), BLACK)
	for _, sx in { -1, 1 } do
		part(m, "Antler", Vector3.new(0.15, 1.2, 0.15), Vector3.new(sx * 0.35, 5.8, -1.9), antler)
		part(m, "Antler", Vector3.new(0.7, 0.15, 0.15), Vector3.new(sx * 0.65, 6.2, -1.9), antler)
		part(m, "Ear", Vector3.new(0.5, 0.2, 0.25), Vector3.new(sx * 0.6, 5.2, -1.8), fur)
	end
	eyes(m, 0.35, 5.05, -2.6, 0.15)
	part(m, "Tail", Vector3.new(0.4, 0.5, 0.3), Vector3.new(0, 3.5, 1.85), WHITE)
	legs(m, 0.55, 1.4, 2.4, 0.35, fur)
end

function builders.Boar(m: Model)
	local fur = Color3.fromRGB(90, 65, 50)
	part(m, "Body", Vector3.new(2, 1.8, 3.4), Vector3.new(0, 1.9, 0), fur)
	part(m, "Mane", Vector3.new(0.5, 0.4, 2.6), Vector3.new(0, 2.95, -0.2), Color3.fromRGB(60, 45, 35))
	part(m, "Head", Vector3.new(1.4, 1.3, 1.3), Vector3.new(0, 1.9, -2.2), fur)
	part(m, "Snout", Vector3.new(0.8, 0.6, 0.4), Vector3.new(0, 1.6, -3), Color3.fromRGB(150, 110, 100))
	for _, sx in { -1, 1 } do
		part(m, "Tusk", Vector3.new(0.15, 0.5, 0.15), Vector3.new(sx * 0.45, 1.75, -3), WHITE)
		part(m, "Ear", Vector3.new(0.3, 0.4, 0.2), Vector3.new(sx * 0.55, 2.7, -1.8), fur)
	end
	eyes(m, 0.4, 2.2, -2.85, 0.15)
	legs(m, 0.7, 1.1, 1.1, 0.45, fur)
end

-- A new animal model of this kind (not yet in the world), or nil for an unknown kind.
function AnimalModels.build(kind: string): Model?
	local builder = builders[kind]
	if not builder then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = kind
	builder(model)
	-- An invisible root on the ground between the feet: the only anchored part, and the pivot.
	-- Everything else (the body too) is welded to it, so moving the animal moves one part.
	local root = part(model, "Root", Vector3.new(0.2, 0.2, 0.2), Vector3.zero, WHITE)
	root.Transparency = 1
	model.PrimaryPart = root
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") and child ~= root then
			child.Anchored = false
			child.Massless = true
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = child
			weld.Parent = child
		end
	end
	return model
end

-- A puff of sparkles where an animal was (shown when it's caught or collected from).
function AnimalModels.puff(position: Vector3)
	local p = Instance.new("Part")
	p.Name = "Puff"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(1, 1, 1)
	p.Position = position
	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkles.Color = ColorSequence.new(Color3.fromRGB(255, 240, 160))
	sparkles.Size = NumberSequence.new(0.8, 0)
	sparkles.Lifetime = NumberRange.new(0.5, 0.9)
	sparkles.Speed = NumberRange.new(6, 10)
	sparkles.SpreadAngle = Vector2.new(180, 180)
	sparkles.Rate = 0
	sparkles.Parent = p
	p.Parent = workspace
	sparkles:Emit(25)
	task.delay(1.5, function()
		p:Destroy()
	end)
end

return AnimalModels
