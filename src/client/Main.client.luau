--[[
	Client bootstrap
	Runs on each player's device. Lives in StarterPlayer.StarterPlayerScripts.Client.Main.
	Client systems (UI, camera, input) will be started from here as they are added.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

print(`[{Config.GAME_NAME}] Client started for {Players.LocalPlayer.Name}`)

local WalletHud = require(script.Parent.WalletHud)
WalletHud.start()

local LandPicker = require(script.Parent.LandPicker)
LandPicker.start()
