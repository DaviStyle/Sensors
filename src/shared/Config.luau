--[[
	Config
	Game-wide constants shared by the server and the client.
	Lives in ReplicatedStorage.Shared.Config.
]]

local Config = {}

Config.GAME_NAME = "Project Genesis"
Config.VERSION = "0.1.0"

-- Land auctions (Phase 3). Values are placeholders until the land system is designed.
Config.Land = {
	AUCTION_DURATION_SECONDS = 3 * 24 * 60 * 60, -- 3-day land-mark window
}

return table.freeze(Config)
