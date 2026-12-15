--[[
	AnimalService
	Wild animals and farm animals. Lives in ServerScriptService.Server.Food.AnimalService.
	The numbers are in Config.Food; food goes into the bag through FoodService.

	Wild animals (rabbits, deer, boars) wander the open land that nobody owns. Rabbits and deer
	run off when someone comes close. Holding "Catch" on one turns it into meat with a puff of
	sparkles (no blood, so the game suits all ages), and a new one appears somewhere else later.

	Farm animals (chickens, sheep, cows) are bought while standing on your own land, and wander
	around that land. Each makes eggs, wool or milk over time; the owner collects with a prompt.
	They are saved with the player's food (FoodService) and only show while the owner is in
	the server.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local LandService = require(script.Parent.Parent.Land.LandService)
local BadgeAwards = require(script.Parent.Parent.Social.BadgeAwards)
local WalletService = require(script.Parent.Parent.Economy.WalletService)
local AnimalModels = require(script.Parent.AnimalModels)
local FoodService = require(script.Parent.FoodService)

local AnimalService = {}

local SETTINGS = Config.Food
local STEP = 1 / 15 -- how often animals move, in seconds
local SPEEDS = {
	Rabbit = { walk = 5, flee = 11 },
	Deer = { walk = 5, flee = 12 },
	Boar = { walk = 4 },
	Chicken = { walk = 3 },
	Sheep = { walk = 3 },
	Cow = { walk = 2.5 },
}
local FLEE_DISTANCE = 14
local WANDER = 35 -- wild animals stay within this many studs of where they appeared

type Area = { minX: number, minZ: number, maxX: number, maxZ: number } -- in squares

type Animal = {
	model: Model,
	kind: string,
	position: Vector3,
	facing: Vector3,
	target: Vector3?,
	speed: number,
	waitUntil: number,
	fleeUntil: number,
	home: Vector3?, -- wild animals
	area: Area?, -- farm animals
	owner: Player?,
	entry: any?, -- the saved farm entry
	prompt: ProximityPrompt,
}

local folder: Folder
local animals: { Animal } = {}
local farms: { [Player]: { Animal } } = {}
local lastRequest: { [Player]: number } = {}

local FARM: { [string]: any } = {}
for _, info in SETTINGS.FARM do
	FARM[info.id] = info
end
local WILD: { [string]: any } = {}
local wildWeight = 0
for _, info in SETTINGS.WILD do
	WILD[info.id] = info
	wildWeight += info.weight
end

-- The ground height at x, z, or nil if it isn't plain ground (a roof, a wall, off the map).
local function groundAt(x: number, z: number): number?
	local hit = workspace:Raycast(Vector3.new(x, 60, z), Vector3.new(0, -80, 0))
	if hit and hit.Position.Y <= CityLayout.LAND_TOP + 0.6 then
		return hit.Position.Y
	end
	return nil
end

local function cellAt(position: Vector3): (number?, number?)
	return LandGrid.worldToCell(position)
end

local function inArea(cellX: number, cellZ: number, area: Area): boolean
	return cellX >= area.minX and cellX <= area.maxX and cellZ >= area.minZ and cellZ <= area.maxZ
end

-- Land nobody has marked or bought.
local function isWildLand(position: Vector3): boolean
	local cellX, cellZ = cellAt(position)
	if not (cellX and cellZ and LandGrid.isLand(cellX, cellZ)) then
		return false
	end
	for _, claim in LandService.getClaims() do
		if inArea(cellX, cellZ, claim) then
			return false
		end
	end
	return true
end

-- Where the player is standing, if it's land they own (or a spot they bought): that area.
local function ownAreaAt(player: Player, position: Vector3): Area?
	local cellX, cellZ = cellAt(position)
	if not (cellX and cellZ) then
		return nil
	end
	for _, claim in LandService.getClaims() do
		if claim.status == "Owned" and inArea(cellX, cellZ, claim) then
			for _, spot in claim.spots or {} do
				if inArea(cellX, cellZ, spot) then
					if spot.status == "Sold" and spot.ownerUserId == player.UserId then
						return { minX = spot.minX, minZ = spot.minZ, maxX = spot.maxX, maxZ = spot.maxZ }
					elseif spot.status == "Sold" then
						return nil
					end
				end
			end
			if claim.ownerUserId == player.UserId then
				return { minX = claim.minX, minZ = claim.minZ, maxX = claim.maxX, maxZ = claim.maxZ }
			end
		end
	end
	return nil
end

-- A random point inside a farm area, kept a little away from its edges.
local function pointInArea(area: Area): Vector3
	local origin = LandGrid.ORIGIN
	local cell = LandGrid.CELL_SIZE
	local minX = origin.X + (area.minX - 1) * cell + 3
	local maxX = origin.X + area.maxX * cell - 3
	local minZ = origin.Z + (area.minZ - 1) * cell + 3
	local maxZ = origin.Z + area.maxZ * cell - 3
	return Vector3.new(minX + math.random() * (maxX - minX), 0, minZ + math.random() * (maxZ - minZ))
end

local function pickTarget(animal: Animal, away: Vector3?): Vector3?
	for _ = 1, 6 do
		local point: Vector3
		if animal.area then
			point = pointInArea(animal.area)
		elseif away then
			local turn = math.rad(math.random(-40, 40))
			point = animal.position + (CFrame.Angles(0, turn, 0) * away) * 25
		else
			local angle = math.random() * math.pi * 2
			local home = animal.home :: Vector3
			point = home + Vector3.new(math.cos(angle), 0, math.sin(angle)) * math.random(5, WANDER)
		end
		local y = groundAt(point.X, point.Z)
		if y and (animal.area or isWildLand(point)) then
			return Vector3.new(point.X, y, point.Z)
		end
	end
	return nil
end

local function place(animal: Animal)
	local flat = Vector3.new(animal.facing.X, 0, animal.facing.Z)
	if flat.Magnitude < 0.01 then
		flat = Vector3.new(0, 0, -1)
	end
	animal.model:PivotTo(CFrame.lookAt(animal.position, animal.position + flat.Unit))
end

local function newAnimal(kind: string, position: Vector3): Animal
	local model = AnimalModels.build(kind) :: Model
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AnimalPrompt"
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	prompt.Parent = model:FindFirstChild("Body")
	local animal: Animal = {
		model = model,
		kind = kind,
		position = position,
		facing = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5),
		target = nil,
		speed = SPEEDS[kind].walk,
		waitUntil = os.clock() + math.random() * 3,
		fleeUntil = 0,
		prompt = prompt,
	}
	place(animal)
	model.Parent = folder
	table.insert(animals, animal)
	return animal
end

local function removeAnimal(animal: Animal)
	local index = table.find(animals, animal)
	if index then
		table.remove(animals, index)
	end
	animal.model:Destroy()
end

local function tooSoon(player: Player): boolean
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < 0.3 then
		return true
	end
	lastRequest[player] = now
	return false
end

local function closeEnough(player: Player, animal: Animal, reach: number): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - animal.position).Magnitude <= reach
end

---------------------------------------------------------------- wild animals

local spawnWild: () -> ()

local function catch(player: Player, animal: Animal)
	if tooSoon(player) or not table.find(animals, animal) or not closeEnough(player, animal, 16) then
		return
	end
	local info = WILD[animal.kind]
	local added = FoodService.addItem(player, "Meat", info.meat)
	if added <= 0 then
		FoodService.notify(player, "Your food bag is full. Eat or sell something first.")
		return
	end
	AnimalModels.puff(animal.position + Vector3.new(0, 1.5, 0))
	removeAnimal(animal)
	FoodService.notify(player, `You caught a {animal.kind:lower()}! +{added} meat 🍖`)
	BadgeAwards.give(player, "FirstCatch")
	task.delay(SETTINGS.WILD_RESPAWN, spawnWild)
end

function spawnWild()
	local roll = math.random() * wildWeight
	local kind = SETTINGS.WILD[1].id
	for _, info in SETTINGS.WILD do
		roll -= info.weight
		if roll <= 0 then
			kind = info.id
			break
		end
	end
	local center = CityLayout.PLAZA_CENTER
	for _ = 1, 40 do
		local angle = math.random() * math.pi * 2
		local distance = 140 + math.random() * (SETTINGS.WILD_RANGE - 140)
		local x = center.X + math.cos(angle) * distance
		local z = center.Z + math.sin(angle) * distance
		local y = groundAt(x, z)
		local point = Vector3.new(x, y or 0, z)
		if y and isWildLand(point) then
			local animal = newAnimal(kind, point)
			animal.home = point
			animal.model.Name = `Wild{kind}`
			animal.prompt.ActionText = "Catch"
			animal.prompt.ObjectText = `Wild {kind:lower()}`
			animal.prompt.HoldDuration = 0.5
			animal.prompt.Triggered:Connect(function(player)
				catch(player, animal)
			end)
			return
		end
	end
	-- No room found this time (lots of land bought?): try again later
	task.delay(SETTINGS.WILD_RESPAWN, spawnWild)
end

---------------------------------------------------------------- farm animals

local function readyCount(entry: any, info: any): number
	return math.min(info.keep, math.floor((os.time() - (entry.made or os.time())) / info.every))
end

local function updateFarmPrompt(animal: Animal)
	local entry = animal.entry
	local info = FARM[animal.kind]
	local item = FoodService.ITEMS[info.makes]
	local ready = readyCount(entry, info)
	local ownerName = if animal.owner then animal.owner.DisplayName else "Someone"
	animal.prompt.ObjectText = `{ownerName}'s {info.name:lower()}`
	if ready > 0 then
		animal.prompt.ActionText = `Collect {item.icon} {item.name:lower()} ({ready})`
	else
		local wait = info.every - (os.time() - entry.made) % info.every
		animal.prompt.ActionText = `{item.name} in {wait // 60}:{string.format("%02d", wait % 60)}`
	end
end

local function collect(player: Player, animal: Animal)
	if tooSoon(player) or not table.find(animals, animal) then
		return
	end
	if animal.owner ~= player then
		FoodService.notify(player, `This is {animal.owner and animal.owner.DisplayName or "someone"}'s animal.`)
		return
	end
	local info = FARM[animal.kind]
	local ready = readyCount(animal.entry, info)
	if ready <= 0 then
		FoodService.notify(player, "Nothing to collect yet. Come back soon!")
		return
	end
	local added = FoodService.addItem(player, info.makes, ready)
	if added <= 0 then
		FoodService.notify(player, "Your food bag is full. Eat or sell something first.")
		return
	end
	-- Keep the time left towards the next one, unless it was full
	if ready >= info.keep then
		animal.entry.made = os.time()
	else
		animal.entry.made += added * info.every
	end
	FoodService.markChanged(player)
	AnimalModels.puff(animal.position + Vector3.new(0, 2, 0))
	local item = FoodService.ITEMS[info.makes]
	FoodService.notify(player, `+{added} {item.name:lower()} {item.icon}`)
	updateFarmPrompt(animal)
end

local function showFarmAnimal(player: Player, entry: any)
	local info = FARM[entry.kind]
	local area = entry.area
	if not (info and type(area) == "table") then
		return
	end
	local start = Vector3.new(entry.x, 0, entry.z)
	local y = groundAt(start.X, start.Z) or CityLayout.LAND_TOP
	local animal = newAnimal(entry.kind, Vector3.new(start.X, y, start.Z))
	animal.model.Name = `{player.Name}'s {entry.kind}`
	animal.area = area
	animal.owner = player
	animal.entry = entry
	animal.prompt.HoldDuration = 0.3
	animal.prompt.Triggered:Connect(function(who)
		collect(who, animal)
	end)
	updateFarmPrompt(animal)
	farms[player] = farms[player] or {}
	table.insert(farms[player], animal)
end

function AnimalService.buyFarmAnimal(player: Player, kind: any): (boolean, string)
	if tooSoon(player) then
		return false, "Slow down a little."
	end
	local info = type(kind) == "string" and FARM[kind]
	local state = FoodService.stateOf(player)
	if not (info and state) then
		return false, "You can't buy that."
	end
	if #state.farm >= SETTINGS.MAX_FARM_ANIMALS then
		return false, `You already have {SETTINGS.MAX_FARM_ANIMALS} farm animals, the most you can keep.`
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local area = root and ownAreaAt(player, root.Position)
	if not (root and area) then
		return false, "Stand on your own land to buy farm animals."
	end
	if not WalletService.spend(player.UserId, info.price, `bought a {info.id}`) then
		return false, `You need {info.price} KTs (starter KTs are only for land).`
	end
	local entry = {
		id = HttpService:GenerateGUID(false),
		kind = info.id,
		x = root.Position.X,
		z = root.Position.Z,
		made = os.time(),
		area = area,
	}
	table.insert(state.farm, entry)
	if not FoodService.saveNow(player) then
		table.remove(state.farm, table.find(state.farm, entry))
		WalletService.give(player.UserId, { kts = info.price, starter = 0 }, "refund, farm animal didn't save")
		return false, "Couldn't save just now, so you got your KTs back. Try again."
	end
	showFarmAnimal(player, entry)
	local item = FoodService.ITEMS[info.makes]
	return true,
		`You bought a {info.name:lower()} {info.icon}! It makes one {item.icon} every {info.every // 60} minutes.`
end

---------------------------------------------------------------- moving

local function nearestPlayer(position: Vector3): (Vector3?, number)
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local distance = (root.Position - position).Magnitude
			if distance < bestDistance then
				best, bestDistance = root.Position, distance
			end
		end
	end
	return best, bestDistance
end

local function move(animal: Animal, now: number, dt: number)
	local speeds = SPEEDS[animal.kind]
	-- Rabbits and deer run off when someone comes close
	if speeds.flee and now > animal.fleeUntil then
		local near, distance = nearestPlayer(animal.position)
		if near and distance < FLEE_DISTANCE then
			local away = animal.position - near
			away = Vector3.new(away.X, 0, away.Z)
			if away.Magnitude > 0.1 then
				local target = pickTarget(animal, away.Unit)
				if target then
					animal.target = target
					animal.speed = speeds.flee
					animal.waitUntil = 0
					animal.fleeUntil = now + 2.5
				end
			end
		end
	end
	if now < animal.waitUntil then
		return
	end
	local target = animal.target
	if not target then
		target = pickTarget(animal)
		animal.target = target
		animal.speed = speeds.walk
		if not target then
			animal.waitUntil = now + 3
			return
		end
	end
	local t = target :: Vector3
	local offset = Vector3.new(t.X - animal.position.X, 0, t.Z - animal.position.Z)
	local stepLength = animal.speed * dt
	if offset.Magnitude <= stepLength then
		animal.position = t
		animal.target = nil
		animal.waitUntil = now + 2 + math.random() * 5
	else
		local direction = offset.Unit
		local y = animal.position.Y + (t.Y - animal.position.Y) * math.min(1, dt * 4)
		animal.position =
			Vector3.new(animal.position.X + direction.X * stepLength, y, animal.position.Z + direction.Z * stepLength)
		animal.facing = direction
	end
	place(animal)
end

local function moveLoop()
	local waited = 0
	RunService.Heartbeat:Connect(function(dt)
		waited += dt
		if waited < STEP then
			return
		end
		local step = math.min(waited, 0.25)
		waited = 0
		local now = os.clock()
		for _, animal in table.clone(animals) do
			move(animal, now, step)
		end
	end)
end

local function promptLoop()
	while true do
		task.wait(1)
		for _, list in farms do
			for _, animal in list do
				updateFarmPrompt(animal)
			end
		end
	end
end

function AnimalService.start()
	folder = Instance.new("Folder")
	folder.Name = "Animals"
	folder.Parent = workspace

	local remote = Instance.new("RemoteFunction")
	remote.Name = "FarmBuy"
	remote.OnServerInvoke = AnimalService.buyFarmAnimal
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")

	local function joined(player: Player)
		if not player:GetAttribute("FoodLoaded") then
			player:GetAttributeChangedSignal("FoodLoaded"):Wait()
		end
		local state = FoodService.stateOf(player)
		if state and player.Parent then
			for _, entry in state.farm do
				showFarmAnimal(player, entry)
			end
		end
	end
	Players.PlayerAdded:Connect(joined)
	for _, player in Players:GetPlayers() do
		task.spawn(joined, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		for _, animal in farms[player] or {} do
			removeAnimal(animal)
		end
		farms[player] = nil
		lastRequest[player] = nil
	end)

	for _ = 1, SETTINGS.WILD_COUNT do
		spawnWild()
	end
	moveLoop()
	task.spawn(promptLoop)
end

return AnimalService
