--[[
	DayNight
	Moves the sun through the day and switches lamps on at night. Lives in
	ServerScriptService.Server.City.DayNight. The timings are in Config.DayNight.

	Any part tagged "NightLight" (street lamps, building lamps, street light pieces) glows and has
	its light switched on at night, and goes plain with its light off in the day. Parts tagged later
	(for example a building placed at night) get the right state straight away.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local DayNight = {}

local TAG = "NightLight"
local SETTINGS = Config.DayNight

local lightsOn: boolean? = nil

local DAY_AMBIENT = Color3.fromRGB(140, 140, 140)
local NIGHT_AMBIENT = Color3.fromRGB(70, 75, 100)

local function isNight(hour: number): boolean
	return hour >= SETTINGS.LIGHTS_ON or hour < SETTINGS.LIGHTS_OFF
end

local function setLamp(part: Instance, on: boolean)
	if not part:IsA("BasePart") then
		return
	end
	part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	for _, child in part:GetChildren() do
		if child:IsA("Light") then
			child.Enabled = on
		end
	end
end

local function setAll(on: boolean)
	lightsOn = on
	for _, part in CollectionService:GetTagged(TAG) do
		setLamp(part, on)
	end
end

-- How dark it is, from 0 (midday) to 1 (midnight), changing smoothly around sunrise and sunset.
local function darkness(hour: number): number
	local fromNoon = math.abs(hour - 12) -- 0 at noon, 12 at midnight
	return math.clamp((fromNoon - 5) / 2, 0, 1) -- dark from about 7 pm to 5 am
end

function DayNight.start()
	Lighting.ClockTime = SETTINGS.START_HOUR
	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(part)
		if lightsOn ~= nil then
			setLamp(part, lightsOn)
		end
	end)
	setAll(isNight(Lighting.ClockTime))

	RunService.Heartbeat:Connect(function(dt)
		local hour = Lighting.ClockTime
		local isDay = hour >= 6 and hour < 18
		local minutes = if isDay then SETTINGS.DAY_MINUTES else SETTINGS.NIGHT_MINUTES
		local hoursPerSecond = 12 / (minutes * 60)
		Lighting.ClockTime = (hour + dt * hoursPerSecond) % 24
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local hour = Lighting.ClockTime
			Lighting.OutdoorAmbient = DAY_AMBIENT:Lerp(NIGHT_AMBIENT, darkness(hour))
			local night = isNight(hour)
			if night ~= lightsOn then
				setAll(night)
			end
		end
	end)
end

return DayNight
