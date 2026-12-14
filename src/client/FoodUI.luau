--[[
	FoodUI
	The hunger bar (under the wallet, top right) and the "Food" tool in the menu: what's in your
	food bag, eating, the market (buy bread, sell food) and buying farm animals.
	Lives in StarterPlayer.StarterPlayerScripts.Client.FoodUI. The server side is
	ServerScriptService.Server.Food (FoodService and AnimalService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)

local Hud = require(script.Parent.Hud)

local FoodUI = {}

local PANEL = Color3.fromRGB(25, 28, 34)
local OFF = Color3.fromRGB(55, 60, 72)
local GREEN = Color3.fromRGB(46, 160, 90)
local GOLD = Color3.fromRGB(200, 150, 40)
local SETTINGS = Config.Food

local player = Players.LocalPlayer
local openButton: TextButton
local panel: ScrollingFrame
local bagList: Frame
local bagTitle: TextLabel
local hungerText: TextLabel
local statusLabel: TextLabel
local noticeLabel: TextLabel
local isOpen = false
local isBusy = false
local onOpen: (() -> ())? = nil
local noticeToken = 0

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function button(name: string, text: string, parent: Instance, order: number, color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.LayoutOrder = order
	b.Size = UDim2.new(1, 0, 0, 36)
	b.BackgroundColor3 = color or OFF
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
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

-- A short message at the top of the screen that fades away.
local function notice(text: string)
	noticeToken += 1
	local token = noticeToken
	noticeLabel.Text = text
	noticeLabel.Visible = true
	noticeLabel.TextTransparency = 0
	noticeLabel.BackgroundTransparency = 0.2
	task.delay(3.5, function()
		if token == noticeToken then
			TweenService:Create(noticeLabel, TweenInfo.new(0.6), { TextTransparency = 1, BackgroundTransparency = 1 })
				:Play()
		end
	end)
end

local function remote(name: string): RemoteFunction?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local r = remotes and remotes:FindFirstChild(name)
	return if r and r:IsA("RemoteFunction") then r else nil
end

local function call(name: string, value: any)
	local r = remote(name)
	if isBusy or not r then
		return
	end
	isBusy = true
	setStatus("Please wait...")
	local ok, message = Hud.invoke(r :: RemoteFunction, value)
	isBusy = false
	setStatus(message or "Something went wrong. Try again.", ok == true)
end

local function hunger(): number
	return player:GetAttribute("Hunger") or SETTINGS.MAX_HUNGER
end

-- One row per kind of food in the bag: name and count, then Eat and Sell.
local function refreshBag()
	if not bagList then
		return
	end
	for _, child in bagList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local total = 0
	for i, item in SETTINGS.ITEMS do
		local count = player:GetAttribute(`Food_{item.id}`) or 0
		total += count
		if count > 0 then
			local row = Instance.new("Frame")
			row.Name = item.id
			row.LayoutOrder = i
			row.Size = UDim2.new(1, 0, 0, 34)
			row.BackgroundTransparency = 1
			row.Parent = bagList
			local name = Instance.new("TextLabel")
			name.BackgroundTransparency = 1
			name.Size = UDim2.new(1, -170, 1, 0)
			name.Font = Enum.Font.GothamBold
			name.TextSize = 14
			name.TextColor3 = Color3.new(1, 1, 1)
			name.TextXAlignment = Enum.TextXAlignment.Left
			name.Text = `{item.icon} {item.name} × {count}`
			name.Parent = row
			if item.fill > 0 then
				local eat = button("Eat", "Eat", row, 1, GREEN)
				eat.AnchorPoint = Vector2.new(1, 0)
				eat.Position = UDim2.new(1, if item.sell then -96 else 0, 0, 0)
				eat.Size = UDim2.fromOffset(64, 34)
				eat.Activated:Connect(function()
					call("FoodEat", item.id)
				end)
			end
			if item.sell then
				local sell = button("Sell", `Sell {count * item.sell}`, row, 2, GOLD)
				sell.AnchorPoint = Vector2.new(1, 0)
				sell.Position = UDim2.fromScale(1, 0)
				sell.Size = UDim2.fromOffset(90, 34)
				sell.TextSize = 13
				sell.Activated:Connect(function()
					call("FoodSell", item.id)
				end)
			end
		end
	end
	if total == 0 then
		label("Your bag is empty. Buy bread at the market, catch wild animals, or keep farm animals.", bagList, 1, 13)
	end
	bagTitle.Text = `Your food bag ({total}/{SETTINGS.BAG_LIMIT})`
	hungerText.Text = `Hunger: {hunger()} / {SETTINGS.MAX_HUNGER}  ·  Sell only at the market`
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
		setStatus("Food fills your hunger bar. An empty stomach slowly hurts.")
		refreshBag()
	end
end

function FoodUI.close()
	if isOpen then
		setOpen(false)
	end
end

-- The hunger bar under the wallet.
local function buildBar()
	local gui = Instance.new("ScreenGui")
	gui.Name = "HungerBar"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	local frame = Instance.new("Frame")
	frame.Name = "Bar"
	frame.AnchorPoint = Vector2.new(1, 0)
	frame.Position = UDim2.new(1, -12, 0, 58)
	frame.Size = UDim2.fromOffset(200, 20)
	frame.BackgroundColor3 = PANEL
	frame.BackgroundTransparency = 0.15
	frame.Parent = gui
	corner(frame, 10)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Position = UDim2.fromOffset(2, 2)
	fill.BorderSizePixel = 0
	fill.Parent = frame
	corner(fill, 8)
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamBold
	text.TextSize = 12
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextStrokeTransparency = 0.6
	text.Parent = frame

	local function update()
		local value = hunger()
		local share = math.clamp(value / SETTINGS.MAX_HUNGER, 0, 1)
		fill.Size = UDim2.new(share, -4 * share, 1, -4)
		fill.BackgroundColor3 = if value <= SETTINGS.HUNGRY_AT
			then Color3.fromRGB(210, 70, 60)
			elseif value <= 50 then Color3.fromRGB(220, 170, 50)
			else Color3.fromRGB(80, 180, 90)
		text.Text = if value <= 0
			then "🍖 Starving! Eat something"
			elseif value <= SETTINGS.HUNGRY_AT then `🍖 Hungry  {value}%`
			else `🍖 Food  {value}%`
		refreshBag()
	end
	player:GetAttributeChangedSignal("Hunger"):Connect(update)
	update()
end

function FoodUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen
	buildBar()

	local gui = Instance.new("ScreenGui")
	gui.Name = "FoodMenu"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	noticeLabel = Instance.new("TextLabel")
	noticeLabel.Name = "FoodNotice"
	noticeLabel.AnchorPoint = Vector2.new(0.5, 0)
	noticeLabel.Position = UDim2.new(0.5, 0, 0, 96)
	noticeLabel.Size = UDim2.fromOffset(0, 34)
	noticeLabel.AutomaticSize = Enum.AutomaticSize.X
	noticeLabel.BackgroundColor3 = PANEL
	noticeLabel.Font = Enum.Font.GothamBold
	noticeLabel.TextSize = 15
	noticeLabel.TextColor3 = Color3.new(1, 1, 1)
	noticeLabel.Visible = false
	noticeLabel.Parent = gui
	corner(noticeLabel, 10)
	local noticePad = Instance.new("UIPadding")
	noticePad.PaddingLeft = UDim.new(0, 14)
	noticePad.PaddingRight = UDim.new(0, 14)
	noticePad.Parent = noticeLabel

	openButton = Instance.new("TextButton")
	openButton.Name = "FoodButton"
	openButton.BackgroundColor3 = Color3.fromRGB(200, 120, 50)
	openButton.Text = "Food"
	openButton.Parent = gui
	Hud.menuItem(openButton, 9, "🍖", "Eat, market, farm animals")

	panel = Instance.new("ScrollingFrame")
	panel.Name = "Panel"
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.05
	panel.BorderSizePixel = 0
	panel.ScrollBarThickness = 5
	panel.CanvasSize = UDim2.new()
	panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
	panel.Visible = false
	panel.Parent = gui
	corner(panel, 12)
	local padding = Instance.new("UIPadding")
	for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(padding :: any)[side] = UDim.new(0, 10)
	end
	padding.PaddingRight = UDim.new(0, 14)
	padding.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 7)
	layout.Parent = panel
	Hud.placePanel(panel, 320)

	label("Food", panel, 1, 20, true)
	hungerText = label("", panel, 2, 13)
	bagTitle = label("Your food bag", panel, 3, 14, true)
	bagList = Instance.new("Frame")
	bagList.Name = "Bag"
	bagList.LayoutOrder = 4
	bagList.Size = UDim2.fromScale(1, 0)
	bagList.AutomaticSize = Enum.AutomaticSize.Y
	bagList.BackgroundTransparency = 1
	bagList.Parent = panel
	local bagLayout = Instance.new("UIListLayout")
	bagLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bagLayout.Padding = UDim.new(0, 5)
	bagLayout.Parent = bagList

	label("Market (the stall in the plaza)", panel, 5, 14, true)
	for _, item in SETTINGS.ITEMS do
		if item.buy then
			local b =
				button(`Buy{item.id}`, `{item.icon}  Buy {item.name:lower()}  ·  {item.buy} KTs`, panel, 6, GREEN)
			b.Activated:Connect(function()
				call("FoodBuy", item.id)
			end)
		end
	end
	label("Snacks 🥪 are sold at players' shops too.", panel, 7, 12)

	label(`Farm animals (stand on your own land, up to {SETTINGS.MAX_FARM_ANIMALS})`, panel, 8, 14, true)
	for i, info in SETTINGS.FARM do
		local makes = ""
		for _, item in SETTINGS.ITEMS do
			if item.id == info.makes then
				makes = `{item.icon} {item.name:lower()}`
			end
		end
		local b = button(`Farm{info.id}`, `{info.icon} {info.name} · {info.price} KTs · makes {makes}`, panel, 8 + i)
		b.TextSize = 13
		b.Activated:Connect(function()
			call("FarmBuy", info.id)
		end)
	end
	label(
		"🐇 Wild rabbits, deer and boars live on the land nobody owns. Walk up and hold E to catch one for meat.",
		panel,
		20,
		12
	)
	statusLabel = label("", panel, 30, 13)

	for _, item in SETTINGS.ITEMS do
		player:GetAttributeChangedSignal(`Food_{item.id}`):Connect(refreshBag)
	end
	refreshBag()

	openButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local event = remotes:WaitForChild("FoodEvent") :: RemoteEvent
	event.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Notice" and type(data) == "string" then
			notice(data)
		elseif kind == "OpenMarket" and not isOpen then
			setOpen(true)
		end
	end)
end

return FoodUI
