--[[
	WalletHud
	Shows the player's KTs in the top-right corner, in the same row as Roblox's top bar buttons. Lives in StarterPlayer.StarterPlayerScripts.Client.WalletHud.
	The server keeps the numbers up to date through attributes on the player (see WalletService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local Hud = require(script.Parent.Hud)

local WalletHud = {}

function WalletHud.start()
	local player = Players.LocalPlayer

	local gui = Instance.new("ScreenGui")
	gui.Name = "WalletHud"
	gui.ResetOnSpawn = false
	-- Sit up in Roblox's top bar row, so the player list (which opens just below it) never covers it
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.Parent = player:WaitForChild("PlayerGui")
	Hud.scale(gui)

	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(1, 0)
	frame.Position = UDim2.new(1, -12, 0, 6)
	frame.Size = UDim2.fromOffset(200, 46)
	frame.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	frame.BackgroundTransparency = 0.15
	frame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame

	local total = Instance.new("TextLabel")
	total.Name = "Total"
	total.Position = UDim2.fromOffset(12, 4)
	total.Size = UDim2.new(1, -24, 0, 24)
	total.BackgroundTransparency = 1
	total.Font = Enum.Font.GothamBold
	total.TextScaled = true
	total.TextXAlignment = Enum.TextXAlignment.Right
	total.TextColor3 = Color3.fromRGB(255, 220, 110)
	total.Parent = frame

	local detail = Instance.new("TextLabel")
	detail.Name = "Detail"
	detail.Position = UDim2.fromOffset(12, 28)
	detail.Size = UDim2.new(1, -24, 0, 13)
	detail.BackgroundTransparency = 1
	detail.Font = Enum.Font.Gotham
	detail.TextScaled = true
	detail.TextXAlignment = Enum.TextXAlignment.Right
	detail.TextColor3 = Color3.fromRGB(190, 190, 195)
	detail.Parent = frame

	local function update()
		local kts = player:GetAttribute("KTs")
		local starter = player:GetAttribute("StarterKTs")
		if kts == nil then
			total.Text = "Loading KTs..."
			detail.Text = ""
			return
		end
		total.Text = LandGrid.formatKTs(kts + (starter or 0))
		detail.Text = if starter and starter > 0
			then `incl. {LandGrid.formatKTs(starter)} starter (land only)`
			else `Land owned: {player:GetAttribute("PlotsOwned") or 0}`
	end

	player:GetAttributeChangedSignal("KTs"):Connect(update)
	player:GetAttributeChangedSignal("StarterKTs"):Connect(update)
	player:GetAttributeChangedSignal("PlotsOwned"):Connect(update)
	update()
end

return WalletHud
