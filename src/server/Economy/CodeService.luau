--[[
	CodeService
	Redeem codes for creators who promote the game. Lives in
	ServerScriptService.Server.Economy.CodeService. The codes are listed in Config.Codes.

	- A player types a code in the menu ("Redeem code") and gets its free KTs, once per code.
	- The first creator code a player uses becomes their creator code. Every Robux purchase they
	  make after that is counted for that code (KTShop calls recordPurchase), so a creator's
	  revenue share can be worked out from real numbers.
	- Numbers are saved per code in the "CodeStats_v1" store: how many players used it, how many
	  picked it as their creator code, and the Robux they spent, in total and per month (UTC).
	- The game owner (or anyone testing in Studio) can see those numbers in the same menu panel.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Store = require(script.Parent.Parent.Data.Store)
local WalletService = require(script.Parent.WalletService)

local CodeService = {}

local STATS = "CodeStats_v1"
local MAX_CODE_LENGTH = 30

type CodeInfo = { code: string, kts: number, creator: string | boolean, active: boolean }

export type MonthStats = { purchases: number, robux: number }
export type CodeStats = {
	redeemed: number, -- players who used the code
	signups: number, -- players for whom it became their creator code
	purchases: number, -- Robux purchases by those players
	robux: number, -- Robux they spent, all time
	months: { [string]: MonthStats }, -- the same, per month, keyed "2026-12"
}

local lastTry: { [Player]: number } = {}

-- Codes by their upper-case text
local function findCode(text: string): CodeInfo?
	for _, info in Config.Codes.LIST do
		if string.upper(info.code) == text then
			return info :: CodeInfo
		end
	end
	return nil
end

local function isCreatorCode(info: CodeInfo): boolean
	return info.creator ~= false and info.creator ~= nil
end

local function newStats(): CodeStats
	return { redeemed = 0, signups = 0, purchases = 0, robux = 0, months = {} }
end

local function monthKey(): string
	-- Roblox's os.date only gives tables, so the "2026-12" text is built by hand
	local now = os.date("!*t", os.time()) :: any
	return string.format("%04d-%02d", now.year, now.month)
end

local function bumpStats(code: string, change: (CodeStats) -> ())
	local ok = Store.update(STATS, code, function(old)
		local stats: CodeStats = old or newStats()
		stats.months = stats.months or {}
		change(stats)
		return stats
	end)
	if not ok then
		warn(`[Codes] Couldn't save the numbers for code {code}`)
	end
end

-- The game's owner, or anyone in Studio, may see every code's numbers.
local function canSeeReport(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	local ok, rank = pcall(function()
		return player:GetRankInGroup(game.CreatorId)
	end)
	return ok and rank == 255
end

local function redeem(player: Player, typed: any): (boolean, string)
	if type(typed) ~= "string" then
		return false, "Type a code first."
	end
	local now = os.clock()
	if now - (lastTry[player] or -math.huge) < Config.Codes.ATTEMPT_COOLDOWN then
		return false, "Wait a moment before trying again."
	end
	lastTry[player] = now

	local text = string.upper((string.gsub(string.sub(typed, 1, MAX_CODE_LENGTH * 2), "%s", "")))
	if text == "" then
		return false, "Type a code first."
	end
	if #text > MAX_CODE_LENGTH then
		return false, "That code doesn't exist. Check the spelling."
	end
	local info = findCode(text)
	if not info then
		return false, "That code doesn't exist. Check the spelling."
	end
	if not info.active then
		return false, "That code has ended."
	end

	local code = string.upper(info.code)
	local result, becameCreator = WalletService.redeemCode(player.UserId, code, info.kts, isCreatorCode(info))
	if result == "already" then
		return false, "You've already used this code."
	elseif result ~= "granted" then
		return false, "Couldn't use the code right now. Try again in a moment."
	end

	task.spawn(bumpStats, code, function(stats)
		stats.redeemed += 1
		if becameCreator then
			stats.signups += 1
		end
	end)
	local thanks = if isCreatorCode(info) and type(info.creator) == "string"
		then ` Thanks for supporting {info.creator}!`
		else ""
	return true, `Code used! {info.kts} KTs added to your wallet.{thanks}`
end

local function report(player: Player): any
	if not canSeeReport(player) then
		return nil
	end
	local month = monthKey()
	local rows = {}
	for _, info in Config.Codes.LIST do
		local code = string.upper(info.code)
		local ok, saved = Store.get(STATS, code)
		local stats: CodeStats = (ok and saved) or newStats()
		local thisMonth = stats.months and stats.months[month]
		table.insert(rows, {
			code = code,
			creator = if type(info.creator) == "string" then info.creator else nil,
			active = info.active,
			redeemed = stats.redeemed,
			signups = stats.signups,
			robux = stats.robux,
			monthRobux = if thisMonth then thisMonth.robux else 0,
		})
	end
	return { month = month, rows = rows }
end

--[[
	Count a Robux purchase for the buyer's creator code, if they have one. KTShop calls this once
	for each purchase it pays out.
]]
function CodeService.recordPurchase(userId: number, robux: number)
	local code = WalletService.creatorCodeOf(userId)
	if not code then
		return
	end
	local month = monthKey()
	bumpStats(code, function(stats)
		stats.purchases += 1
		stats.robux += robux
		local m = stats.months[month] or { purchases = 0, robux = 0 }
		m.purchases += 1
		m.robux += robux
		stats.months[month] = m
	end)
	print(`[Codes] {userId} spent {robux} Robux, counted for code {code}`)
end

function CodeService.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local redeemRemote = Instance.new("RemoteFunction")
	redeemRemote.Name = "RedeemCode"
	redeemRemote.Parent = remotes
	local reportRemote = Instance.new("RemoteFunction")
	reportRemote.Name = "CodeReport"
	reportRemote.Parent = remotes

	local busy: { [Player]: boolean } = {}
	redeemRemote.OnServerInvoke = function(player, typed)
		if busy[player] then
			return false, "Please wait..."
		end
		busy[player] = true
		local ok, good, message = pcall(redeem, player, typed)
		busy[player] = nil
		if not ok then
			warn(`[Codes] {good}`)
			return false, "Something went wrong. Try again."
		end
		return good, message
	end
	reportRemote.OnServerInvoke = function(player)
		local ok, result = pcall(report, player)
		return if ok then result else nil
	end

	Players.PlayerRemoving:Connect(function(player)
		lastTry[player] = nil
		busy[player] = nil
	end)
end

return CodeService
