--!strict
-- Reel a Monster: the fishing rules, shared by the server (which decides) and the client
-- (which shows them). Pure functions so they can be tested outside Roblox.

local Config = require("./Config")
local Monsters = require("../Config/Monsters")
local Rarities = require("../Config/Rarities")
local Sizes = require("../Config/Sizes")
local Variants = require("../Config/Variants")

local Fishing = {}

export type Catch = {
	uid: string,
	monsterId: string,
	rarity: string,
	size: string,
	variant: string?,
	at: number, -- os.time() when it was caught
}

local function order(rarityId: string): number
	local rarity = Rarities[rarityId]
	return if rarity then rarity.order else 0
end

-- How deep a spot on the water is: 0 at the shore, Pond.radius in the middle, negative on land.
function Fishing.depth(x: number, z: number): number
	local pond = Config.Pond
	local dx, dz = x - pond.centre.x, z - pond.centre.z
	return pond.radius - math.sqrt(dx * dx + dz * dz)
end

-- The ring (1 = Shallows) a depth falls in; 0 on land.
function Fishing.ringIndex(depth: number): number
	if depth < 0 then
		return 0
	end
	local found = 1
	for index, ring in Config.Rings do
		if depth >= ring.fromDepth then
			found = index
		end
	end
	return found
end

function Fishing.rod(rodId: string): Config.Rod?
	for _, rod in Config.Rods do
		if rod.id == rodId then
			return rod
		end
	end
	return nil
end

-- Where the bobber lands: the spot the player aimed at, pulled back toward them so it's no
-- farther than the rod reaches. Returns x, z.
function Fishing.clampCast(
	fromX: number,
	fromZ: number,
	toX: number,
	toZ: number,
	reach: number
): (number, number)
	local dx, dz = toX - fromX, toZ - fromZ
	local distance = math.sqrt(dx * dx + dz * dz)
	if distance <= reach or distance == 0 then
		return toX, toZ
	end
	local k = reach / distance
	return fromX + dx * k, fromZ + dz * k
end

-- Whether the Moon Tide is on at Unix time `now`, and how many seconds until it changes.
function Fishing.tide(now: number): (boolean, number)
	local tide = Config.Tide
	local into = now % tide.CycleSeconds
	if into < tide.TideSeconds then
		return true, tide.TideSeconds - into
	end
	return false, tide.CycleSeconds - into
end

-- Every monster that can bite in a ring, with its weight for this rod's luck and the tide.
export type Bite = { monsterId: string, weight: number }

function Fishing.pool(ringIndex: number, luck: number, tideOn: boolean): { Bite }
	local ring = Config.Rings[ringIndex]
	local result: { Bite } = {}
	if not ring then
		return result
	end
	local rareOrder = order("Rare")
	local multiplier = luck * (if tideOn then Config.Tide.TideLuck else 1)
	for _, entry in ring.pool do
		local upTo = if entry.upTo then order(entry.upTo) else math.huge
		local from = if entry.from then order(entry.from) else 0
		for id, monster in Monsters do
			local o = order(monster.rarity)
			if monster.zone == entry.zone and o <= upTo and o >= from and (monster.spawnWeight or 0) > 0 then
				local weight = monster.spawnWeight :: number
				if o >= rareOrder then
					weight *= multiplier
				end
				table.insert(result, { monsterId = id, weight = weight })
			end
		end
	end
	-- Sorted so the same random number always picks the same monster.
	table.sort(result, function(a, b)
		return a.monsterId < b.monsterId
	end)
	return result
end

local function pick(list: { Bite }, roll: number): string?
	local total = 0
	for _, bite in list do
		total += bite.weight
	end
	if total <= 0 then
		return nil
	end
	local at = roll * total
	for _, bite in list do
		at -= bite.weight
		if at < 0 then
			return bite.monsterId
		end
	end
	return list[#list].monsterId
end

-- Which monster bites. `random` gives numbers in [0, 1): one decides whether the tide brings
-- a bite up from the next deeper ring, one picks the monster.
function Fishing.rollMonster(ringIndex: number, luck: number, tideOn: boolean, random: () -> number): string?
	local ring = ringIndex
	local reachRoll = random()
	if tideOn and reachRoll < Config.Tide.TideReach and Config.Rings[ringIndex + 1] then
		ring = ringIndex + 1
	end
	return pick(Fishing.pool(ring, luck, tideOn), random())
end

-- Size, by Config/Sizes weights (Titans never bite).
function Fishing.rollSize(roll: number): string
	local total = 0
	for _, size in Sizes do
		total += size.weight
	end
	local at = roll * total
	for _, size in Sizes do
		if size.weight > 0 then
			at -= size.weight
			if at < 0 then
				return size.id
			end
		end
	end
	return "Normal"
end

-- Catch variant (rarest checked first), or nil for a plain one.
function Fishing.rollVariant(roll: number): string?
	local at = roll * 100
	for _, variant in Variants do
		local chance = Config.VariantChances[variant.id] or 0
		if at < chance then
			return variant.id
		end
		at -= chance
	end
	return nil
end

-- Seconds until a bite with this rod. `roll` in [0, 1).
function Fishing.biteDelay(speed: number, roll: number): number
	local b = Config.BiteSeconds
	return (b.min + (b.max - b.min) * roll) / math.max(speed, 0.1)
end

-- What the jar shop pays for a catch: base value x size x variant.
function Fishing.value(catch: { monsterId: string, size: string, variant: string? }): number
	local monster = Monsters[catch.monsterId]
	if not monster then
		return 0
	end
	local sizeMultiplier = 1
	for _, size in Sizes do
		if size.id == catch.size then
			sizeMultiplier = size.valueMultiplier
		end
	end
	local variantMultiplier = 1
	for _, variant in Variants do
		if variant.id == catch.variant then
			variantMultiplier = variant.multiplier
		end
	end
	return math.floor(monster.baseValue * sizeMultiplier * variantMultiplier)
end

-- Whether a catch of this rarity is shouted to the whole server.
function Fishing.shout(rarityId: string): boolean
	return order(rarityId) >= order(Config.ShoutFrom)
end

-- "1:05" for 65 seconds.
function Fishing.clock(seconds: number): string
	local s = math.max(math.floor(seconds), 0)
	return string.format("%d:%02d", s // 60, s % 60)
end

return Fishing
