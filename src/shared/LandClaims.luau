--[[
	LandClaims
	Small helpers about land claims that the server and players' devices both need.
	Lives in ReplicatedStorage.Shared.LandClaims.

	A claim is a rectangle of land squares (see LandGrid) with a status:
		"Marked"  someone paid the listed price and the 5-hour bidding is running
		"Owned"   bidding finished; the top bidder owns it
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local LandClaims = {}

export type Rect = {
	minX: number,
	minZ: number,
	maxX: number,
	maxZ: number,
}

-- Do two rectangles of squares share at least one square?
function LandClaims.overlaps(a: Rect, b: Rect): boolean
	return a.minX <= b.maxX and b.minX <= a.maxX and a.minZ <= b.maxZ and b.minZ <= a.maxZ
end

-- The id of the first claim that overlaps `rect`, or nil.
function LandClaims.findOverlap(claims: { [string]: Rect }, rect: Rect): string?
	for id, claim in claims do
		if LandClaims.overlaps(claim, rect) then
			return id
		end
	end
	return nil
end

-- Smallest bid allowed after a top bid of `topAmount`, rounded up to the nearest 10 KTs.
function LandClaims.minNextBid(topAmount: number): number
	local raw = topAmount * (1 + Config.Land.MIN_BID_INCREASE)
	return math.ceil(raw / 10) * 10
end

-- 200000 seconds -> "2d 7h", 4000 -> "1h 6m", 75 -> "1m 15s"
function LandClaims.formatTimeLeft(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local days = seconds // 86400
	local hours = (seconds % 86400) // 3600
	local minutes = (seconds % 3600) // 60
	if days > 0 then
		return `{days}d {hours}h`
	elseif hours > 0 then
		return `{hours}h {minutes}m`
	end
	return `{minutes}m {seconds % 60}s`
end

return LandClaims
