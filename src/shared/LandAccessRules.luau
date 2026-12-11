--[[
	LandAccessRules
	Who may come onto a piece of owned land. Lives in ReplicatedStorage.Shared.LandAccessRules.

	The owner picks one of three levels for each piece of land:
		Open     anyone can walk in and use everything (the default)
		Visit    anyone can walk around the land, but only the owner and guests can go into or
		         onto buildings, or use things there
		Private  only the owner and guests can come onto the land at all; others can ask to enter
	"Guests" are the owner's guest list plus anyone with a share of the land.
	Land that is still being bid on is always open.
]]

local LandAccessRules = {}

LandAccessRules.LEVELS = { "Open", "Visit", "Private" }

LandAccessRules.NAMES = {
	Open = "Open",
	Visit = "Visit only",
	Private = "Private",
}

LandAccessRules.DESCRIPTIONS = {
	Open = "Anyone can come in and use everything.",
	Visit = "Anyone can walk around, but only guests can go into buildings or use things.",
	Private = "Only you and your guests can come in. Others can ask.",
}

LandAccessRules.MAX_GUESTS = 50

function LandAccessRules.isLevel(value: any): boolean
	return value == "Open" or value == "Visit" or value == "Private"
end

-- The level a claim is at right now.
function LandAccessRules.levelOf(claim: any): string
	if claim.status ~= "Owned" then
		return "Open"
	end
	return if LandAccessRules.isLevel(claim.access) then claim.access else "Open"
end

-- Everyone who always gets in: the owner, the guest list and share holders.
function LandAccessRules.allowedIds(claim: any): { [number]: boolean }
	local allowed = {}
	if claim.ownerUserId then
		allowed[claim.ownerUserId] = true
	end
	for key in claim.guests or {} do
		local userId = tonumber(key)
		if userId then
			allowed[userId] = true
		end
	end
	for _, share in claim.shares or {} do
		allowed[share.userId] = true
	end
	return allowed
end

-- Can this player come onto the land?
function LandAccessRules.canEnter(claim: any, userId: number): boolean
	return LandAccessRules.levelOf(claim) ~= "Private" or LandAccessRules.allowedIds(claim)[userId] == true
end

-- Can this player go into buildings and use things on the land?
function LandAccessRules.canUse(claim: any, userId: number): boolean
	return LandAccessRules.levelOf(claim) == "Open" or LandAccessRules.allowedIds(claim)[userId] == true
end

return LandAccessRules
