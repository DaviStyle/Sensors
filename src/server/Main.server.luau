--[[
	Server bootstrap
	Runs once when a server starts. Lives in ServerScriptService.Server.Main.
	Game systems (land, building, economy) are started from here.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local AnimalService = require(script.Parent.Food.AnimalService)
local AvatarService = require(script.Parent.Avatar.AvatarService)
local BadgeAwards = require(script.Parent.Social.BadgeAwards)
local BuildService = require(script.Parent.Building.BuildService)
local BusinessService = require(script.Parent.Economy.BusinessService)
local CodeService = require(script.Parent.Economy.CodeService)
local CityBuilder = require(script.Parent.City.CityBuilder)
local DesignService = require(script.Parent.Building.DesignService)
local DayNight = require(script.Parent.City.DayNight)
local EarnService = require(script.Parent.Economy.EarnService)
local FoodService = require(script.Parent.Food.FoodService)
local Graphics = require(script.Parent.City.Graphics)
local KTShop = require(script.Parent.Economy.KTShop)
local LandAccess = require(script.Parent.Land.LandAccess)
local LandService = require(script.Parent.Land.LandService)
local Store = require(script.Parent.Data.Store)
local VehicleService = require(script.Parent.Vehicles.VehicleService)
local WalletService = require(script.Parent.Economy.WalletService)

CityBuilder.build()
print(`[{Config.GAME_NAME}] City built: {#LandGrid.landBlocks()} areas of land for sale`)

Players.PlayerAdded:Connect(function(player)
	print(`[{Config.GAME_NAME}] {player.Name} joined`)
end)

Store.init()
WalletService.start()
LandService.start()
KTShop.start()
CodeService.start()
EarnService.start()
DayNight.start()
Graphics.start()
AvatarService.start()
FoodService.start()
AnimalService.start()
LandAccess.start()
BuildService.start()
DesignService.start()
BusinessService.start()
VehicleService.start()
BadgeAwards.start()

print(`[{Config.GAME_NAME}] Server started (v{Config.VERSION})`)
