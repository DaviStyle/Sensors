--[[
	EarnUI
	The "Earn KTs" tool in the menu: the daily reward and delivery jobs. While a delivery runs it
	also shows a card at the top of the screen and a yellow beacon where the parcel goes.
	Lives in StarterPlayer.StarterPlayerScripts.Client.EarnUI. The server side is
	ServerScriptService.Server.Economy.EarnService.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Hud = require(script.Parent.Hud)

local EarnUI = {}

local PANEL = Color3.fromRGB(25, 28, 34)
local OFF = Color3.fromRGB(55, 60, 72)
local GREEN = Color3.fromRGB(46, 160, 90)
local GOLD = Color3.fromRGB(255, 205, 90)
local RED = Color3.fromRGB(190, 70, 70)

local player = Players.LocalPlayer
local openButton: TextButton
local panel: Frame
local dailyButton: TextButton
local dailyLabel: TextLabel
local jobButton: TextButton
local statusLabel: TextLabel
local jobCard: Frame
local jobText: TextLabel
local toast: Frame
local beacon: BasePart? = nil
local isOpen = false
local isBusy = false
local dailyReady = false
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

local function remote(name: string): RemoteFunction?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local r = remotes and remotes:FindFirstChild(name)
	return if r and r:IsA("RemoteFunction") then r else nil
end

local function timeText(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return `{seconds // 3600}h {(seconds % 3600) // 60}m`
	end
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function hasJob(): boolean
	return player:GetAttribute("DeliveryX") ~= nil
end

local function refreshDaily()
	local r = remote("EarnStatus")
	if not r then
		return
	end
	local ok, info = pcall(function()
		return (r :: RemoteFunction):InvokeServer()
	end)
	if not ok or type(info) ~= "table" then
		return
	end
	dailyReady = info.dailyReady
	if info.dailyReady then
		dailyLabel.Text = `Day {info.dailyStreak} reward is ready. Come back every day for more (up to 1,000 KTs).`
		dailyButton.Text = `🎁  Take {info.dailyAmount} KTs`
		dailyButton.BackgroundColor3 = GREEN
		dailyButton.AutoButtonColor = true
	else
		dailyLabel.Text = `Day {info.dailyStreak} done. Next reward in {timeText(info.dailyWait)}.`
		dailyButton.Text = "Come back tomorrow"
		dailyButton.BackgroundColor3 = OFF
		dailyButton.AutoButtonColor = false
	end
	toast.Visible = info.dailyReady and not isOpen
end

local function refreshJob()
	if hasJob() then
		jobButton.Text = "Cancel this delivery"
		jobButton.BackgroundColor3 = RED
	else
		jobButton.Text = "📦  Start a delivery"
		jobButton.BackgroundColor3 = GREEN
	end
end

local function call(name: string, after: (() -> ())?)
	local r = remote(name)
	if isBusy or not r then
		return
	end
	isBusy = true
	setStatus("Please wait...")
	local ok, message = Hud.invoke(r :: RemoteFunction)
	isBusy = false
	setStatus(message or "Something went wrong. Try again.", ok == true)
	if after then
		after()
	end
end

local function claim()
	if not dailyReady then
		return
	end
	call("ClaimDaily", refreshDaily)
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
		toast.Visible = false
		setStatus("")
		refreshJob()
		task.spawn(refreshDaily)
	end
end

function EarnUI.close()
	if isOpen then
		setOpen(false)
	end
end

-- The beacon and the card at the top while a delivery runs
local function updateJobVisuals()
	local x, z = player:GetAttribute("DeliveryX"), player:GetAttribute("DeliveryZ")
	if not (x and z) then
		if beacon then
			beacon:Destroy()
			beacon = nil
		end
		jobCard.Visible = false
		return
	end
	if not beacon then
		local part = Instance.new("Part")
		part.Name = "DeliveryBeacon"
		part.Shape = Enum.PartType.Cylinder
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		part.Color = GOLD
		part.Transparency = 0.35
		part.Size = Vector3.new(160, 14, 14)
		part.CFrame = CFrame.new(x, 80, z) * CFrame.Angles(0, 0, math.rad(90))
		local tag = Instance.new("BillboardGui")
		tag.AlwaysOnTop = true
		tag.Size = UDim2.fromOffset(160, 40)
		tag.StudsOffsetWorldSpace = Vector3.new(0, -70, 0)
		tag.LightInfluence = 0
		tag.Parent = part
		local text = Instance.new("TextLabel")
		text.Name = "Text"
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundColor3 = PANEL
		text.BackgroundTransparency = 0.15
		text.Font = Enum.Font.GothamBold
		text.TextSize = 15
		text.TextColor3 = GOLD
		text.Text = "📦 Drop-off"
		text.Parent = tag
		corner(text, 10)
		part.Parent = workspace
		beacon = part
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local distance = if root
		then (Vector3.new(x, 0, z) - Vector3.new(root.Position.X, 0, root.Position.Z)).Magnitude
		else 0
	local left = (player:GetAttribute("DeliveryEnds") or 0) - os.time()
	jobText.Text = `📦  {math.floor(distance)} studs to go  ·  {timeText(left)} left  ·  {player:GetAttribute(
		"DeliveryPay"
	) or 0} KTs`
	jobCard.Visible = true
	local tag = beacon and beacon:FindFirstChildOfClass("BillboardGui")
	local tagText = tag and tag:FindFirstChild("Text") :: TextLabel?
	if tagText then
		tagText.Text = `📦 Drop-off · {math.floor(distance)} studs`
	end
end

function EarnUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen

	local gui = Instance.new("ScreenGui")
	gui.Name = "Earn"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	openButton = Instance.new("TextButton")
	openButton.Name = "EarnButton"
	openButton.BackgroundColor3 = Color3.fromRGB(46, 160, 90)
	openButton.Text = "Earn KTs"
	openButton.Parent = gui
	Hud.menuItem(openButton, 6, "🎁", "Daily reward and delivery jobs")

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

	label("Earn KTs", panel, 1, 20, true)
	label("Daily reward", panel, 2, 15, true)
	dailyLabel = label("Checking...", panel, 3, 13)
	dailyButton = button("Daily", "...", panel, 4, OFF)
	dailyButton.Activated:Connect(claim)
	label("Delivery jobs", panel, 5, 15, true)
	label("Take a parcel to the yellow beacon before time runs out. Walk, or drive for speed!", panel, 6, 13)
	jobButton = button("Delivery", "📦  Start a delivery", panel, 7, GREEN)
	jobButton.Activated:Connect(function()
		if hasJob() then
			call("CancelDelivery", refreshJob)
		else
			call("StartDelivery", function()
				refreshJob()
				if hasJob() then
					setOpen(false)
				end
			end)
		end
	end)
	statusLabel = label("", panel, 8, 13)

	openButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	-- The delivery card at the top middle
	jobCard = Instance.new("Frame")
	jobCard.Name = "DeliveryCard"
	jobCard.AnchorPoint = Vector2.new(0.5, 0)
	jobCard.Position = UDim2.new(0.5, 0, 0, 8)
	jobCard.Size = UDim2.fromOffset(340, 36)
	jobCard.BackgroundColor3 = PANEL
	jobCard.BackgroundTransparency = 0.1
	jobCard.Visible = false
	jobCard.Parent = gui
	corner(jobCard, 12)
	jobText = Instance.new("TextLabel")
	jobText.BackgroundTransparency = 1
	jobText.Size = UDim2.fromScale(1, 1)
	jobText.Font = Enum.Font.GothamBold
	jobText.TextSize = 14
	jobText.TextColor3 = GOLD
	jobText.Parent = jobCard

	-- "Your daily reward is ready" pop-up
	toast = Instance.new("Frame")
	toast.Name = "DailyToast"
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Position = UDim2.new(0.5, 0, 0, 52)
	toast.Size = UDim2.fromOffset(300, 46)
	toast.BackgroundColor3 = PANEL
	toast.BackgroundTransparency = 0.05
	toast.Visible = false
	toast.Parent = gui
	corner(toast, 12)
	local toastText = Instance.new("TextLabel")
	toastText.BackgroundTransparency = 1
	toastText.Position = UDim2.fromOffset(12, 0)
	toastText.Size = UDim2.new(1, -120, 1, 0)
	toastText.Font = Enum.Font.GothamBold
	toastText.TextSize = 14
	toastText.TextColor3 = Color3.new(1, 1, 1)
	toastText.TextXAlignment = Enum.TextXAlignment.Left
	toastText.Text = "🎁 Daily reward ready!"
	toastText.Parent = toast
	local take = Instance.new("TextButton")
	take.Name = "Take"
	take.AnchorPoint = Vector2.new(1, 0.5)
	take.Position = UDim2.new(1, -8, 0.5, 0)
	take.Size = UDim2.fromOffset(96, 32)
	take.BackgroundColor3 = GREEN
	take.Font = Enum.Font.GothamBold
	take.TextSize = 14
	take.TextColor3 = Color3.new(1, 1, 1)
	take.Text = "Take it"
	take.Parent = toast
	corner(take, 8)
	take.Activated:Connect(function()
		setOpen(true)
	end)

	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes")
		local event = remotes:WaitForChild("EarnEvent") :: RemoteEvent
		event.OnClientEvent:Connect(function(message: string)
			if not isOpen then
				setOpen(true)
			end
			setStatus(message, message:find("^Delivered!") ~= nil)
		end)
		remotes:WaitForChild("EarnStatus")
		refreshDaily()
	end)
	-- The wallet changing may mean today's reward was taken (maybe from another device)
	local pending = false
	player:GetAttributeChangedSignal("KTs"):Connect(function()
		if dailyReady and not pending then
			pending = true
			task.delay(1, function()
				pending = false
				refreshDaily()
			end)
		end
	end)
	player:GetAttributeChangedSignal("DeliveryX"):Connect(function()
		if isOpen then
			refreshJob()
		end
	end)
	task.spawn(function()
		while true do
			updateJobVisuals()
			task.wait(0.25)
		end
	end)
end

return EarnUI
