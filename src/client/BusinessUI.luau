--[[
	BusinessUI
	The "Businesses" panel. Lives in StarterPlayer.StarterPlayerScripts.Client.BusinessUI.

	Two tabs:
		Mine             your businesses: set the price (within the game's contract), see how many
		                 city visitors come and what's waiting, and collect your earnings
		Places to visit  every business you're allowed into, cheapest first, with a Go button
	Businesses are started from the Business tab of the Build menu. The server (BusinessService)
	decides everything; this panel reads ReplicatedStorage.Businesses and asks.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BusinessRules = require(ReplicatedStorage.Shared.BusinessRules)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local BusinessUI = {}

local player = Players.LocalPlayer

local ON = Color3.fromRGB(46, 160, 90)
local OFF = Color3.fromRGB(60, 66, 78)
local CARD = Color3.fromRGB(38, 42, 52)
local PANEL = Color3.fromRGB(25, 28, 34)
local TEXT = Color3.fromRGB(220, 225, 235)
local GOLD = Color3.fromRGB(255, 220, 110)

local remotes: Folder
local businesses: Folder
local claimsFolder: Folder
local onOpen: (() -> ())? = nil

local openButton: TextButton
local panel: ScrollingFrame
local content: Frame
local statusLabel: TextLabel
local tabButtons: { [string]: TextButton } = {}
local noticeLabel: TextLabel

local isOpen = false
local tab = "Mine"
local typing = false
local dirty = false
local noticeToken = 0

local function addCorner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function addPadding(parent: Instance, size: number)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, size)
	padding.PaddingBottom = UDim.new(0, size)
	padding.PaddingLeft = UDim.new(0, size)
	padding.PaddingRight = UDim.new(0, size)
	padding.Parent = parent
end

local function addList(parent: Instance, gap: number)
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, gap)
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
	padding.PaddingTop = UDim.new(0, 5)
	padding.PaddingBottom = UDim.new(0, 5)
	padding.PaddingLeft = UDim.new(0, 5)
	padding.PaddingRight = UDim.new(0, 5)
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
	label.TextSize = if bold then 16 else 14
	label.TextWrapped = true
	label.TextColor3 = TEXT
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = text
	label.Parent = parent
	return label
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

local function roundText(): string
	return if RunService:IsStudio()
		then `every {BusinessRules.STUDIO_ROUND_SECONDS} seconds (Studio test speed)`
		else `every {BusinessRules.ROUND_SECONDS // 60} minutes`
end

local function card(parent: Instance, order: number): Frame
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order
	frame.Size = UDim2.fromScale(1, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = CARD
	frame.Parent = parent
	addCorner(frame, 8)
	addPadding(frame, 8)
	addList(frame, 4)
	return frame
end

-- Can the local player go onto this claim? (Same rule as the server.)
local function mayEnter(claimId: string): boolean
	for _, claim in claimsFolder:GetChildren() do
		if claim:GetAttribute("ClaimId") == claimId then
			if claim:GetAttribute("Access") ~= "Private" then
				return true
			end
			local allowed = claim:GetAttribute("AllowedIds")
			return type(allowed) == "string" and string.find(allowed, `,{player.UserId},`, 1, true) ~= nil
		end
	end
	return true
end

local function list(filter: (Instance) -> boolean): { Instance }
	local result = {}
	for _, info in businesses:GetChildren() do
		if filter(info) then
			table.insert(result, info)
		end
	end
	return result
end

local function ask(remoteName: string, ...: any): (boolean, string)
	setStatus("...")
	local ok, message = remotes:WaitForChild(remoteName):InvokeServer(...)
	setStatus(message, ok)
	return ok, message
end

local function showMine()
	local mine = list(function(info)
		return info:GetAttribute("OwnerUserId") == player.UserId
	end)
	if #mine == 0 then
		makeLabel(
			"You don't have a business yet. Open Build, go to the Business tab and build a ticket booth "
				.. "(amusement park), a shop counter or a laptop workbench on your land.",
			content,
			1
		)
		return
	end
	-- Parks, then shops, then companies
	local rank = {}
	for i, kindId in BusinessRules.ORDER do
		rank[kindId] = i
	end
	table.sort(mine, function(a, b)
		local ra, rb = rank[a:GetAttribute("Kind")] or 99, rank[b:GetAttribute("Kind")] or 99
		if ra ~= rb then
			return ra < rb
		end
		return a:GetAttribute("BusinessId") < b:GetAttribute("BusinessId")
	end)
	local waiting = 0
	for _, info in mine do
		waiting += info:GetAttribute("Waiting") or 0
	end
	local collect = makeButton(
		"Collect",
		if waiting > 0 then `Collect {LandGrid.formatKTs(waiting)}` else "Nothing to collect yet",
		content,
		if waiting > 0 then ON else OFF
	)
	collect.LayoutOrder = 1
	collect.Size = UDim2.new(1, 0, 0, 38)
	collect.Activated:Connect(function()
		ask("CollectEarnings")
	end)

	for i, info in mine do
		local kind = BusinessRules.KINDS[info:GetAttribute("Kind")]
		local box = card(content, i + 1)
		makeLabel(kind.name, box, 1, true).TextColor3 = GOLD

		local priceRow = Instance.new("Frame")
		priceRow.LayoutOrder = 2
		priceRow.Size = UDim2.new(1, 0, 0, 28)
		priceRow.BackgroundTransparency = 1
		priceRow.Parent = box
		local priceLabel = makeLabel(`Price of a {kind.product}:`, priceRow, 0)
		priceLabel.AutomaticSize = Enum.AutomaticSize.None
		priceLabel.Size = UDim2.fromScale(0.55, 1)
		local priceBox = Instance.new("TextBox")
		priceBox.Name = "PriceBox"
		priceBox.AnchorPoint = Vector2.new(1, 0)
		priceBox.Position = UDim2.new(1, -30, 0, 0)
		priceBox.Size = UDim2.fromScale(0.3, 1)
		priceBox.BackgroundColor3 = Color3.fromRGB(55, 60, 72)
		priceBox.Font = Enum.Font.GothamBold
		priceBox.TextSize = 16
		priceBox.TextColor3 = Color3.new(1, 1, 1)
		priceBox.ClearTextOnFocus = false
		priceBox.Text = tostring(info:GetAttribute("Price"))
		priceBox.Parent = priceRow
		addCorner(priceBox, 6)
		local unit = makeLabel("KTs", priceRow, 0)
		unit.AutomaticSize = Enum.AutomaticSize.None
		unit.AnchorPoint = Vector2.new(1, 0)
		unit.Position = UDim2.fromScale(1, 0)
		unit.Size = UDim2.new(0, 28, 1, 0)
		unit.TextXAlignment = Enum.TextXAlignment.Right
		priceBox.Focused:Connect(function()
			typing = true
		end)
		priceBox.FocusLost:Connect(function()
			typing = false
			local price = tonumber(priceBox.Text)
			if price and price ~= info:GetAttribute("Price") then
				ask("SetBusinessPrice", info:GetAttribute("BusinessId"), price)
			end
			if dirty then
				dirty = false
				BusinessUI.refresh()
			end
		end)

		makeLabel(`The contract allows {kind.minPrice} to {kind.maxPrice} KTs. Cheaper brings more customers.`, box, 3).TextColor3 =
			Color3.fromRGB(170, 178, 190)
		makeLabel(
			`Quality {info:GetAttribute("Quality")} · about {info:GetAttribute("Visitors")} city visitors {roundText()}`,
			box,
			4
		)
		makeLabel(
			`Waiting: {LandGrid.formatKTs(info:GetAttribute("Waiting") or 0)} · Earned so far: {LandGrid.formatKTs(
				info:GetAttribute("Earned") or 0
			)}`,
			box,
			5
		)
	end
	makeLabel(
		`The game keeps {math.floor(BusinessRules.GAME_SHARE * 100)}% of every sale. Build extras (rides, benches, `
			.. "trees, more workbenches) on the same land to raise quality.",
		content,
		#mine + 2
	).TextColor3 =
		Color3.fromRGB(170, 178, 190)
end

local function showPlaces()
	local order = 1
	local any = false
	for _, kindId in BusinessRules.ORDER do
		local kind = BusinessRules.KINDS[kindId]
		local places = list(function(info)
			local yours = info:GetAttribute("OwnerUserId") == player.UserId
			return info:GetAttribute("Kind") == kindId
				and mayEnter(info:GetAttribute("ClaimId"))
				and (yours or not info:GetAttribute("PrivateSpot"))
		end)
		if #places > 0 then
			any = true
			-- Cheapest first; better quality first when the price is the same
			table.sort(places, function(a, b)
				if a:GetAttribute("Price") ~= b:GetAttribute("Price") then
					return a:GetAttribute("Price") < b:GetAttribute("Price")
				end
				return a:GetAttribute("Quality") > b:GetAttribute("Quality")
			end)
			makeLabel(kind.plural, content, order, true).TextColor3 = GOLD
			order += 1
			for i, info in places do
				-- A card with the text on the left and a Go button on the right
				local box = Instance.new("Frame")
				box.LayoutOrder = order
				box.Size = UDim2.fromScale(1, 0)
				box.AutomaticSize = Enum.AutomaticSize.Y
				box.BackgroundColor3 = CARD
				box.Parent = content
				addCorner(box, 8)
				addPadding(box, 8)
				order += 1
				local yours = info:GetAttribute("OwnerUserId") == player.UserId
				local tag = if i == 1 and #places > 1 then " · Best price" else ""
				local price = LandGrid.formatKTs(info:GetAttribute("Price"))
				local label = makeLabel(
					`{info:GetAttribute("OwnerName")}{if yours then " (you)" else ""}{tag}\n`
						.. `{price} a {kind.product} · quality {info:GetAttribute("Quality")}`,
					box,
					1
				)
				label.Size = UDim2.new(1, -64, 0, 0)
				local go = makeButton("Go", "Go", box, Color3.fromRGB(70, 130, 255))
				go.AnchorPoint = Vector2.new(1, 0.5)
				go.Position = UDim2.fromScale(1, 0.5)
				go.Size = UDim2.fromOffset(56, 32)
				go.Activated:Connect(function()
					local ok = ask("GoToBusiness", info:GetAttribute("BusinessId"))
					if ok then
						BusinessUI.close()
					end
				end)
			end
		end
	end
	if not any then
		makeLabel("No businesses in the city yet. Be the first!", content, 1)
	end
end

function BusinessUI.refresh()
	if not isOpen then
		return
	end
	if typing then
		dirty = true
		return
	end
	for _, child in content:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
	for name, button in tabButtons do
		button.BackgroundColor3 = if name == tab then ON else OFF
	end
	if tab == "Mine" then
		showMine()
	else
		showPlaces()
	end
end

local function setOpen(open: boolean)
	if open and onOpen then
		onOpen()
	end
	isOpen = open
	panel.Visible = open
	openButton.Text = if open then "Close" else "Businesses"
	setStatus("")
	BusinessUI.refresh()
end

function BusinessUI.close()
	if isOpen then
		setOpen(false)
	end
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Businesses"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 3 -- under the land access panel, which can reach up past the Businesses button
	gui.Parent = player:WaitForChild("PlayerGui")

	openButton = makeButton("OpenButton", "Businesses", gui, Color3.fromRGB(200, 140, 40))
	openButton.AnchorPoint = Vector2.new(1, 0)
	openButton.Position = UDim2.new(1, -16, 0, 140)
	openButton.Size = UDim2.fromOffset(180, 40)

	-- Bottom left, clear of the chat window at the top left
	panel = Instance.new("ScrollingFrame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0, 1)
	panel.Position = UDim2.new(0, 16, 1, -90)
	panel.Size = UDim2.new(0, 310, 1, -210)
	panel.BackgroundColor3 = PANEL
	panel.BackgroundTransparency = 0.05
	panel.BorderSizePixel = 0
	panel.ScrollBarThickness = 6
	panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
	panel.CanvasSize = UDim2.new()
	panel.Visible = false
	panel.Parent = gui
	addCorner(panel, 12)
	addPadding(panel, 10)
	addList(panel, 6)
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(310, 440)
	sizeLimit.Parent = panel

	local title = makeLabel("Businesses", panel, 1, true)
	title.TextSize = 20
	title.TextColor3 = Color3.new(1, 1, 1)

	local tabs = Instance.new("Frame")
	tabs.Name = "Tabs"
	tabs.LayoutOrder = 2
	tabs.Size = UDim2.new(1, -8, 0, 30)
	tabs.BackgroundTransparency = 1
	tabs.Parent = panel
	for i, name in { "Mine", "Places to visit" } do
		local button = makeButton(name, name, tabs)
		button.Position = UDim2.new((i - 1) / 2, if i == 2 then 3 else 0, 0, 0)
		button.Size = UDim2.new(0.5, -3, 1, 0)
		tabButtons[name] = button
		button.Activated:Connect(function()
			tab = name
			setStatus("")
			BusinessUI.refresh()
		end)
	end

	content = Instance.new("Frame")
	content.Name = "Content"
	content.LayoutOrder = 3
	content.Size = UDim2.new(1, -8, 0, 0)
	content.AutomaticSize = Enum.AutomaticSize.Y
	content.BackgroundTransparency = 1
	content.Parent = panel
	addList(content, 6)

	statusLabel = makeLabel("", panel, 4)
	statusLabel.Name = "Status"

	noticeLabel = Instance.new("TextLabel")
	noticeLabel.Name = "Notice"
	noticeLabel.AnchorPoint = Vector2.new(0.5, 0)
	noticeLabel.Position = UDim2.new(0.5, 0, 0, 120)
	noticeLabel.Size = UDim2.fromOffset(460, 40)
	noticeLabel.BackgroundColor3 = Color3.fromRGB(60, 45, 15)
	noticeLabel.BackgroundTransparency = 0.1
	noticeLabel.Font = Enum.Font.GothamBold
	noticeLabel.TextScaled = true
	noticeLabel.TextColor3 = GOLD
	noticeLabel.Visible = false
	noticeLabel.Parent = gui
	addCorner(noticeLabel, 10)
	addPadding(noticeLabel, 8)
end

function BusinessUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen
	remotes = ReplicatedStorage:WaitForChild("Remotes")
	businesses = ReplicatedStorage:WaitForChild("Businesses")
	claimsFolder = workspace:WaitForChild("City"):WaitForChild("Land"):WaitForChild("Claims")
	buildGui()

	openButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)

	-- Redraw when anything about a business changes (a little later, so changes come in together)
	local pending = false
	local function soon()
		if pending then
			return
		end
		pending = true
		task.delay(0.3, function()
			pending = false
			BusinessUI.refresh()
		end)
	end
	local function watch(info: Instance)
		info.AttributeChanged:Connect(soon)
	end
	for _, info in businesses:GetChildren() do
		watch(info)
	end
	businesses.ChildAdded:Connect(function(info)
		watch(info)
		soon()
	end)
	businesses.ChildRemoved:Connect(soon)

	local event = remotes:WaitForChild("BusinessEvent") :: RemoteEvent
	event.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Notice" then
			showNotice(data)
		end
	end)
end

return BusinessUI
