--[[
	VehicleDrive
	Drives the car or bike you're sitting in. Lives in StarterPlayer.StarterPlayerScripts.Client.VehicleDrive.

	While you're in the driver's seat, the server hands the vehicle's physics to your device, so
	this script moves it every frame: it speeds up and slows down smoothly, turns with the steering,
	and floats a little above the ground so it rolls over kerbs and land edges. The numbers are in
	Config.Vehicles.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local Hud = require(script.Parent.Hud)

local VehicleDrive = {}

local player = Players.LocalPlayer

function VehicleDrive.start()
	local speed = 0
	local current: Model? = nil

	-- A "Get out" button while you're in any vehicle seat (Space works too)
	local gui = Instance.new("ScreenGui")
	gui.Name = "VehicleControls"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)
	local exit = Instance.new("TextButton")
	exit.Name = "GetOut"
	exit.AnchorPoint = Vector2.new(0.5, 1)
	exit.Position = UDim2.new(0.5, 0, 1, -Hud.PROMPT_BOTTOM)
	exit.Size = UDim2.fromOffset(170, 38)
	exit.BackgroundColor3 = Color3.fromRGB(200, 70, 70)
	exit.Font = Enum.Font.GothamBold
	exit.TextSize = 16
	exit.TextColor3 = Color3.new(1, 1, 1)
	exit.Text = "Get out  (Space)"
	exit.Visible = false
	exit.Parent = gui
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0, 19)
	round.Parent = exit
	exit.Activated:Connect(function()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.SeatPart then
			humanoid.Sit = false
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(0.25)
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local seat = humanoid and humanoid.SeatPart
			local inVehicle = seat ~= nil and seat.Parent ~= nil and seat.Parent:GetAttribute("Kind") ~= nil
			exit.Visible = inVehicle
		end
	end)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	RunService.Heartbeat:Connect(function(dt)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local seat = humanoid and humanoid.SeatPart
		local model = seat and seat:IsA("VehicleSeat") and seat.Parent
		if not (model and model:IsA("Model") and model:GetAttribute("Kind")) then
			current = nil
			speed = 0
			return
		end
		local info = Config.Vehicles[model:GetAttribute("Kind")]
		local root = model.PrimaryPart
		local move = root and root:FindFirstChild("Move") :: LinearVelocity?
		local turn = root and root:FindFirstChild("Turn") :: AngularVelocity?
		if not (info and root and move and turn) or root.Anchored then
			return
		end
		if current ~= model then
			current = model
			speed = 0
			rayParams.FilterDescendantsInstances = { model, character }
		end

		local vehicleSeat = seat :: VehicleSeat
		local throttle = vehicleSeat.ThrottleFloat
		local steer = vehicleSeat.SteerFloat

		-- Speed up, brake, or roll to a stop
		local target = if throttle > 0
			then info.maxSpeed * throttle
			elseif throttle < 0 then info.reverseSpeed * throttle
			else 0
		local rate = if (target > speed and speed >= 0) or (target < speed and speed <= 0)
			then info.accel
			else info.brake
		if throttle == 0 then
			rate = info.accel * 0.6
		end
		if speed < target then
			speed = math.min(target, speed + rate * dt)
		else
			speed = math.max(target, speed - rate * dt)
		end

		-- Turning works better the faster you go, and flips when reversing
		local grip = math.clamp(math.abs(speed) / 12, 0, 1)
		local yaw = -steer * info.turn * grip * (if speed < 0 then -1 else 1)

		-- Float just above the ground
		local look = root.CFrame.LookVector
		local forward = Vector3.new(look.X, 0, look.Z)
		forward = if forward.Magnitude > 0.01 then forward.Unit else Vector3.new(0, 0, -1)
		local hit = workspace:Raycast(root.Position + Vector3.new(0, 4, 0), Vector3.new(0, -30, 0), rayParams)
		local climb = -30
		if hit then
			local wanted = hit.Position.Y + Config.Vehicles.HOVER + root.Size.Y / 2
			climb = math.clamp((wanted - root.Position.Y) * 10, -40, 30)
		end

		move.VectorVelocity = forward * speed + Vector3.new(0, climb, 0)
		turn.AngularVelocity = Vector3.new(0, yaw, 0)
	end)
end

return VehicleDrive
