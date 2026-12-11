--[[
	BusinessRules
	What businesses there are and how they earn. Lives in ReplicatedStorage.Shared.BusinessRules.

	A business starts when you build its "counter" on your land: a ticket booth makes an
	amusement park, a shop counter makes a shop, a workbench makes a laptop company. One business
	of each kind per piece of land. Building extras next to it (rides, more benches...) on the
	same land makes it better, so more customers pick it.

	The contract: the game sets the lowest and highest price for each kind of business. The owner
	picks a price in between.

	Customers:
		- City visitors (simulated people) come every few minutes, even when the owner is away.
		  They spread across every business of that kind. Cheaper and better businesses get more
		  of them, so a higher price earns more per customer but brings fewer customers.
		- Real players can buy at the counter.
	The game keeps 10% of every sale. The rest waits at the business until the owner collects it.
]]

local BusinessRules = {}

export type Kind = {
	id: string,
	name: string, -- "Amusement park"
	plural: string, -- "Amusement parks"
	counter: string, -- the BuildCatalog item that starts it
	product: string, -- what a customer buys, "ticket"
	minPrice: number,
	maxPrice: number,
	fairPrice: number, -- what visitors expect to pay; pricing here earns the most when you're alone
	visitorsPerRound: number, -- city visitors shared by all businesses of this kind, each round
	extras: { [string]: number }, -- BuildCatalog items on the same land that make it better, and by how much
}

BusinessRules.GAME_SHARE = 0.1 -- 10% of every sale goes to the game
BusinessRules.ROUND_SECONDS = 5 * 60 -- city visitors come every 5 minutes
BusinessRules.STUDIO_ROUND_SECONDS = 20 -- much faster when testing in Studio
BusinessRules.MAX_CATCH_UP_ROUNDS = 144 -- if no server was running, pay for up to 12 hours missed
BusinessRules.MAX_QUALITY = 10
-- How strongly price puts visitors off. 2 means double the price, a quarter of the pull.
BusinessRules.PRICE_SENSITIVITY = 2
-- Some visitors don't go anywhere. Counted like one plain business at the fair price.
BusinessRules.STAY_HOME_PULL = 1

BusinessRules.KINDS = {
	Park = {
		id = "Park",
		name = "Amusement park",
		plural = "Amusement parks",
		counter = "TicketBooth",
		product = "ticket",
		minPrice = 5,
		maxPrice = 80,
		fairPrice = 20,
		visitorsPerRound = 8,
		extras = { FerrisWheel = 3, Carousel = 2, Slide = 1, Bench = 0.25, Tree = 0.25 },
	},
	Shop = {
		id = "Shop",
		name = "Shop",
		plural = "Shops",
		counter = "ShopCounter",
		product = "snack",
		minPrice = 2,
		maxPrice = 40,
		fairPrice = 10,
		visitorsPerRound = 12,
		extras = { Shop = 2, ShopCounter = 0.5, Bench = 0.25, Tree = 0.25 },
	},
	Factory = {
		id = "Factory",
		name = "Laptop company",
		plural = "Laptop companies",
		counter = "Workbench",
		product = "laptop",
		minPrice = 100,
		maxPrice = 900,
		fairPrice = 300,
		visitorsPerRound = 1,
		extras = { Workbench = 1, Tower = 2 },
	},
} :: { [string]: Kind }

BusinessRules.ORDER = { "Park", "Shop", "Factory" }

-- Which kind of business a counter item starts, if any.
function BusinessRules.kindForCounter(itemId: string): Kind?
	for _, kind in BusinessRules.KINDS do
		if kind.counter == itemId then
			return kind
		end
	end
	return nil
end

function BusinessRules.validPrice(kind: Kind, price: any): boolean
	return type(price) == "number" and price == math.floor(price) and price >= kind.minPrice and price <= kind.maxPrice
end

--[[
	How good a business is, from the items built on its land: 1 for the counter, plus the
	extras. `counts` maps item id -> how many. A second counter of the same kind counts as an extra.
]]
function BusinessRules.quality(kind: Kind, counts: { [string]: number }): number
	local quality = 1
	for itemId, count in counts do
		local bonus = kind.extras[itemId]
		if bonus then
			local extra = if itemId == kind.counter then count - 1 else count
			quality += bonus * math.max(extra, 0)
		end
	end
	return math.min(quality, BusinessRules.MAX_QUALITY)
end

-- How strongly a business pulls in visitors.
function BusinessRules.pull(kind: Kind, price: number, quality: number): number
	return quality * (kind.fairPrice / price) ^ BusinessRules.PRICE_SENSITIVITY
end

--[[
	Share out one round of city visitors among `businesses` of one kind.
	Each entry needs price and quality. Returns how many visitors each gets (can be fractional;
	think of it as an average).
]]
function BusinessRules.shareVisitors(kind: Kind, businesses: { { price: number, quality: number } }): { number }
	local total = BusinessRules.STAY_HOME_PULL
	local pulls = {}
	for i, business in businesses do
		pulls[i] = BusinessRules.pull(kind, business.price, business.quality)
		total += pulls[i]
	end
	local visitors = {}
	for i in businesses do
		visitors[i] = kind.visitorsPerRound * pulls[i] / total
	end
	return visitors
end

-- Split a sale into what the owner gets and what the game keeps.
function BusinessRules.split(amount: number): (number, number)
	local gameShare = math.ceil(amount * BusinessRules.GAME_SHARE)
	return amount - gameShare, gameShare
end

return BusinessRules
