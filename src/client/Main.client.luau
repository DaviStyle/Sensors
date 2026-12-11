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

local BuildTool = require(script.Parent.BuildTool)
local LandPicker = require(script.Parent.LandPicker)
local RewardPrompt = require(script.Parent.RewardPrompt)

-- Only one tool open at a time
task.spawn(LandPicker.start, { onOpen = BuildTool.close })
task.spawn(BuildTool.start, { onOpen = LandPicker.close })
task.spawn(RewardPrompt.start)
