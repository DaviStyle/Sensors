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
local BusinessUI = require(script.Parent.BusinessUI)
local LandAccessUI = require(script.Parent.LandAccessUI)
local LandPicker = require(script.Parent.LandPicker)
local RewardPrompt = require(script.Parent.RewardPrompt)

-- Only one tool open at a time
task.spawn(LandPicker.start, {
	onOpen = function()
		BuildTool.close()
		LandAccessUI.close()
		BusinessUI.close()
	end,
})
task.spawn(BuildTool.start, {
	onOpen = function()
		LandPicker.close()
		LandAccessUI.close()
		BusinessUI.close()
	end,
})
task.spawn(LandAccessUI.start, {
	onOpen = function()
		LandPicker.close()
		BuildTool.close()
		BusinessUI.close()
	end,
})
task.spawn(BusinessUI.start, {
	onOpen = function()
		LandPicker.close()
		BuildTool.close()
		LandAccessUI.close()
	end,
})
task.spawn(RewardPrompt.start)
