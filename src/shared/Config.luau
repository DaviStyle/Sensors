--[[
	Config
	Game-wide constants shared by the server and the client.
	Lives in ReplicatedStorage.Shared.Config.
]]

local Config = {}

Config.GAME_NAME = "Build Your World: Land & Farms"
Config.VERSION = "0.21.0"

-- KAITs: currency associated in-game transactions. "KTs" for short.
Config.Currency = {
	NAME = "KAITs",
	SHORT = "KTs",
}

--[[
	KT packs players can buy with Robux (Roblox developer products). Each pack needs a developer
	product with exactly this name in the Creator Dashboard (Monetization > Developer Products);
	the game finds them by name, so no ids need copying here. The Robux price shown in the game
	is whatever the product costs on Roblox; `robux` here is only the suggested price.
	Bought KTs are normal KTs: they can be spent on anything.
]]
--[[
	Ways to earn KTs by playing. Kept small next to land prices so land still feels valuable
	(a square of land is about 500 KTs), and so the Robux packs stay worth buying.
]]
Config.Earn = {
	-- Daily reward: come back on the next day (UTC) to move up a day; miss a day and it starts over.
	DAILY = { 200, 300, 400, 500, 600, 800, 1000 }, -- day 1, day 2, ... day 7 and every day after

	-- Delivery jobs: take a parcel to a beacon somewhere on the land. Pay grows with the distance.
	DELIVERY = {
		MIN_DISTANCE = 250, -- studs from the plaza
		MAX_DISTANCE = 2000,
		BASE_PAY = 40,
		PAY_PER_STUD = 0.15, -- so 80 to 340 KTs a delivery
		REACH = 20, -- how close to the beacon counts as delivered
		SECONDS_PER_STUD = 1 / 10, -- time allowed (walking pace) ...
		EXTRA_SECONDS = 30, -- ... plus this
		FASTEST_SPEED = 130, -- studs a second; arriving faster than this isn't paid (teleporting)
		COOLDOWN_SECONDS = 45, -- wait between jobs
	},
}

-- Day and night. Lamps tagged "NightLight" switch on in the evening and off in the morning.
Config.DayNight = {
	DAY_MINUTES = 14, -- real minutes from 6 am to 6 pm
	NIGHT_MINUTES = 6, -- real minutes from 6 pm to 6 am
	START_HOUR = 9, -- the time when a server starts
	LIGHTS_ON = 17.8, -- lamps come on at about 5:50 pm...
	LIGHTS_OFF = 6.4, -- ...and go off at about 6:25 am
}

-- The avatar store. Prices are in normal KTs (starter KTs are for land only).
Config.Avatar = {
	OUTFIT_PRICE = 100, -- each time you put on a new shirt and trousers colour
	-- Colours to pick from, by their number in BuildCatalog.COLORS
	COLORS = { 1, 11, 10, 3, 4, 5, 6, 14, 7, 13, 8, 17, 9, 15, 12, 18 },
	-- Hats: buy once, then wear or take off for free. Their look is in Shared.AvatarItems.
	HATS = {
		{ id = "Cap", name = "Cap", price = 500 },
		{ id = "Shades", name = "Shades", price = 800 },
		{ id = "Headphones", name = "Headphones", price = 1200 },
		{ id = "TopHat", name = "Top hat", price = 1500 },
		{ id = "Crown", name = "Crown", price = 5000 },
	},
}

Config.KTShop = {
	PACKS = {
		{ name = "1,000 KTs", kts = 1000, robux = 25 },
		{ name = "5,000 KTs", kts = 5000, robux = 100 },
		{ name = "12,000 KTs", kts = 12000, robux = 200 },
		{ name = "30,000 KTs", kts = 30000, robux = 450 },
	},
}

-- Vehicles players can take out from the menu (free for now). Speeds are studs per second; turn is
-- how fast it turns at full steering, in turns of the wheel per second (radians).
Config.Vehicles = {
	Car = { name = "Car", maxSpeed = 95, reverseSpeed = 22, accel = 28, brake = 60, turn = 1.7 },
	Bike = { name = "Bike", maxSpeed = 80, reverseSpeed = 12, accel = 34, brake = 60, turn = 2.3 },
	-- The plane: speed up on the ground, and once it's past `takeoff` speed, R (or the Up button)
	-- climbs and F (or Down) dives. Too slow in the air and it sinks back down.
	Plane = {
		name = "Plane",
		maxSpeed = 170,
		reverseSpeed = 0,
		accel = 24,
		brake = 40,
		turn = 0.8,
		takeoff = 60,
		climb = 45, -- studs a second up or down
		maxHeight = 700,
	},
	HOVER = 1.1, -- studs between the bottom of a vehicle and the ground, so it rolls over kerbs
	ORDER = { "Car", "Bike", "Plane" },
}

-- Land. Prices are placeholders to tune once players are testing.
Config.Land = {
	-- Bidding
	AUCTION_DURATION_SECONDS = 5 * 60 * 60, -- bidding stays open for 5 hours after land is marked
	STUDIO_AUCTION_SECONDS = 120, -- much shorter when testing in Studio, so you can see it finish
	MIN_BID_INCREASE = 0.05, -- a new bid must beat the top bid by at least 5%
	LATE_BID_EXTENSION_SECONDS = 5 * 60, -- a bid in the last 5 minutes pushes the end back to 5 minutes
	FIRST_BIDDER_REWARD = 0.02, -- if the first bidder loses, the game gives them 2% of the listed price
	OWNER_ANSWER_SECONDS = 24 * 60 * 60, -- an owner asked for a 2% share has a day to answer, then it's KTs

	-- Every new player gets this many starter KTs. Starter KTs can only be spent on land.
	STARTER_KTS = 20000,

	-- Every 10 x 10 square of land costs SQUARE_BASE_PRICE KTs, times these location bonuses:
	SQUARE_BASE_PRICE = 500, -- a 60 x 60 area (36 squares) comes to roughly 20,000 KTs
	STREET_FRONT_BONUS = 1.3, -- squares facing the ring road around the spawn
	PLAZA_BONUS_MAX = 0.6, -- up to +60% for squares closest to the spawn plaza...
	PLAZA_BONUS_RADIUS = 500, -- ...fading to nothing this many studs away

	-- Smallest and largest area one player can pick at once, in squares per side
	MIN_SQUARES_PER_SIDE = 3, -- 30 x 30 studs
	MAX_SQUARES_PER_SIDE = 60, -- 600 x 600 studs in one go (buy more next to it for even more)
}

--[[
	Food and hunger. Everyone gets hungry over time and has to eat. Food comes from:
	  - the market stall in the plaza (bread, bought with KTs),
	  - farm animals on your own land (eggs, milk, wool),
	  - wild animals roaming the land, which you can catch (meat),
	  - snacks bought at players' shops.
	Food can be eaten, or sold at the market for KTs. Wool can only be sold.
]]
Config.Food = {
	MAX_HUNGER = 100, -- a full stomach
	DROP_SECONDS = 15, -- lose 1 hunger point this often (full to empty in 25 minutes)
	HUNGRY_AT = 25, -- below this the bar turns red and a reminder shows
	STARVE_DAMAGE = 4, -- with an empty stomach you lose this much health...
	STARVE_SECONDS = 5, -- ...this often
	RESPAWN_HUNGER = 50, -- after respawning you're at least this full
	BAG_LIMIT = 60, -- most food you can carry, all kinds together
	MARKET_REACH = 30, -- how close to the market stall you must be to buy or sell
	-- icon, how much hunger it fills, what the market pays for it (sell), what it costs (buy)
	ITEMS = {
		{ id = "Bread", name = "Bread", icon = "🍞", fill = 25, buy = 40 },
		{ id = "Snack", name = "Snack", icon = "🥪", fill = 20 },
		{ id = "Egg", name = "Egg", icon = "🥚", fill = 10, sell = 12 },
		{ id = "Milk", name = "Milk", icon = "🥛", fill = 15, sell = 20 },
		{ id = "Meat", name = "Meat", icon = "🍖", fill = 35, sell = 40 },
		{ id = "Wool", name = "Wool", icon = "🧶", fill = 0, sell = 35 },
	},
	-- Farm animals: buy them while standing on your own land. Each makes one thing every `every`
	-- seconds, and keeps up to `keep` of them until you collect.
	FARM = {
		{ id = "Chicken", name = "Chicken", icon = "🐔", price = 250, makes = "Egg", every = 120, keep = 3 },
		{ id = "Sheep", name = "Sheep", icon = "🐑", price = 500, makes = "Wool", every = 300, keep = 3 },
		{ id = "Cow", name = "Cow", icon = "🐄", price = 800, makes = "Milk", every = 240, keep = 3 },
	},
	MAX_FARM_ANIMALS = 8,
	-- Wild animals roam the open land. Catching one turns it into meat (no blood, all ages).
	WILD = {
		{ id = "Rabbit", meat = 1, weight = 3 },
		{ id = "Deer", meat = 2, weight = 2 },
		{ id = "Boar", meat = 2, weight = 1 },
	},
	WILD_COUNT = 24, -- wild animals in each server
	WILD_RANGE = 1400, -- they live within this many studs of the plaza
	WILD_RESPAWN = 45, -- seconds before a caught animal is replaced somewhere else
}

--[[
	Redeem codes, for creators who promote the game. Each code gives free KTs, once per player.
	Codes are typed in any case ("genesis" works for "GENESIS"). To add a creator, copy a line and
	change the code, the KTs and who it's for. Set `active = false` to stop a code working (players
	who already used it keep their KTs, and its numbers are kept).

	The first creator code a player uses becomes "their" creator: every later Robux purchase that
	player makes is counted for that code, month by month, so a revenue share can be worked out.
	The game owner sees the numbers in the menu under "Redeem code".
	`creator = false` marks a code that is just a gift (for example a launch code), so it never
	counts as anyone's creator code.
]]
Config.Codes = {
	ATTEMPT_COOLDOWN = 2, -- seconds between tries, so nobody can guess codes quickly
	LIST = {
		{ code = "GENESIS", kts = 1000, creator = false, active = true }, -- launch gift for everyone
		-- { code = "REPPO", kts = 2000, creator = "REPPO", active = true },
	},
}

--[[
	Roblox badges for "firsts". Make each one in the Creator Dashboard (the game > Engagement >
	Badges), then put its ID here. 0 means it isn't made yet, and the game skips it.
]]
Config.Badges = {
	FirstLand = 1823739394041559, -- own your first piece of land
	FirstFlight = 549245144251069, -- get a plane up in the air
	FirstCatch = 4271370888838105, -- catch a wild animal
	FLIGHT_HEIGHT = 40, -- how high counts as flying
}

return table.freeze(Config)
