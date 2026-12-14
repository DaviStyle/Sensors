--[[
	Graphics
	The look of the world: haze in the distance, clouds, a soft glow, sun rays and gentle colour.
	Lives in ServerScriptService.Server.City.Graphics. The lighting style (Future lighting, shadows)
	and the swaying grass (Terrain.Decoration) are set in default.project.json instead, because
	scripts aren't allowed to change them.

	Kept moderate on purpose: Roblox lowers these effects by itself on slower phones.

	Grass: the land is covered with real Roblox terrain grass, whose blades sway in the wind (only
	drawn near each player, so it stays light). The terrain sits just under the land's flat green
	ground parts, and the blades poke up through them: from far away or from a plane the land
	stays a clean green, and walking, driving and building work just the same.
]]

local Lighting = game:GetService("Lighting")

local CityLayout = require(game:GetService("ReplicatedStorage").Shared.CityLayout)

local Graphics = {}

local GRASS_DEPTH = 8 -- how deep the terrain goes under the land
local PIECE = 500 -- fill the terrain in pieces this size

-- Lay terrain grass under every piece of land, just under the land's top; the grass blades poke
-- up through the land. Terrain is smoothed over 4-stud blocks, so its surface does not land where
-- the fill stops: filling to 2 studs below zero gives a surface at 0.5, half a stud under the land.
local function grassLand()
	local terrain = workspace.Terrain
	terrain:SetMaterialColor(Enum.Material.Grass, Color3.fromRGB(96, 150, 70))
	local city = workspace:FindFirstChild("City")
	local land = city and city:FindFirstChild("Land")
	local grounds = land and land:FindFirstChild("Ground")
	if not grounds then
		return
	end
	local top = CityLayout.LAND_TOP - 3
	for _, ground in grounds:GetChildren() do
		if ground:IsA("BasePart") then
			local size = ground.Size
			local corner = ground.Position - Vector3.new(size.X / 2, 0, size.Z / 2)
			for x = 0, size.X - 1, PIECE do
				for z = 0, size.Z - 1, PIECE do
					local w = math.min(PIECE, size.X - x)
					local d = math.min(PIECE, size.Z - z)
					local center = Vector3.new(corner.X + x + w / 2, top - GRASS_DEPTH / 2, corner.Z + z + d / 2)
					terrain:FillBlock(CFrame.new(center), Vector3.new(w, GRASS_DEPTH, d), Enum.Material.Grass)
				end
				task.wait()
			end
		end
	end
end

local function ensure(className: string, parent: Instance, props: { [string]: any })
	local existing = parent:FindFirstChildOfClass(className)
	local object = existing or Instance.new(className)
	for key, value in props do
		(object :: any)[key] = value
	end
	object.Parent = parent
	return object
end

function Graphics.start()
	ensure("Atmosphere", Lighting, {
		Density = 0.3,
		Offset = 0.15,
		Color = Color3.fromRGB(199, 214, 230),
		Decay = Color3.fromRGB(106, 120, 140),
		Glare = 0.2,
		Haze = 1.4,
	})
	ensure("Clouds", workspace.Terrain, {
		Cover = 0.55,
		Density = 0.6,
		Color = Color3.fromRGB(245, 247, 250),
	})
	ensure("BloomEffect", Lighting, { Intensity = 0.35, Size = 28, Threshold = 1.6 })
	ensure("SunRaysEffect", Lighting, { Intensity = 0.06, Spread = 0.8 })
	ensure("ColorCorrectionEffect", Lighting, {
		Brightness = 0.02,
		Contrast = 0.08,
		Saturation = 0.12,
		TintColor = Color3.fromRGB(255, 252, 245),
	})
	-- Shiny, life-like surfaces reflect the sky
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 1
	task.spawn(grassLand)
end

return Graphics
