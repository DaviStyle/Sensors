--[[
	RewardPrompt
	The pop-up for the 2% reward. Lives in StarterPlayer.StarterPlayerScripts.Client.RewardPrompt.

	It shows up for two people:
		- the first bidder who lost: "Take the KTs, or ask the owner for a 2% share?"
		- the owner, if the first bidder asked: "Accept or refuse giving them a 2% share?"
	It reads the reward details the server puts on each claim (see ClaimVisuals), so it also appears
	when the player joins later.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local Hud = require(script.Parent.Hud)

local RewardPrompt = {}

local player = Players.LocalPlayer

local frame: Frame
local message: TextLabel
local leftButton: TextButton
local rightButton: TextButton
local current: { claimId: string, role: string }? = nil
local isBusy = false

local function addCorner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function makeButton(name: string, position: UDim2, color: Color3): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = position
	button.Size = UDim2.new(0.44, 0, 0, 42)
	button.BackgroundColor3 = color
	button.Font = Enum.Font.GothamBold
	button.TextScaled = true
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Parent = frame
	addCorner(button, 10)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 8)
	padding.PaddingBottom = UDim.new(0, 8)
	padding.Parent = button
	return button
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "RewardPrompt"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.42)
	frame.Size = UDim2.fromOffset(440, 210)
	frame.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	frame.Visible = false
	frame.Parent = gui
	addCorner(frame, 14)

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(16, 12)
	title.Size = UDim2.new(1, -32, 0, 28)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(255, 220, 110)
	title.Text = "Your 2% reward"
	title.Parent = frame

	message = Instance.new("TextLabel")
	message.Position = UDim2.fromOffset(16, 46)
	message.Size = UDim2.new(1, -32, 0, 96)
	message.BackgroundTransparency = 1
	message.Font = Enum.Font.Gotham
	message.TextWrapped = true
	message.TextSize = 17
	message.TextColor3 = Color3.new(1, 1, 1)
	message.Parent = frame

	leftButton = makeButton("LeftButton", UDim2.new(0.27, 0, 1, -14), Color3.fromRGB(40, 160, 80))
	rightButton = makeButton("RightButton", UDim2.new(0.73, 0, 1, -14), Color3.fromRGB(70, 110, 200))
end

-- The first claim that needs an answer from this player, if any.
local function findPending(claimsFolder: Instance): (Instance?, string?)
	for _, claim in claimsFolder:GetChildren() do
		local status = claim:GetAttribute("RewardStatus")
		if status == "Choosing" and claim:GetAttribute("RewardUserId") == player.UserId then
			return claim, "FirstBidder"
		elseif status == "AskingOwner" and claim:GetAttribute("OwnerUserId") == player.UserId then
			return claim, "Owner"
		end
	end
	return nil, nil
end

local function show(claimsFolder: Instance)
	if isBusy then
		return
	end
	local claim, role = findPending(claimsFolder)
	if not claim or not role then
		current = nil
		frame.Visible = false
		return
	end
	current = { claimId = claim:GetAttribute("ClaimId"), role = role }
	local amount = LandGrid.formatKTs(claim:GetAttribute("RewardAmount"))
	local percent = claim:GetAttribute("RewardPercent")
	if role == "FirstBidder" then
		message.Text = `You found and marked this land first, but {claim:GetAttribute("OwnerName")} won it. `
			.. `As a thank-you, the game gives you {amount}. Or you can ask the owner for a {percent}% share `
			.. "of the land instead (if they say no, you still get the KTs)."
		leftButton.Text = `Take {amount}`
		rightButton.Text = `Ask for {percent}% share`
	else
		message.Text = `{claim:GetAttribute("RewardName")} found your land first and asks for a {percent}% share of it. `
			.. `If you refuse, the game pays them {amount} instead. It costs you nothing either way.`
		leftButton.Text = "Accept"
		rightButton.Text = "Refuse"
	end
	frame.Visible = true
end

local function answer(choice: string, claimsFolder: Instance)
	if isBusy or not current then
		return
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		return
	end
	isBusy = true
	leftButton.Text, rightButton.Text = "...", "..."
	local _, reply = remotes.AnswerReward:InvokeServer(current.claimId, choice)
	message.Text = reply or "Something went wrong. Try again."
	task.wait(2.5)
	isBusy = false
	show(claimsFolder)
end

function RewardPrompt.start()
	buildGui()
	local claimsFolder = workspace:WaitForChild("City"):WaitForChild("Land"):WaitForChild("Claims")

	leftButton.Activated:Connect(function()
		if current then
			answer(if current.role == "FirstBidder" then "TakeKTs" else "AcceptShare", claimsFolder)
		end
	end)
	rightButton.Activated:Connect(function()
		if current then
			answer(if current.role == "FirstBidder" then "AskShare" else "RefuseShare", claimsFolder)
		end
	end)

	claimsFolder.ChildAdded:Connect(function()
		show(claimsFolder)
	end)
	claimsFolder.ChildRemoved:Connect(function()
		show(claimsFolder)
	end)
	show(claimsFolder)
end

return RewardPrompt
