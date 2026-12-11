--[[
	LandAccessUI
	Everything players see about who may come onto land. Lives in
	StarterPlayer.StarterPlayerScripts.Client.LandAccessUI.

	- Owners get a "Who can come in" button. It opens a panel to pick Open, Visit only or Private
	  for each piece of land they own, and to remove people from the guest list.
	- Private land you aren't allowed on gets a see-through red wall around it, and an
	  "Ask to enter" button shows up when you walk up to it.
	- Owners get a pop-up when someone asks to come in: Allow or Refuse.
	- Short notices from the server ("This land is private...") show at the top of the screen.
	The server (LandAccess) makes the real decisions; this only shows them.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LandAccessRules = require(ReplicatedStorage.Shared.LandAccessRules)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local LandAccessUI = {}

local player = Players.LocalPlayer

local ON = Color3.fromRGB(46, 160, 90)
local OFF = Color3.fromRGB(60, 66, 78)
local RED = Color3.fromRGB(200, 70, 70)
local PANEL = Color3.fromRGB(25, 28, 34)
local WALL_COLOR = Color3.fromRGB(230, 70, 70)
local WALL_HEIGHT = 60
local ASK_DISTANCE = 14 -- studs from private land at which "Ask to enter" shows

local remotes: Folder
local claimsFolder: Folder
local walls: Folder
local onOpen: (() -> ())? = nil

local accessButton: TextButton
local panel: ScrollingFrame
local landTitle: TextLabel
local levelButtons: { [string]: TextButton } = {}
local levelInfo: TextLabel
local guestList: Frame
local statusLabel: TextLabel
local askButton: TextButton
local noticeLabel: TextLabel
local requestFrame: Frame
local requestText: TextLabel

local isOpen = false
local landIndex = 1
local askClaimId: string? = nil
local requests: { { claimId: string, userId: number, name: string } } = {}
local noticeToken = 0

local function addCorner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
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

local function makeLabel(text: string, parent: Instance, height: number, order: number?): TextLabel
	local label = Instance.new("TextLabel")
	label.LayoutOrder = order or 0
	label.Size = UDim2.new(1, 0, 0, height)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Gotham
	label.TextWrapped = true
	label.TextSize = 14
	label.TextColor3 = Color3.fromRGB(220, 225, 235)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = text
	label.Parent = parent
	return label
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

-- Is the local player allowed on this claim? (Same rule as the server, from the claim's attributes.)
local function mayEnter(claim: Instance): boolean
	if claim:GetAttribute("Access") ~= "Private" then
		return true
	end
	local allowed = claim:GetAttribute("AllowedIds")
	return type(allowed) == "string" and string.find(allowed, `,{player.UserId},`, 1, true) ~= nil
end

local function boxOf(claim: Instance): (number, number, number, number)
	local origin = LandGrid.ORIGIN
	local cell = LandGrid.CELL_SIZE
	return origin.X + ((claim:GetAttribute("MinX") :: number) - 1) * cell,
		origin.X + (claim:GetAttribute("MaxX") :: number) * cell,
		origin.Z + ((claim:GetAttribute("MinZ") :: number) - 1) * cell,
		origin.Z + (claim:GetAttribute("MaxZ") :: number) * cell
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

-- Red see-through walls around private land you aren't allowed on.
local function refreshWalls()
	walls:ClearAllChildren()
	for _, claim in claimsFolder:GetChildren() do
		if claim:GetAttribute("Status") == "Owned" and not mayEnter(claim) then
			local minX, maxX, minZ, maxZ = boxOf(claim)
			local centerY = LandGrid.TOP + WALL_HEIGHT / 2
			local sides = {
				{ Vector3.new(maxX - minX, WALL_HEIGHT, 1), Vector3.new((minX + maxX) / 2, centerY, minZ) },
				{ Vector3.new(maxX - minX, WALL_HEIGHT, 1), Vector3.new((minX + maxX) / 2, centerY, maxZ) },
				{ Vector3.new(1, WALL_HEIGHT, maxZ - minZ), Vector3.new(minX, centerY, (minZ + maxZ) / 2) },
				{ Vector3.new(1, WALL_HEIGHT, maxZ - minZ), Vector3.new(maxX, centerY, (minZ + maxZ) / 2) },
			}
			for _, side in sides do
				local wall = Instance.new("Part")
				wall.Name = `Wall_{claim:GetAttribute("ClaimId")}`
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
	end
end

-- Show "Ask to enter" when you're right next to private land you can't go on.
local function refreshAskButton()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	askClaimId = nil
	if root then
		local position = root.Position
		for _, claim in claimsFolder:GetChildren() do
			if claim:GetAttribute("Status") == "Owned" and not mayEnter(claim) then
				local minX, maxX, minZ, maxZ = boxOf(claim)
				local dx = math.max(minX - position.X, 0, position.X - maxX)
				local dz = math.max(minZ - position.Z, 0, position.Z - maxZ)
				if math.sqrt(dx * dx + dz * dz) < ASK_DISTANCE then
					askClaimId = claim:GetAttribute("ClaimId")
					askButton.Text = `Ask {claim:GetAttribute("OwnerName")} to let you in`
					break
				end
			end
		end
	end
	askButton.Visible = askClaimId ~= nil
end

local function currentClaim(): Instance?
	local list = myClaims()
	if #list == 0 then
		return nil
	end
	landIndex = math.clamp(landIndex, 1, #list)
	return list[landIndex]
end

local function refreshPanel()
	local claim = currentClaim()
	if not claim then
		return
	end
	local count = #myClaims()
	local width = (claim:GetAttribute("MaxX") :: number) - (claim:GetAttribute("MinX") :: number) + 1
	local depth = (claim:GetAttribute("MaxZ") :: number) - (claim:GetAttribute("MinZ") :: number) + 1
	landTitle.Text = if count > 1
		then `Your land {landIndex} of {count} ({width} x {depth} squares)`
		else `Your land ({width} x {depth} squares)`
	local level = claim:GetAttribute("Access") or "Open"
	for name, button in levelButtons do
		button.BackgroundColor3 = if name == level then ON else OFF
	end
	levelInfo.Text = LandAccessRules.DESCRIPTIONS[level] or ""

	for _, child in guestList:GetChildren() do
		if child:IsA("Frame") or child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local ok, guests = pcall(HttpService.JSONDecode, HttpService, claim:GetAttribute("GuestsJson") or "[]")
	if not ok or #guests == 0 then
		makeLabel("No guests yet. People who ask and you allow show up here.", guestList, 36)
	else
		table.sort(guests, function(a, b)
			return tostring(a.name) < tostring(b.name)
		end)
		for i, guest in guests do
			local row = Instance.new("Frame")
			row.LayoutOrder = i
			row.Size = UDim2.new(1, -8, 0, 30)
			row.BackgroundTransparency = 1
			row.Parent = guestList
			local name = makeLabel(tostring(guest.name), row, 30)
			name.Size = UDim2.new(1, -90, 1, 0)
			local remove = makeButton("Remove", "Remove", row, RED)
			remove.AnchorPoint = Vector2.new(1, 0)
			remove.Position = UDim2.fromScale(1, 0)
			remove.Size = UDim2.new(0, 84, 1, 0)
			remove.Activated:Connect(function()
				statusLabel.Text = "Saving..."
				local done, message =
					remotes:WaitForChild("RemoveGuest"):InvokeServer(claim:GetAttribute("ClaimId"), guest.userId)
				statusLabel.Text = message
				if not done then
					statusLabel.TextColor3 = RED
				end
			end)
		end
	end
end

local function setOpen(open: boolean)
	if open and onOpen then
		onOpen()
	end
	isOpen = open
	panel.Visible = open
	accessButton.Text = if open then "Done" else "Who can come in"
	accessButton.BackgroundColor3 = if open then OFF else Color3.fromRGB(70, 130, 255)
	statusLabel.Text = ""
	if open then
		refreshPanel()
	end
end

local function showNextRequest()
	local request = requests[1]
	requestFrame.Visible = request ~= nil
	if request then
		requestText.Text = `{request.name} wants to come onto your private land.`
	end
end

local function answerRequest(allow: boolean)
	local request = table.remove(requests, 1)
	showNextRequest()
	if request then
		local _, message = remotes:WaitForChild("AnswerEntry"):InvokeServer(request.claimId, request.userId, allow)
		showNotice(message)
	end
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "LandAccess"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")

	accessButton = makeButton("AccessButton", "Who can come in", gui, Color3.fromRGB(70, 130, 255))
	accessButton.AnchorPoint = Vector2.new(0.5, 1)
	accessButton.Position = UDim2.new(0.5, -220, 1, -24)
	accessButton.Size = UDim2.fromOffset(200, 50)
	accessButton.Visible = false

	-- Scrolls when the screen is short (phones, small windows)
	panel = Instance.new("ScrollingFrame")
	panel.Name = "AccessPanel"
	-- Bottom right, where the Build menu goes, so the chat window never covers it
	panel.AnchorPoint = Vector2.new(1, 1)
	panel.Position = UDim2.new(1, -16, 1, -90)
	panel.Size = UDim2.new(0, 300, 1, -190)
	panel.BorderSizePixel = 0
	panel.ScrollBarThickness = 6
	panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
	panel.CanvasSize = UDim2.new()
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(300, 380)
	sizeLimit.Parent = panel
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.05
	panel.Visible = false
	panel.Parent = gui
	addCorner(panel, 12)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 6)
	layout.Parent = panel

	local title = makeLabel("Who can come in", panel, 24, 1)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 20

	local landRow = Instance.new("Frame")
	landRow.Name = "LandChooser"
	landRow.LayoutOrder = 2
	landRow.Size = UDim2.new(1, 0, 0, 28)
	landRow.BackgroundTransparency = 1
	landRow.Parent = panel
	local previous = makeButton("Previous", "<", landRow)
	previous.Size = UDim2.fromOffset(28, 28)
	local nextLand = makeButton("Next", ">", landRow)
	nextLand.AnchorPoint = Vector2.new(1, 0)
	nextLand.Position = UDim2.fromScale(1, 0)
	nextLand.Size = UDim2.fromOffset(28, 28)
	landTitle = makeLabel("", landRow, 28)
	landTitle.Position = UDim2.fromOffset(34, 0)
	landTitle.Size = UDim2.new(1, -68, 1, 0)
	landTitle.TextXAlignment = Enum.TextXAlignment.Center
	previous.Activated:Connect(function()
		landIndex -= 1
		if landIndex < 1 then
			landIndex = #myClaims()
		end
		refreshPanel()
	end)
	nextLand.Activated:Connect(function()
		landIndex += 1
		if landIndex > #myClaims() then
			landIndex = 1
		end
		refreshPanel()
	end)

	local levelRow = Instance.new("Frame")
	levelRow.Name = "Levels"
	levelRow.LayoutOrder = 3
	levelRow.Size = UDim2.new(1, 0, 0, 36)
	levelRow.BackgroundTransparency = 1
	levelRow.Parent = panel
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Padding = UDim.new(0, 6)
	rowLayout.Parent = levelRow
	for i, level in LandAccessRules.LEVELS do
		local button = makeButton(level, LandAccessRules.NAMES[level], levelRow)
		button.LayoutOrder = i
		button.Size = UDim2.new(1 / 3, -4, 1, 0)
		levelButtons[level] = button
		button.Activated:Connect(function()
			local claim = currentClaim()
			if not claim then
				return
			end
			statusLabel.TextColor3 = Color3.fromRGB(220, 225, 235)
			statusLabel.Text = "Saving..."
			local ok, message = remotes:WaitForChild("SetLandAccess"):InvokeServer(claim:GetAttribute("ClaimId"), level)
			statusLabel.Text = message
			if not ok then
				statusLabel.TextColor3 = RED
			end
		end)
	end

	levelInfo = makeLabel("", panel, 36, 4)
	local guestTitle = makeLabel("Guest list (always allowed in)", panel, 20, 5)
	guestTitle.Font = Enum.Font.GothamBold

	guestList = Instance.new("Frame")
	guestList.LayoutOrder = 6
	guestList.Size = UDim2.new(1, 0, 0, 0)
	guestList.AutomaticSize = Enum.AutomaticSize.Y
	guestList.BackgroundTransparency = 1
	guestList.Parent = panel
	local guestLayout = Instance.new("UIListLayout")
	guestLayout.SortOrder = Enum.SortOrder.LayoutOrder
	guestLayout.Padding = UDim.new(0, 4)
	guestLayout.Parent = guestList

	statusLabel = makeLabel("", panel, 36, 7)
	statusLabel.Name = "Status"

	askButton = makeButton("AskButton", "Ask to enter", gui, Color3.fromRGB(70, 130, 255))
	askButton.AnchorPoint = Vector2.new(0.5, 1)
	askButton.Position = UDim2.new(0.5, 0, 1, -84)
	askButton.Size = UDim2.fromOffset(320, 46)
	askButton.Visible = false
	askButton.Activated:Connect(function()
		if askClaimId then
			local _, message = remotes:WaitForChild("RequestEntry"):InvokeServer(askClaimId)
			showNotice(message)
		end
	end)

	noticeLabel = Instance.new("TextLabel")
	noticeLabel.Name = "Notice"
	noticeLabel.AnchorPoint = Vector2.new(0.5, 0)
	noticeLabel.Position = UDim2.new(0.5, 0, 0, 70)
	noticeLabel.Size = UDim2.fromOffset(460, 44)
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
	requestFrame.Size = UDim2.fromOffset(400, 170)
	requestFrame.BackgroundColor3 = PANEL
	requestFrame.Visible = false
	requestFrame.Parent = gui
	addCorner(requestFrame, 14)
	local requestTitle = makeLabel("Someone wants to come in", requestFrame, 28)
	requestTitle.Position = UDim2.fromOffset(16, 12)
	requestTitle.Size = UDim2.new(1, -32, 0, 28)
	requestTitle.Font = Enum.Font.GothamBold
	requestTitle.TextSize = 20
	requestTitle.TextColor3 = Color3.fromRGB(255, 220, 110)
	requestText = makeLabel("", requestFrame, 50)
	requestText.Position = UDim2.fromOffset(16, 46)
	requestText.Size = UDim2.new(1, -32, 0, 50)
	requestText.TextSize = 17
	local allow = makeButton("Allow", "Allow", requestFrame, ON)
	allow.AnchorPoint = Vector2.new(0, 1)
	allow.Position = UDim2.new(0, 16, 1, -14)
	allow.Size = UDim2.new(0.5, -22, 0, 42)
	local refuse = makeButton("Refuse", "Refuse", requestFrame, RED)
	refuse.AnchorPoint = Vector2.new(1, 1)
	refuse.Position = UDim2.new(1, -16, 1, -14)
	refuse.Size = UDim2.new(0.5, -22, 0, 42)
	allow.Activated:Connect(function()
		answerRequest(true)
	end)
	refuse.Activated:Connect(function()
		answerRequest(false)
	end)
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

	accessButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	local function refresh()
		local owns = #myClaims() > 0
		accessButton.Visible = owns
		if not owns then
			LandAccessUI.close()
		elseif isOpen then
			refreshPanel()
		end
		refreshWalls()
		refreshAskButton()
	end
	claimsFolder.ChildAdded:Connect(refresh)
	claimsFolder.ChildRemoved:Connect(refresh)
	refresh()

	local event = remotes:WaitForChild("LandAccessEvent") :: RemoteEvent
	event.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Notice" then
			showNotice(data)
		elseif kind == "Request" then
			for _, request in requests do
				if request.claimId == data.claimId and request.userId == data.userId then
					return
				end
			end
			table.insert(requests, data)
			showNextRequest()
		end
	end)

	task.spawn(function()
		while true do
			task.wait(0.5)
			refreshAskButton()
		end
	end)
end

return LandAccessUI
