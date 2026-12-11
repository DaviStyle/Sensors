--[[
	EarnService
	Ways to earn KTs by playing. Lives in ServerScriptService.Server.Economy.EarnService.
	The amounts are in Config.Earn.

	- Daily reward: once a day (UTC), more each day in a row, back to day 1 after a missed day.
	  Saved in the wallet, so it can't be taken twice even from two servers.
	- Delivery jobs: the server picks a spot on the land and puts a beacon there. Reach it in time
	  (on foot or in a vehicle) to get paid. The server checks the player really is there and didn't
	  get there impossibly fast.

	A running job is shown to its player through attributes on their Player object:
		DeliveryX, DeliveryZ (the beacon), DeliveryEnds (os.time() it runs out), DeliveryPay
	and NextDeliveryAt (os.time() a new job can start).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)

local WalletService = require(script.Parent.WalletService)

local EarnService = {}

local DELIVERY = Config.Earn.DELIVERY

type Job = { target: Vector3, started: number, ends: number, pay: number, distance: number }

local jobs: { [Player]: Job } = {}
local busy: { [Player]: boolean } = {}

local function today(): number
	return os.time() // 86400
end

local function secondsToTomorrow(): number
	return 86400 - os.time() % 86400
end

local function clearJob(player: Player)
	jobs[player] = nil
	for _, name in { "DeliveryX", "DeliveryZ", "DeliveryEnds", "DeliveryPay" } do
		player:SetAttribute(name, nil)
	end
end

-- A random spot on the land, some way from the plaza, with ground under it.
local function pickTarget(): Vector3?
	local half = CityLayout.WORLD_SIZE / 2 - Vector2.new(30, 30)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local vehicles = workspace:FindFirstChild("Vehicles")
	if vehicles then
		table.insert(ignore, vehicles)
	end
	params.FilterDescendantsInstances = ignore
	for _ = 1, 30 do
		local angle = math.random() * math.pi * 2
		local distance = DELIVERY.MIN_DISTANCE + math.random() * (DELIVERY.MAX_DISTANCE - DELIVERY.MIN_DISTANCE)
		local x = CityLayout.PLAZA_CENTER.X + math.cos(angle) * distance
		local z = CityLayout.PLAZA_CENTER.Z + math.sin(angle) * distance
		if math.abs(x) < half.X and math.abs(z) < half.Y then
			local hit = workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -400, 0), params)
			if hit and hit.Position.Y < 60 then
				return Vector3.new(x, hit.Position.Y, z)
			end
		end
	end
	return nil
end

local function status(player: Player)
	local ready, streak, amount = WalletService.dailyStatus(player.UserId, today(), Config.Earn.DAILY)
	return {
		dailyReady = ready,
		dailyStreak = streak,
		dailyAmount = amount,
		dailyWait = secondsToTomorrow(),
	}
end

local function claimDaily(player: Player): (boolean, string)
	local result, amount, streak = WalletService.claimDaily(player.UserId, today(), Config.Earn.DAILY)
	if result == "granted" then
		return true, `Day {streak}: +{amount} KTs! Come back tomorrow for more.`
	elseif result == "already" then
		return false, "You've already taken today's reward. Come back tomorrow."
	end
	return false, "Couldn't give the reward right now. Try again in a moment."
end

local function startDelivery(player: Player): (boolean, string)
	if jobs[player] then
		return false, "You already have a delivery. Follow the beacon!"
	end
	local waitUntil = player:GetAttribute("NextDeliveryAt") or 0
	if os.time() < waitUntil then
		return false, `Next job in {waitUntil - os.time()} seconds.`
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false, "Wait until your character has loaded."
	end
	local target = pickTarget()
	if not target then
		return false, "Couldn't find a drop-off spot. Try again."
	end
	local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
	local distance = flat.Magnitude
	local pay = math.floor((DELIVERY.BASE_PAY + distance * DELIVERY.PAY_PER_STUD) / 5 + 0.5) * 5
	local seconds = math.ceil(distance * DELIVERY.SECONDS_PER_STUD + DELIVERY.EXTRA_SECONDS)
	local job = { target = target, started = os.clock(), ends = os.time() + seconds, pay = pay, distance = distance }
	jobs[player] = job
	player:SetAttribute("DeliveryX", target.X)
	player:SetAttribute("DeliveryZ", target.Z)
	player:SetAttribute("DeliveryEnds", job.ends)
	player:SetAttribute("DeliveryPay", pay)
	return true, `Take the parcel to the yellow beacon, {math.floor(distance)} studs away. Pay: {pay} KTs.`
end

local function finish(player: Player, job: Job)
	clearJob(player)
	player:SetAttribute("NextDeliveryAt", os.time() + DELIVERY.COOLDOWN_SECONDS)
	local tookSeconds = os.clock() - job.started
	if tookSeconds < job.distance / DELIVERY.FASTEST_SPEED then
		warn(`[Earn] {player.Name} reached a delivery too fast ({tookSeconds}s for {job.distance} studs); not paid`)
		return
	end
	local paid = WalletService.give(player.UserId, { kts = job.pay, starter = 0 }, "delivery")
	local events = ReplicatedStorage:FindFirstChild("Remotes")
	local event = events and events:FindFirstChild("EarnEvent")
	if event and event:IsA("RemoteEvent") then
		event:FireClient(
			player,
			if paid
				then `Delivered! +{job.pay} KTs.`
				else "Delivered, but the pay couldn't be saved. Sorry, try another job."
		)
	end
end

local function checkJobs()
	for player, job in jobs do
		if not player.Parent then
			jobs[player] = nil
			continue
		end
		if os.time() > job.ends then
			clearJob(player)
			player:SetAttribute("NextDeliveryAt", os.time() + 5)
			local events = ReplicatedStorage:FindFirstChild("Remotes")
			local event = events and events:FindFirstChild("EarnEvent")
			if event and event:IsA("RemoteEvent") then
				event:FireClient(player, "Too late, the delivery ran out of time. Try another one!")
			end
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local offset = root.Position - job.target
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= DELIVERY.REACH and math.abs(offset.Y) < 40 then
				finish(player, job)
			end
		end
	end
end

local function guarded(handler: (Player) -> (boolean, string)): (Player) -> (boolean, string)
	return function(player: Player)
		if busy[player] then
			return false, "Please wait..."
		end
		busy[player] = true
		local ok, good, message = pcall(handler, player)
		busy[player] = nil
		if not ok then
			warn(`[Earn] {good}`)
			return false, "Something went wrong. Try again."
		end
		return good, message
	end
end

function EarnService.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local function remote(name: string): RemoteFunction
		local r = Instance.new("RemoteFunction")
		r.Name = name
		r.Parent = remotes
		return r
	end
	local event = Instance.new("RemoteEvent")
	event.Name = "EarnEvent"
	event.Parent = remotes

	remote("EarnStatus").OnServerInvoke = function(player)
		return status(player)
	end
	remote("ClaimDaily").OnServerInvoke = guarded(claimDaily)
	remote("StartDelivery").OnServerInvoke = guarded(startDelivery)
	remote("CancelDelivery").OnServerInvoke = function(player)
		if jobs[player] then
			clearJob(player)
			player:SetAttribute("NextDeliveryAt", os.time() + 5)
		end
		return true, "Delivery cancelled."
	end

	Players.PlayerRemoving:Connect(function(player)
		jobs[player] = nil
		busy[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(0.5)
			checkJobs()
		end
	end)
end

return EarnService
