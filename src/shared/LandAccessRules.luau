--[[
	LandAccessRules
	Who may come onto a piece of owned land. Lives in ReplicatedStorage.Shared.LandAccessRules.

	The owner picks one of three levels for each piece of land:
		Open     anyone can walk in and use everything (the default)
		Visit    anyone can walk around the land, but only the owner and guests can go into or
		         onto buildings; visitors can ask for one building at a time
		Private  only the owner and guests can come onto the land at all; others can ask to enter
	"Guests" are the owner's guest list plus anyone with a share of the land.

	Passes: when the owner lets someone in, it's either for this visit only (it ends when the
	guest leaves the game, kept by the server, not saved) or always (saved on the land).
	Building passes cover one ready-made building ("item:<id>") or all scratch builds ("scratch").

	Spots: the owner can sell an area of their land. The buyer owns that spot for good. Only the
	buyer may go into it (not even the land owner), and only the buyer can build there. The buyer
	can open their spot to everyone (for example for a shop), and close it again.
	Spot owners can always walk across the rest of the land to get to their spot.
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
	Visit = "Anyone can walk around, but only guests can go into buildings. Others can ask.",
	Private = "Only you and your guests can come in. Others can ask.",
}

LandAccessRules.MAX_GUESTS = 50
LandAccessRules.MAX_BUILDING_PASSES = 100
LandAccessRules.MAX_SPOTS = 20
LandAccessRules.MAX_SPOT_PRICE = 1000000
LandAccessRules.SCRATCH_KEY = "scratch"

-- Extra rights the server keeps in memory: passes for this visit only.
-- { land = { [claimId] = true }, building = { ["<claimId>|<key>"] = true } }
export type Extra = { land: { [string]: boolean }?, building: { [string]: boolean }? }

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

-- The owner, the guest list and share holders: they always get in and can use everything.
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

-- Everyone who owns a spot on this claim.
function LandAccessRules.spotOwnerIds(claim: any): { [number]: boolean }
	local ids = {}
	for _, spot in claim.spots or {} do
		if spot.status == "Sold" and spot.ownerUserId then
			ids[spot.ownerUserId] = true
		end
	end
	return ids
end

-- Can this player come onto the land? (Spots are checked separately, with spotAt.)
function LandAccessRules.canEnter(claim: any, userId: number, extra: Extra?): boolean
	if LandAccessRules.levelOf(claim) ~= "Private" then
		return true
	end
	if LandAccessRules.allowedIds(claim)[userId] or LandAccessRules.spotOwnerIds(claim)[userId] then
		return true
	end
	return extra ~= nil and extra.land ~= nil and extra.land[claim.id] == true
end

-- Can this player go into this building (key: "item:<id>" or "scratch") on the land?
function LandAccessRules.canUseBuilding(claim: any, userId: number, key: string, extra: Extra?): boolean
	if LandAccessRules.levelOf(claim) == "Open" or LandAccessRules.allowedIds(claim)[userId] then
		return true
	end
	-- Saved as buildingGuests[key] = { name = "Small house", guests = { [userId] = guestName } }
	local passes = claim.buildingGuests and claim.buildingGuests[key]
	if passes and passes.guests and passes.guests[tostring(userId)] then
		return true
	end
	return extra ~= nil and extra.building ~= nil and extra.building[`{claim.id}|{key}`] == true
end

-- The spot (and its id) whose squares contain square (cellX, cellZ), if any.
function LandAccessRules.spotAt(claim: any, cellX: number, cellZ: number): (any, string?)
	for id, spot in claim.spots or {} do
		if cellX >= spot.minX and cellX <= spot.maxX and cellZ >= spot.minZ and cellZ <= spot.maxZ then
			return spot, id
		end
	end
	return nil, nil
end

-- Can this player stand in this spot? Spots for sale are open to look at; sold ones are the
-- buyer's, unless the buyer opened theirs to everyone.
function LandAccessRules.canEnterSpot(spot: any, userId: number): boolean
	return spot.status ~= "Sold" or spot.ownerUserId == userId or spot.access == "Open"
end

return LandAccessRules
