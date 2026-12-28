--!strict
-- Reel a Monster (prototype, Giles 2026-12-28): every tunable number of the fishing game.
-- The game itself is its own Roblox place (places/reel); it shares Hunt a Monster's monsters,
-- rarities, sizes, variants and the struggle needle. All numbers are first guesses to tune by
-- playing.

local Config = {}

-- The pond is a circle; "depth" is how far a spot is from its edge (0 at the shore, Radius at
-- the middle). Deeper water holds rarer monsters.
Config.Pond = {
	centre = { x = 0, z = 0 },
	radius = 130,
	surfaceY = 0, -- the water's top, in studs
}

-- The water's depth bands, shallowest first. `pool` lists which monsters can bite there:
-- a zone of Config/Monsters, optionally only up to (or from) a rarity.
export type PoolEntry = { zone: number, upTo: string?, from: string? }
export type Ring = { id: string, name: string, fromDepth: number, pool: { PoolEntry } }

Config.Rings = {
	{
		id = "Shallows",
		name = "Shallows",
		fromDepth = 0,
		pool = { { zone = 1, upTo = "Epic" } },
	},
	{
		id = "Deep",
		name = "Deep water",
		fromDepth = 55,
		pool = { { zone = 1 }, { zone = 2, upTo = "Epic" } },
	},
	{
		id = "Abyss",
		name = "The Abyss",
		fromDepth = 95,
		pool = { { zone = 2 }, { zone = 1, from = "Legendary" } },
	},
} :: { Ring }

-- Rods, cheapest first. reach: how far you can cast (studs from where you stand). luck: times
-- the weight of Rare and rarer bites. speed: bites come this many times faster.
export type Rod = { id: string, name: string, price: number, reach: number, luck: number, speed: number }

Config.Rods = {
	{ id = "TwigRod", name = "Twig Rod", price = 0, reach = 32, luck = 1, speed = 1 },
	{ id = "BoneRod", name = "Bone Rod", price = 25_000, reach = 50, luck = 1.3, speed = 1.15 },
	{ id = "MoonRod", name = "Moon Rod", price = 250_000, reach = 70, luck = 1.7, speed = 1.3 },
	{ id = "AbyssRod", name = "Abyss Rod", price = 2_500_000, reach = 95, luck = 2.2, speed = 1.5 },
} :: { Rod }

-- Seconds before a bite (before the rod's speed), and how long the "!" stays.
Config.BiteSeconds = { min = 2.5, max = 6 }
Config.HookSeconds = 1.3

-- The struggle: the monster pulls this many times (Config/Struggles by rarity); this many
-- misses in one catch and it gets away.
Config.MissesAllowed = 3
-- Seconds of reeling between two struggles (and after the last one).
Config.ReelSeconds = 0.7

-- Moon Tide: every CycleSeconds (counted from the Unix epoch, so every server has it at the
-- same moment), the first TideSeconds are a tide. During it Rare and rarer bites are
-- TideLuck times as likely in every ring, and TideReach of each bite comes from the next
-- deeper ring instead, with the same odds whatever rod you hold.
Config.Tide = {
	CycleSeconds = 300,
	TideSeconds = 60,
	TideLuck = 2.5,
	TideReach = 0.15,
}

-- Catch variant chances per catch, in percent (Config/Variants has the multipliers).
Config.VariantChances = {
	Rainbow = 0.1,
	Shiny = 0.5,
	Gold = 1.5,
	Silver = 4,
} :: { [string]: number }

-- How many monsters fit in your jars before you have to sell.
Config.JarSlots = 40

-- Catches this rare (or rarer) are announced to the whole server.
Config.ShoutFrom = "Epic"

return Config
