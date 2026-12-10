--[[
	Server bootstrap
	Runs once when a server starts. Lives in ServerScriptService.Server.Main.
	Game systems (land, building, economy) will be started from here as they are added.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local CityBuilder = require(script.Parent.City.CityBuilder)

CityBuilder.build()
print(`[{Config.GAME_NAME}] City built: {LandGrid.CELLS_X} x {LandGrid.CELLS_Z} squares of land for sale`)

print(`[{Config.GAME_NAME}] Server started (v{Config.VERSION})`)

Players.PlayerAdded:Connect(function(player)
	print(`[{Config.GAME_NAME}] {player.Name} joined`)
end)
