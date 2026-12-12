--[[
	AvatarItems
	Builds the hats sold in the avatar store, out of plain parts, fitted to a character's head.
	Lives in ReplicatedStorage.Shared.AvatarItems. Names and prices are in Config.Avatar.HATS.

	AvatarItems.build(id, head) returns a Model welded to `head` (or nil for an unknown id).
]]

local AvatarItems = {}

local GOLD = Color3.fromRGB(240, 190, 60)
local DARK = Color3.fromRGB(35, 37, 42)

type Builder = (
	add: (
		name: string,
		size: Vector3,
		offset: CFrame,
		color: Color3,
		shape: Enum.PartType?,
		material: Enum.Material?
	) -> BasePart,
	head: Vector3,
	color: Color3
) -> ()

local builders: { [string]: Builder } = {
	Cap = function(add, head, color)
		local top = head.Y / 2
		add(
			"Crown",
			Vector3.new(head.X * 1.05, head.Y * 0.55, head.Z * 1.05),
			CFrame.new(0, top - head.Y * 0.08, 0),
			color,
			Enum.PartType.Ball
		)
		add(
			"Brim",
			Vector3.new(head.X * 0.9, 0.08, head.Z * 0.6),
			CFrame.new(0, top - head.Y * 0.12, -head.Z * 0.62),
			color
		)
		add(
			"Button",
			Vector3.new(0.18, 0.12, 0.18),
			CFrame.new(0, top + head.Y * 0.2, 0),
			Color3.new(1, 1, 1),
			Enum.PartType.Ball
		)
	end,
	Shades = function(add, head)
		local y = head.Y * 0.08
		local front = -head.Z / 2 - 0.04
		for _, x in { -head.X * 0.22, head.X * 0.22 } do
			add(
				"Lens",
				Vector3.new(head.X * 0.34, head.Y * 0.2, 0.06),
				CFrame.new(x, y, front),
				DARK,
				nil,
				Enum.Material.Glass
			)
		end
		add("Bridge", Vector3.new(head.X * 0.12, 0.05, 0.05), CFrame.new(0, y + 0.03, front), DARK)
		for _, x in { -head.X / 2 - 0.03, head.X / 2 + 0.03 } do
			add("Arm", Vector3.new(0.05, 0.05, head.Z * 0.9), CFrame.new(x, y + 0.03, -0.05), DARK)
		end
	end,
	Headphones = function(add, head, color)
		local top = head.Y / 2
		add("Band", Vector3.new(head.X * 1.15, 0.14, 0.22), CFrame.new(0, top + 0.06, 0), DARK)
		for _, side in { -1, 1 } do
			add(
				"Side",
				Vector3.new(0.14, head.Y * 0.45, 0.22),
				CFrame.new(side * head.X * 0.57, top - head.Y * 0.18, 0),
				DARK
			)
			add(
				"Cup",
				Vector3.new(0.3, head.Y * 0.5, head.Y * 0.5),
				CFrame.new(side * head.X * 0.58, 0, 0),
				color,
				Enum.PartType.Cylinder
			)
		end
	end,
	TopHat = function(add, head, color)
		local top = head.Y / 2
		add(
			"Brim",
			Vector3.new(0.08, head.X * 1.5, head.X * 1.5),
			CFrame.new(0, top - 0.02, 0) * CFrame.Angles(0, 0, math.rad(90)),
			DARK,
			Enum.PartType.Cylinder
		)
		add(
			"Tube",
			Vector3.new(head.Y * 0.9, head.X * 0.95, head.X * 0.95),
			CFrame.new(0, top + head.Y * 0.45, 0) * CFrame.Angles(0, 0, math.rad(90)),
			DARK,
			Enum.PartType.Cylinder
		)
		add(
			"Ribbon",
			Vector3.new(head.Y * 0.16, head.X * 0.97, head.X * 0.97),
			CFrame.new(0, top + head.Y * 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)),
			color,
			Enum.PartType.Cylinder
		)
	end,
	Crown = function(add, head)
		local top = head.Y / 2
		add(
			"Band",
			Vector3.new(head.Y * 0.25, head.X * 0.95, head.X * 0.95),
			CFrame.new(0, top + head.Y * 0.05, 0) * CFrame.Angles(0, 0, math.rad(90)),
			GOLD,
			Enum.PartType.Cylinder,
			Enum.Material.Metal
		)
		for i = 1, 6 do
			local angle = i * math.pi / 3
			local spot =
				Vector3.new(math.cos(angle) * head.X * 0.42, top + head.Y * 0.28, math.sin(angle) * head.X * 0.42)
			add("Point", Vector3.new(0.16, head.Y * 0.3, 0.16), CFrame.new(spot), GOLD, nil, Enum.Material.Metal)
			add(
				"Jewel",
				Vector3.new(0.16, 0.16, 0.16),
				CFrame.new(spot + Vector3.new(0, head.Y * 0.17, 0)),
				Color3.fromRGB(220, 40, 70),
				Enum.PartType.Ball,
				Enum.Material.Neon
			)
		end
	end,
}

function AvatarItems.has(id: string): boolean
	return builders[id] ~= nil
end

-- Build hat `id` on `head`, in `color` where the hat has a coloured part.
function AvatarItems.build(id: string, head: BasePart, color: Color3?): Model?
	local builder = builders[id]
	if not builder then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "GenesisHat"
	model:SetAttribute("HatId", id)
	local function add(
		name: string,
		size: Vector3,
		offset: CFrame,
		partColor: Color3,
		shape: Enum.PartType?,
		material: Enum.Material?
	): BasePart
		local p = Instance.new("Part")
		p.Name = name
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.CFrame = head.CFrame * offset
		p.Color = partColor
		p.Material = material or Enum.Material.SmoothPlastic
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = p
		weld.Parent = p
		p.Parent = model
		return p
	end
	builder(add, head.Size, color or Color3.fromRGB(70, 110, 190))
	return model
end

return AvatarItems
