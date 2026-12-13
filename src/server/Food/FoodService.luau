--[[
	FoodService
	Hunger, the food bag, and the market stall in the plaza. Lives in
	ServerScriptService.Server.Food.FoodService. The numbers are in Config.Food.

	- Everyone's hunger drops by 1 every Config.Food.DROP_SECONDS. With an empty stomach the
	  player slowly loses health, so they have to eat.
	- Food goes in a bag (Config.Food.BAG_LIMIT items at most). Eating fills hunger.
	- At the market stall players buy bread and sell eggs, milk, meat and wool for KTs.
	- Farm animals (AnimalService) are saved here too, so one record holds all of a player's food.

	Shown to the player's device through attributes on the Player: Hunger, and Food_<itemId> for
	each item in the bag. Notices go through the FoodEvent RemoteEvent.

	Saved in Food_v1 under player_<userId>:
		{ hunger = number, bag = { [itemId] = count }, farm = { { id, kind, x, z, made, area } } }
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CityLayout = require(ReplicatedStorage.Shared.CityLayout)
local Config = require(ReplicatedStorage.Shared.Config)

local Store = require(script.Parent.Parent.Data.Store)
local WalletService = require(script.Parent.Parent.Economy.WalletService)

local FoodService = {}

local FOOD = "Food_v1"
local SETTINGS = Config.Food
local SAVE_EVERY = 30

export type State = {
	hunger: number,
	bag: { [string]: number },
	farm: { any },
}

local states: { [Player]: State } = {}
local dirty: { [Player]: boolean } = {}
local canSave: { [Player]: boolean } = {}
local lastRequest: { [Player]: number } = {}
local event: RemoteEvent
local market: Model? = nil

local ITEMS: { [string]: any } = {}
for _, item in SETTINGS.ITEMS do
	ITEMS[item.id] = item
end
FoodService.ITEMS = ITEMS

local function keyFor(player: Player): string
	return `player_{player.UserId}`
end

local function show(player: Player)
	local state = states[player]
	if not state then
		return
	end
	player:SetAttribute("Hunger", state.hunger)
	for id in ITEMS do
		player:SetAttribute(`Food_{id}`, state.bag[id] or 0)
	end
end

local function save(player: Player): boolean
	local state = states[player]
	if not (state and canSave[player]) then
		return false
	end
	local ok = Store.update(FOOD, keyFor(player), function()
		return {
			hunger = state.hunger,
			bag = table.clone(state.bag),
			farm = state.farm,
		}
	end)
	if ok then
		dirty[player] = nil
	end
	return ok
end

local function bagCount(state: State): number
	local total = 0
	for _, count in state.bag do
		total += count
	end
	return total
end

local function tooSoon(player: Player): boolean
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < 0.25 then
		return true
	end
	lastRequest[player] = now
	return false
end

local function nearMarket(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local stall = market and market.PrimaryPart
	return root ~= nil and stall ~= nil and (root.Position - stall.Position).Magnitude <= SETTINGS.MARKET_REACH
end

-- A short message on the player's screen.
function FoodService.notify(player: Player, text: string)
	if event then
		event:FireClient(player, "Notice", text)
	end
end

-- This player's food record while they're in the game (nil until it has loaded).
function FoodService.stateOf(player: Player): State?
	return states[player]
end

-- Remember to save this player's food soon (farm changes use this too).
function FoodService.markChanged(player: Player)
	dirty[player] = true
	show(player)
end

-- Save this player's food now. Returns true if it saved.
function FoodService.saveNow(player: Player): boolean
	return save(player)
end

-- Put food in a player's bag. Returns how many fitted (the bag has a limit).
function FoodService.addItem(player: Player, itemId: string, count: number): number
	local state = states[player]
	if not (state and ITEMS[itemId]) then
		return 0
	end
	local room = math.max(0, SETTINGS.BAG_LIMIT - bagCount(state))
	local added = math.min(room, count)
	if added > 0 then
		state.bag[itemId] = (state.bag[itemId] or 0) + added
		FoodService.markChanged(player)
	end
	return added
end

function FoodService.eat(player: Player, itemId: any): (boolean, string)
	local state = states[player]
	local item = type(itemId) == "string" and ITEMS[itemId]
	if not (state and item) then
		return false, "You can't eat that."
	end
	if item.fill <= 0 then
		return false, `You can't eat {item.name:lower()}. Sell it at the market instead.`
	end
	if (state.bag[itemId] or 0) <= 0 then
		return false, `You don't have any {item.name:lower()}.`
	end
	if state.hunger >= SETTINGS.MAX_HUNGER then
		return false, "You're full!"
	end
	state.bag[itemId] -= 1
	state.hunger = math.min(SETTINGS.MAX_HUNGER, state.hunger + item.fill)
	FoodService.markChanged(player)
	return true, `Yum! {item.icon} +{item.fill} food`
end

function FoodService.sell(player: Player, itemId: any): (boolean, string)
	local state = states[player]
	local item = type(itemId) == "string" and ITEMS[itemId]
	if not (state and item and item.sell) then
		return false, "The market doesn't buy that."
	end
	if not nearMarket(player) then
		return false, "Go to the market stall in the plaza to sell."
	end
	local count = state.bag[itemId] or 0
	if count <= 0 then
		return false, `You don't have any {item.name:lower()}.`
	end
	local pay = count * item.sell
	-- Take the food out and save that first, so a failed save can never pay twice
	state.bag[itemId] = 0
	if not save(player) then
		state.bag[itemId] = count
		show(player)
		return false, "Couldn't save just now. Try again."
	end
	if not WalletService.give(player.UserId, { kts = pay, starter = 0 }, `sold {count} {itemId}`) then
		state.bag[itemId] = count
		FoodService.markChanged(player)
		return false, "Couldn't pay you just now. Your food is back in your bag."
	end
	show(player)
	return true, `Sold {count} {item.name:lower()} for {pay} KTs!`
end

function FoodService.buy(player: Player, itemId: any): (boolean, string)
	local state = states[player]
	local item = type(itemId) == "string" and ITEMS[itemId]
	if not (state and item and item.buy) then
		return false, "The market doesn't sell that."
	end
	if not nearMarket(player) then
		return false, "Go to the market stall in the plaza to buy food."
	end
	if bagCount(state) >= SETTINGS.BAG_LIMIT then
		return false, "Your bag is full. Eat or sell something first."
	end
	if not WalletService.spend(player.UserId, item.buy, `bought {itemId}`) then
		return false, `You need {item.buy} KTs (starter KTs are only for land).`
	end
	FoodService.addItem(player, itemId, 1)
	return true, `Bought {item.icon} {item.name:lower()} for {item.buy} KTs.`
end

-- The market stall on the west side of the plaza.
local function buildMarket()
	local model = Instance.new("Model")
	model.Name = "Market"
	local center = CityLayout.PLAZA_CENTER + Vector3.new(-44, 0, 0)
	local hit = workspace:Raycast(center + Vector3.new(0, 50, 0), Vector3.new(0, -100, 0))
	local ground = if hit then hit.Position.Y else CityLayout.SIDEWALK_TOP
	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.Color = color
		p.Material = material or Enum.Material.Wood
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		-- The stall faces east, towards the middle of the plaza
		p.CFrame = CFrame.new(center.X, ground, center.Z) * CFrame.Angles(0, math.rad(-90), 0) * CFrame.new(offset)
		p.Parent = model
		return p
	end
	local counter = piece("Counter", Vector3.new(12, 3.4, 3), Vector3.new(0, 1.7, -2), Color3.fromRGB(150, 105, 65))
	piece("Top", Vector3.new(12.4, 0.3, 3.4), Vector3.new(0, 3.55, -2), Color3.fromRGB(120, 80, 50))
	for _, x in { -5.8, 5.8 } do
		for _, z in { -3.4, 2 } do
			piece("Post", Vector3.new(0.5, 9, 0.5), Vector3.new(x, 4.5, z), Color3.fromRGB(110, 75, 45))
		end
	end
	-- Striped awning
	for i = 0, 5 do
		local color = if i % 2 == 0 then Color3.fromRGB(210, 60, 55) else Color3.fromRGB(245, 240, 230)
		piece(
			"Awning",
			Vector3.new(2.1, 0.3, 6.6),
			Vector3.new(-5.25 + i * 2.1, 9.1, -0.7),
			color,
			Enum.Material.Fabric
		)
	end
	-- Crates of food on the counter
	local crateColors = { Color3.fromRGB(240, 200, 90), Color3.fromRGB(245, 245, 240), Color3.fromRGB(200, 120, 80) }
	for i, color in crateColors do
		piece(
			"Goods",
			Vector3.new(2.2, 1, 1.8),
			Vector3.new(-4 + (i - 1) * 4, 4.2, -2),
			color,
			Enum.Material.SmoothPlastic
		)
	end
	local sign = piece("Sign", Vector3.new(8, 1.8, 0.3), Vector3.new(0, 10.4, -4), Color3.fromRGB(40, 30, 25))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.PixelsPerStud = 40
	gui.Parent = sign
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(255, 220, 120)
	text.Text = "🍞 MARKET 🥛"
	text.Parent = gui

	model.PrimaryPart = counter
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "MarketPrompt"
	prompt.ActionText = "Buy and sell food"
	prompt.ObjectText = "Market"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = counter
	prompt.Triggered:Connect(function(player)
		event:FireClient(player, "OpenMarket")
	end)
	model.Parent = workspace
	market = model
end

local function load(player: Player)
	local ok, saved = Store.get(FOOD, keyFor(player))
	if not player.Parent then
		return
	end
	local state: State = {
		hunger = SETTINGS.MAX_HUNGER,
		bag = {},
		farm = {},
	}
	if ok and type(saved) == "table" then
		state.hunger = math.clamp(tonumber(saved.hunger) or SETTINGS.MAX_HUNGER, 0, SETTINGS.MAX_HUNGER)
		for id, count in saved.bag or {} do
			if ITEMS[id] and type(count) == "number" then
				state.bag[id] = math.max(0, math.floor(count))
			end
		end
		state.farm = if type(saved.farm) == "table" then saved.farm else {}
	end
	-- If the saved copy couldn't be read, play on but don't overwrite it
	canSave[player] = ok
	states[player] = state
	show(player)
	player:SetAttribute("FoodLoaded", true)
end

local function hungerLoop()
	while true do
		task.wait(SETTINGS.DROP_SECONDS)
		for player, state in states do
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 and state.hunger > 0 then
				state.hunger -= 1
				dirty[player] = true
				player:SetAttribute("Hunger", state.hunger)
				if state.hunger == SETTINGS.HUNGRY_AT then
					FoodService.notify(player, "You're getting hungry! Open Menu > Food to eat.")
				end
			end
		end
	end
end

local function starveLoop()
	while true do
		task.wait(SETTINGS.STARVE_SECONDS)
		for player, state in states do
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if state.hunger <= 0 and humanoid and humanoid.Health > 0 then
				humanoid:TakeDamage(SETTINGS.STARVE_DAMAGE)
			end
		end
	end
end

local function saveLoop()
	while true do
		task.wait(SAVE_EVERY)
		for player in dirty do
			if player.Parent then
				save(player)
			else
				dirty[player] = nil
			end
		end
	end
end

function FoodService.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	event = Instance.new("RemoteEvent")
	event.Name = "FoodEvent"
	event.Parent = remotes

	local function handler(name: string, action: (Player, any) -> (boolean, string))
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.OnServerInvoke = function(player, itemId)
			if tooSoon(player) then
				return false, "Slow down a little."
			end
			return action(player, itemId)
		end
		remote.Parent = remotes
	end
	handler("FoodEat", FoodService.eat)
	handler("FoodSell", FoodService.sell)
	handler("FoodBuy", FoodService.buy)

	buildMarket()

	local function joined(player: Player)
		player.CharacterAdded:Connect(function()
			local state = states[player]
			if state and state.hunger < SETTINGS.RESPAWN_HUNGER then
				state.hunger = SETTINGS.RESPAWN_HUNGER
				FoodService.markChanged(player)
			end
		end)
		load(player)
	end
	Players.PlayerAdded:Connect(joined)
	for _, player in Players:GetPlayers() do
		task.spawn(joined, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		if dirty[player] then
			save(player)
		end
		states[player] = nil
		dirty[player] = nil
		canSave[player] = nil
		lastRequest[player] = nil
	end)
	game:BindToClose(function()
		if RunService:IsStudio() then
			return
		end
		for player in dirty do
			save(player)
		end
	end)

	task.spawn(hungerLoop)
	task.spawn(starveLoop)
	task.spawn(saveLoop)
end

return FoodService
