--[[
	Config
	Game-wide constants shared by the server and the client.
	Lives in ReplicatedStorage.Shared.Config.
]]

local Config = {}

Config.GAME_NAME = "Project Genesis"
Config.VERSION = "0.2.0"

-- Land (Phase 3). Prices are placeholders until the currency and land pricing are decided.
Config.Land = {
	AUCTION_DURATION_SECONDS = 3 * 24 * 60 * 60, -- 3-day land-mark window

	-- Starting offer for a plot = its area (width x depth) x PRICE_PER_SQUARE_STUD x location bonuses
	PRICE_PER_SQUARE_STUD = 1,
	CORNER_BONUS = 1.25, -- corner plots touch two streets
	PLAZA_FRONTAGE_BONUS = 1.1, -- plots facing the busy spawn plaza
	PRICE_ROUNDING = 50, -- round prices to the nearest 50
}

return table.freeze(Config)
