--!strict
-- Housing tiers (blueprint 9.2). Players own a tier, not a specific plot: the server
-- claims a free plot of that tier for them each session. Apartments are weekly rent,
-- houses are bought once.

export type Tier = {
	id: string,
	name: string,
	price: number, -- rent per period for apartments, one-time price for houses
	rentDays: number?, -- set only for rentals
}

local list: { Tier } = {
	{ id = "apartment", name = "Apartment", price = 500, rentDays = 7 },
	{ id = "small", name = "Small house", price = 12000 },
	{ id = "suburban", name = "Suburban house", price = 25000 },
	{ id = "luxury", name = "Luxury house", price = 60000 },
}

local byId: { [string]: Tier } = {}
for _, tier in list do
	byId[tier.id] = tier
end

return {
	list = list,
	byId = byId,
	BUY_RANGE = 15, -- studs from a Realty office
	MAX_GUESTS = 12,
	SECONDS_PER_DAY = 86400,
}
