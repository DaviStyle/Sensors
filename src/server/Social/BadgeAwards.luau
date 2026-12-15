--[[
	BadgeAwards
	Gives players Roblox badges for their "firsts". Lives in ServerScriptService.Server.Social.BadgeAwards.

	The badges are made in the Creator Dashboard and their IDs go in Config.Badges. A badge whose
	ID is still 0 is skipped, so the game works fine before they exist.

	- FirstLand: checked against who owns land, so it's also given to someone who won a bid while
	  they were away, the next time they join.
	- FirstFlight: given once the player is properly up in the air in their own plane.
	- FirstCatch: AnimalService calls BadgeAwards.give when an animal is caught.
]]

local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local LandService = require(script.Parent.Parent.Land.LandService)

local BadgeAwards = {}

local CHECK_SECONDS = 3
local RETRY_SECONDS = 60 -- wait this long after Roblox's badge service fails

-- player -> badge name -> don't try again before this time (math.huge: they have it)
local nextTry: { [Player]: { [string]: number } } = {}

-- Safe to call as often as you like: each badge is only asked for once per player and visit.
function BadgeAwards.give(player: Player, name: string)
	local badgeId = Config.Badges[name]
	local tries = nextTry[player]
	if not tries or not badgeId or badgeId == 0 or os.clock() < (tries[name] or 0) then
		return
	end
	tries[name] = math.huge -- nobody else starts this one while we wait for Roblox
	task.spawn(function()
		local ok, result = pcall(function()
			if BadgeService:UserHasBadgeAsync(player.UserId, badgeId) then
				return true
			end
			return BadgeService:AwardBadgeAsync(player.UserId, badgeId)
		end)
		if ok and result then
			return
		end
		warn(`[Badges] Couldn't give {name} to {player.Name}: {result}`)
		tries[name] = os.clock() + RETRY_SECONDS
	end)
end

local function isFlying(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	local model = seat and seat.Name == "DriverSeat" and seat.Parent
	return model ~= nil
		and model ~= false
		and model:GetAttribute("Kind") == "Plane"
		and seat.Position.Y > Config.Badges.FLIGHT_HEIGHT
end

function BadgeAwards.start()
	local function added(player: Player)
		nextTry[player] = {}
	end
	Players.PlayerAdded:Connect(added)
	for _, player in Players:GetPlayers() do
		added(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		nextTry[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			local owners: { [number]: boolean } = {}
			for _, claim in LandService.getClaims() do
				if claim.status == "Owned" and claim.ownerUserId then
					owners[claim.ownerUserId] = true
				end
			end
			for _, player in Players:GetPlayers() do
				if owners[player.UserId] then
					BadgeAwards.give(player, "FirstLand")
				end
				if isFlying(player) then
					BadgeAwards.give(player, "FirstFlight")
				end
			end
		end
	end)
end

return BadgeAwards
