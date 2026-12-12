--[[
	AvatarService
	The avatar store: a shirt and trousers colour, and hats bought with KTs.
	Lives in ServerScriptService.Server.Avatar.AvatarService. Prices are in Config.Avatar; the hats'
	look is in ReplicatedStorage.Shared.AvatarItems.

	Saved in Avatars_v1 under player_<userId>:
		{ owned = { [hatId] = true }, hat = hatId?, shirt = colorIndex?, pants = colorIndex? }
	A shirt or trousers colour replaces the player's own shirt or trousers; "My own clothes" puts
	their Roblox outfit back. It is all put on again each time the character spawns.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AvatarItems = require(ReplicatedStorage.Shared.AvatarItems)
local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local Config = require(ReplicatedStorage.Shared.Config)

local Store = require(script.Parent.Parent.Data.Store)
local WalletService = require(script.Parent.Parent.Economy.WalletService)

local AvatarService = {}

local AVATARS = "Avatars_v1"
local SETTINGS = Config.Avatar

type Look = { owned: { [string]: boolean }, hat: string?, shirt: number?, pants: number? }

local looks: { [Player]: Look } = {}
local busy: { [Player]: boolean } = {}

local function keyFor(player: Player): string
	return `player_{player.UserId}`
end

local function hatInfo(id: any)
	for _, hat in SETTINGS.HATS do
		if hat.id == id then
			return hat
		end
	end
	return nil
end

local function validColor(index: any): boolean
	return type(index) == "number" and table.find(SETTINGS.COLORS, index) ~= nil
end

local function colorOf(index: number?): Color3?
	local entry = index and BuildCatalog.COLORS[index]
	return entry and entry.color
end

local function save(player: Player, change: (Look) -> ()): boolean
	local ok, saved = Store.update(AVATARS, keyFor(player), function(old)
		local look: Look = old or { owned = {} }
		look.owned = look.owned or {}
		change(look)
		return look
	end)
	if ok and saved then
		looks[player] = saved
		return true
	end
	return false
end

-- Put the saved look on the player's current character.
local function dress(player: Player)
	local look = looks[player]
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	if not (look and character and head) then
		return
	end
	local colors = character:FindFirstChildOfClass("BodyColors")
	if (look.shirt or look.pants) and not colors then
		colors = Instance.new("BodyColors")
		colors.Parent = character
	end
	local shirt = colorOf(look.shirt)
	if shirt and colors then
		for _, item in character:GetChildren() do
			if item:IsA("Shirt") or item:IsA("ShirtGraphic") then
				item:Destroy()
			end
		end
		colors.TorsoColor3 = shirt
		colors.LeftArmColor3 = shirt
		colors.RightArmColor3 = shirt
	end
	local pants = colorOf(look.pants)
	if pants and colors then
		for _, item in character:GetChildren() do
			if item:IsA("Pants") then
				item:Destroy()
			end
		end
		colors.LeftLegColor3 = pants
		colors.RightLegColor3 = pants
	end

	local old = character:FindFirstChild("GenesisHat")
	if old then
		old:Destroy()
	end
	if look.hat and look.owned[look.hat] then
		-- Take off the player's own hats and hair so the new hat sits properly
		for _, item in character:GetChildren() do
			if
				item:IsA("Accessory")
				and (item.AccessoryType == Enum.AccessoryType.Hat or item.AccessoryType == Enum.AccessoryType.Hair)
			then
				item:Destroy()
			end
		end
		local hat = AvatarItems.build(look.hat, head, shirt or colorOf(8))
		if hat then
			hat.Parent = character
		end
	end
end

-- Put the player's own Roblox outfit back, then whatever they still wear from the store.
local function undress(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local ok, description = pcall(function()
		return Players:GetHumanoidDescriptionFromUserId(player.UserId)
	end)
	if ok and description then
		pcall(function()
			humanoid:ApplyDescription(description)
		end)
	end
	dress(player)
end

local function state(player: Player)
	local look = looks[player] or { owned = {} }
	return {
		owned = look.owned,
		hat = look.hat,
		shirt = look.shirt,
		pants = look.pants,
	}
end

local function buyHat(player: Player, id: any): (boolean, string)
	local hat = hatInfo(id)
	if not hat then
		return false, "That hat isn't in the store."
	end
	local look = looks[player]
	if not look then
		return false, "Your avatar is still loading. Try again in a moment."
	end
	if look.owned[hat.id] then
		if not save(player, function(l)
			l.hat = hat.id
		end) then
			return false, "Couldn't save that. Try again."
		end
		dress(player)
		return true, `You're wearing your {hat.name}.`
	end
	if not WalletService.spend(player.UserId, hat.price, `hat {hat.id}`) then
		return false, `You need {hat.price} KTs (starter KTs can only be spent on land).`
	end
	if not save(player, function(l)
		l.owned[hat.id] = true
		l.hat = hat.id
	end) then
		WalletService.give(player.UserId, { kts = hat.price, starter = 0 }, `refund: hat {hat.id} not saved`)
		return false, "Couldn't save your new hat, so your KTs were given back. Try again."
	end
	dress(player)
	return true, `New {hat.name}! It's yours to keep.`
end

local function takeOffHat(player: Player): (boolean, string)
	if not save(player, function(l)
		l.hat = nil
	end) then
		return false, "Couldn't save that. Try again."
	end
	local character = player.Character
	local old = character and character:FindFirstChild("GenesisHat")
	if old then
		old:Destroy()
	end
	undress(player)
	return true, "Hat off."
end

local function setOutfit(player: Player, shirt: any, pants: any): (boolean, string)
	if not (validColor(shirt) and validColor(pants)) then
		return false, "Pick a shirt colour and a trousers colour."
	end
	local look = looks[player]
	if look and look.shirt == shirt and look.pants == pants then
		return false, "You're already wearing that."
	end
	if not WalletService.spend(player.UserId, SETTINGS.OUTFIT_PRICE, "outfit") then
		return false, `You need {SETTINGS.OUTFIT_PRICE} KTs (starter KTs can only be spent on land).`
	end
	if not save(player, function(l)
		l.shirt = shirt
		l.pants = pants
	end) then
		WalletService.give(player.UserId, { kts = SETTINGS.OUTFIT_PRICE, starter = 0 }, "refund: outfit not saved")
		return false, "Couldn't save your outfit, so your KTs were given back. Try again."
	end
	dress(player)
	return true, "Looking good! New outfit on."
end

local function ownClothes(player: Player): (boolean, string)
	if not save(player, function(l)
		l.shirt = nil
		l.pants = nil
	end) then
		return false, "Couldn't save that. Try again."
	end
	undress(player)
	return true, "Back in your own clothes."
end

local function load(player: Player)
	local ok, look = Store.get(AVATARS, keyFor(player))
	local loaded: Look = if ok and look then look else { owned = {} }
	loaded.owned = loaded.owned or {}
	looks[player] = loaded
	if player.Character then
		dress(player)
	end
end

local function guarded(handler: (Player, ...any) -> (boolean, string)): (Player, ...any) -> (boolean, string)
	return function(player: Player, ...)
		if busy[player] then
			return false, "Please wait..."
		end
		busy[player] = true
		local ok, good, message = pcall(handler, player, ...)
		busy[player] = nil
		if not ok then
			warn(`[Avatar] {good}`)
			return false, "Something went wrong. Try again."
		end
		return good, message
	end
end

function AvatarService.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local function remote(name: string): RemoteFunction
		local r = Instance.new("RemoteFunction")
		r.Name = name
		r.Parent = remotes
		return r
	end
	remote("AvatarState").OnServerInvoke = function(player)
		return state(player)
	end
	remote("BuyHat").OnServerInvoke = guarded(buyHat)
	remote("TakeOffHat").OnServerInvoke = guarded(takeOffHat)
	remote("SetOutfit").OnServerInvoke = guarded(setOutfit)
	remote("OwnClothes").OnServerInvoke = guarded(ownClothes)

	local function joined(player: Player)
		player.CharacterAppearanceLoaded:Connect(function()
			dress(player)
		end)
		load(player)
	end
	Players.PlayerAdded:Connect(joined)
	for _, player in Players:GetPlayers() do
		task.spawn(joined, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		looks[player] = nil
		busy[player] = nil
	end)
end

return AvatarService
