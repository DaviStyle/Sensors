--[[
	CodeUI
	The "Redeem code" tool in the menu. Players type a code from a creator's video and get free
	KTs. Lives in StarterPlayer.StarterPlayerScripts.Client.CodeUI. The server side is
	ServerScriptService.Server.Economy.CodeService; the codes are in Config.Codes.

	The game owner (and anyone testing in Studio) also sees each code's numbers here: players who
	used it, players who signed up with it, and the Robux they spent (this month and all time).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Hud = require(script.Parent.Hud)

local CodeUI = {}

local PANEL = Color3.fromRGB(25, 28, 34)
local FIELD = Color3.fromRGB(40, 44, 54)
local GREEN = Color3.fromRGB(46, 160, 90)
local DIM = Color3.fromRGB(200, 205, 215)

local player = Players.LocalPlayer
local openButton: TextButton
local panel: Frame
local box: TextBox
local redeemButton: TextButton
local statusLabel: TextLabel
local reportFrame: Frame
local isOpen = false
local isBusy = false
local onOpen: (() -> ())? = nil

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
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
	l.TextColor3 = if bold then Color3.new(1, 1, 1) else DIM
	l.Text = text
	l.Parent = parent
	return l
end

local function setStatus(text: string, good: boolean?)
	statusLabel.Text = text
	statusLabel.TextColor3 = if good == false
		then Color3.fromRGB(255, 140, 130)
		elseif good then Color3.fromRGB(140, 230, 150)
		else DIM
end

local function remote(name: string): RemoteFunction?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local r = remotes and remotes:FindFirstChild(name)
	return if r and r:IsA("RemoteFunction") then r else nil
end

local function withCommas(n: number): string
	local text = tostring(math.floor(n))
	local result = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (result:gsub("^,", ""))
end

-- The owner's numbers for every code (hidden for everyone else)
local function refreshReport()
	for _, child in reportFrame:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	reportFrame.Visible = false
	local r = remote("CodeReport")
	if not r then
		return
	end
	-- Only the owner gets a table back; everyone else gets nothing
	local data: any = Hud.invoke(r :: RemoteFunction)
	if type(data) ~= "table" then
		return
	end
	label(`Creator codes (owner only) · {data.month}`, reportFrame, 1, 14, true)
	for i, row in data.rows do
		local who = if row.creator then ` ({row.creator})` else " (gift)"
		local ended = if row.active then "" else " · ended"
		label(
			`{row.code}{who}{ended}\n{withCommas(row.redeemed)} used · {withCommas(row.signups)} signed up · `
				.. `{withCommas(row.monthRobux)} R$ this month · {withCommas(row.robux)} R$ total`,
			reportFrame,
			i + 1,
			12
		)
	end
	reportFrame.Visible = true
end

local function redeem()
	local r = remote("RedeemCode")
	if isBusy or not r then
		return
	end
	local typed = box.Text
	if (typed:gsub("%s", "")) == "" then
		setStatus("Type a code first.", false)
		return
	end
	isBusy = true
	redeemButton.Text = "Please wait..."
	setStatus("")
	local ok, message = Hud.invoke(r :: RemoteFunction, typed)
	isBusy = false
	redeemButton.Text = "Redeem"
	setStatus(message or "Something went wrong. Try again.", ok == true)
	if ok == true then
		box.Text = ""
		if reportFrame.Visible then
			task.delay(2, refreshReport)
		end
	end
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
		setStatus("")
		task.spawn(refreshReport)
	end
end

function CodeUI.close()
	if isOpen then
		setOpen(false)
	end
end

function CodeUI.start(options: { onOpen: (() -> ())? }?)
	onOpen = options and options.onOpen

	local gui = Instance.new("ScreenGui")
	gui.Name = "Codes"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	openButton = Instance.new("TextButton")
	openButton.Name = "CodeButton"
	openButton.BackgroundColor3 = Color3.fromRGB(150, 90, 210)
	openButton.Text = "Redeem code"
	openButton.Parent = gui
	Hud.menuItem(openButton, 11, "🎟️", "Got a code from a video? Get free KTs")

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

	label("Redeem code", panel, 1, 20, true)
	label("Type a code from a creator's video to get free KTs. Each code works once.", panel, 2, 13)

	box = Instance.new("TextBox")
	box.Name = "CodeBox"
	box.LayoutOrder = 3
	box.Size = UDim2.new(1, 0, 0, 40)
	box.BackgroundColor3 = FIELD
	box.ClearTextOnFocus = false
	box.Font = Enum.Font.GothamBold
	box.TextSize = 16
	box.TextColor3 = Color3.new(1, 1, 1)
	box.PlaceholderText = "Enter code"
	box.PlaceholderColor3 = Color3.fromRGB(130, 136, 150)
	box.Text = ""
	box.Parent = panel
	corner(box, 10)
	box.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			redeem()
		end
	end)

	redeemButton = Instance.new("TextButton")
	redeemButton.Name = "Redeem"
	redeemButton.LayoutOrder = 4
	redeemButton.Size = UDim2.new(1, 0, 0, 40)
	redeemButton.BackgroundColor3 = GREEN
	redeemButton.Font = Enum.Font.GothamBold
	redeemButton.TextSize = 16
	redeemButton.TextColor3 = Color3.new(1, 1, 1)
	redeemButton.Text = "Redeem"
	redeemButton.Parent = panel
	corner(redeemButton, 10)
	redeemButton.Activated:Connect(redeem)

	statusLabel = label("", panel, 5, 13)

	reportFrame = Instance.new("Frame")
	reportFrame.Name = "Report"
	reportFrame.LayoutOrder = 6
	reportFrame.Size = UDim2.fromScale(1, 0)
	reportFrame.AutomaticSize = Enum.AutomaticSize.Y
	reportFrame.BackgroundTransparency = 1
	reportFrame.Visible = false
	reportFrame.Parent = panel
	local reportLayout = Instance.new("UIListLayout")
	reportLayout.SortOrder = Enum.SortOrder.LayoutOrder
	reportLayout.Padding = UDim.new(0, 4)
	reportLayout.Parent = reportFrame

	openButton.Activated:Connect(function()
		setOpen(not isOpen)
	end)
end

return CodeUI
