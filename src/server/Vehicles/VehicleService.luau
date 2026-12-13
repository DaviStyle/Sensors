--[[
	VehicleService
	Lets players take out a car, a bike or a plane from the menu and drive (or fly) it anywhere.
	Lives in ServerScriptService.Server.Vehicles.VehicleService.

	- Each player has at most one vehicle out. Taking out another one puts the old one away.
	- Only its owner can drive it. In a car, one friend can sit in the passenger seat.
	- While nobody drives it, a vehicle is parked (anchored). When its owner sits in, the server
	  hands its physics to the owner's device, which drives it smoothly (see the client's
	  VehicleDrive).
	- Vehicles are free for now and go away when their owner leaves.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local Config = require(ReplicatedStorage.Shared.Config)
local VehicleModels = require(script.Parent.VehicleModels)

local VehicleService = {}

local folder: Folder
local vehicles: { [Player]: Model } = {}
local lastRequest: { [Player]: number } = {}

local function park(model: Model)
	local root = model.PrimaryPart
	if not root then
		return
	end
	-- Settle it flat on whatever is under it, then hold it there.
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		flat = Vector3.new(0, 0, -1)
	end
	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
end

-- Put someone who just got out next to the vehicle, and stop the seat grabbing them straight back.
local function stepOut(model: Model, seat: Seat | VehicleSeat, humanoid: Humanoid)
	seat.Disabled = true
	task.delay(1.5, function()
		if seat.Parent then
			seat.Disabled = false
		end
	end)
	local root = model.PrimaryPart
	local character = humanoid.Parent
	if not (root and character and character:IsA("Model")) then
		return
	end
	local _, size = model:GetBoundingBox()
	-- Out on the seat's side of the vehicle, standing up, facing the same way
	local side = if seat.CFrame:PointToObjectSpace(root.Position).X >= 0 then -1 else 1
	local offset = root.CFrame:VectorToWorldSpace(Vector3.new(side * (size.X / 2 + 2.5), 0, 0))
	local spot = root.Position + offset + Vector3.new(0, 3, 0)
	local look = root.CFrame.LookVector
	character:PivotTo(CFrame.lookAt(spot, spot + Vector3.new(look.X, 0, look.Z)))
end

local function watchSeat(model: Model, owner: Player)
	local seat = model:FindFirstChild("DriverSeat") :: VehicleSeat
	local root = model.PrimaryPart :: BasePart
	local lastDriver: Humanoid? = nil
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		local humanoid = seat.Occupant
		if not humanoid then
			local leaving = lastDriver
			lastDriver = nil
			-- A plane left up in the air is put away (nobody can reach it there).
			if model:GetAttribute("Kind") == "Plane" then
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = { model, folder }
				local below = workspace:Raycast(root.Position, Vector3.new(0, -20, 0), params)
				if not below then
					if leaving then
						leaving.Sit = false
					end
					if vehicles[owner] == model then
						vehicles[owner] = nil
					end
					model:Destroy()
					return
				end
			end
			park(model)
			if leaving then
				stepOut(model, seat, leaving)
			end
			return
		end
		local driver = Players:GetPlayerFromCharacter(humanoid.Parent)
		if driver ~= owner then
			-- Not your vehicle: hop back off.
			local weld = seat:FindFirstChild("SeatWeld")
			if weld then
				weld:Destroy()
			end
			humanoid.Sit = false
			return
		end
		lastDriver = humanoid
		root.Anchored = false
		root:SetNetworkOwner(owner)
	end)

	local passenger = model:FindFirstChild("PassengerSeat") :: Seat?
	if passenger then
		local lastRider: Humanoid? = nil
		passenger:GetPropertyChangedSignal("Occupant"):Connect(function()
			if passenger.Occupant then
				lastRider = passenger.Occupant
			elseif lastRider then
				local leaving = lastRider
				lastRider = nil
				stepOut(model, passenger, leaving)
			end
		end)
	end
end

-- A clear spot on the ground a little in front of the player, or nil if there's no room.
local function findSpot(player: Player, size: Vector3): CFrame?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return nil
	end
	local look = root.CFrame.LookVector
	local forward = Vector3.new(look.X, 0, look.Z)
	forward = if forward.Magnitude > 0.01 then forward.Unit else Vector3.new(0, 0, -1)
	local right = forward:Cross(Vector3.yAxis)

	local ignore = RaycastParams.new()
	ignore.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = { folder }
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(skip, other.Character)
		end
	end
	ignore.FilterDescendantsInstances = skip

	local boxParams = OverlapParams.new()
	boxParams.FilterType = Enum.RaycastFilterType.Exclude
	boxParams.FilterDescendantsInstances = skip

	-- Bigger vehicles (the plane) need to stand further away
	local reach = math.max(10, size.Z / 2 + 4)
	local side = math.max(9, size.X / 2 + 3)
	for _, offset in { reach, -reach, 0 } do
		for _, sideways in { 0, side, -side } do
			local guess = root.Position + forward * (if offset == 0 then reach else offset) + right * sideways
			local hit = workspace:Raycast(guess + Vector3.new(0, 30, 0), Vector3.new(0, -80, 0), ignore)
			if hit then
				local ground = hit.Position.Y
				local cframe =
					CFrame.lookAt(Vector3.new(guess.X, ground, guess.Z), Vector3.new(guess.X, ground, guess.Z) - right)
				-- Room for the whole vehicle, from just above the ground up?
				local check = cframe * CFrame.new(0, 0.6 + 3, 0)
				local inTheWay = workspace:GetPartBoundsInBox(check, size + Vector3.new(1, 6 - size.Y, 1), boxParams)
				local blocked = false
				for _, p in inTheWay do
					if p.CanCollide and p.Transparency < 1 then
						blocked = true
						break
					end
				end
				if not blocked then
					return cframe
				end
			end
		end
	end
	return nil
end

local function putAway(player: Player)
	local old = vehicles[player]
	if old then
		local seat = old:FindFirstChild("DriverSeat") :: VehicleSeat?
		if seat and seat.Occupant then
			seat.Occupant.Sit = false
		end
		old:Destroy()
		vehicles[player] = nil
	end
end

local function spawnVehicle(player: Player, kind: any, colorIndex: any): (boolean, string)
	if type(kind) ~= "string" or not VehicleModels.has(kind) then
		return false, "Pick a car, a bike or a plane."
	end
	local colors = BuildCatalog.COLORS
	local index = if type(colorIndex) == "number" and colors[colorIndex] then colorIndex else 8
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false, "Wait until you've respawned."
	end
	if humanoid.SeatPart then
		return false, "Get out of your seat first (press Space)."
	end

	putAway(player)
	local model = VehicleModels.build(kind, colors[index].color)
	local _, size = model:GetBoundingBox()
	local spot = findSpot(player, size)
	if not spot then
		model:Destroy()
		return false, "There's no room here. Move to an open spot and try again."
	end
	model.Name = `{player.Name}'s {Config.Vehicles[kind].name}`
	model:SetAttribute("Kind", kind)
	model:SetAttribute("OwnerId", player.UserId)
	model:PivotTo(spot * CFrame.new(0, Config.Vehicles.HOVER, 0))
	model.PrimaryPart.Anchored = true

	-- What the driver's device uses to move it
	local root = model.PrimaryPart :: BasePart
	local attachment = Instance.new("Attachment")
	attachment.Name = "Drive"
	attachment.Parent = root
	local linear = Instance.new("LinearVelocity")
	linear.Name = "Move"
	linear.Attachment0 = attachment
	linear.RelativeTo = Enum.ActuatorRelativeTo.World
	linear.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	linear.MaxForce = 4e5
	linear.VectorVelocity = Vector3.zero
	linear.Parent = root
	local angular = Instance.new("AngularVelocity")
	angular.Name = "Turn"
	angular.Attachment0 = attachment
	angular.RelativeTo = Enum.ActuatorRelativeTo.World
	angular.MaxTorque = 4e6
	angular.AngularVelocity = Vector3.zero
	angular.Parent = root
	if kind == "Plane" then
		-- Planes lean into turns and tip up and down, so they're steered by a target angle instead
		angular.Enabled = false
		local align = Instance.new("AlignOrientation")
		align.Name = "Align"
		align.Mode = Enum.OrientationAlignmentMode.OneAttachment
		align.Attachment0 = attachment
		align.MaxTorque = 4e7
		align.Responsiveness = 18
		align.CFrame = root.CFrame.Rotation
		align.Parent = root
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DrivePrompt"
	prompt.ActionText = "Drive"
	prompt.ObjectText = `{player.DisplayName}'s {string.lower(Config.Vehicles[kind].name)}`
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = root
	prompt.Triggered:Connect(function(who)
		local seat = model:FindFirstChild("DriverSeat") :: VehicleSeat
		local h = who.Character and who.Character:FindFirstChildOfClass("Humanoid")
		if not h then
			return
		end
		if who == player then
			if not seat.Occupant then
				seat.Disabled = false
				seat:Sit(h)
			end
		else
			local passenger = model:FindFirstChild("PassengerSeat") :: Seat?
			if passenger and not passenger.Occupant then
				passenger.Disabled = false
				passenger:Sit(h)
			end
		end
	end)

	model.Parent = folder
	vehicles[player] = model
	watchSeat(model, player)
	if kind == "Plane" then
		return true,
			"Here's your plane! Press E to get in. Hold W to speed up, then R to take off. Space gets out (on the ground!)."
	end
	return true,
		`Here's your {string.lower(Config.Vehicles[kind].name)}! Walk up to it and press E to drive. Space gets out.`
end

local function makeRemote(name: string): RemoteFunction
	local remote = Instance.new("RemoteFunction")
	remote.Name = name
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
	return remote
end

local function tooSoon(player: Player): boolean
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < 1.5 then
		return true
	end
	lastRequest[player] = now
	return false
end

function VehicleService.start()
	folder = Instance.new("Folder")
	folder.Name = "Vehicles"
	folder.Parent = workspace

	makeRemote("SpawnVehicle").OnServerInvoke = function(player, kind, colorIndex)
		if tooSoon(player) then
			return false, "Slow down a little."
		end
		return spawnVehicle(player, kind, colorIndex)
	end
	makeRemote("PutAwayVehicle").OnServerInvoke = function(player)
		putAway(player)
		return true, "Put away."
	end

	Players.PlayerRemoving:Connect(function(player)
		putAway(player)
		lastRequest[player] = nil
	end)
end

return VehicleService
