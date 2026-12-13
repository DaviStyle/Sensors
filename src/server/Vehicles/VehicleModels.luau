--[[
	VehicleModels
	Builds what the car, the bike and the plane look like, out of plain parts.
	Lives in ServerScriptService.Server.Vehicles.VehicleModels.

	Every vehicle is a Model facing north (-Z). Its "Base" part is the only part that touches
	things: an invisible, slippery slab that the driver's device moves (see the client's
	VehicleDrive). Every other part is welded to it and weighs nothing, so they're only for looks.
]]

local VehicleModels = {}

local GLASS = Color3.fromRGB(120, 170, 210)
local TYRE = Color3.fromRGB(30, 30, 34)
local RIM = Color3.fromRGB(200, 200, 205)
local DARK = Color3.fromRGB(45, 48, 56)

local function part(
	model: Model,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.Massless = true
	p.Parent = model
	return p
end

local function wheel(model: Model, x: number, y: number, z: number, radius: number, width: number)
	local spin = CFrame.Angles(0, 0, math.pi / 2) -- cylinders lie along X
	local tyre = part(model, "Wheel", Vector3.new(width, radius * 2, radius * 2), CFrame.new(x, y, z) * spin, TYRE)
	tyre.Shape = Enum.PartType.Cylinder
	local rim = part(
		model,
		"Rim",
		Vector3.new(width + 0.1, radius * 1.1, radius * 1.1),
		CFrame.new(x, y, z) * spin,
		RIM,
		Enum.Material.Metal
	)
	rim.Shape = Enum.PartType.Cylinder
end

local function light(model: Model, name: string, size: Vector3, cframe: CFrame, color: Color3, glow: boolean)
	local p = part(model, name, size, cframe, color, Enum.Material.Neon)
	if glow then
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Front
		spot.Range = 40
		spot.Angle = 50
		spot.Brightness = 2
		spot.Color = Color3.fromRGB(255, 245, 220)
		spot.Parent = p
	end
end

local function base(model: Model, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = "Base"
	p.Size = size
	p.CFrame = CFrame.new(0, size.Y / 2, 0)
	p.Transparency = 1
	p.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0, 0, 100, 1)
	p.Parent = model
	model.PrimaryPart = p
	return p
end

local builders: { [string]: (Model, Color3) -> () } = {
	Car = function(model, color)
		local h = 0 -- the Base's bottom; the body sits a little higher
		base(model, Vector3.new(6.4, 1.2, 12))
		local wheelY = h + 1.3
		for _, x in { -3.1, 3.1 } do
			for _, z in { -3.8, 3.8 } do
				wheel(model, x, wheelY, z, 1.3, 1.1)
			end
		end
		part(model, "Body", Vector3.new(6.2, 1.8, 12), CFrame.new(0, h + 2.2, 0), color, Enum.Material.SmoothPlastic).Reflectance =
			0.1
		part(model, "Hood", Vector3.new(6, 0.4, 3.6), CFrame.new(0, h + 3.25, -4), color)
		part(model, "Cabin", Vector3.new(5.6, 3.4, 5.6), CFrame.new(0, h + 4.6, 0.8), color)
		part(model, "Roof", Vector3.new(5.8, 0.3, 5.2), CFrame.new(0, h + 6.45, 0.9), DARK)
		local front = part(
			model,
			"Windscreen",
			Vector3.new(5.2, 2.8, 0.2),
			CFrame.new(0, h + 4.8, -2.05),
			GLASS,
			Enum.Material.Glass
		)
		front.Transparency = 0.3
		local back = part(
			model,
			"RearWindow",
			Vector3.new(5.2, 2.6, 0.2),
			CFrame.new(0, h + 4.8, 3.65),
			GLASS,
			Enum.Material.Glass
		)
		back.Transparency = 0.3
		for _, x in { -2.85, 2.85 } do
			local side = part(
				model,
				"SideWindow",
				Vector3.new(0.2, 2.6, 4.6),
				CFrame.new(x, h + 4.8, 0.8),
				GLASS,
				Enum.Material.Glass
			)
			side.Transparency = 0.3
		end
		part(model, "FrontBumper", Vector3.new(6.4, 0.7, 0.5), CFrame.new(0, h + 1.6, -6.1), DARK)
		part(model, "RearBumper", Vector3.new(6.4, 0.7, 0.5), CFrame.new(0, h + 1.6, 6.1), DARK)
		for _, x in { -2.2, 2.2 } do
			light(
				model,
				"Headlight",
				Vector3.new(1.2, 0.5, 0.2),
				CFrame.new(x, h + 2.5, -6.05),
				Color3.fromRGB(255, 250, 225),
				true
			)
			light(
				model,
				"TailLight",
				Vector3.new(1.2, 0.5, 0.2),
				CFrame.new(x, h + 2.5, 6.05) * CFrame.Angles(0, math.pi, 0),
				Color3.fromRGB(230, 40, 40),
				false
			)
		end
		local seat = Instance.new("VehicleSeat")
		seat.Name = "DriverSeat"
		seat.Size = Vector3.new(2, 0.6, 2)
		seat.CFrame = CFrame.new(-1.3, h + 2.4, 0.6)
		seat.Transparency = 1
		seat.CanCollide = false
		seat.Massless = true
		seat.MaxSpeed = 0
		seat.Torque = 0
		seat.HeadsUpDisplay = false
		seat.Parent = model
		local passenger = Instance.new("Seat")
		passenger.Name = "PassengerSeat"
		passenger.Size = Vector3.new(2, 0.6, 2)
		passenger.CFrame = CFrame.new(1.3, h + 2.4, 0.6)
		passenger.Transparency = 1
		passenger.CanCollide = false
		passenger.Massless = true
		passenger.Parent = model
	end,

	Bike = function(model, color)
		local h = 0
		base(model, Vector3.new(2, 1.2, 6.5))
		for _, z in { -2.4, 2.4 } do
			wheel(model, 0, h + 1.4, z, 1.4, 0.5)
		end
		part(model, "Frame", Vector3.new(0.7, 0.9, 4.2), CFrame.new(0, h + 2.4, 0), color, Enum.Material.Metal)
		part(model, "Tank", Vector3.new(1.4, 1, 1.8), CFrame.new(0, h + 3, -0.9), color).Reflectance = 0.1
		part(model, "SeatPad", Vector3.new(1.3, 0.4, 2), CFrame.new(0, h + 3.1, 0.9), DARK, Enum.Material.Fabric)
		part(
			model,
			"Fork",
			Vector3.new(0.3, 2.6, 0.3),
			CFrame.new(0, h + 2.8, -2.2) * CFrame.Angles(math.rad(-20), 0, 0),
			RIM,
			Enum.Material.Metal
		)
		part(model, "Handlebar", Vector3.new(2.6, 0.25, 0.25), CFrame.new(0, h + 4, -1.8), DARK, Enum.Material.Metal)
		part(model, "Mudguard", Vector3.new(0.8, 0.2, 1.6), CFrame.new(0, h + 3, 2.4), color)
		light(
			model,
			"Headlight",
			Vector3.new(0.7, 0.7, 0.2),
			CFrame.new(0, h + 3.4, -2.6),
			Color3.fromRGB(255, 250, 225),
			true
		)
		light(
			model,
			"TailLight",
			Vector3.new(0.6, 0.3, 0.2),
			CFrame.new(0, h + 3.2, 3.25) * CFrame.Angles(0, math.pi, 0),
			Color3.fromRGB(230, 40, 40),
			false
		)
		local seat = Instance.new("VehicleSeat")
		seat.Name = "DriverSeat"
		seat.Size = Vector3.new(1.4, 0.4, 1.6)
		seat.CFrame = CFrame.new(0, h + 3.1, 0.8)
		seat.Transparency = 1
		seat.CanCollide = false
		seat.Massless = true
		seat.MaxSpeed = 0
		seat.Torque = 0
		seat.HeadsUpDisplay = false
		seat.Parent = model
	end,
}

local function seatAt(model: Model, name: string, className: string, cframe: CFrame): Seat | VehicleSeat
	local seat = Instance.new(className) :: any
	seat.Name = name
	seat.Size = Vector3.new(2, 0.4, 2)
	seat.CFrame = cframe
	seat.Transparency = 1
	seat.CanCollide = false
	seat.Massless = true
	if className == "VehicleSeat" then
		seat.MaxSpeed = 0
		seat.Torque = 0
		seat.HeadsUpDisplay = false
	end
	seat.Parent = model
	return seat
end

builders.Plane = function(model, color)
	local h = 0
	base(model, Vector3.new(4.4, 1.2, 18))
	-- Wheels: one at the nose, two under the wings
	wheel(model, 0, h + 0.9, -6.5, 0.9, 0.6)
	for _, x in { -2.8, 2.8 } do
		wheel(model, x, h + 0.9, 1.5, 0.9, 0.7)
		part(model, "Strut", Vector3.new(0.3, 1.6, 0.3), CFrame.new(x * 0.8, h + 1.8, 1.5), DARK, Enum.Material.Metal)
	end
	part(model, "Strut", Vector3.new(0.3, 1.6, 0.3), CFrame.new(0, h + 1.8, -6.5), DARK, Enum.Material.Metal)

	-- Body
	part(model, "Fuselage", Vector3.new(4.2, 3.6, 16), CFrame.new(0, h + 3.8, 0), color).Reflectance = 0.1
	part(model, "Belly", Vector3.new(3.6, 0.6, 15), CFrame.new(0, h + 1.9, 0), Color3.fromRGB(235, 235, 240))
	local nose = part(model, "Nose", Vector3.new(3.4, 3, 2.4), CFrame.new(0, h + 3.7, -9.2), color)
	nose.Reflectance = 0.1
	local hub = part(
		model,
		"Spinner",
		Vector3.new(1.2, 1.4, 1.4),
		CFrame.new(0, h + 3.7, -10.8) * CFrame.Angles(0, math.pi / 2, 0),
		DARK,
		Enum.Material.Metal
	)
	hub.Shape = Enum.PartType.Cylinder
	part(model, "Propeller", Vector3.new(0.4, 7.5, 0.25), CFrame.new(0, h + 3.7, -11.3), DARK, Enum.Material.Metal)
	part(model, "Cockpit", Vector3.new(3.4, 1.8, 4.6), CFrame.new(0, h + 6.4, -3), GLASS, Enum.Material.Glass).Transparency =
		0.45
	part(model, "TailCone", Vector3.new(2.6, 2.4, 4), CFrame.new(0, h + 4.2, 9.5), color)

	-- Wings, tail and lights
	part(model, "Wing", Vector3.new(28, 0.5, 5), CFrame.new(0, h + 3.4, -1), color)
	part(model, "WingStripe", Vector3.new(28.1, 0.52, 1), CFrame.new(0, h + 3.4, 0.6), Color3.new(1, 1, 1))
	part(model, "Tailplane", Vector3.new(10, 0.4, 3), CFrame.new(0, h + 4.8, 10), color)
	part(model, "Fin", Vector3.new(0.4, 4.4, 3.4), CFrame.new(0, h + 7.4, 10.2), color)
	light(
		model,
		"LeftLight",
		Vector3.new(0.6, 0.6, 0.6),
		CFrame.new(-14, h + 3.4, -1),
		Color3.fromRGB(230, 40, 40),
		false
	)
	light(
		model,
		"RightLight",
		Vector3.new(0.6, 0.6, 0.6),
		CFrame.new(14, h + 3.4, -1),
		Color3.fromRGB(40, 220, 80),
		false
	)
	light(
		model,
		"Headlight",
		Vector3.new(1, 0.5, 0.2),
		CFrame.new(0, h + 2.6, -10.3),
		Color3.fromRGB(255, 250, 225),
		true
	)

	seatAt(model, "DriverSeat", "VehicleSeat", CFrame.new(0, h + 4.4, -3))
	seatAt(model, "PassengerSeat", "Seat", CFrame.new(0, h + 4.4, 1))
end

-- A new vehicle Model at the origin, facing north, all parts welded to its Base. Not parented yet.
function VehicleModels.build(kind: string, color: Color3): Model
	local model = Instance.new("Model")
	model.Name = kind
	builders[kind](model, color)
	local root = model.PrimaryPart :: BasePart
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p ~= root then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = p
			weld.Parent = p
		end
	end
	return model
end

function VehicleModels.has(kind: string): boolean
	return builders[kind] ~= nil
end

return VehicleModels
