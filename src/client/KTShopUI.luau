--[[
	KTShopUI
	The "Get KTs" tool in the menu: packs of KTs players can buy with Robux.
	Lives in StarterPlayer.StarterPlayerScripts.Client.KTShopUI. The server side is
	ServerScriptService.Server.Economy.KTShop, which pays the KTs out once Roblox confirms the payment.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Hud = require(script.Parent.Hud)

local KTShopUI = {}

local PANEL = Color3.fromRGB(25, 28, 34)
local OFF = Color3.fromRGB(55, 60, 72)
local GOLD = Color3.fromRGB(255, 205, 90)
local BUY = Color3.fromRGB(46, 160, 90)

type Pack = { productId: number, name: string, kts: number, robux: number }

local player = Players.LocalPlayer
local openButton: TextButton
local panel: Frame
local list: Frame
local statusLabel: TextLabel
local isOpen = false
local onOpen: (() -> ())? = nil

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

local function packRow(pack: Pack, order: number)
	local row = button(`Pack{order}`, "", list, order, OFF)
	row.Size = UDim2.new(1, 0, 0, 46)
	local amount = Instance.new("TextLabel")
	amount.BackgroundTransparency = 1
	amount.Position = UDim2.fromOffset(12, 0)
	amount.Size = UDim2.new(1, -110, 1, 0)
	amount.Font = Enum.Font.GothamBold
	amount.TextSize = 17
	amount.TextColor3 = GOLD
	amount.TextXAlignment = Enum.TextXAlignment.Left
	amount.Text = `💰 {pack.name}`
	amount.Parent = row
	local price = Instance.new("TextLabel")
	price.AnchorPoint = Vector2.new(1, 0.5)
	price.Position = UDim2.new(1, -8, 0.5, 0)
	price.Size = UDim2.fromOffset(90, 30)
	price.BackgroundColor3 = BUY
	price.Font = Enum.Font.GothamBold
	price.TextSize = 15
	price.TextColor3 = Color3.new(1, 1, 1)
	price.Text = `R$ {pack.robux}`
	price.Parent = row
	corner(price, 8)
	row.Activated:Connect(function()
		setStatus("Check the Roblox purchase window...")
		MarketplaceService:PromptProductPurchase(player, pack.productId)
	end)
end

local function loadPacks()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("GetKTPacks")
	if not remote then
		setStatus("The shop isn't ready yet. Try again in a moment.", false)
		return
	end
	local ok, packs = pcall(function()
		return (remote :: RemoteFunction):InvokeServer()
	end)
	if not ok or type(packs) ~= "table" or #packs == 0 then
		setStatus("No KT packs are on sale right now. Check back soon.", false)
		return
	end
	for order, pack in packs do
		packRow(pack, order)
	end
	setStatus("Bought KTs can be spent on anything: land, buildings and businesses.")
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
		task.spawn(loadPacks)
	end
end

function KTShopUI.close()
	if isOpen then
		setOpen(false)
	end
end

function KTShopUI.open()
	if not isOpen then
		setOpen(true)
	end
end

function KTShopUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen

	local gui = Instance.new("ScreenGui")
	gui.Name = "KTShop"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	openButton = Instance.new("TextButton")
	openButton.Name = "KTShopButton"
	openButton.BackgroundColor3 = Color3.fromRGB(200, 160, 40)
	openButton.Text = "Get KTs"
	openButton.Parent = gui
	Hud.menuItem(openButton, 6, "💰", "Buy KTs with Robux")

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
	Hud.placePanel(panel, 280)

	label("Get KTs", panel, 1, 20, true)
	list = Instance.new("Frame")
	list.Name = "Packs"
	list.LayoutOrder = 2
	list.Size = UDim2.fromScale(1, 0)
	list.AutomaticSize = Enum.AutomaticSize.Y
	list.BackgroundTransparency = 1
	list.Parent = panel
	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 6)
	listLayout.Parent = list
	statusLabel = label("", panel, 3, 13)

	openButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes")
		local event = remotes:WaitForChild("KTShopEvent") :: RemoteEvent
		event.OnClientEvent:Connect(function(message: string)
			if isOpen then
				setStatus(message, true)
			end
		end)
	end)
end

return KTShopUI
