--[[
	InviteUI
	The "Invite friends" row in the menu. Lives in StarterPlayer.StarterPlayerScripts.Client.InviteUI.

	It opens Roblox's own invite window, where the player picks which friends to ask. The row is
	hidden for players Roblox doesn't let send invites.
]]

local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local StarterGui = game:GetService("StarterGui")

local Hud = require(script.Parent.Hud)

local InviteUI = {}

local player = Players.LocalPlayer

-- true or false from Roblox, or nil if it couldn't be checked
local function canInvite(): boolean?
	local ok, allowed = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	if ok then
		return allowed
	end
	return nil
end

local function tell(text: string)
	pcall(function()
		StarterGui:SetCore("SendNotification", { Title = "Invite friends", Text = text, Duration = 5 })
	end)
end

function InviteUI.start()
	local button = Instance.new("TextButton")
	button.Name = "InviteButton"
	button.BackgroundColor3 = Color3.fromRGB(70, 150, 220)
	button.Text = "Invite friends"
	Hud.menuItem(button, 10, "👋", "Play together with your friends")

	local busy = false
	button.Activated:Connect(function()
		if busy then
			return
		end
		busy = true
		local opened = false
		if canInvite() then
			local options = Instance.new("ExperienceInviteOptions")
			options.PromptMessage = "Ask your friends to build with you!"
			opened = pcall(function()
				SocialService:PromptGameInvite(player, options)
			end)
		end
		if not opened then
			tell("Invites aren't available right now. Try again later.")
		end
		busy = false
	end)

	if canInvite() == false then
		button.Visible = false
	end
end

return InviteUI
