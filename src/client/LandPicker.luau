--[[
	LandPicker
	The "Pick land" tool. Lives in StarterPlayer.StarterPlayerScripts.Client.LandPicker.

	Press "Pick land" and the free land lights up as a price map (green squares are cheaper, red ones
	cost more). Then:
		- click and drag across free land to choose an area of any size, then press "Mark" to pay
		  its price and open 5 hours of bidding;
		- or click on land someone has marked (orange) to see the top bid and place a higher one.
	The panel on the left shows sizes, prices and what's happening.

	This script only asks. The server (LandService) checks every request and decides.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local LandClaims = require(ReplicatedStorage.Shared.LandClaims)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local Hud = require(script.Parent.Hud)

local LandPicker = {}

local player = Players.LocalPlayer

local CHEAP_COLOR = Color3.fromRGB(80, 200, 90)
local MID_COLOR = Color3.fromRGB(240, 210, 60)
local PRICEY_COLOR = Color3.fromRGB(230, 80, 60)
local SELECTION_COLOR = Color3.fromRGB(60, 140, 255)
local GOOD_TEXT = Color3.fromRGB(120, 230, 140)
local BAD_TEXT = Color3.fromRGB(255, 120, 110)
local PLAIN_TEXT = Color3.fromRGB(220, 220, 225)
local ACTION_ON = Color3.fromRGB(40, 160, 80)
local ACTION_OFF = Color3.fromRGB(90, 95, 105)

local isOpen = false
local isDragging = false
local isBusy = false
local anchorX, anchorZ = 0, 0
local currentSelection: LandGrid.Selection? = nil
local selectedClaimId: string? = nil
local onOpen: (() -> ())? = nil -- lets Main close other tools when this one opens

local gui: ScreenGui
local pickButton: TextButton
local hereButton: TextButton -- "Free land here" while you stand on land nobody owns
local panel: Frame
local sizeLabel: TextLabel
local priceLabel: TextLabel
local statusLabel: TextLabel
local bidBox: TextBox
local actionButton: TextButton
local priceMap: Folder?
local priceMapSquares: { [string]: Part } = {}
local selectionPart: Part
local selectionTag: TextLabel
local claimsFolder: Folder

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
	Hud.scale(gui)

	pickButton = Instance.new("TextButton")
	pickButton.Name = "PickLandButton"
	pickButton.AnchorPoint = Vector2.new(0.5, 1)
	pickButton.Position = UDim2.new(0.5, 0, 1, -24)
	pickButton.Size = UDim2.fromOffset(200, 50)
	pickButton.BackgroundColor3 = ACTION_ON
	pickButton.Font = Enum.Font.GothamBold
	pickButton.TextScaled = true
	pickButton.TextColor3 = Color3.new(1, 1, 1)
	pickButton.Text = "Buy land"
	pickButton.Parent = gui
	addCorner(pickButton, 12)
	Hud.menuItem(pickButton, 1, "🗺️", "See prices, mark land, bid")

	hereButton = Instance.new("TextButton")
	hereButton.Name = "FreeLandHere"
	hereButton.AnchorPoint = Vector2.new(0.5, 1)
	hereButton.Position = UDim2.new(0.5, 0, 1, -Hud.PROMPT_BOTTOM)
	hereButton.Size = UDim2.fromOffset(250, 38)
	hereButton.BackgroundColor3 = ACTION_ON
	hereButton.Font = Enum.Font.GothamBold
	hereButton.TextSize = 16
	hereButton.TextColor3 = Color3.new(1, 1, 1)
	hereButton.Text = "🏷️  Free land here · Buy it"
	hereButton.Visible = false
	hereButton.Parent = gui
	addCorner(hereButton, 19)

	panel = Instance.new("Frame")
	panel.Name = "InfoPanel"
	Hud.placePanel(panel, 320)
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
	list.Padding = UDim.new(0, 6)
	list.Parent = panel

	makeLabel("Title", panel, 1, 26, "Pick your land")
	sizeLabel = makeLabel("Size", panel, 2, 20, "")
	priceLabel = makeLabel("Price", panel, 3, 24, "")
	priceLabel.TextColor3 = Color3.fromRGB(255, 220, 110)
	statusLabel = makeLabel("Status", panel, 4, 36, "")
	statusLabel.TextWrapped = true

	bidBox = Instance.new("TextBox")
	bidBox.Name = "BidBox"
	bidBox.LayoutOrder = 5
	bidBox.Size = UDim2.new(1, 0, 0, 34)
	bidBox.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
	bidBox.Font = Enum.Font.GothamBold
	bidBox.TextScaled = true
	bidBox.TextColor3 = Color3.fromRGB(30, 30, 35)
	bidBox.PlaceholderText = "Your bid in KTs"
	bidBox.ClearTextOnFocus = false
	bidBox.Visible = false
	bidBox.Parent = panel
	addCorner(bidBox, 8)

	actionButton = Instance.new("TextButton")
	actionButton.Name = "ActionButton"
	actionButton.LayoutOrder = 6
	actionButton.Size = UDim2.new(1, 0, 0, 40)
	actionButton.BackgroundColor3 = ACTION_ON
	actionButton.Font = Enum.Font.GothamBold
	actionButton.TextScaled = true
	actionButton.TextColor3 = Color3.new(1, 1, 1)
	actionButton.Visible = false
	actionButton.Parent = panel
	addCorner(actionButton, 10)

	local legend =
		makeLabel("Legend", panel, 7, 30, "Green = cheaper, red = pricier. Orange = being bid on, blue = owned.")
	legend.Font = Enum.Font.Gotham
	legend.TextWrapped = true
	legend.TextColor3 = Color3.fromRGB(190, 190, 195)
end

local function setStatus(text: string, color: Color3)
	statusLabel.Text = text
	statusLabel.TextColor3 = color
end

local function setAction(text: string?, enabled: boolean)
	actionButton.Visible = text ~= nil
	actionButton.Text = text or ""
	actionButton.Active = enabled
	actionButton.AutoButtonColor = enabled
	actionButton.BackgroundColor3 = if enabled then ACTION_ON else ACTION_OFF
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

-- Claims as plain rectangles, read from the attributes the server puts on each claim model.
local function claimRect(model: Instance): LandClaims.Rect
	return {
		minX = model:GetAttribute("MinX"),
		minZ = model:GetAttribute("MinZ"),
		maxX = model:GetAttribute("MaxX"),
		maxZ = model:GetAttribute("MaxZ"),
	}
end

local function claimModelAt(cellX: number, cellZ: number): Instance?
	local cell = { minX = cellX, minZ = cellZ, maxX = cellX, maxZ = cellZ }
	for _, model in claimsFolder:GetChildren() do
		if model:GetAttribute("ClaimId") and LandClaims.overlaps(claimRect(model), cell) then
			return model
		end
	end
	return nil
end

local function overlapsAnyClaim(selection: LandGrid.Selection): boolean
	for _, model in claimsFolder:GetChildren() do
		if model:GetAttribute("ClaimId") and LandClaims.overlaps(claimRect(model), selection) then
			return true
		end
	end
	return false
end

local function findClaimModel(claimId: string): Instance?
	return claimsFolder:FindFirstChild(`Claim_{claimId}`)
end

-- Coloured squares laid over the free land, only on this player's screen. The world is big, so
-- only the blocks near you get squares; they follow you as you walk.
local PRICE_MAP_REACH = 110 -- studs from you to an area's edge for its squares to show
local blockSquares: { [string]: { folder: Folder, land: LandGrid.Selection } } = {}

local function squaresFor(block: { blockX: number, blockZ: number, land: LandGrid.Selection }): Folder
	local key = `{block.blockX}_{block.blockZ}`
	local existing = blockSquares[key]
	if existing then
		return existing.folder
	end
	local folder = Instance.new("Folder")
	folder.Name = `Block_{key}`
	local cell = LandGrid.CELL_SIZE
	local rect = block.land
	for cellX = rect.minX, rect.maxX do
		for cellZ = rect.minZ, rect.maxZ do
			local part = makeOverlayPart("Square")
			part.Size = Vector3.new(cell - 0.6, 0.1, cell - 0.6)
			part.Position = LandGrid.cellCenter(cellX, cellZ) + Vector3.new(0, 0.08, 0)
			part.Color = colorForPrice(LandGrid.cellPrice(cellX, cellZ))
			part.Transparency = 0.45
			part.Parent = folder
			priceMapSquares[`{cellX},{cellZ}`] = part
		end
	end
	blockSquares[key] = { folder = folder, land = rect }
	return folder
end

-- Hide price squares on land that's already claimed, so the claim colours show.
local function refreshBlock(land: LandGrid.Selection)
	for cellX = land.minX, land.maxX do
		for cellZ = land.minZ, land.maxZ do
			local square = priceMapSquares[`{cellX},{cellZ}`]
			if square then
				square.Transparency = if claimModelAt(cellX, cellZ) then 1 else 0.45
			end
		end
	end
end

local function nearBlocks(): { any }
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local position = if root then root.Position else workspace.CurrentCamera.Focus.Position
	local list = {}
	for _, block in LandGrid.landBlocks() do
		local center, size = LandGrid.selectionBounds(block.land)
		local dx = math.max(math.abs(position.X - center.X) - size.X / 2, 0)
		local dz = math.max(math.abs(position.Z - center.Z) - size.Y / 2, 0)
		if math.sqrt(dx * dx + dz * dz) < PRICE_MAP_REACH then
			table.insert(list, block)
		end
	end
	return list
end

-- Show squares on the blocks near you and hide the rest.
local function updatePriceMap()
	if not priceMap then
		return
	end
	local wanted = {}
	for _, block in nearBlocks() do
		local folder = squaresFor(block)
		wanted[folder] = true
		if folder.Parent ~= priceMap then
			folder.Parent = priceMap
			refreshBlock(block.land)
		end
	end
	for _, entry in blockSquares do
		if not wanted[entry.folder] then
			entry.folder.Parent = nil
		end
	end
end

local function refreshPriceMap()
	if not priceMap then
		return
	end
	for _, entry in blockSquares do
		if entry.folder.Parent then
			refreshBlock(entry.land)
		end
	end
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

local function spendable(): number
	return (player:GetAttribute("KTs") or 0) + (player:GetAttribute("StarterKTs") or 0)
end

local function showHint()
	currentSelection = nil
	selectedClaimId = nil
	selectionPart.Parent = nil
	bidBox.Visible = false
	sizeLabel.Text = "Click and drag across any free grass"
	priceLabel.Text = ""
	setStatus("to choose an area of any size. Click orange land to bid on it.", PLAIN_TEXT)
	setAction(nil, false)
end

local function showSelection(selection: LandGrid.Selection)
	currentSelection = selection
	selectedClaimId = nil
	bidBox.Visible = false

	local squaresX, squaresZ = LandGrid.selectionSquares(selection)
	local center, size = LandGrid.selectionBounds(selection)
	local price = LandGrid.selectionPrice(selection)
	local ok, problem = LandGrid.validateSelection(selection)
	if ok and overlapsAnyClaim(selection) then
		ok, problem = false, "Part of this land is already claimed."
	end

	selectionPart.Size = Vector3.new(size.X, 0.3, size.Y)
	selectionPart.Position = center + Vector3.new(0, 0.2, 0)
	selectionPart.Color = if ok then SELECTION_COLOR else Color3.fromRGB(220, 70, 70)
	selectionPart.Parent = workspace.CurrentCamera
	selectionTag.Text = LandGrid.formatKTs(price)

	sizeLabel.Text = `{size.X} x {size.Y} studs  ({squaresX * squaresZ} squares)`
	priceLabel.Text = `Price: {LandGrid.formatKTs(price)}`
	if not ok then
		setStatus(problem :: string, BAD_TEXT)
		setAction(nil, false)
	elseif spendable() < price then
		setStatus(`You have {LandGrid.formatKTs(spendable())}. Try a smaller or cheaper area.`, BAD_TEXT)
		setAction("Not enough KTs", false)
	else
		setStatus("Mark it to start 5 hours of bidding. If nobody outbids you, it's yours.", GOOD_TEXT)
		setAction(`Mark for {LandGrid.formatKTs(price)}`, true)
	end
end

local function showClaim(claimId: string, resetBid: boolean)
	local model = findClaimModel(claimId)
	if not model then
		showHint()
		return
	end
	currentSelection = nil
	selectedClaimId = claimId
	selectionPart.Parent = nil

	local rect = claimRect(model)
	local _, size = LandGrid.selectionBounds(rect)
	local status = model:GetAttribute("Status")
	local topBid = model:GetAttribute("TopBid")
	local topBidder = model:GetAttribute("TopBidderName")

	if status == "Owned" then
		sizeLabel.Text = `Owned land, {size.X} x {size.Y} studs`
		priceLabel.Text = `Owner: {model:GetAttribute("OwnerName")}`
		setStatus(`Bought for {LandGrid.formatKTs(topBid)}.`, PLAIN_TEXT)
		bidBox.Visible = false
		setAction(nil, false)
		return
	end

	local left = model:GetAttribute("EndsAt") - workspace:GetServerTimeNow()
	sizeLabel.Text = `Marked land, {size.X} x {size.Y} studs`
	priceLabel.Text = `Top bid: {LandGrid.formatKTs(topBid)} by {topBidder}`
	if left <= 0 then
		setStatus("Bidding has closed. Handing it over...", PLAIN_TEXT)
		bidBox.Visible = false
		setAction(nil, false)
	elseif model:GetAttribute("TopBidderId") == player.UserId then
		setStatus(`You're the top bidder! Bidding ends in {LandClaims.formatTimeLeft(left)}.`, GOOD_TEXT)
		bidBox.Visible = false
		setAction(nil, false)
	else
		local minimum = model:GetAttribute("MinNextBid")
		setStatus(
			`Bidding ends in {LandClaims.formatTimeLeft(left)}. Bid at least {LandGrid.formatKTs(minimum)}.`,
			PLAIN_TEXT
		)
		bidBox.Visible = true
		if resetBid or bidBox.Text == "" then
			bidBox.Text = tostring(minimum)
		end
		setAction("Place bid", true)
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
	if open and onOpen then
		onOpen()
	end
	isOpen = open
	isDragging = false
	panel.Visible = open
	Hud.setToolOpen(pickButton, open, function()
		setOpen(false)
	end)

	if open then
		if not priceMap then
			local folder = Instance.new("Folder")
			folder.Name = "LandPriceMap"
			priceMap = folder
		end
		(priceMap :: Folder).Parent = workspace.CurrentCamera
		updatePriceMap()
		showHint()
	else
		if priceMap then
			priceMap.Parent = nil
		end
		selectionPart.Parent = nil
		currentSelection = nil
		selectedClaimId = nil
	end
end

local function onAction()
	if isBusy or not actionButton.Active then
		return
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		return
	end
	isBusy = true
	setAction("Please wait...", false)

	local ok, message
	if currentSelection then
		ok, message = Hud.invoke(remotes.MarkLand, currentSelection)
	elseif selectedClaimId then
		local amount = tonumber((bidBox.Text:gsub("[^%d]", "")))
		if amount then
			ok, message = Hud.invoke(remotes.PlaceBid, selectedClaimId, amount)
		else
			ok, message = false, "Type how many KTs you want to bid."
		end
	end
	isBusy = false

	local claimId = selectedClaimId
	if ok and currentSelection then
		showHint()
	elseif claimId then
		showClaim(claimId, ok == true)
	elseif currentSelection then
		showSelection(currentSelection)
	end
	setStatus(message or "Something went wrong. Try again.", if ok then GOOD_TEXT else BAD_TEXT)
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

function LandPicker.close()
	if isOpen then
		setOpen(false)
	end
end

function LandPicker.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen
	buildGui()
	buildSelectionMarker()
	claimsFolder = workspace:WaitForChild("City"):WaitForChild("Land"):WaitForChild("Claims") :: Folder

	pickButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)
	hereButton.Activated:Connect(function()
		setOpen(true)
	end)

	-- "Free land here" shows only while you stand on land nobody has marked or bought.
	task.spawn(function()
		while true do
			task.wait(0.4)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local free = false
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local seated = humanoid ~= nil and humanoid.SeatPart ~= nil
			if root and not seated and not Hud.isToolOpen() then
				local cellX, cellZ = LandGrid.worldToCell(root.Position)
				free = cellX ~= nil
					and cellZ ~= nil
					and LandGrid.isLand(cellX, cellZ)
					and claimModelAt(cellX, cellZ) == nil
			end
			hereButton.Visible = free
		end
	end)
	actionButton.Activated:Connect(onAction)

	-- Claims are redrawn by the server when anything changes.
	local function claimsChanged()
		refreshPriceMap()
		if isOpen and selectedClaimId and not isBusy then
			showClaim(selectedClaimId, false)
		end
	end
	claimsFolder.ChildAdded:Connect(claimsChanged)
	claimsFolder.ChildRemoved:Connect(claimsChanged)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not isOpen or gameProcessed or isBusy or not isPointer(input) then
			return
		end
		local cellX, cellZ = pointerToCell(input.Position, false)
		if not cellX or not cellZ then
			return
		end
		if not LandGrid.isLand(cellX, cellZ) and not claimModelAt(cellX, cellZ) then
			sizeLabel.Text = "That's a street or the plaza"
			priceLabel.Text = ""
			setStatus("The spawn plaza and its road can't be bought. Drag across the grass.", BAD_TEXT)
			return
		end
		local claim = claimModelAt(cellX, cellZ)
		if claim then
			showClaim(claim:GetAttribute("ClaimId"), true)
			return
		end
		anchorX, anchorZ = cellX, cellZ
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

	-- Keep the countdown in the panel ticking, and the price map following you.
	task.spawn(function()
		while true do
			task.wait(1)
			if isOpen then
				updatePriceMap()
			end
			if isOpen and selectedClaimId and not isBusy then
				showClaim(selectedClaimId, false)
			end
		end
	end)
end

return LandPicker
