--[[
	Server bootstrap
	Runs once when a server starts. Lives in ServerScriptService.Server.Main.
	Game systems (land, building, economy) will be started from here as they are added.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

print(`[{Config.GAME_NAME}] Server started (v{Config.VERSION})`)

Players.PlayerAdded:Connect(function(player)
	print(`[{Config.GAME_NAME}] {player.Name} joined`)
end)
