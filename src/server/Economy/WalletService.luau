--[[
	WalletService
	Each player's saved KTs. Lives in ServerScriptService.Server.Economy.WalletService.

	A wallet has two pots:
		kts         normal KTs, earned in the game (and later from businesses); spendable on anything
		starterKts  the 20,000 KTs every new player gets; can only be spent on land, never given away
	plotsOwned counts the land the player has won.

	Every change is saved straight away with Store.update, so it is safe even when the player is in
	a different server (for example, a refund after someone outbids them from another server).
	The wallet is shown to the player through attributes on their Player object:
		KTs, StarterKTs, PlotsOwned
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CrossServer = require(script.Parent.Parent.Data.CrossServer)
local Store = require(script.Parent.Parent.Data.Store)

local WalletService = {}

local WALLETS = "Wallets_v1"
local CHANGED_TOPIC = "WalletChanged"

export type Wallet = {
	kts: number,
	starterKts: number,
	plotsOwned: number,
	receipts: { string }?, -- the last Robux purchases already paid out, so none is paid twice
}

local MAX_RECEIPTS = 100

-- How a land payment was split between the two pots, so a refund can go back the same way.
export type Spend = {
	kts: number,
	starter: number,
}

local function keyFor(userId: number): string
	return `player_{userId}`
end

local function newWallet(): Wallet
	return { kts = 0, starterKts = Config.Land.STARTER_KTS, plotsOwned = 0 }
end

local function show(userId: number, wallet: Wallet?)
	local player = Players:GetPlayerByUserId(userId)
	if player and wallet then
		player:SetAttribute("KTs", wallet.kts)
		player:SetAttribute("StarterKTs", wallet.starterKts)
		player:SetAttribute("PlotsOwned", wallet.plotsOwned)
	end
end

local function changed(userId: number, wallet: Wallet)
	show(userId, wallet)
	-- If the player is in another server, tell that server to re-read their wallet.
	if not Players:GetPlayerByUserId(userId) then
		CrossServer.publish(CHANGED_TOPIC, { userId = userId })
	end
end

local function refresh(userId: number)
	local ok, wallet = Store.get(WALLETS, keyFor(userId))
	if ok then
		show(userId, wallet)
	end
end

local function load(player: Player)
	local ok, wallet = Store.update(WALLETS, keyFor(player.UserId), function(old)
		return old or newWallet()
	end)
	if ok then
		show(player.UserId, wallet)
	else
		warn(`[Wallet] Couldn't load {player.Name}'s wallet`)
	end
end

-- Total a player could spend on land right now, from what this server last saw.
function WalletService.landSpendable(player: Player): number
	return (player:GetAttribute("KTs") or 0) + (player:GetAttribute("StarterKTs") or 0)
end

-- Take `amount` KTs for land, starter KTs first. Returns true and how it was split, or false.
function WalletService.payForLand(userId: number, amount: number): (boolean, Spend?)
	local spend: Spend? = nil
	local ok, wallet = Store.update(WALLETS, keyFor(userId), function(old)
		local current: Wallet = old or newWallet()
		spend = nil
		if current.kts + current.starterKts < amount then
			return nil
		end
		local fromStarter = math.min(current.starterKts, amount)
		current.starterKts -= fromStarter
		current.kts -= amount - fromStarter
		spend = { kts = amount - fromStarter, starter = fromStarter }
		return current
	end)
	if ok and wallet and spend then
		changed(userId, wallet)
		return true, spend
	end
	return false, nil
end

-- Give KTs back (a refund) or give new KTs (a reward). Starter KTs go back into the starter pot.
function WalletService.give(userId: number, spend: Spend, reason: string): boolean
	local ok, wallet = Store.update(WALLETS, keyFor(userId), function(old)
		local current: Wallet = old or newWallet()
		current.kts += spend.kts
		current.starterKts += spend.starter
		return current
	end)
	if ok and wallet then
		print(`[Wallet] {userId} received {spend.kts} KTs + {spend.starter} starter KTs ({reason})`)
		changed(userId, wallet)
		return true
	end
	warn(`[Wallet] FAILED to give {userId} {spend.kts} KTs + {spend.starter} starter KTs ({reason})`)
	return false
end

-- Take `amount` normal KTs (never starter KTs) to buy something. Returns true if paid.
function WalletService.spend(userId: number, amount: number, reason: string): boolean
	local ok, wallet = Store.update(WALLETS, keyFor(userId), function(old)
		local current: Wallet = old or newWallet()
		if current.kts < amount then
			return nil
		end
		current.kts -= amount
		return current
	end)
	if ok and wallet then
		print(`[Wallet] {userId} spent {amount} KTs ({reason})`)
		changed(userId, wallet)
		return true
	end
	return false
end

function WalletService.addPlot(userId: number)
	local ok, wallet = Store.update(WALLETS, keyFor(userId), function(old)
		local current: Wallet = old or newWallet()
		current.plotsOwned += 1
		return current
	end)
	if ok and wallet then
		changed(userId, wallet)
	end
end

function WalletService.removePlot(userId: number)
	local ok, wallet = Store.update(WALLETS, keyFor(userId), function(old)
		local current: Wallet = old or newWallet()
		current.plotsOwned = math.max(current.plotsOwned - 1, 0)
		return current
	end)
	if ok and wallet then
		changed(userId, wallet)
	end
end

--[[
	Pay out a Robux purchase of `kts` KTs, once. Roblox can send the same purchase more than once,
	so the purchase id is saved in the wallet in the same save as the KTs.
	Returns "granted", "already" (paid before), or "failed" (try again later).
]]
function WalletService.grantPurchase(userId: number, purchaseId: string, kts: number): string
	local result = "failed"
	local ok, wallet = Store.update(WALLETS, keyFor(userId), function(old)
		local current: Wallet = old or newWallet()
		local receipts = current.receipts or {}
		if table.find(receipts, purchaseId) then
			result = "already"
			return nil
		end
		table.insert(receipts, purchaseId)
		while #receipts > MAX_RECEIPTS do
			table.remove(receipts, 1)
		end
		current.receipts = receipts
		current.kts += kts
		result = "granted"
		return current
	end)
	if not ok then
		return "failed"
	end
	if result == "granted" and wallet then
		print(`[Wallet] {userId} bought {kts} KTs (purchase {purchaseId})`)
		changed(userId, wallet)
	end
	return result
end

function WalletService.start()
	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	CrossServer.subscribe(CHANGED_TOPIC, function(data)
		if type(data.userId) == "number" and Players:GetPlayerByUserId(data.userId) then
			refresh(data.userId)
		end
	end)
end

return WalletService
