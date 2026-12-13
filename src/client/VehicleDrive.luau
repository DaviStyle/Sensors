--[[
	VehicleDrive
	Drives the car, bike or plane you're sitting in. Lives in StarterPlayer.StarterPlayerScripts.Client.VehicleDrive.

	While you're in the driver's seat, the server hands the vehicle's physics to your device, so
	this script moves it every frame: it speeds up and slows down smoothly, turns with the steering,
	and floats a little above the ground so it rolls over kerbs and land edges. The numbers are in
	Config.Vehicles.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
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
	-- Up and Down buttons while flying (R and F do the same)
	local held = { up = false, down = false }
	local function flyButton(name: string, text: string, offsetX: number, key: string)
		local b = Instance.new("TextButton")
		b.Name = name
		b.AnchorPoint = Vector2.new(0.5, 1)
		b.Position = UDim2.new(0.5, offsetX, 1, -Hud.PROMPT_BOTTOM)
		b.Size = UDim2.fromOffset(64, 38)
		b.BackgroundColor3 = Color3.fromRGB(55, 60, 72)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 15
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Text = text
		b.Visible = false
		b.Parent = gui
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 12)
		c.Parent = b
		b.MouseButton1Down:Connect(function()
			held[key] = true
		end)
		b.MouseButton1Up:Connect(function()
			held[key] = false
		end)
		b.MouseLeave:Connect(function()
			held[key] = false
		end)
		return b
	end
	local upButton = flyButton("Up", "▲ Up", -125, "up")
	local downButton = flyButton("Down", "▼ Down", 125, "down")
	local hint = Instance.new("TextLabel")
	hint.Name = "FlyHint"
	hint.AnchorPoint = Vector2.new(0.5, 1)
	hint.Position = UDim2.new(0.5, 0, 1, -Hud.PROMPT_BOTTOM - 44)
	hint.Size = UDim2.fromOffset(420, 24)
	hint.BackgroundTransparency = 0.3
	hint.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	hint.Font = Enum.Font.GothamMedium
	hint.TextSize = 13
	hint.TextColor3 = Color3.new(1, 1, 1)
	hint.Visible = false
	hint.Parent = gui
	local hintCorner = Instance.new("UICorner")
	hintCorner.CornerRadius = UDim.new(0, 8)
	hintCorner.Parent = hint
	local flightInfo = ""

	task.spawn(function()
		while true do
			task.wait(0.25)
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local seat = humanoid and humanoid.SeatPart
			local inVehicle = seat ~= nil and seat.Parent ~= nil and seat.Parent:GetAttribute("Kind") ~= nil
			exit.Visible = inVehicle
			local flying = inVehicle and seat:IsA("VehicleSeat") and seat.Parent:GetAttribute("Kind") == "Plane"
			upButton.Visible = flying
			downButton.Visible = flying
			hint.Visible = flying
			hint.Text = flightInfo
			if not flying then
				held.up = false
				held.down = false
			end
		end
	end)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local yaw, pitch, roll = 0, 0, 0
	-- Planes stay above the land or the highway (never over the edge wall)
	local edge = CityLayout.WORLD_SIZE / 2 + Vector2.new(CityLayout.HIGHWAY_WIDTH, CityLayout.HIGHWAY_WIDTH) / 2

	-- The plane: arcade flying. W/S speed, A/D turn (it leans into turns), R/F (or the buttons) up/down.
	local function fly(
		dt: number,
		info: any,
		root: BasePart,
		seat: VehicleSeat,
		move: LinearVelocity,
		align: AlignOrientation
	)
		local throttle = seat.ThrottleFloat
		local steer = seat.SteerFloat
		local climbInput = 0
		if held.up or UserInputService:IsKeyDown(Enum.KeyCode.R) then
			climbInput += 1
		end
		if held.down or UserInputService:IsKeyDown(Enum.KeyCode.F) then
			climbInput -= 1
		end

		local ground = workspace:Raycast(root.Position + Vector3.new(0, 2, 0), Vector3.new(0, -1000, 0), rayParams)
		local groundY = if ground then ground.Position.Y else -500
		local rest = groundY + Config.Vehicles.HOVER + root.Size.Y / 2
		-- Getting in can drag the plane down into the ground; lift it straight back out
		if ground and root.Position.Y < rest - 0.4 then
			root.CFrame += Vector3.new(0, rest - root.Position.Y, 0)
		end
		local height = root.Position.Y - rest
		local airborne = height > 2

		-- Speed: W speeds up, S slows down; in the air it keeps its speed, on the ground it rolls to a stop
		if throttle > 0 then
			speed = math.min(info.maxSpeed, speed + info.accel * dt)
		elseif throttle < 0 then
			speed = math.max(0, speed - info.brake * dt)
		elseif not airborne then
			speed = math.max(0, speed - info.accel * 0.6 * dt)
		end

		-- Up and down
		local vy = 0
		if speed >= info.takeoff then
			vy = climbInput * info.climb
		elseif airborne then
			vy = -25 -- too slow to fly: sink
		end
		if not airborne and vy < 0 then
			vy = 0
		end
		if root.Position.Y > info.maxHeight and vy > 0 then
			vy = 0
		end
		if root.Position.Y < rest then
			vy = math.max(vy, (rest - root.Position.Y) * 10)
		end

		-- Turning, and leaning into the turn
		local grip = math.clamp(speed / 30, 0, 1)
		yaw += -steer * info.turn * grip * dt
		local wantRoll = if airborne then -steer * 0.6 else 0
		local wantPitch = if airborne or vy > 0 then math.clamp(vy / info.climb, -1, 1) * 0.3 else 0
		roll += (wantRoll - roll) * math.min(1, dt * 4)
		pitch += (wantPitch - pitch) * math.min(1, dt * 4)
		align.CFrame = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, roll)

		local forward = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
		local velocity = forward * speed + Vector3.new(0, vy, 0)
		-- Don't fly off the edge of the world
		local offset = root.Position - CityLayout.PLAZA_CENTER
		if math.abs(offset.X) > edge.X and math.sign(velocity.X) == math.sign(offset.X) then
			velocity = Vector3.new(0, velocity.Y, velocity.Z)
		end
		if math.abs(offset.Z) > edge.Y and math.sign(velocity.Z) == math.sign(offset.Z) then
			velocity = Vector3.new(velocity.X, velocity.Y, 0)
		end
		move.VectorVelocity = velocity

		local altitude = math.max(0, math.floor(height))
		flightInfo = if speed < info.takeoff and not airborne
			then `Hold W to speed up ({math.floor(speed)}/{info.takeoff}), then R to take off`
			else `Speed {math.floor(speed)}  ·  Height {altitude}  ·  R up, F down, A/D turn`
	end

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
			local look = root.CFrame.LookVector
			yaw = math.atan2(-look.X, -look.Z)
			pitch, roll = 0, 0
		end

		local align = root:FindFirstChild("Align") :: AlignOrientation?
		if align then
			fly(dt, info, root, seat :: VehicleSeat, move, align)
			return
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
		local turnRate = -steer * info.turn * grip * (if speed < 0 then -1 else 1)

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
		turn.AngularVelocity = Vector3.new(0, turnRate, 0)
	end)
end

return VehicleDrive
