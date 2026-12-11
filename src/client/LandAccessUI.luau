--[[
	LandAccessUI
	Everything players see about who may go where. Lives in
	StarterPlayer.StarterPlayerScripts.Client.LandAccessUI.

	- The "Who can come in" button (for land owners and spot owners) opens a panel to:
		pick Open, Visit only or Private for each piece of land you own,
		see and remove your guest list and building passes,
		mark spots of your land to sell (type a price, press Mark a spot, drag over empty ground),
		open or close spots you bought on other people's land,
		accept or refuse offers to buy your land, and take back your own offers.
	- Private land and other people's spots you can't go into get a see-through red wall.
	- "Ask to enter" shows up next to private land, and after you're stopped at a building on
	  Visit only land ("Ask to go into the Small house").
	- Owners get a pop-up when someone asks: Just this visit, Always, or Refuse.
	- "Offer to buy this land" shows when you stand on (or next to) someone else's land.
	- Short notices from the server show at the top of the screen.
	The server (LandAccess) makes the real decisions; this only shows them.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local LandAccessRules = require(ReplicatedStorage.Shared.LandAccessRules)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local LandAccessUI = {}

local player = Players.LocalPlayer

local ON = Color3.fromRGB(46, 160, 90)
local OFF = Color3.fromRGB(60, 66, 78)
local RED = Color3.fromRGB(200, 70, 70)
local BLUE = Color3.fromRGB(70, 130, 255)
local PANEL = Color3.fromRGB(25, 28, 34)
local TEXT = Color3.fromRGB(220, 225, 235)
local DIM = Color3.fromRGB(170, 178, 190)
local GOLD = Color3.fromRGB(255, 220, 110)
local WALL_COLOR = Color3.fromRGB(230, 70, 70)
local SPOT_COLOR = Color3.fromRGB(255, 215, 60)
local WALL_HEIGHT = 60
local ASK_DISTANCE = 14 -- studs from private land at which "Ask to enter" shows
local BLOCKED_ASK_SECONDS = 20 -- how long "Ask to go into..." stays after being stopped at a building

local remotes: Folder
local claimsFolder: Folder
local walls: Folder
local onOpen: (() -> ())? = nil

local accessButton: TextButton
local panel: ScrollingFrame
local content: Frame
local statusLabel: TextLabel
local askButton: TextButton
local noticeLabel: TextLabel
local requestFrame: Frame
local requestText: TextLabel
local spotPreview: Part

local isOpen = false
local landIndex = 1
local typing = false
local dirty = false
local spotPrice = ""
local markingSpot = false
local dragStart: { x: number, z: number }? = nil
local ask: { claimId: string, buildingKey: string? }? = nil
local blocked: { claimId: string, buildingKey: string, buildingName: string, ownerName: string, at: number }? = nil
local visitLand: { [string]: boolean } = {} -- land you have a pass to for this visit
local requests: { any } = {}
local offers: { received: { any }, made: { any } } = { received = {}, made = {} } -- from GetLandOffers
local confirmAccept: string? = nil -- the offer whose Accept was pressed once ("Sure?")
local offerButton: TextButton
local offerFrame: Frame
local offerText: TextLabel
local offerBox: TextBox
local offerClaimId: string? = nil -- land the offer button is for
local noticeToken = 0

local function addCorner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function addList(parent: Instance, gap: number, horizontal: boolean?)
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, gap)
	if horizontal then
		layout.FillDirection = Enum.FillDirection.Horizontal
	end
	layout.Parent = parent
end

local function makeButton(name: string, text: string, parent: Instance, color: Color3?): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.BackgroundColor3 = color or OFF
	button.Font = Enum.Font.GothamBold
	button.TextScaled = true
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Text = text
	button.Parent = parent
	addCorner(button, 8)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 6)
	padding.PaddingBottom = UDim.new(0, 6)
	padding.PaddingLeft = UDim.new(0, 6)
	padding.PaddingRight = UDim.new(0, 6)
	padding.Parent = button
	return button
end

local function makeLabel(text: string, parent: Instance, order: number, bold: boolean?): TextLabel
	local label = Instance.new("TextLabel")
	label.LayoutOrder = order
	label.Size = UDim2.fromScale(1, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundTransparency = 1
	label.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
	label.TextWrapped = true
	label.TextSize = if bold then 16 else 14
	label.TextColor3 = if bold then GOLD else TEXT
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = text
	label.Parent = parent
	return label
end

local function makeRow(parent: Instance, order: number, height: number): Frame
	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, height)
	row.BackgroundTransparency = 1
	row.Parent = parent
	return row
end

-- A line of text with a button on the right.
local function makeItem(parent: Instance, order: number, text: string, buttonText: string, color: Color3): TextButton
	local row = makeRow(parent, order, 30)
	local label = makeLabel(text, row, 0)
	label.AutomaticSize = Enum.AutomaticSize.None
	label.Size = UDim2.new(1, -92, 1, 0)
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.TextWrapped = false
	local button = makeButton(buttonText, buttonText, row, color)
	button.AnchorPoint = Vector2.new(1, 0)
	button.Position = UDim2.fromScale(1, 0)
	button.Size = UDim2.new(0, 86, 1, 0)
	return button
end

local function decode(claim: Instance, attribute: string): { any }
	local ok, value = pcall(HttpService.JSONDecode, HttpService, claim:GetAttribute(attribute) or "[]")
	return if ok and type(value) == "table" then value else {}
end

local function myClaims(): { Instance }
	local list = {}
	for _, claim in claimsFolder:GetChildren() do
		if claim:GetAttribute("Status") == "Owned" and claim:GetAttribute("OwnerUserId") == player.UserId then
			table.insert(list, claim)
		end
	end
	table.sort(list, function(a, b)
		return tostring(a:GetAttribute("ClaimId")) < tostring(b:GetAttribute("ClaimId"))
	end)
	return list
end

-- Spots you bought on other people's land: { claim, spot }
local function mySpots(): { { claim: Instance, spot: any } }
	local list = {}
	for _, claim in claimsFolder:GetChildren() do
		for _, spot in decode(claim, "SpotsJson") do
			if spot.status == "Sold" and spot.ownerUserId == player.UserId then
				table.insert(list, { claim = claim, spot = spot })
			end
		end
	end
	return list
end

-- May the local player come onto this claim? (Same rule as the server, from the claim's attributes.)
local function mayEnter(claim: Instance): boolean
	if claim:GetAttribute("Access") ~= "Private" or visitLand[claim:GetAttribute("ClaimId")] then
		return true
	end
	local allowed = claim:GetAttribute("AllowedIds")
	return type(allowed) == "string" and string.find(allowed, `,{player.UserId},`, 1, true) ~= nil
end

local function boxOf(rect: any): (number, number, number, number)
	local origin = LandGrid.ORIGIN
	local cell = LandGrid.CELL_SIZE
	return origin.X + (rect.minX - 1) * cell,
		origin.X + rect.maxX * cell,
		origin.Z + (rect.minZ - 1) * cell,
		origin.Z + rect.maxZ * cell
end

local function rectOf(claim: Instance): any
	return {
		minX = claim:GetAttribute("MinX"),
		maxX = claim:GetAttribute("MaxX"),
		minZ = claim:GetAttribute("MinZ"),
		maxZ = claim:GetAttribute("MaxZ"),
	}
end

local function showNotice(text: string)
	noticeToken += 1
	local token = noticeToken
	noticeLabel.Text = text
	noticeLabel.Visible = true
	task.delay(4, function()
		if noticeToken == token then
			noticeLabel.Visible = false
		end
	end)
end

local function setStatus(text: string, good: boolean?)
	statusLabel.Text = text
	statusLabel.TextColor3 = if good == false then Color3.fromRGB(255, 120, 110) else TEXT
end

-- Red see-through walls around places you can't go into.
local function addWalls(rect: any, name: string)
	local minX, maxX, minZ, maxZ = boxOf(rect)
	local centerY = LandGrid.TOP + WALL_HEIGHT / 2
	local sides = {
		{ Vector3.new(maxX - minX, WALL_HEIGHT, 1), Vector3.new((minX + maxX) / 2, centerY, minZ) },
		{ Vector3.new(maxX - minX, WALL_HEIGHT, 1), Vector3.new((minX + maxX) / 2, centerY, maxZ) },
		{ Vector3.new(1, WALL_HEIGHT, maxZ - minZ), Vector3.new(minX, centerY, (minZ + maxZ) / 2) },
		{ Vector3.new(1, WALL_HEIGHT, maxZ - minZ), Vector3.new(maxX, centerY, (minZ + maxZ) / 2) },
	}
	for _, side in sides do
		local wall = Instance.new("Part")
		wall.Name = name
		wall.Anchored = true
		wall.CanCollide = true
		wall.CanQuery = false
		wall.CanTouch = false
		wall.CastShadow = false
		wall.Material = Enum.Material.ForceField
		wall.Color = WALL_COLOR
		wall.Transparency = 0.3
		wall.Size = side[1]
		wall.Position = side[2]
		wall.Parent = walls
	end
end

local function refreshWalls()
	walls:ClearAllChildren()
	for _, claim in claimsFolder:GetChildren() do
		if claim:GetAttribute("Status") == "Owned" then
			if not mayEnter(claim) then
				addWalls(rectOf(claim), `Wall_{claim:GetAttribute("ClaimId")}`)
			else
				for _, spot in decode(claim, "SpotsJson") do
					if not LandAccessRules.canEnterSpot(spot, player.UserId) then
						addWalls(spot, `SpotWall_{spot.id}`)
					end
				end
			end
		end
	end
end

-- The "Ask" button: after being stopped at a building, or when next to private land.
local function refreshAskButton()
	ask = nil
	if blocked and os.clock() - blocked.at < BLOCKED_ASK_SECONDS then
		ask = { claimId = blocked.claimId, buildingKey = blocked.buildingKey }
		askButton.Text = `Ask {blocked.ownerName} to go into the {blocked.buildingName}`
	else
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local position = root.Position
			for _, claim in claimsFolder:GetChildren() do
				if claim:GetAttribute("Status") == "Owned" and not mayEnter(claim) then
					local minX, maxX, minZ, maxZ = boxOf(rectOf(claim))
					local dx = math.max(minX - position.X, 0, position.X - maxX)
					local dz = math.max(minZ - position.Z, 0, position.Z - maxZ)
					if math.sqrt(dx * dx + dz * dz) < ASK_DISTANCE then
						ask = { claimId = claim:GetAttribute("ClaimId") }
						askButton.Text = `Ask {claim:GetAttribute("OwnerName")} to let you in`
						break
					end
				end
			end
		end
	end
	askButton.Visible = ask ~= nil
end

-- "Offer to buy this land" while you're on (or right next to) land someone else owns.
local function refreshOfferButton()
	offerClaimId = nil
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root and not ask then
		local position = root.Position
		for _, claim in claimsFolder:GetChildren() do
			if claim:GetAttribute("Status") == "Owned" and claim:GetAttribute("OwnerUserId") ~= player.UserId then
				local minX, maxX, minZ, maxZ = boxOf(rectOf(claim))
				local dx = math.max(minX - position.X, 0, position.X - maxX)
				local dz = math.max(minZ - position.Z, 0, position.Z - maxZ)
				if math.sqrt(dx * dx + dz * dz) < 6 then
					offerClaimId = claim:GetAttribute("ClaimId")
					offerButton.Text = `Offer to buy {claim:GetAttribute("OwnerName")}'s land`
					break
				end
			end
		end
	end
	offerButton.Visible = offerClaimId ~= nil and not offerFrame.Visible
end

local function call(remoteName: string, ...: any): boolean
	setStatus("Saving...")
	local ok, message = remotes:WaitForChild(remoteName):InvokeServer(...)
	setStatus(message, ok)
	return ok
end

local function currentClaim(): Instance?
	local list = myClaims()
	if #list == 0 then
		return nil
	end
	landIndex = math.clamp(landIndex, 1, #list)
	return list[landIndex]
end

-- Panel ------------------------------------------------------------------------------------------

-- LayoutOrder for the next row of the panel, top to bottom.
local rowCount = 0
local function nextOrder(): number
	rowCount += 1
	return rowCount
end

local function showLand(claim: Instance)
	local count = #myClaims()
	local rect = rectOf(claim)
	local claimId = claim:GetAttribute("ClaimId")

	local chooser = makeRow(content, nextOrder(), 28)
	local width, depth = rect.maxX - rect.minX + 1, rect.maxZ - rect.minZ + 1
	local title = makeLabel(
		if count > 1
			then `Your land {landIndex} of {count} ({width} x {depth})`
			else `Your land ({width} x {depth} squares)`,
		chooser,
		0
	)
	title.AutomaticSize = Enum.AutomaticSize.None
	title.Position = UDim2.fromOffset(34, 0)
	title.Size = UDim2.new(1, -68, 1, 0)
	title.TextXAlignment = Enum.TextXAlignment.Center
	if count > 1 then
		local previous = makeButton("Previous", "<", chooser)
		previous.Size = UDim2.fromOffset(28, 28)
		local nextLand = makeButton("Next", ">", chooser)
		nextLand.AnchorPoint = Vector2.new(1, 0)
		nextLand.Position = UDim2.fromScale(1, 0)
		nextLand.Size = UDim2.fromOffset(28, 28)
		previous.Activated:Connect(function()
			landIndex = if landIndex <= 1 then count else landIndex - 1
			LandAccessUI.refresh()
		end)
		nextLand.Activated:Connect(function()
			landIndex = if landIndex >= count then 1 else landIndex + 1
			LandAccessUI.refresh()
		end)
	end

	local levels = makeRow(content, nextOrder(), 36)
	levels.Name = "Levels"
	addList(levels, 6, true)
	local level = claim:GetAttribute("Access") or "Open"
	for i, name in LandAccessRules.LEVELS do
		local button = makeButton(name, LandAccessRules.NAMES[name], levels, if name == level then ON else OFF)
		button.LayoutOrder = i
		button.Size = UDim2.new(1 / 3, -4, 1, 0)
		button.Activated:Connect(function()
			call("SetLandAccess", claimId, name)
		end)
	end
	makeLabel(LandAccessRules.DESCRIPTIONS[level] or "", content, nextOrder()).TextColor3 = DIM

	-- Guest list
	makeLabel("Guest list (always allowed in)", content, nextOrder(), true)
	local guests = decode(claim, "GuestsJson")
	table.sort(guests, function(a, b)
		return tostring(a.name) < tostring(b.name)
	end)
	if #guests == 0 then
		makeLabel('Nobody yet. Add someone below, or pick "Always" when they ask.', content, nextOrder()).TextColor3 =
			DIM
	end
	for _, guest in guests do
		makeItem(content, nextOrder(), tostring(guest.name), "Remove", RED).Activated:Connect(function()
			call("RemoveGuest", claimId, guest.userId)
		end)
	end
	local addRow = makeRow(content, nextOrder(), 30)
	local nameBox = Instance.new("TextBox")
	nameBox.Name = "GuestName"
	nameBox.Size = UDim2.new(1, -92, 1, 0)
	nameBox.BackgroundColor3 = Color3.fromRGB(55, 60, 72)
	nameBox.Font = Enum.Font.Gotham
	nameBox.TextSize = 14
	nameBox.TextColor3 = Color3.new(1, 1, 1)
	nameBox.PlaceholderText = "Add by username"
	nameBox.ClearTextOnFocus = false
	nameBox.Text = ""
	nameBox.Parent = addRow
	addCorner(nameBox, 6)
	nameBox.Focused:Connect(function()
		typing = true
	end)
	nameBox.FocusLost:Connect(function()
		typing = false
		if dirty then
			dirty = false
			LandAccessUI.refresh()
		end
	end)
	local add = makeButton("AddGuest", "Add", addRow, ON)
	add.AnchorPoint = Vector2.new(1, 0)
	add.Position = UDim2.fromScale(1, 0)
	add.Size = UDim2.new(0, 86, 1, 0)
	add.Activated:Connect(function()
		call("AddGuest", claimId, nameBox.Text)
	end)

	-- Building passes
	local passes = decode(claim, "BuildingPassesJson")
	if #passes > 0 then
		makeLabel("Building passes", content, nextOrder(), true)
		table.sort(passes, function(a, b)
			return `{a.building}{a.name}` < `{b.building}{b.name}`
		end)
		for _, pass in passes do
			makeItem(content, nextOrder(), `{pass.name} · {pass.building}`, "Remove", RED).Activated:Connect(function()
				call("RemoveGuest", claimId, pass.userId, pass.key)
			end)
		end
	end

	-- Offers to buy this land
	local landOffers = {}
	for _, offer in offers.received do
		if offer.claimId == claimId then
			table.insert(landOffers, offer)
		end
	end
	if #landOffers > 0 then
		makeLabel("Offers to buy this land", content, nextOrder(), true)
		makeLabel(
			"If you accept, the land and what you built on it go to them, and you get all the KTs.",
			content,
			nextOrder()
		).TextColor3 =
			DIM
		for _, offer in landOffers do
			local id = `{claimId}/{offer.userId}`
			local row = makeRow(content, nextOrder(), 30)
			local label = makeLabel(`{offer.name} · {LandGrid.formatKTs(offer.amount)}`, row, 0)
			label.AutomaticSize = Enum.AutomaticSize.None
			label.Size = UDim2.new(1, -130, 1, 0)
			label.TextTruncate = Enum.TextTruncate.AtEnd
			label.TextWrapped = false
			local sure = confirmAccept == id
			local accept = makeButton("Accept", if sure then "Sure?" else "Accept", row, ON)
			accept.AnchorPoint = Vector2.new(1, 0)
			accept.Position = UDim2.new(1, -56, 0, 0)
			accept.Size = UDim2.new(0, 70, 1, 0)
			local no = makeButton("No", "No", row, RED)
			no.AnchorPoint = Vector2.new(1, 0)
			no.Position = UDim2.fromScale(1, 0)
			no.Size = UDim2.new(0, 50, 1, 0)
			accept.Activated:Connect(function()
				if confirmAccept ~= id then
					confirmAccept = id
					setStatus(`Press Sure? to sell this land to {offer.name}.`)
					LandAccessUI.refresh()
					return
				end
				confirmAccept = nil
				call("AnswerLandOffer", claimId, offer.userId, true)
				LandAccessUI.loadOffers()
			end)
			no.Activated:Connect(function()
				confirmAccept = nil
				call("AnswerLandOffer", claimId, offer.userId, false)
				LandAccessUI.loadOffers()
			end)
		end
	end

	-- Spots to sell
	makeLabel("Sell a spot of this land", content, nextOrder(), true)
	local sellRow = makeRow(content, nextOrder(), 32)
	local priceBox = Instance.new("TextBox")
	priceBox.Name = "SpotPrice"
	priceBox.Size = UDim2.new(0.42, -4, 1, 0)
	priceBox.BackgroundColor3 = Color3.fromRGB(55, 60, 72)
	priceBox.Font = Enum.Font.GothamBold
	priceBox.TextSize = 15
	priceBox.TextColor3 = Color3.new(1, 1, 1)
	priceBox.PlaceholderText = "Price (KTs)"
	priceBox.ClearTextOnFocus = false
	priceBox.Text = spotPrice
	priceBox.Parent = sellRow
	addCorner(priceBox, 6)
	priceBox.Focused:Connect(function()
		typing = true
	end)
	priceBox:GetPropertyChangedSignal("Text"):Connect(function()
		spotPrice = priceBox.Text
	end)
	priceBox.FocusLost:Connect(function()
		typing = false
		if dirty then
			dirty = false
			LandAccessUI.refresh()
		end
	end)
	local mark = makeButton("MarkSpot", if markingSpot then "Drag on your land..." else "Mark a spot", sellRow, BLUE)
	mark.AnchorPoint = Vector2.new(1, 0)
	mark.Position = UDim2.fromScale(1, 0)
	mark.Size = UDim2.fromScale(0.58, 1)
	mark.Activated:Connect(function()
		local price = tonumber(spotPrice)
		if not price or price < 1 or price ~= math.floor(price) then
			setStatus("Type a price first (whole KTs).", false)
			return
		end
		markingSpot = not markingSpot
		setStatus(if markingSpot then "Now drag over an empty area of your land." else "")
		LandAccessUI.refresh()
	end)
	local spots = decode(claim, "SpotsJson")
	table.sort(spots, function(a, b)
		return `{a.minX},{a.minZ}` < `{b.minX},{b.minZ}`
	end)
	for _, spot in spots do
		local size = `{spot.maxX - spot.minX + 1}x{spot.maxZ - spot.minZ + 1} spot`
		if spot.status == "Sold" then
			makeLabel(`{size} · sold to {spot.ownerName}`, content, nextOrder()).TextColor3 = DIM
		else
			makeItem(content, nextOrder(), `{size} · {LandGrid.formatKTs(spot.price)}`, "Cancel", RED).Activated:Connect(
				function()
					call("CancelSpot", claimId, spot.id)
				end
			)
		end
	end
end

local function showMySpots()
	local spots = mySpots()
	if #spots == 0 then
		return
	end
	makeLabel("Spots you bought", content, nextOrder(), true)
	makeLabel("Only you can go into your spot, unless you open it (for a shop, say).", content, nextOrder()).TextColor3 =
		DIM
	for _, entry in spots do
		local spot = entry.spot
		local open = spot.access == "Open"
		local text = `On {entry.claim:GetAttribute("OwnerName")}'s land · {if open then "Open" else "Private"}`
		makeItem(content, nextOrder(), text, if open then "Make private" else "Open it", if open then RED else ON).Activated:Connect(
			function()
				call("SetSpotAccess", entry.claim:GetAttribute("ClaimId"), spot.id, if open then "Private" else "Open")
			end
		)
	end
end

local function showMyOffers()
	if #offers.made == 0 then
		return
	end
	makeLabel("Your offers", content, nextOrder(), true)
	makeLabel("Your KTs are held until the owner answers.", content, nextOrder()).TextColor3 = DIM
	for _, offer in offers.made do
		makeItem(content, nextOrder(), `{offer.land} · {LandGrid.formatKTs(offer.amount)}`, "Take back", RED).Activated:Connect(
			function()
				call("WithdrawLandOffer", offer.claimId)
				LandAccessUI.loadOffers()
			end
		)
	end
end

function LandAccessUI.refresh()
	if not isOpen then
		return
	end
	if typing then
		dirty = true
		return
	end
	-- Rebuild the rows, keeping the scroll position (the list shrinks to nothing for a moment)
	local scroll = panel.CanvasPosition
	for _, child in content:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
	rowCount = 0
	local claim = currentClaim()
	if claim then
		showLand(claim)
	end
	showMySpots()
	showMyOffers()
	task.defer(function()
		panel.CanvasPosition = scroll
	end)
end

function LandAccessUI.loadOffers()
	task.spawn(function()
		local ok, result = pcall(function()
			return remotes:WaitForChild("GetLandOffers"):InvokeServer()
		end)
		if ok and type(result) == "table" then
			offers = { received = result.received or {}, made = result.made or {} }
			accessButton.Visible = #myClaims() > 0 or #mySpots() > 0 or #offers.made > 0
			LandAccessUI.refresh()
		end
	end)
end

local function setOpen(open: boolean)
	if open and onOpen then
		onOpen()
	end
	isOpen = open
	panel.Visible = open
	accessButton.Text = if open then "Done" else "Who can come in"
	accessButton.BackgroundColor3 = if open then OFF else BLUE
	markingSpot = false
	dragStart = nil
	spotPreview.Parent = nil
	confirmAccept = nil
	setStatus("")
	LandAccessUI.refresh()
	if open then
		LandAccessUI.loadOffers()
	end
end

-- Marking a spot: drag over the ground -----------------------------------------------------------

local function cellUnder(screen: Vector2): (number?, number?)
	local camera = workspace.CurrentCamera
	local ray = camera:ScreenPointToRay(screen.X, screen.Y)
	if math.abs(ray.Direction.Y) < 1e-4 then
		return nil, nil
	end
	local t = (LandGrid.TOP - ray.Origin.Y) / ray.Direction.Y
	if t < 0 then
		return nil, nil
	end
	return LandGrid.worldToCell(ray.Origin + ray.Direction * t)
end

local function dragRect(x: number, z: number): any
	local start = dragStart :: { x: number, z: number }
	return {
		minX = math.min(start.x, x),
		maxX = math.max(start.x, x),
		minZ = math.min(start.z, z),
		maxZ = math.max(start.z, z),
	}
end

local function showSpotPreview(rect: any)
	local center, size = LandGrid.selectionBounds(rect)
	spotPreview.Size = Vector3.new(size.X - 0.2, 0.6, size.Y - 0.2)
	spotPreview.CFrame = CFrame.new(center + Vector3.new(0, 0.3, 0))
	spotPreview.Parent = workspace
end

local function watchDragging()
	local function isPress(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if markingSpot and not gameProcessed and isPress(input) then
			local x, z = cellUnder(Vector2.new(input.Position.X, input.Position.Y))
			if x and z then
				dragStart = { x = x, z = z }
				showSpotPreview(dragRect(x, z))
			end
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if
			markingSpot
			and dragStart
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			local x, z = cellUnder(Vector2.new(input.Position.X, input.Position.Y))
			if x and z then
				showSpotPreview(dragRect(x, z))
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if markingSpot and dragStart and isPress(input) then
			local x, z = cellUnder(Vector2.new(input.Position.X, input.Position.Y))
			local start = dragStart :: { x: number, z: number }
			local rect = dragRect(x or start.x, z or start.z)
			dragStart = nil
			markingSpot = false
			spotPreview.Parent = nil
			call("SellSpot", rect, tonumber(spotPrice))
			LandAccessUI.refresh()
		end
	end)
end

-- Requests from visitors -------------------------------------------------------------------------

local function showNextRequest()
	local request = requests[1]
	requestFrame.Visible = request ~= nil
	if request then
		requestText.Text = if request.buildingKey
			then `{request.name} wants to go into your {request.buildingName}.`
			else `{request.name} wants to come onto your private land.`
	end
end

local function answerRequest(answer: string)
	local request = table.remove(requests, 1)
	showNextRequest()
	if request then
		local _, message = remotes
			:WaitForChild("AnswerEntry")
			:InvokeServer(request.claimId, request.userId, answer, request.buildingKey)
		showNotice(message)
	end
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "LandAccess"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")

	accessButton = makeButton("AccessButton", "Who can come in", gui, BLUE)
	accessButton.AnchorPoint = Vector2.new(0.5, 1)
	accessButton.Position = UDim2.new(0.5, -220, 1, -24)
	accessButton.Size = UDim2.fromOffset(200, 50)
	accessButton.Visible = false

	-- Bottom right, where the Build menu goes, so the chat window never covers it. Scrolls when
	-- the screen is short.
	panel = Instance.new("ScrollingFrame")
	panel.Name = "AccessPanel"
	panel.AnchorPoint = Vector2.new(1, 1)
	panel.Position = UDim2.new(1, -16, 1, -90)
	panel.Size = UDim2.new(0, 310, 1, -190)
	panel.BorderSizePixel = 0
	panel.ScrollBarThickness = 6
	panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
	panel.CanvasSize = UDim2.new()
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.05
	panel.Visible = false
	panel.Parent = gui
	addCorner(panel, 12)
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(310, 460)
	sizeLimit.Parent = panel
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 14)
	padding.Parent = panel
	addList(panel, 6)

	local title = makeLabel("Who can come in", panel, 1, true)
	title.TextSize = 20
	title.TextColor3 = Color3.new(1, 1, 1)

	content = Instance.new("Frame")
	content.Name = "Content"
	content.LayoutOrder = 2
	content.Size = UDim2.fromScale(1, 0)
	content.AutomaticSize = Enum.AutomaticSize.Y
	content.BackgroundTransparency = 1
	content.Parent = panel
	addList(content, 6)

	statusLabel = makeLabel("", panel, 3)
	statusLabel.Name = "Status"

	askButton = makeButton("AskButton", "Ask to enter", gui, BLUE)
	askButton.AnchorPoint = Vector2.new(0.5, 1)
	askButton.Position = UDim2.new(0.5, 0, 1, -84)
	askButton.Size = UDim2.fromOffset(360, 46)
	askButton.Visible = false
	askButton.Activated:Connect(function()
		local current = ask
		if current then
			local _, message = remotes:WaitForChild("RequestEntry"):InvokeServer(current.claimId, current.buildingKey)
			showNotice(message)
			if current.buildingKey then
				blocked = nil
				refreshAskButton()
			end
		end
	end)

	noticeLabel = Instance.new("TextLabel")
	noticeLabel.Name = "Notice"
	noticeLabel.AnchorPoint = Vector2.new(0.5, 0)
	noticeLabel.Position = UDim2.new(0.5, 0, 0, 70)
	noticeLabel.Size = UDim2.fromOffset(480, 44)
	noticeLabel.BackgroundColor3 = PANEL
	noticeLabel.BackgroundTransparency = 0.1
	noticeLabel.Font = Enum.Font.GothamBold
	noticeLabel.TextScaled = true
	noticeLabel.TextColor3 = Color3.new(1, 1, 1)
	noticeLabel.Visible = false
	noticeLabel.Parent = gui
	addCorner(noticeLabel, 10)
	local noticePadding = Instance.new("UIPadding")
	noticePadding.PaddingTop = UDim.new(0, 8)
	noticePadding.PaddingBottom = UDim.new(0, 8)
	noticePadding.PaddingLeft = UDim.new(0, 12)
	noticePadding.PaddingRight = UDim.new(0, 12)
	noticePadding.Parent = noticeLabel

	requestFrame = Instance.new("Frame")
	requestFrame.Name = "EntryRequest"
	requestFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	requestFrame.Position = UDim2.fromScale(0.5, 0.42)
	requestFrame.Size = UDim2.fromOffset(440, 176)
	requestFrame.BackgroundColor3 = PANEL
	requestFrame.Visible = false
	requestFrame.Parent = gui
	addCorner(requestFrame, 14)
	local requestTitle = makeLabel("Someone wants to come in", requestFrame, 0, true)
	requestTitle.AutomaticSize = Enum.AutomaticSize.None
	requestTitle.Position = UDim2.fromOffset(16, 12)
	requestTitle.Size = UDim2.new(1, -32, 0, 28)
	requestTitle.TextSize = 20
	requestText = makeLabel("", requestFrame, 0)
	requestText.AutomaticSize = Enum.AutomaticSize.None
	requestText.Position = UDim2.fromOffset(16, 46)
	requestText.Size = UDim2.new(1, -32, 0, 50)
	requestText.TextSize = 17
	local buttons = Instance.new("Frame")
	buttons.Name = "Buttons"
	buttons.AnchorPoint = Vector2.new(0.5, 1)
	buttons.Position = UDim2.new(0.5, 0, 1, -14)
	buttons.Size = UDim2.new(1, -32, 0, 44)
	buttons.BackgroundTransparency = 1
	buttons.Parent = requestFrame
	addList(buttons, 8, true)
	for i, choice in
		{
			{ "Visit", "Just this visit", ON },
			{ "Always", "Always", BLUE },
			{ "Refuse", "Refuse", RED },
		}
	do
		local button = makeButton(choice[1], choice[2], buttons, choice[3])
		button.LayoutOrder = i
		button.Size = UDim2.new(1 / 3, -6, 1, 0)
		button.TextScaled = false
		button.TextSize = 17
		button.Activated:Connect(function()
			answerRequest(choice[1])
		end)
	end

	offerButton = makeButton("OfferButton", "Offer to buy this land", gui, Color3.fromRGB(200, 150, 40))
	offerButton.AnchorPoint = Vector2.new(0.5, 1)
	offerButton.Position = UDim2.new(0.5, 0, 1, -84) -- same place as Ask; only one shows at a time
	offerButton.Size = UDim2.fromOffset(300, 42)
	offerButton.Visible = false

	offerFrame = Instance.new("Frame")
	offerFrame.Name = "LandOffer"
	offerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	offerFrame.Position = UDim2.fromScale(0.5, 0.42)
	offerFrame.Size = UDim2.fromOffset(400, 190)
	offerFrame.BackgroundColor3 = PANEL
	offerFrame.Visible = false
	offerFrame.Parent = gui
	addCorner(offerFrame, 14)
	local offerTitle = makeLabel("Offer to buy this land", offerFrame, 0, true)
	offerTitle.Name = "Title"
	offerTitle.AutomaticSize = Enum.AutomaticSize.None
	offerTitle.Position = UDim2.fromOffset(16, 12)
	offerTitle.Size = UDim2.new(1, -32, 0, 26)
	offerTitle.TextSize = 19
	offerText = makeLabel("", offerFrame, 0)
	offerText.AutomaticSize = Enum.AutomaticSize.None
	offerText.Position = UDim2.fromOffset(16, 42)
	offerText.Size = UDim2.new(1, -32, 0, 54)
	offerBox = Instance.new("TextBox")
	offerBox.Name = "Amount"
	offerBox.Position = UDim2.fromOffset(16, 100)
	offerBox.Size = UDim2.new(1, -32, 0, 30)
	offerBox.BackgroundColor3 = Color3.fromRGB(55, 60, 72)
	offerBox.Font = Enum.Font.GothamBold
	offerBox.TextSize = 16
	offerBox.TextColor3 = Color3.new(1, 1, 1)
	offerBox.PlaceholderText = "Your price in KTs"
	offerBox.ClearTextOnFocus = false
	offerBox.Text = ""
	offerBox.Parent = offerFrame
	addCorner(offerBox, 6)
	local send = makeButton("Send", "Send offer", offerFrame, ON)
	send.Position = UDim2.new(0, 16, 1, -50)
	send.Size = UDim2.new(0.5, -20, 0, 38)
	local close = makeButton("Close", "Close", offerFrame, OFF)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -16, 1, -50)
	close.Size = UDim2.new(0.5, -20, 0, 38)
	close.Activated:Connect(function()
		offerFrame.Visible = false
	end)
	send.Activated:Connect(function()
		local amount = tonumber(offerBox.Text)
		local claimId = offerClaimId
		if not amount or amount < 1 or amount ~= math.floor(amount) then
			showNotice("Type a price in whole KTs.")
			return
		end
		if claimId then
			local ok, message = remotes:WaitForChild("MakeLandOffer"):InvokeServer(claimId, amount)
			showNotice(message)
			if ok then
				offerFrame.Visible = false
				LandAccessUI.loadOffers()
			end
		end
	end)
	offerButton.Activated:Connect(function()
		local claimId = offerClaimId
		local claim = claimId and claimsFolder:FindFirstChild(claimId)
		if not claim then
			return
		end
		local mine = nil
		for _, offer in offers.made do
			if offer.claimId == claimId then
				mine = offer
			end
		end
		offerTitle.Text = `Offer to buy {claim:GetAttribute("OwnerName")}'s land`
		offerText.Text = if mine
			then `Your offer now: {LandGrid.formatKTs(mine.amount)}. A new offer replaces it.`
			else "Name your price. Your KTs are held until they answer, and come back if they say no."
		offerBox.Text = ""
		offerFrame.Visible = true
	end)

	spotPreview = Instance.new("Part")
	spotPreview.Name = "SpotPreview"
	spotPreview.Anchored = true
	spotPreview.CanCollide = false
	spotPreview.CanQuery = false
	spotPreview.CanTouch = false
	spotPreview.Material = Enum.Material.Neon
	spotPreview.Color = SPOT_COLOR
	spotPreview.Transparency = 0.5
end

function LandAccessUI.close()
	if isOpen then
		setOpen(false)
	end
end

function LandAccessUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen
	remotes = ReplicatedStorage:WaitForChild("Remotes")
	claimsFolder = workspace:WaitForChild("City"):WaitForChild("Land"):WaitForChild("Claims")
	walls = Instance.new("Folder")
	walls.Name = "PrivateLandWalls"
	walls.Parent = workspace
	buildGui()
	watchDragging()

	accessButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	local function refresh()
		local shows = #myClaims() > 0 or #mySpots() > 0 or #offers.made > 0
		accessButton.Visible = shows
		if not shows then
			LandAccessUI.close()
		else
			LandAccessUI.refresh()
		end
		refreshWalls()
		refreshAskButton()
	end
	claimsFolder.ChildAdded:Connect(refresh)
	claimsFolder.ChildRemoved:Connect(refresh)
	refresh()
	LandAccessUI.loadOffers()

	local event = remotes:WaitForChild("LandAccessEvent") :: RemoteEvent
	event.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Notice" then
			showNotice(data)
		elseif kind == "Request" then
			for _, request in requests do
				if
					request.claimId == data.claimId
					and request.userId == data.userId
					and request.buildingKey == data.buildingKey
				then
					return
				end
			end
			table.insert(requests, data)
			showNextRequest()
		elseif kind == "Pass" then
			if not data.buildingKey then
				visitLand[data.claimId] = true
				refreshWalls()
			end
			refreshAskButton()
		elseif kind == "Offers" then
			LandAccessUI.loadOffers()
		elseif kind == "Blocked" then
			blocked = {
				claimId = data.claimId,
				buildingKey = data.buildingKey,
				buildingName = data.buildingName,
				ownerName = data.ownerName,
				at = os.clock(),
			}
			refreshAskButton()
		end
	end)

	task.spawn(function()
		while true do
			task.wait(0.5)
			refreshAskButton()
			refreshOfferButton()
		end
	end)
end

return LandAccessUI
