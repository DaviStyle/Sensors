--[[
	Hud
	Shared screen layout, so the tools never sit on top of each other. Lives in
	StarterPlayer.StarterPlayerScripts.Client.Hud.

	- One toolbar along the bottom of the screen holds every tool's main button (Pick land, Build,
	  Businesses, My land), all the same size, side by side.
	- Every tool's panel opens in the same place: on the right, between the wallet (top right) and
	  the toolbar. Only one tool is open at a time, so panels never overlap.
	- Everything shrinks on small screens (phones, or a small Studio window) with a UIScale.
]]

local Players = game:GetService("Players")

local Hud = {}

local BAR_HEIGHT = 42
local BAR_GAP = 10 -- from the bottom of the screen to the toolbar
local PANEL_TOP = 84 -- panels start below the wallet
local PANEL_MAX_HEIGHT = 470

-- Design size: on screens smaller than this, everything is scaled down to fit.
local DESIGN_WIDTH = 1000
local DESIGN_HEIGHT = 620
local SMALLEST_SCALE = 0.6

Hud.PANEL_BOTTOM = BAR_GAP + BAR_HEIGHT + 12 -- panels end just above the toolbar
Hud.PROMPT_BOTTOM = Hud.PANEL_BOTTOM + 4 -- buttons like "Ask to enter" sit just above the toolbar

local toolbar: Frame? = nil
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

local function getToolbar(): Frame
	if toolbar then
		return toolbar
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "Toolbar"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 2 -- under every panel and pop-up
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	Hud.scale(gui)

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -BAR_GAP)
	bar.Size = UDim2.fromOffset(0, BAR_HEIGHT)
	bar.AutomaticSize = Enum.AutomaticSize.X
	bar.BackgroundTransparency = 1
	bar.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.Parent = bar
	toolbar = bar
	return bar
end

-- Put a tool's main button on the toolbar. `order` sets its place, left to right.
function Hud.toolbarButton(button: TextButton, order: number)
	button.LayoutOrder = order
	button.AnchorPoint = Vector2.zero
	button.Position = UDim2.new()
	button.Size = UDim2.new(0, 124, 1, 0)
	button.TextScaled = false
	button.TextSize = 17
	button.TextWrapped = false
	for _, child in button:GetChildren() do
		if child:IsA("UIPadding") then
			child:Destroy()
		elseif child:IsA("UICorner") then
			child.CornerRadius = UDim.new(0, 10)
		end
	end
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.fromRGB(20, 22, 26)
	stroke.Transparency = 0.4
	stroke.Thickness = 1.5
	stroke.Parent = button
	button.Parent = getToolbar()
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
