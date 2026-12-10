--[[
	LandPricing
	Works out the starting offer for a land plot from its size and location.
	Lives in ReplicatedStorage.Shared.LandPricing.

	This is only the opening price. Once the land system exists (Phase 3), demand and auctions
	will push the real value of a plot up from here.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local LandPricing = {}

export type PlotFacts = {
	width: number,
	depth: number,
	isCorner: boolean,
	facesPlaza: boolean,
}

function LandPricing.startingOffer(plot: PlotFacts): number
	local land = Config.Land
	local price = plot.width * plot.depth * land.PRICE_PER_SQUARE_STUD
	if plot.isCorner then
		price *= land.CORNER_BONUS
	end
	if plot.facesPlaza then
		price *= land.PLAZA_FRONTAGE_BONUS
	end
	return math.floor(price / land.PRICE_ROUNDING + 0.5) * land.PRICE_ROUNDING
end

-- 12345 -> "12,345"
function LandPricing.format(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

return LandPricing
