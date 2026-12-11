--[[
	AvatarUI
	The "Avatar store" tool in the menu: pick a shirt and trousers colour, and buy hats with KTs.
	Lives in StarterPlayer.StarterPlayerScripts.Client.AvatarUI. The server side is
	ServerScriptService.Server.Avatar.AvatarService.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local Config = require(ReplicatedStorage.Shared.Config)

local Hud = require(script.Parent.Hud)

local AvatarUI = {}

local PANEL = Color3.fromRGB(25, 28, 34)
local OFF = Color3.fromRGB(55, 60, 72)
local GREEN = Color3.fromRGB(46, 160, 90)
local BLUE = Color3.fromRGB(70, 110, 200)
local SETTINGS = Config.Avatar
local HAT_ICONS = { Cap = "🧢", Shades = "🕶️", Headphones = "🎧", TopHat = "🎩", Crown = "👑" }

local player = Players.LocalPlayer
local openButton: TextButton
local panel: Frame
local statusLabel: TextLabel
local isOpen = false
local isBusy = false
local onOpen: (() -> ())? = nil
local shirt = SETTINGS.COLORS[11]
local pants = SETTINGS.COLORS[2]
local shirtSwatches: { [number]: TextButton } = {}
local pantsSwatches: { [number]: TextButton } = {}
local hatButtons: { [string]: TextButton } = {}
local owned: { [string]: boolean } = {}
local wearing: string? = nil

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

local function setStatus(text: string, good: boolean?)
	statusLabel.Text = text
	statusLabel.TextColor3 = if good == false
		then Color3.fromRGB(255, 140, 130)
		elseif good then Color3.fromRGB(140, 230, 150)
		else Color3.fromRGB(200, 205, 215)
end

local function remote(name: string): RemoteFunction?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local r = remotes and remotes:FindFirstChild(name)
	return if r and r:IsA("RemoteFunction") then r else nil
end

local function refreshSwatches()
	for index, swatch in shirtSwatches do
		(swatch:FindFirstChildOfClass("UIStroke") :: UIStroke).Enabled = index == shirt
	end
	for index, swatch in pantsSwatches do
		(swatch:FindFirstChildOfClass("UIStroke") :: UIStroke).Enabled = index == pants
	end
end

local function refreshHats()
	for _, hat in SETTINGS.HATS do
		local b = hatButtons[hat.id]
		local icon = HAT_ICONS[hat.id] or "🎩"
		if wearing == hat.id then
			b.Text = `{icon} {hat.name}\nTake off`
			b.BackgroundColor3 = BLUE
		elseif owned[hat.id] then
			b.Text = `{icon} {hat.name}\nWear`
			b.BackgroundColor3 = OFF
		else
			b.Text = `{icon} {hat.name}\n{hat.price} KTs`
			b.BackgroundColor3 = OFF
		end
	end
end

local function loadState()
	local r = remote("AvatarState")
	if not r then
		return
	end
	local ok, info = pcall(function()
		return (r :: RemoteFunction):InvokeServer()
	end)
	if ok and type(info) == "table" then
		owned = info.owned or {}
		wearing = info.hat
		shirt = info.shirt or shirt
		pants = info.pants or pants
		refreshSwatches()
		refreshHats()
	end
end

local function call(name: string, ...: any)
	local r = remote(name)
	if isBusy or not r then
		return
	end
	isBusy = true
	setStatus("Please wait...")
	local ok, message = Hud.invoke(r :: RemoteFunction, ...)
	isBusy = false
	setStatus(message or "Something went wrong. Try again.", ok == true)
	loadState()
end

local function swatchRow(parent: Instance, order: number, list: { [number]: TextButton }, pick: (number) -> ())
	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, 24)
	row.AutomaticSize = Enum.AutomaticSize.Y
	row.BackgroundTransparency = 1
	row.Parent = parent
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(22, 22)
	grid.CellPadding = UDim2.fromOffset(5, 5)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = row
	for i, index in SETTINGS.COLORS do
		local swatch = Instance.new("TextButton")
		swatch.LayoutOrder = i
		swatch.Text = ""
		swatch.BackgroundColor3 = BuildCatalog.COLORS[index].color
		swatch.Parent = row
		corner(swatch, 11)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Color3.new(1, 1, 1)
		stroke.Thickness = 2
		stroke.Parent = swatch
		swatch.Activated:Connect(function()
			pick(index)
			refreshSwatches()
		end)
		list[index] = swatch
	end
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
		setStatus("Bought KTs and earned KTs both work here.")
		task.spawn(loadState)
	end
end

function AvatarUI.close()
	if isOpen then
		setOpen(false)
	end
end

function AvatarUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen

	local gui = Instance.new("ScreenGui")
	gui.Name = "AvatarStore"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	openButton = Instance.new("TextButton")
	openButton.Name = "AvatarButton"
	openButton.BackgroundColor3 = Color3.fromRGB(170, 90, 200)
	openButton.Text = "Avatar store"
	openButton.Parent = gui
	Hud.menuItem(openButton, 7, "👕", "Clothes colours and hats")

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
	layout.Padding = UDim.new(0, 7)
	layout.Parent = panel
	Hud.placePanel(panel, 300)

	label("Avatar store", panel, 1, 20, true)
	label("Shirt", panel, 2, 13, true)
	swatchRow(panel, 3, shirtSwatches, function(index)
		shirt = index
	end)
	label("Trousers", panel, 4, 13, true)
	swatchRow(panel, 5, pantsSwatches, function(index)
		pants = index
	end)
	local wear = button("Wear", `👕  Put on this outfit  ·  {SETTINGS.OUTFIT_PRICE} KTs`, panel, 6, GREEN)
	wear.Activated:Connect(function()
		call("SetOutfit", shirt, pants)
	end)
	local own = button("OwnClothes", "My own clothes", panel, 7)
	own.Size = UDim2.new(1, 0, 0, 32)
	own.TextSize = 14
	own.Activated:Connect(function()
		call("OwnClothes")
	end)
	label("Hats (buy once, keep forever)", panel, 8, 13, true)
	local hats = Instance.new("Frame")
	hats.Name = "Hats"
	hats.LayoutOrder = 9
	hats.Size = UDim2.fromScale(1, 0)
	hats.AutomaticSize = Enum.AutomaticSize.Y
	hats.BackgroundTransparency = 1
	hats.Parent = panel
	local hatGrid = Instance.new("UIGridLayout")
	hatGrid.CellSize = UDim2.new(0.5, -3, 0, 40)
	hatGrid.CellPadding = UDim2.fromOffset(6, 6)
	hatGrid.SortOrder = Enum.SortOrder.LayoutOrder
	hatGrid.Parent = hats
	for i, hat in SETTINGS.HATS do
		local b = button(hat.id, "", hats, i)
		b.TextSize = 13
		b.Activated:Connect(function()
			if wearing == hat.id then
				call("TakeOffHat")
			else
				call("BuyHat", hat.id)
			end
		end)
		hatButtons[hat.id] = b
	end
	statusLabel = label("", panel, 20, 13)
	refreshSwatches()
	refreshHats()

	openButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)
end

return AvatarUI
