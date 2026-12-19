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

local AvatarUI = require(script.Parent.AvatarUI)
local BuildTool = require(script.Parent.BuildTool)
local BusinessUI = require(script.Parent.BusinessUI)
local CodeUI = require(script.Parent.CodeUI)
local LandAccessUI = require(script.Parent.LandAccessUI)
local EarnUI = require(script.Parent.EarnUI)
local FoodUI = require(script.Parent.FoodUI)
local InviteUI = require(script.Parent.InviteUI)
local KTShopUI = require(script.Parent.KTShopUI)
local LandPicker = require(script.Parent.LandPicker)
local RewardPrompt = require(script.Parent.RewardPrompt)
local VehicleDrive = require(script.Parent.VehicleDrive)
local VehicleUI = require(script.Parent.VehicleUI)

-- Only one tool open at a time: opening any of them closes the rest
local tools = { LandPicker, BuildTool, LandAccessUI, BusinessUI, VehicleUI, EarnUI, AvatarUI, KTShopUI, FoodUI, CodeUI }
for _, tool in tools do
	task.spawn(tool.start, {
		onOpen = function()
			for _, other in tools do
				if other ~= tool then
					other.close()
				end
			end
		end,
	})
end
task.spawn(InviteUI.start)
task.spawn(VehicleDrive.start)
task.spawn(RewardPrompt.start)
