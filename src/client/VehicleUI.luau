--[[
	VehicleUI
	The "Vehicles" tool in the menu: pick a car or a bike and a colour, and it appears next to you.
	Lives in StarterPlayer.StarterPlayerScripts.Client.VehicleUI. The server side is
	ServerScriptService.Server.Vehicles.VehicleService; driving is VehicleDrive.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local Config = require(ReplicatedStorage.Shared.Config)

local Hud = require(script.Parent.Hud)

local VehicleUI = {}

local PANEL = Color3.fromRGB(25, 28, 34)
local OFF = Color3.fromRGB(55, 60, 72)
local PICKED = Color3.fromRGB(70, 110, 200)
local ICONS = { Car = "🚗", Bike = "🏍️", Plane = "✈️" }
local SWATCHES = { 8, 3, 5, 6, 7, 9, 13, 15, 1, 11 } -- colours from BuildCatalog.COLORS

local player = Players.LocalPlayer
local openButton: TextButton
local panel: Frame
local statusLabel: TextLabel
local isOpen = false
local isBusy = false
local onOpen: (() -> ())? = nil
local colorIndex = 8
local swatchButtons: { [number]: TextButton } = {}

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function button(name: string, text: string, parent: Instance, order: number, color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.LayoutOrder = order
	b.Size = UDim2.new(1, 0, 0, 40)
	b.BackgroundColor3 = color or OFF
	b.Font = Enum.Font.GothamBold
	b.TextSize = 16
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.Parent = parent
	corner(b, 10)
	return b
end

local function label(text: string, parent: Instance, order: number, size: number, bold: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = order
	l.Size = UDim2.fromScale(1, 0)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.BackgroundTransparency = 1
	l.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
	l.TextSize = size
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextColor3 = if bold then Color3.new(1, 1, 1) else Color3.fromRGB(200, 205, 215)
	l.Text = text
	l.Parent = parent
	return l
end

local function refreshSwatches()
	for index, swatch in swatchButtons do
		local stroke = swatch:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Enabled = index == colorIndex
		end
	end
end

local function setStatus(text: string, good: boolean?)
	statusLabel.Text = text
	statusLabel.TextColor3 = if good == false
		then Color3.fromRGB(255, 140, 130)
		elseif good then Color3.fromRGB(140, 230, 150)
		else Color3.fromRGB(200, 205, 215)
end

local function ask(remoteName: string, ...: any)
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild(remoteName)
	if isBusy or not remote then
		return
	end
	isBusy = true
	setStatus("Please wait...")
	local ok, message = Hud.invoke(remote :: RemoteFunction, ...)
	isBusy = false
	setStatus(message or "Something went wrong. Try again.", ok == true)
end

local function setOpen(open: boolean)
	if open and onOpen then
		onOpen()
	end
	isOpen = open
	panel.Visible = open
	Hud.setToolOpen(openButton, open, function()
		setOpen(false)
	end)
	if open then
		setStatus("Pick one and it appears next to you. Walk up and press E to drive.")
	end
end

function VehicleUI.close()
	if isOpen then
		setOpen(false)
	end
end

function VehicleUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen

	local gui = Instance.new("ScreenGui")
	gui.Name = "Vehicles"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	openButton = Instance.new("TextButton")
	openButton.Name = "VehiclesButton"
	openButton.BackgroundColor3 = Color3.fromRGB(200, 70, 70)
	openButton.Text = "Vehicles"
	openButton.Parent = gui
	Hud.menuItem(openButton, 5, "🚗", "Take out a car, a bike or a plane")

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.05
	panel.Visible = false
	panel.Parent = gui
	corner(panel, 12)
	local padding = Instance.new("UIPadding")
	for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(padding :: any)[side] = UDim.new(0, 10)
	end
	padding.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.Parent = panel
	Hud.placePanel(panel, 260)

	label("Vehicles", panel, 1, 20, true)
	label("Colour", panel, 2, 13)
	local swatches = Instance.new("Frame")
	swatches.LayoutOrder = 3
	swatches.Size = UDim2.new(1, 0, 0, 24)
	swatches.AutomaticSize = Enum.AutomaticSize.Y
	swatches.BackgroundTransparency = 1
	swatches.Parent = panel
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(20, 20)
	grid.CellPadding = UDim2.fromOffset(4, 4)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = swatches
	for order, index in SWATCHES do
		local swatch = Instance.new("TextButton")
		swatch.LayoutOrder = order
		swatch.Text = ""
		swatch.BackgroundColor3 = BuildCatalog.COLORS[index].color
		swatch.Parent = swatches
		corner(swatch, 10)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Color3.new(1, 1, 1)
		stroke.Thickness = 2
		stroke.Parent = swatch
		swatch.Activated:Connect(function()
			colorIndex = index
			refreshSwatches()
		end)
		swatchButtons[index] = swatch
	end
	refreshSwatches()

	for order, kind in Config.Vehicles.ORDER do
		local info = Config.Vehicles[kind]
		local b =
			button(kind, `{ICONS[kind] or "🚗"}  Take out a {string.lower(info.name)}`, panel, 3 + order, PICKED)
		b.Activated:Connect(function()
			ask("SpawnVehicle", kind, colorIndex)
		end)
	end
	local away = button("PutAway", "Put it away", panel, 10)
	away.Activated:Connect(function()
		ask("PutAwayVehicle")
	end)
	statusLabel = label("", panel, 11, 13)
	label("Drive with W A S D. Planes: R goes up, F goes down. Space gets out.", panel, 12, 12)

	openButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)
end

return VehicleUI
