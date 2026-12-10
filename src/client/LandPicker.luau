--[[
	LandPicker
	The "Pick land" tool. Lives in StarterPlayer.StarterPlayerScripts.Client.LandPicker.

	Press "Pick land" and the land lights up as a price map (green squares are cheaper, red ones
	cost more). Then click and drag across the land to choose an area of any size. The panel on
	the left shows its size and its price in KTs as you drag.

	This only shows prices for now. Buying and the 3-day bidding will be checked and handled by the
	server once the land system is built, so nothing here can be trusted for a real purchase.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local LandPicker = {}

local player = Players.LocalPlayer

local CHEAP_COLOR = Color3.fromRGB(80, 200, 90)
local MID_COLOR = Color3.fromRGB(240, 210, 60)
local PRICEY_COLOR = Color3.fromRGB(230, 80, 60)
local SELECTION_COLOR = Color3.fromRGB(60, 140, 255)
local GOOD_TEXT = Color3.fromRGB(120, 230, 140)
local BAD_TEXT = Color3.fromRGB(255, 120, 110)

local isOpen = false
local isDragging = false
local anchorX, anchorZ = 0, 0

local gui: ScreenGui
local pickButton: TextButton
local panel: Frame
local sizeLabel: TextLabel
local priceLabel: TextLabel
local statusLabel: TextLabel
local priceMap: Folder?
local selectionPart: Part
local selectionTag: TextLabel

local function addCorner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function makeLabel(name: string, parent: Instance, order: number, height: number, text: string): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.LayoutOrder = order
	label.Size = UDim2.new(1, 0, 0, height)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = text
	label.Parent = parent
	return label
end

local function buildGui()
	gui = Instance.new("ScreenGui")
	gui.Name = "LandPickerGui"
	gui.ResetOnSpawn = false
	gui.Parent = player:WaitForChild("PlayerGui")

	pickButton = Instance.new("TextButton")
	pickButton.Name = "PickLandButton"
	pickButton.AnchorPoint = Vector2.new(0.5, 1)
	pickButton.Position = UDim2.new(0.5, 0, 1, -24)
	pickButton.Size = UDim2.fromOffset(200, 50)
	pickButton.BackgroundColor3 = Color3.fromRGB(40, 160, 80)
	pickButton.Font = Enum.Font.GothamBold
	pickButton.TextScaled = true
	pickButton.TextColor3 = Color3.new(1, 1, 1)
	pickButton.Text = "Pick land"
	pickButton.Parent = gui
	addCorner(pickButton, 12)
	local buttonPadding = Instance.new("UIPadding")
	buttonPadding.PaddingTop = UDim.new(0, 10)
	buttonPadding.PaddingBottom = UDim.new(0, 10)
	buttonPadding.Parent = pickButton

	panel = Instance.new("Frame")
	panel.Name = "InfoPanel"
	-- Off to the left, so it doesn't cover the land you're dragging across
	panel.AnchorPoint = Vector2.new(0, 0.5)
	panel.Position = UDim2.new(0, 16, 0.5, 0)
	panel.Size = UDim2.fromOffset(340, 160)
	panel.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	panel.BackgroundTransparency = 0.15
	panel.Visible = false
	panel.Parent = gui
	addCorner(panel, 12)

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 14)
	padding.PaddingRight = UDim.new(0, 14)
	padding.Parent = panel

	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 4)
	list.Parent = panel

	makeLabel("Title", panel, 1, 26, "Pick your land")
	sizeLabel = makeLabel("Size", panel, 2, 20, "")
	priceLabel = makeLabel("Price", panel, 3, 26, "")
	priceLabel.TextColor3 = Color3.fromRGB(255, 220, 110)
	statusLabel = makeLabel("Status", panel, 4, 18, "")
	local legend = makeLabel("Legend", panel, 5, 16, "Green squares are cheaper, red squares cost more.")
	legend.Font = Enum.Font.Gotham
	legend.TextColor3 = Color3.fromRGB(190, 190, 195)
end

local function colorForPrice(price: number): Color3
	local cheapest, priciest = LandGrid.priceRange()
	local t = if priciest > cheapest then (price - cheapest) / (priciest - cheapest) else 0
	if t < 0.5 then
		return CHEAP_COLOR:Lerp(MID_COLOR, t * 2)
	end
	return MID_COLOR:Lerp(PRICEY_COLOR, (t - 0.5) * 2)
end

local function makeOverlayPart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

-- Coloured squares laid over the land, only on this player's screen.
local function buildPriceMap(): Folder
	local folder = Instance.new("Folder")
	folder.Name = "LandPriceMap"
	local cell = LandGrid.CELL_SIZE
	for cellX = 1, LandGrid.CELLS_X do
		for cellZ = 1, LandGrid.CELLS_Z do
			local part = makeOverlayPart("Square")
			part.Size = Vector3.new(cell - 0.6, 0.1, cell - 0.6)
			part.Position = LandGrid.cellCenter(cellX, cellZ) + Vector3.new(0, 0.08, 0)
			part.Color = colorForPrice(LandGrid.cellPrice(cellX, cellZ))
			part.Transparency = 0.45
			part.Parent = folder
		end
	end
	return folder
end

local function buildSelectionMarker()
	selectionPart = makeOverlayPart("LandSelection")
	selectionPart.Color = SELECTION_COLOR
	selectionPart.Transparency = 0.3

	local outline = Instance.new("SelectionBox")
	outline.Adornee = selectionPart
	outline.Color3 = Color3.new(1, 1, 1)
	outline.LineThickness = 0.25
	outline.Parent = selectionPart

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(200, 44)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 6, 0)
	billboard.AlwaysOnTop = true
	billboard.Parent = selectionPart

	selectionTag = Instance.new("TextLabel")
	selectionTag.Size = UDim2.fromScale(1, 1)
	selectionTag.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	selectionTag.BackgroundTransparency = 0.2
	selectionTag.Font = Enum.Font.GothamBold
	selectionTag.TextScaled = true
	selectionTag.TextColor3 = Color3.fromRGB(255, 220, 110)
	selectionTag.Parent = billboard
	addCorner(selectionTag, 8)
end

local function showHint()
	sizeLabel.Text = "Click and drag across the land"
	priceLabel.Text = ""
	statusLabel.Text = "to choose an area of any size."
	statusLabel.TextColor3 = Color3.fromRGB(220, 220, 225)
end

local function showSelection(selection: LandGrid.Selection)
	local squaresX, squaresZ = LandGrid.selectionSquares(selection)
	local center, size = LandGrid.selectionBounds(selection)
	local price = LandGrid.selectionPrice(selection)
	local ok, problem = LandGrid.validateSelection(selection)

	selectionPart.Size = Vector3.new(size.X, 0.3, size.Y)
	selectionPart.Position = center + Vector3.new(0, 0.2, 0)
	selectionPart.Color = if ok then SELECTION_COLOR else Color3.fromRGB(220, 70, 70)
	selectionPart.Parent = workspace.CurrentCamera
	selectionTag.Text = LandGrid.formatKTs(price)

	sizeLabel.Text = `{size.X} x {size.Y} studs  ({squaresX * squaresZ} squares)`
	priceLabel.Text = `Price: {LandGrid.formatKTs(price)}`
	if ok then
		statusLabel.Text = "Good size! Buying this land is coming soon."
		statusLabel.TextColor3 = GOOD_TEXT
	else
		statusLabel.Text = problem :: string
		statusLabel.TextColor3 = BAD_TEXT
	end
end

-- Where on the land's flat top surface the pointer is, even if it's past the edge.
local function pointerToCell(screenPosition: Vector3, clamp: boolean): (number?, number?)
	local ray = workspace.CurrentCamera:ScreenPointToRay(screenPosition.X, screenPosition.Y)
	if ray.Direction.Y >= 0 then
		return nil, nil
	end
	local distance = (LandGrid.TOP - ray.Origin.Y) / ray.Direction.Y
	return LandGrid.worldToCell(ray.Origin + ray.Direction * distance, clamp)
end

local function setOpen(open: boolean)
	isOpen = open
	isDragging = false
	panel.Visible = open
	pickButton.Text = if open then "Done" else "Pick land"
	pickButton.BackgroundColor3 = if open then Color3.fromRGB(90, 95, 105) else Color3.fromRGB(40, 160, 80)

	if open then
		priceMap = priceMap or buildPriceMap();
		(priceMap :: Folder).Parent = workspace.CurrentCamera
		showHint()
	else
		if priceMap then
			priceMap.Parent = nil
		end
		selectionPart.Parent = nil
	end
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

function LandPicker.start()
	buildGui()
	buildSelectionMarker()

	pickButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not isOpen or gameProcessed or not isPointer(input) then
			return
		end
		local cellX, cellZ = pointerToCell(input.Position, false)
		if not cellX then
			return
		end
		anchorX, anchorZ = cellX, cellZ :: number
		isDragging = true
		showSelection(LandGrid.selectionFromCorners(anchorX, anchorZ, anchorX, anchorZ))
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not isDragging then
			return
		end
		local moved = input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch
		if not moved then
			return
		end
		local cellX, cellZ = pointerToCell(input.Position, true)
		if cellX and cellZ then
			showSelection(LandGrid.selectionFromCorners(anchorX, anchorZ, cellX, cellZ))
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if isPointer(input) then
			isDragging = false
		end
	end)
end

return LandPicker
