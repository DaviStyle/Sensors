--[[
	BuildTool
	The "Build" menu for land you own. Lives in StarterPlayer.StarterPlayerScripts.Client.BuildTool.

	The Build button appears once you own land (or a spot on someone else's land). The menu has five tabs:
		Buildings  ready-made houses, shops, towers, trees, paving
		Roads      road squares, zebra crossings, sidewalks, street lights, fences, benches
		Business   ticket booth, rides, shop counter, laptop workbench (see BusinessRules)
		Scratch    basic pieces (blocks, walls, windows, floors, pillars, roof slopes) that you
		           stack into your own design: point at the ground or at another piece
		Designs    save an area of your scratch pieces as a named design, then place it again
		           anywhere on your land (turned any way); Remove + click a design deletes it
	Under the tabs you pick the colour, trim colour and material. Move the mouse over your land to
	see where it goes (green = fits, red = doesn't), press R or Turn to turn it, and click to place.
	"Paint" recolours something you already built with the chosen colours, "Remove" takes it away.

	This script only asks. The server (BuildService) checks every request and decides.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local BuildCatalog = require(ReplicatedStorage.Shared.BuildCatalog)
local StructureModels = require(ReplicatedStorage.Shared.StructureModels)
local LandClaims = require(ReplicatedStorage.Shared.LandClaims)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local Hud = require(script.Parent.Hud)

local BuildTool = {}

local player = Players.LocalPlayer

local ON = Color3.fromRGB(40, 160, 80)
local OFF = Color3.fromRGB(90, 95, 105)
local PICKED = Color3.fromRGB(70, 110, 200)
local GOOD = Color3.fromRGB(120, 230, 140)
local BAD = Color3.fromRGB(255, 120, 110)
local FITS = Color3.fromRGB(80, 220, 120)
local BLOCKED = Color3.fromRGB(230, 70, 70)

type Target = { which: string, id: string, instance: Instance }

local isOpen = false
local isBusy = false
local tab = "Buildings"
local chosen: string? = nil -- item or piece id
local mode = "Place" -- "Place", "Paint" or "Remove"
local rotation = 0
local look = { color = 1, trim = 1, material = 1 }
local mouseAt: Vector3? = nil -- last mouse position on screen
local designs: { { name: string, w: number, d: number, count: number } } = {}
local dragStart: { x: number, z: number }? = nil -- first corner while dragging out an area to save
local SAVE_AREA = "__save"
local onOpen: (() -> ())? = nil

local buildButton: TextButton
local panel: ScrollingFrame
local statusLabel: TextLabel
local tabButtons: { [string]: TextButton } = {}
local choiceGrid: Frame
local choiceButtons: { [string]: TextButton } = {}
local colorSwatches: { GuiButton } = {}
local trimSwatches: { GuiButton } = {}
local trimSection: { GuiObject } = {}
local lookSection: { GuiObject } = {}
local nameRow: Frame
local nameBox: TextBox
local materialButtons: { TextButton } = {}
local modeButtons: { [string]: TextButton } = {}
local preview: Folder
local ghostBox: Part
local ghostWedge: WedgePart
local highlight: SelectionBox
local claimsFolder: Instance
local structuresFolder: Instance

-- Small helpers ------------------------------------------------------------------------------

local function addCorner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function textButton(name: string, text: string, parent: Instance, order: number?): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.LayoutOrder = order or 0
	button.BackgroundColor3 = OFF
	button.Font = Enum.Font.GothamBold
	button.TextScaled = true
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Text = text
	button.AutoButtonColor = true
	button.Parent = parent
	addCorner(button, 6)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 5)
	padding.PaddingBottom = UDim.new(0, 5)
	padding.PaddingLeft = UDim.new(0, 4)
	padding.PaddingRight = UDim.new(0, 4)
	padding.Parent = button
	return button
end

local function label(text: string, parent: Instance, order: number, height: number): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = order
	l.Size = UDim2.new(1, 0, 0, height)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextScaled = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextColor3 = Color3.fromRGB(220, 220, 225)
	l.Text = text
	l.Parent = parent
	return l
end

local function row(parent: Instance, order: number, height: number, columns: number): Frame
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, 0, 0, height)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	local grid = Instance.new("UIGridLayout")
	grid.CellPadding = UDim2.fromOffset(4, 4)
	grid.CellSize = UDim2.new(1 / columns, -4, 0, height)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = frame
	return frame
end

local function setStatus(text: string, color: Color3?)
	statusLabel.Text = text
	statusLabel.TextColor3 = color or Color3.fromRGB(220, 220, 225)
end

local function attributeRect(model: Instance): LandClaims.Rect
	return {
		minX = model:GetAttribute("MinX"),
		minZ = model:GetAttribute("MinZ"),
		maxX = model:GetAttribute("MaxX"),
		maxZ = model:GetAttribute("MaxZ"),
	}
end

local function myClaims(): { Instance }
	local list = {}
	for _, claim in claimsFolder:GetChildren() do
		if claim:GetAttribute("Status") == "Owned" and claim:GetAttribute("OwnerUserId") == player.UserId then
			table.insert(list, claim)
		end
	end
	return list
end

local function cellsInside(inner: LandClaims.Rect, outer: LandClaims.Rect): boolean
	return inner.minX >= outer.minX
		and inner.maxX <= outer.maxX
		and inner.minZ >= outer.minZ
		and inner.maxZ <= outer.maxZ
end

type Area = { rect: LandClaims.Rect, blocked: { LandClaims.Rect } }

-- Where you can build: your land (except spots you're selling or sold) and spots you bought.
local function myAreas(): { Area }
	local list = {}
	for _, claim in claimsFolder:GetChildren() do
		if claim:GetAttribute("Status") == "Owned" then
			local ok, spots = pcall(HttpService.JSONDecode, HttpService, claim:GetAttribute("SpotsJson") or "[]")
			if not ok then
				spots = {}
			end
			if claim:GetAttribute("OwnerUserId") == player.UserId then
				table.insert(list, { rect = attributeRect(claim), blocked = spots })
			end
			for _, spot in spots do
				if spot.status == "Sold" and spot.ownerUserId == player.UserId then
					table.insert(list, { rect = spot, blocked = {} })
				end
			end
		end
	end
	return list
end

-- Is this rectangle of squares somewhere you can build?
local function rectIsMine(rect: LandClaims.Rect): boolean
	for _, area in myAreas() do
		if cellsInside(rect, area.rect) then
			local clear = true
			for _, spot in area.blocked do
				if LandClaims.overlaps(spot, rect) then
					clear = false
				end
			end
			if clear then
				return true
			end
		end
	end
	return false
end

-- Same rules as the server, so the preview colour is right before you click.
local function itemFits(rect: LandClaims.Rect): boolean
	if not rectIsMine(rect) then
		return false
	end
	for _, structure in structuresFolder:GetChildren() do
		if structure:GetAttribute("StructureId") and LandClaims.overlaps(attributeRect(structure), rect) then
			return false
		end
	end
	return true
end

local function pieceFits(center: Vector3, size: Vector3, bottom: number): boolean
	if bottom + size.Y > BuildCatalog.MAX_BUILD_HEIGHT + 0.01 then
		return false
	end
	local origin = LandGrid.ORIGIN
	local cell = LandGrid.CELL_SIZE
	local function studs(rect: LandClaims.Rect): (number, number, number, number)
		return origin.X + (rect.minX - 1) * cell,
			origin.X + rect.maxX * cell,
			origin.Z + (rect.minZ - 1) * cell,
			origin.Z + rect.maxZ * cell
	end
	local left, right = center.X - size.X / 2, center.X + size.X / 2
	local top, bottomZ = center.Z - size.Z / 2, center.Z + size.Z / 2
	for _, area in myAreas() do
		local minX, maxX, minZ, maxZ = studs(area.rect)
		if left >= minX - 0.01 and right <= maxX + 0.01 and top >= minZ - 0.01 and bottomZ <= maxZ + 0.01 then
			local clear = true
			for _, spot in area.blocked do
				local sx1, sx2, sz1, sz2 = studs(spot)
				if left < sx2 - 0.01 and sx1 < right - 0.01 and top < sz2 - 0.01 and sz1 < bottomZ - 0.01 then
					clear = false
				end
			end
			if clear then
				return true
			end
		end
	end
	return false
end

-- Pointing at the world ------------------------------------------------------------------------

local function rayFromMouse(): Ray?
	if not mouseAt then
		return nil
	end
	return workspace.CurrentCamera:ScreenPointToRay(mouseAt.X, mouseAt.Y)
end

local function cellUnderMouse(): (number?, number?)
	local ray = rayFromMouse()
	if not ray or ray.Direction.Y >= 0 then
		return nil, nil
	end
	local distance = (LandGrid.TOP - ray.Origin.Y) / ray.Direction.Y
	return LandGrid.worldToCell(ray.Origin + ray.Direction * distance, false)
end

local function castFromMouse(): RaycastResult?
	local ray = rayFromMouse()
	if not ray then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { preview, player.Character :: Instance }
	return workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
end

-- Your own built thing under the mouse, for Paint and Remove.
local function targetUnderMouse(): Target?
	local hit = castFromMouse()
	local instance: Instance? = hit and hit.Instance
	while instance and instance ~= structuresFolder do
		local pieceId = instance:GetAttribute("PieceId")
		local structureId = instance:GetAttribute("StructureId")
		if pieceId or structureId then
			if instance:GetAttribute("OwnerUserId") ~= player.UserId then
				return nil
			end
			return {
				which = if pieceId then "piece" else "item",
				id = pieceId or structureId,
				instance = instance,
			}
		end
		instance = instance.Parent
	end
	return nil
end

-- Where a scratch piece would go: on top of, or next to, whatever the mouse points at.
local function piecePlacement(): (Vector3?, number?)
	local hit = castFromMouse()
	if not hit or not chosen then
		return nil, nil
	end
	local size = BuildCatalog.pieceSize(chosen, rotation)
	local normal = hit.Normal
	local position = hit.Position
	local bottom
	local center = position
	if normal.Y > 0.5 then
		bottom = position.Y - LandGrid.TOP
	elseif normal.Y < -0.5 then
		bottom = position.Y - LandGrid.TOP - size.Y
	else
		-- Against a side: sit level with what was hit, pushed out by half the piece
		local part = hit.Instance
		local partBottom = part.Position.Y - part.Size.Y / 2
		bottom = if part:GetAttribute("PieceId")
			then partBottom - LandGrid.TOP
			else position.Y - LandGrid.TOP - size.Y / 2
		local extent = math.abs(normal.X) * size.X + math.abs(normal.Z) * size.Z
		center = position + Vector3.new(normal.X, 0, normal.Z).Unit * (extent / 2)
	end
	local x, z, snappedBottom = BuildCatalog.snapPiece(chosen, rotation, center.X, center.Z, bottom)
	return Vector3.new(x, LandGrid.TOP + snappedBottom + size.Y / 2, z), snappedBottom
end

-- Designs ------------------------------------------------------------------------------------

local function designFor(id: string): { name: string, w: number, d: number, count: number }?
	for _, design in designs do
		if `design:{design.name}` == id then
			return design
		end
	end
	return nil
end

-- Preview ------------------------------------------------------------------------------------

local function hidePreview()
	ghostBox.Parent = nil
	ghostWedge.Parent = nil
	highlight.Adornee = nil
end

local function updatePreview()
	hidePreview()
	if not isOpen then
		return
	end
	if mode ~= "Place" then
		local target = targetUnderMouse()
		if target then
			highlight.Color3 = if mode == "Remove" then BLOCKED else PICKED
			highlight.Adornee = target.instance
		end
		return
	end
	if not chosen then
		return
	end
	if tab == "Designs" then
		local x, z = cellUnderMouse()
		if not x or not z then
			return
		end
		local rect
		if chosen == SAVE_AREA then
			local start = dragStart or { x = x, z = z }
			rect = LandGrid.selectionFromCorners(start.x, start.z, x, z)
		else
			local design = designFor(chosen)
			if not design then
				return
			end
			local w, d = design.w, design.d
			if rotation % 2 == 1 then
				w, d = d, w
			end
			rect = { minX = x, minZ = z, maxX = x + w - 1, maxZ = z + d - 1 }
		end
		local center, size = LandGrid.selectionBounds(rect)
		local inside = rectIsMine(rect)
		local height = if chosen == SAVE_AREA then 0.6 else 4
		ghostBox.Size = Vector3.new(size.X - 0.2, height, size.Y - 0.2)
		ghostBox.CFrame = CFrame.new(center + Vector3.new(0, height / 2, 0))
		ghostBox.Color = if inside then (if chosen == SAVE_AREA then PICKED else FITS) else BLOCKED
		ghostBox.Parent = preview
		return
	end
	if tab == "Scratch" then
		local center, bottom = piecePlacement()
		if not center or not bottom then
			return
		end
		local info = BuildCatalog.pieces[chosen]
		local ghost: BasePart = if info.shape == "Wedge" then ghostWedge else ghostBox
		ghost.Size = info.size
		ghost.CFrame = CFrame.new(center) * BuildCatalog.turn(rotation)
		ghost.Color = if pieceFits(center, BuildCatalog.pieceSize(chosen, rotation), bottom) then FITS else BLOCKED
		ghost.Parent = preview
	else
		local x, z = cellUnderMouse()
		if not x or not z then
			return
		end
		local sizeX, sizeZ = BuildCatalog.footprint(chosen, rotation)
		local rect = { minX = x, minZ = z, maxX = x + sizeX - 1, maxZ = z + sizeZ - 1 }
		local center, size = LandGrid.selectionBounds(rect)
		local height = math.max(BuildCatalog.items[chosen].height, 0.4)
		ghostBox.Size = Vector3.new(size.X - 0.4, height, size.Y - 0.4)
		ghostBox.CFrame = CFrame.new(center + Vector3.new(0, height / 2, 0))
		ghostBox.Color = if itemFits(rect) then FITS else BLOCKED
		ghostBox.Parent = preview
	end
end

-- Menu state ---------------------------------------------------------------------------------

local function refreshLook()
	for index, swatch in colorSwatches do
		(swatch:FindFirstChildOfClass("UIStroke") :: UIStroke).Enabled = index == look.color
	end
	for index, swatch in trimSwatches do
		(swatch:FindFirstChildOfClass("UIStroke") :: UIStroke).Enabled = index == look.trim
	end
	for index, button in materialButtons do
		button.BackgroundColor3 = if index == look.material then PICKED else OFF
	end
	for _, thing in lookSection do
		thing.Visible = tab ~= "Designs"
	end
	for _, thing in trimSection do
		thing.Visible = tab ~= "Scratch" and tab ~= "Designs"
	end
	nameRow.Visible = tab == "Designs"
end

local function refreshButtons()
	for name, button in tabButtons do
		button.BackgroundColor3 = if name == tab then PICKED else OFF
	end
	for id, button in choiceButtons do
		button.BackgroundColor3 = if mode == "Place" and id == chosen then PICKED else OFF
	end
	for name, button in modeButtons do
		if name ~= "Turn" then
			button.BackgroundColor3 = if mode == name then PICKED else Color3.fromRGB(60, 64, 74)
		end
	end
	refreshLook()
end

local function setStatusForState()
	if mode == "Paint" then
		setStatus("Pick colours, then click something you built to paint it.")
	elseif mode == "Remove" then
		setStatus(
			if tab == "Designs"
				then "Click a design in the list to delete it, or something you built to remove it."
				else "Click something you built to remove it."
		)
	elseif tab == "Designs" and not chosen then
		setStatus("Save an area of your scratch pieces, or pick a design to place.")
	elseif chosen == SAVE_AREA then
		setStatus("Type a name above, then drag over your pieces on your land.")
	elseif tab == "Designs" then
		setStatus("Move over your land and click to place your design. R turns it.")
	elseif not chosen then
		setStatus(if tab == "Scratch" then "Pick a piece to stack." else "Pick something to build.")
	elseif tab == "Scratch" then
		setStatus("Point at the ground or another piece and click. R turns it.")
	else
		setStatus("Move over your land and click to place it. R turns it.")
	end
end

local function choose(id: string?)
	chosen = id
	mode = "Place"
	if id and BuildCatalog.items[id] then
		local info = BuildCatalog.items[id]
		look = { color = info.color, trim = info.trim, material = info.material }
	end
	refreshButtons()
	setStatusForState()
	updatePreview()
end

local function setMode(newMode: string)
	mode = if mode == newMode then "Place" else newMode
	refreshButtons()
	setStatusForState()
	updatePreview()
end

local deleteDesign: (string) -> ()

-- A card with a little 3D picture of the item, turned to show its front and side, and its name.
local function pictureButton(id: string, name: string, order: number): TextButton
	local button = Instance.new("TextButton")
	button.Name = id
	button.LayoutOrder = order
	button.BackgroundColor3 = OFF
	button.Text = ""
	button.AutoButtonColor = true
	button.Parent = choiceGrid
	addCorner(button, 8)

	local view = Instance.new("ViewportFrame")
	view.Name = "Picture"
	view.BackgroundTransparency = 1
	view.Position = UDim2.fromOffset(2, 2)
	view.Size = UDim2.new(1, -4, 1, -22)
	view.Ambient = Color3.fromRGB(170, 170, 180)
	view.LightColor = Color3.fromRGB(255, 250, 240)
	view.LightDirection = Vector3.new(-1, -2, -1)
	view.Parent = button

	local info = BuildCatalog.items[id]
	local ok, model =
		pcall(StructureModels.build, id, { color = info.color, trim = info.trim, material = info.material })
	if ok and model then
		model.Parent = view
		local box, size = model:GetBoundingBox()
		local reach = math.max(size.X, size.Y, size.Z)
		local camera = Instance.new("Camera")
		camera.FieldOfView = 40
		local eye = box.Position + Vector3.new(-0.9, 0.7, -1.3).Unit * reach * 1.6
		camera.CFrame = CFrame.lookAt(eye, box.Position)
		camera.Parent = view
		view.CurrentCamera = camera
	end

	local caption = Instance.new("TextLabel")
	caption.Name = "Caption"
	caption.BackgroundTransparency = 1
	caption.AnchorPoint = Vector2.new(0, 1)
	caption.Position = UDim2.new(0, 2, 1, -2)
	caption.Size = UDim2.new(1, -4, 0, 18)
	caption.Font = Enum.Font.GothamBold
	caption.TextSize = 12
	caption.TextColor3 = Color3.new(1, 1, 1)
	caption.TextTruncate = Enum.TextTruncate.AtEnd
	caption.Text = name
	caption.Parent = button
	return button
end

local function fillChoices()
	for _, button in choiceButtons do
		button:Destroy()
	end
	table.clear(choiceButtons)
	local ids, names = {}, {}
	if tab == "Designs" then
		table.insert(ids, SAVE_AREA)
		names[SAVE_AREA] = "+ Save an area"
		for _, design in designs do
			local id = `design:{design.name}`
			table.insert(ids, id)
			names[id] = `{design.name} {design.w}x{design.d}`
		end
	elseif tab == "Scratch" then
		for _, id in BuildCatalog.PIECE_ORDER do
			table.insert(ids, id)
			names[id] = BuildCatalog.pieces[id].name
		end
	else
		for _, category in BuildCatalog.CATEGORIES do
			if category.name == tab then
				for _, id in category.items do
					table.insert(ids, id)
					local info = BuildCatalog.items[id]
					names[id] = if info.size.X * info.size.Y > 1
						then `{info.name} {info.size.X}x{info.size.Y}`
						else info.name
				end
			end
		end
	end
	local withPictures = BuildCatalog.items[ids[1] or ""] ~= nil
	local grid = choiceGrid:FindFirstChildOfClass("UIGridLayout") :: UIGridLayout
	grid.CellSize = if withPictures then UDim2.new(1 / 3, -4, 0, 84) else UDim2.new(1 / 2, -4, 0, 28)
	for order, id in ids do
		local button = if withPictures
			then pictureButton(id, BuildCatalog.items[id].name, order)
			else textButton(id, names[id], choiceGrid, order)
		button.Activated:Connect(function()
			if tab == "Designs" and mode == "Remove" and id ~= SAVE_AREA then
				deleteDesign(id)
				return
			end
			choose(if chosen == id and mode == "Place" then nil else id)
		end)
		choiceButtons[id] = button
	end
end

local function refreshDesigns()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("ListDesigns")
	if not remote then
		return
	end
	local ok, list = pcall(function()
		return remote:InvokeServer()
	end)
	if ok and type(list) == "table" then
		designs = list
	end
	if tab == "Designs" then
		fillChoices()
		refreshButtons()
	end
end

local function setTab(newTab: string)
	tab = newTab
	dragStart = nil
	fillChoices()
	choose(nil)
	if newTab == "Designs" then
		task.spawn(refreshDesigns)
	end
end

-- While building, hide the floating "OWNED by" label over your own land so it doesn't block the view.
local function showOwnLabels(show: boolean)
	for _, claim in myClaims() do
		local billboard = claim:FindFirstChild("Label", true)
		if billboard and billboard:IsA("BillboardGui") then
			billboard.Enabled = show
		end
	end
end

local function setOpen(open: boolean)
	if open and onOpen then
		onOpen()
	end
	isOpen = open
	showOwnLabels(not open)
	panel.Visible = open
	Hud.setToolOpen(buildButton, open, function()
		setOpen(false)
	end)
	choose(nil)
end

local function ask(remoteName: string, ...: any)
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild(remoteName)
	if not remote then
		return
	end
	isBusy = true
	local ok, message = remote:InvokeServer(...)
	isBusy = false
	setStatus(message or "Something went wrong. Try again.", if ok then GOOD else BAD)
	updatePreview()
end

deleteDesign = function(id: string)
	local design = designFor(id)
	if design then
		ask("DeleteDesign", design.name)
		if chosen == id then
			chosen = nil
		end
		refreshDesigns()
	end
end

local function finishSaveArea()
	local start = dragStart
	dragStart = nil
	local x, z = cellUnderMouse()
	if not start or not x or not z then
		updatePreview()
		return
	end
	ask("SaveDesign", nameBox.Text, LandGrid.selectionFromCorners(start.x, start.z, x, z))
	refreshDesigns()
end

local function click()
	if tab == "Designs" and mode == "Place" and chosen then
		local x, z = cellUnderMouse()
		if not x or not z then
			return
		end
		if chosen == SAVE_AREA then
			dragStart = { x = x, z = z }
			updatePreview()
		else
			local design = designFor(chosen)
			if design then
				ask("PlaceDesign", design.name, x, z, rotation)
			end
		end
		return
	end
	if mode ~= "Place" then
		local target = targetUnderMouse()
		if not target then
			return
		end
		if mode == "Remove" then
			ask("RemoveBuilt", target.which, target.id)
		else
			ask("PaintBuilt", target.which, target.id, look)
		end
		return
	end
	if not chosen then
		return
	end
	if tab == "Scratch" then
		local center, bottom = piecePlacement()
		if center and bottom then
			ask("PlacePiece", chosen, center.X, center.Z, bottom, rotation, look)
		end
	else
		local x, z = cellUnderMouse()
		if x and z then
			ask("PlaceStructure", chosen, x, z, rotation, look)
		end
	end
end

-- Building the menu --------------------------------------------------------------------------

local function swatchRow(parent: Instance, order: number, onPick: (number) -> ()): { GuiButton }
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, 0, 0, 18)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	local grid = Instance.new("UIGridLayout")
	grid.CellPadding = UDim2.fromOffset(3, 3)
	grid.CellSize = UDim2.fromOffset(16, 16)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = frame
	local swatches = {}
	for index, entry in BuildCatalog.COLORS do
		local swatch = Instance.new("TextButton")
		swatch.Name = entry.name
		swatch.Text = ""
		swatch.LayoutOrder = index
		swatch.BackgroundColor3 = entry.color
		swatch.Parent = frame
		addCorner(swatch, 4)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Color3.new(1, 1, 1)
		stroke.Thickness = 2
		stroke.Enabled = false
		stroke.Parent = swatch
		swatch.Activated:Connect(function()
			onPick(index)
		end)
		table.insert(swatches, swatch)
	end
	return swatches
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "BuildToolGui"
	gui.ResetOnSpawn = false
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	buildButton = textButton("BuildButton", "Build", gui)
	buildButton.BackgroundColor3 = ON
	buildButton.Visible = false
	Hud.menuItem(buildButton, 2, "🔨", "Houses, roads, businesses, your designs")

	-- On the right, clear of the chat window (top left) and the wallet (top right). It scrolls
	-- when the screen is short.
	panel = Instance.new("ScrollingFrame")
	panel.Name = "BuildPanel"
	panel.CanvasSize = UDim2.new()
	panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
	panel.ScrollBarThickness = 5
	panel.ScrollingDirection = Enum.ScrollingDirection.Y
	panel.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	panel.BackgroundTransparency = 0.1
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = gui
	addCorner(panel, 12)
	Hud.placePanel(panel, 262)

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = panel

	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 5)
	list.Parent = panel

	local title = label("Build on your land", panel, 1, 22)
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextColor3 = Color3.new(1, 1, 1)

	local tabs = row(panel, 2, 26, 3)
	for order, name in { "Buildings", "Roads", "Business", "Scratch", "Designs" } do
		local button = textButton(name, name, tabs, order)
		button.Activated:Connect(function()
			setTab(name)
		end)
		tabButtons[name] = button
	end

	nameRow = Instance.new("Frame")
	nameRow.LayoutOrder = 3
	nameRow.Size = UDim2.new(1, 0, 0, 28)
	nameRow.BackgroundTransparency = 1
	nameRow.Visible = false
	nameRow.Parent = panel
	nameBox = Instance.new("TextBox")
	nameBox.Size = UDim2.fromScale(1, 1)
	nameBox.BackgroundColor3 = Color3.fromRGB(45, 48, 56)
	nameBox.Font = Enum.Font.Gotham
	nameBox.TextSize = 15
	nameBox.TextColor3 = Color3.new(1, 1, 1)
	nameBox.PlaceholderText = "Design name"
	nameBox.PlaceholderColor3 = Color3.fromRGB(150, 150, 160)
	nameBox.Text = ""
	nameBox.ClearTextOnFocus = false
	nameBox.Parent = nameRow
	addCorner(nameBox, 6)

	choiceGrid = row(panel, 4, 28, 2)

	local colourLabel = label("Colour", panel, 5, 14)
	colorSwatches = swatchRow(panel, 6, function(index)
		look.color = index
		refreshLook()
	end)
	local trimLabel = label("Trim / roof", panel, 7, 14)
	local trimRow: Frame? = nil
	trimSwatches = swatchRow(panel, 8, function(index)
		look.trim = index
		refreshLook()
	end)
	trimRow = (trimSwatches[1] :: GuiButton).Parent :: Frame
	trimSection = { trimLabel, trimRow :: Frame }

	local materialLabel = label("Material", panel, 9, 14)
	local materials = row(panel, 10, 22, 3)
	lookSection = {
		colourLabel,
		(colorSwatches[1] :: GuiButton).Parent :: Frame,
		materialLabel,
		materials,
	}
	for index, entry in BuildCatalog.MATERIALS do
		local button = textButton(entry.name, entry.name, materials, index)
		button.Activated:Connect(function()
			look.material = index
			refreshLook()
		end)
		table.insert(materialButtons, button)
	end

	local actions = row(panel, 11, 26, 3)
	local turn = textButton("Turn", "Turn (R)", actions, 1)
	turn.BackgroundColor3 = Color3.fromRGB(60, 64, 74)
	turn.Activated:Connect(function()
		rotation = (rotation + 1) % 4
		updatePreview()
	end)
	modeButtons.Turn = turn
	for order, name in { "Paint", "Remove" } do
		local button = textButton(name, name, actions, order + 1)
		button.Activated:Connect(function()
			setMode(name)
		end)
		modeButtons[name] = button
	end

	statusLabel = label("", panel, 12, 34)
	statusLabel.Font = Enum.Font.Gotham
	statusLabel.TextWrapped = true
	statusLabel.TextXAlignment = Enum.TextXAlignment.Center

	-- Previews live under the camera, so only this player sees them
	preview = Instance.new("Folder")
	preview.Name = "BuildPreview"
	preview.Parent = workspace.CurrentCamera

	local function setupGhost(ghost: BasePart)
		ghost.Name = "Ghost"
		ghost.Anchored = true
		ghost.CanCollide = false
		ghost.CanQuery = false
		ghost.CanTouch = false
		ghost.CastShadow = false
		ghost.Transparency = 0.5
		ghost.Material = Enum.Material.SmoothPlastic
	end
	ghostBox = Instance.new("Part")
	setupGhost(ghostBox)
	ghostWedge = Instance.new("WedgePart")
	setupGhost(ghostWedge)

	highlight = Instance.new("SelectionBox")
	highlight.LineThickness = 0.15
	highlight.SurfaceTransparency = 0.8
	highlight.Parent = preview
end

function BuildTool.close()
	if isOpen then
		setOpen(false)
	end
end

function BuildTool.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen
	buildGui()
	local land = workspace:WaitForChild("City"):WaitForChild("Land")
	claimsFolder = land:WaitForChild("Claims")
	structuresFolder = land:WaitForChild("Structures")
	setTab("Buildings")

	buildButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	-- Show the Build button only to players who own land.
	local function refreshButton()
		local owns = #myAreas() > 0
		buildButton.Visible = owns
		if not owns then
			BuildTool.close()
		end
		showOwnLabels(not isOpen)
		updatePreview()
	end
	claimsFolder.ChildAdded:Connect(refreshButton)
	claimsFolder.ChildRemoved:Connect(refreshButton)
	structuresFolder.ChildAdded:Connect(updatePreview)
	structuresFolder.ChildRemoved:Connect(updatePreview)
	refreshButton()

	UserInputService.InputChanged:Connect(function(input)
		if isOpen and input.UserInputType == Enum.UserInputType.MouseMovement then
			mouseAt = input.Position
			updatePreview()
		end
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not isOpen or gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.R then
			rotation = (rotation + 1) % 4
			updatePreview()
			return
		end
		local isClick = input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		if not isClick or isBusy then
			return
		end
		mouseAt = input.Position
		click()
	end)

	UserInputService.InputEnded:Connect(function(input)
		local isRelease = input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		if isOpen and isRelease and dragStart then
			mouseAt = input.Position
			finishSaveArea()
		end
	end)
end

return BuildTool
