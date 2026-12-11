--[[
	Hud
	Shared screen layout, so the tools never sit on top of each other. Lives in
	StarterPlayer.StarterPlayerScripts.Client.Hud.

	- One small "Menu" button at the bottom middle opens a list of every tool (Buy land, Build,
	  Businesses, My land). While a tool is open, the same button closes it.
	- Every tool's panel opens in the same place: on the right, between the wallet (top right) and
	  the menu button. Only one tool is open at a time, so panels never overlap.
	- Everything shrinks on small screens (phones, or a small Studio window) with a UIScale.
]]

local Players = game:GetService("Players")

local Hud = {}

local BAR_HEIGHT = 42
local BAR_GAP = 10 -- from the bottom of the screen to the menu button
local PANEL_TOP = 84 -- panels start below the wallet
local PANEL_MAX_HEIGHT = 470

-- Design size: on screens smaller than this, everything is scaled down to fit.
local DESIGN_WIDTH = 1000
local DESIGN_HEIGHT = 620
local SMALLEST_SCALE = 0.6

Hud.PANEL_BOTTOM = BAR_GAP + BAR_HEIGHT + 12 -- panels end just above the menu button
Hud.PROMPT_BOTTOM = Hud.PANEL_BOTTOM + 4 -- buttons like "Ask to enter" sit just above it

local scales: { UIScale } = {}

local function scaleNow(): number
	local camera = workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else Vector2.new(DESIGN_WIDTH, DESIGN_HEIGHT)
	return math.clamp(math.min(size.X / DESIGN_WIDTH, size.Y / DESIGN_HEIGHT), SMALLEST_SCALE, 1)
end

local function updateScales()
	local value = scaleNow()
	for _, scale in scales do
		scale.Scale = value
	end
end

local watching = false
local function watchScreen()
	if watching then
		return
	end
	watching = true
	local function watchCamera()
		local camera = workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScales)
		end
		updateScales()
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
	watchCamera()
end

-- Shrink everything in this ScreenGui on small screens.
function Hud.scale(gui: ScreenGui)
	local scale = Instance.new("UIScale")
	scale.Name = "ScreenScale"
	scale.Scale = scaleNow()
	scale.Parent = gui
	table.insert(scales, scale)
	watchScreen()
end

local PANEL_COLOR = Color3.fromRGB(25, 28, 34)
local ROW_COLOR = Color3.fromRGB(40, 44, 54)
local ROW_OPEN = Color3.fromRGB(60, 66, 82)
local DIM_TEXT = Color3.fromRGB(170, 178, 190)

local menuButton: TextButton? = nil
local dropdown: Frame? = nil
local activeButton: TextButton? = nil
local activeClose: (() -> ())? = nil

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function setMenuOpen(open: boolean)
	if dropdown and menuButton then
		dropdown.Visible = open
		menuButton.Text = if activeClose then "Close" elseif open then "Hide" else "Menu"
	end
end

-- The one small button at the bottom middle, and the list it opens.
local function getDropdown(): Frame
	if dropdown then
		return dropdown
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "Menu"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 3
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	Hud.scale(gui)

	local button = Instance.new("TextButton")
	button.Name = "MenuButton"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.new(0.5, 0, 1, -BAR_GAP)
	button.Size = UDim2.fromOffset(124, BAR_HEIGHT)
	button.BackgroundColor3 = PANEL_COLOR
	button.BackgroundTransparency = 0.1
	button.Font = Enum.Font.GothamBold
	button.TextSize = 17
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Text = "Menu"
	button.Parent = gui
	local textPad = Instance.new("UIPadding")
	textPad.PaddingLeft = UDim.new(0, 22)
	textPad.Parent = button
	-- Three little bars, the usual "menu" sign
	for i = 0, 2 do
		local bar = Instance.new("Frame")
		bar.Name = "Bar"
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = Color3.new(1, 1, 1)
		bar.AnchorPoint = Vector2.new(0, 0.5)
		bar.Position = UDim2.new(0, 2, 0.5, (i - 1) * 6)
		bar.Size = UDim2.fromOffset(16, 2)
		bar.Parent = button
	end
	corner(button, BAR_HEIGHT // 2)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Transparency = 0.75
	stroke.Parent = button
	menuButton = button

	local list = Instance.new("Frame")
	list.Name = "Dropdown"
	list.AnchorPoint = Vector2.new(0.5, 1)
	list.Position = UDim2.new(0.5, 0, 1, -(BAR_GAP + BAR_HEIGHT + 8))
	list.Size = UDim2.fromOffset(250, 0)
	list.AutomaticSize = Enum.AutomaticSize.Y
	list.BackgroundColor3 = PANEL_COLOR
	list.BackgroundTransparency = 0.05
	list.Visible = false
	list.Parent = gui
	corner(list, 14)
	local padding = Instance.new("UIPadding")
	for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(padding :: any)[side] = UDim.new(0, 8)
	end
	padding.Parent = list
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 6)
	layout.Parent = list
	dropdown = list

	button.Activated:Connect(function()
		local close = activeClose
		if close then
			close()
		else
			setMenuOpen(not list.Visible)
		end
	end)
	return list
end

--[[
	Put a tool's main button in the menu, as a row with an icon, a name and a short hint.
	`order` sets its place, top to bottom. The tool still listens to the button's Activated, and
	still decides when the row shows (button.Visible).
]]
function Hud.menuItem(button: TextButton, order: number, icon: string, hint: string)
	local accent = button.BackgroundColor3
	local title = button.Text
	button.LayoutOrder = order
	button.AnchorPoint = Vector2.zero
	button.Position = UDim2.new()
	button.Size = UDim2.new(1, 0, 0, 48)
	button.BackgroundColor3 = ROW_COLOR
	button.TextScaled = false
	button.Text = ""
	for _, child in button:GetChildren() do
		if child:IsA("UIPadding") or child:IsA("UIStroke") then
			child:Destroy()
		elseif child:IsA("UICorner") then
			child.CornerRadius = UDim.new(0, 10)
		end
	end
	if not button:FindFirstChildOfClass("UICorner") then
		corner(button, 10)
	end

	local badge = Instance.new("TextLabel")
	badge.Name = "Icon"
	badge.AnchorPoint = Vector2.new(0, 0.5)
	badge.Position = UDim2.new(0, 8, 0.5, 0)
	badge.Size = UDim2.fromOffset(34, 34)
	badge.BackgroundColor3 = accent
	badge.Font = Enum.Font.GothamBold
	badge.TextSize = 18
	badge.Text = icon
	badge.Parent = button
	corner(badge, 17)

	local name = Instance.new("TextLabel")
	name.Name = "Title"
	name.BackgroundTransparency = 1
	name.Position = UDim2.fromOffset(52, 6)
	name.Size = UDim2.new(1, -60, 0, 20)
	name.Font = Enum.Font.GothamBold
	name.TextSize = 16
	name.TextColor3 = Color3.new(1, 1, 1)
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.Text = title
	name.Parent = button

	local small = Instance.new("TextLabel")
	small.Name = "Hint"
	small.BackgroundTransparency = 1
	small.Position = UDim2.fromOffset(52, 26)
	small.Size = UDim2.new(1, -60, 0, 16)
	small.Font = Enum.Font.Gotham
	small.TextSize = 12
	small.TextColor3 = DIM_TEXT
	small.TextXAlignment = Enum.TextXAlignment.Left
	small.TextTruncate = Enum.TextTruncate.AtEnd
	small.Text = hint
	small.Parent = button

	button.Activated:Connect(function()
		setMenuOpen(false)
	end)
	button.Parent = getDropdown()
end

--[[
	Ask the server something (a RemoteFunction) without ever getting stuck: if the server doesn't
	answer within `timeout` seconds (15 by default), this returns false and a message instead of
	waiting forever, so buttons never stay on "Please wait...".
]]
function Hud.invoke(remote: RemoteFunction, ...: any): (any, any)
	local args = table.pack(...)
	local thread = coroutine.running()
	local done = false
	local function finish(first: any, second: any)
		if not done then
			done = true
			task.spawn(thread, first, second)
		end
	end
	task.spawn(function()
		local ok, first, second = pcall(function()
			return remote:InvokeServer(table.unpack(args, 1, args.n))
		end)
		if ok then
			finish(first, second)
		else
			finish(false, "Something went wrong. Try again.")
		end
	end)
	task.delay(15, function()
		finish(false, "The game server didn't answer. Try again in a moment.")
	end)
	return coroutine.yield()
end

-- True while a tool is open or the menu list is showing (pop-ups stay out of the way then).
function Hud.isToolOpen(): boolean
	return activeClose ~= nil or (dropdown ~= nil and dropdown.Visible)
end

-- Tools call this when they open or close, so the menu button can turn into "Close".
function Hud.setToolOpen(button: TextButton, open: boolean, close: () -> ())
	if open then
		activeButton = button
		activeClose = close
	elseif activeButton == button then
		activeButton = nil
		activeClose = nil
	end
	button.BackgroundColor3 = if open then ROW_OPEN else ROW_COLOR
	setMenuOpen(false)
end

-- Open a tool's panel in the shared spot on the right. `width` in pixels (before scaling).
-- Scrolling panels fill the height available; others grow to fit what's in them.
function Hud.placePanel(panel: GuiObject, width: number)
	panel.AnchorPoint = Vector2.new(1, 1)
	panel.Position = UDim2.new(1, -12, 1, -Hud.PANEL_BOTTOM)
	if panel:IsA("ScrollingFrame") then
		panel.Size = UDim2.new(0, width, 1, -(Hud.PANEL_BOTTOM + PANEL_TOP))
	else
		panel.Size = UDim2.fromOffset(width, 0)
		panel.AutomaticSize = Enum.AutomaticSize.Y
	end
	local limit = panel:FindFirstChildOfClass("UISizeConstraint")
	if not limit then
		limit = Instance.new("UISizeConstraint")
		limit.Parent = panel
	end
	(limit :: UISizeConstraint).MaxSize = Vector2.new(width, PANEL_MAX_HEIGHT)
end

return Hud
