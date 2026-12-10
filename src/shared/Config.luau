--[[
	Config
	Game-wide constants shared by the server and the client.
	Lives in ReplicatedStorage.Shared.Config.
]]

local Config = {}

Config.GAME_NAME = "Project Genesis"
Config.VERSION = "0.3.0"

-- KAITs: currency associated in-game transactions. "KTs" for short.
Config.Currency = {
	NAME = "KAITs",
	SHORT = "KTs",
	ROBUX_PER_KT = 2, -- for selling KTs with Robux later
}

-- Land. Prices are placeholders to tune once players are testing.
Config.Land = {
	AUCTION_DURATION_SECONDS = 3 * 24 * 60 * 60, -- 3-day land-mark window

	-- Every 10 x 10 square of land costs SQUARE_BASE_PRICE KTs, times these location bonuses:
	SQUARE_BASE_PRICE = 500, -- a 60 x 60 area (36 squares) comes to roughly 20,000 KTs
	STREET_FRONT_BONUS = 1.3, -- squares along a street
	CORNER_BONUS = 1.2, -- extra on top, for squares on a corner (two streets)
	PLAZA_BONUS_MAX = 0.6, -- up to +60% for squares closest to the spawn plaza...
	PLAZA_BONUS_RADIUS = 160, -- ...fading to nothing this many studs away

	-- Smallest and largest area one player can pick at once, in squares per side
	MIN_SQUARES_PER_SIDE = 3, -- 30 x 30 studs
	MAX_SQUARES_PER_SIDE = 10, -- 100 x 100 studs
}

return table.freeze(Config)
