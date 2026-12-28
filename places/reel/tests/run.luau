-- Plain-Luau checks for Reel a Monster's fishing rules.
-- Run from the repo root: luau places/reel/tests/run.luau

local Config = require("../../../src/shared/Reel/Config")
local Fishing = require("../../../src/shared/Reel/Fishing")
local Monsters = require("../../../src/shared/Config/Monsters")
local Net = require("../../../src/shared/Reel/Net")

local failures = 0
local function check(name: string, ok: boolean)
	if ok then
		print("ok   " .. name)
	else
		failures += 1
		print("FAIL " .. name)
	end
end

-- depth and rings
check(
	"depth: 0 at the shore, radius in the middle",
	Fishing.depth(Config.Pond.radius, 0) == 0 and Fishing.depth(0, 0) == Config.Pond.radius
)
check("ring: land is 0", Fishing.ringIndex(-1) == 0)
check(
	"ring: shallows, deep, abyss by depth",
	Fishing.ringIndex(5) == 1 and Fishing.ringIndex(60) == 2 and Fishing.ringIndex(100) == 3
)

-- casting
local x, z = Fishing.clampCast(0, 0, 100, 0, 30)
check("cast: pulled back to the rod's reach", x == 30 and z == 0)
x, z = Fishing.clampCast(0, 0, 10, 0, 30)
check("cast: a short cast lands where aimed", x == 10 and z == 0)

-- tide
local on, left = Fishing.tide(300 * 1000 + 10)
check("tide: on in the first minute of a cycle", on and left == Config.Tide.TideSeconds - 10)
on, left = Fishing.tide(300 * 1000 + 100)
check("tide: off later, counting to the next one", not on and left == 200)

-- pools
local function has(list, id)
	for _, b in list do
		if b.monsterId == id then
			return true
		end
	end
	return false
end
local shallows = Fishing.pool(1, 1, false)
check("pool: shallows has zone 1 commons", has(shallows, "Gloomlet"))
check(
	"pool: shallows has no Legendary or rarer",
	not has(shallows, "TheGroundskeeper") and not has(shallows, "LadyOfLanterns")
)
check(
	"pool: abyss has zone 1 Divine and zone 2 Mythic",
	has(Fishing.pool(3, 1, false), "LadyOfLanterns") and has(Fishing.pool(3, 1, false), "MireSerpent")
)
check("pool: abyss has no zone 1 commons", not has(Fishing.pool(3, 1, false), "Gloomlet"))
local function weightOf(list, id)
	for _, b in list do
		if b.monsterId == id then
			return b.weight
		end
	end
	return 0
end
check(
	"pool: luck raises Rare+ only",
	weightOf(Fishing.pool(1, 2, false), "Gravepup") == 2 * weightOf(shallows, "Gravepup")
		and weightOf(Fishing.pool(1, 2, false), "Gloomlet") == weightOf(shallows, "Gloomlet")
)
check(
	"pool: tide raises Rare+",
	weightOf(Fishing.pool(1, 1, true), "Tombgrin") > weightOf(shallows, "Tombgrin")
)

-- rolls
local function seq(...)
	local values = { ... }
	local i = 0
	return function()
		i += 1
		return values[i]
	end
end
check(
	"roll: tide can bring a deeper bite to the shallows",
	Fishing.rollMonster(1, 1, true, seq(0, 0.999)) ~= nil
		and Monsters[Fishing.rollMonster(1, 1, true, seq(0, 0.999)) :: string].zone ~= nil
)
local deepOnly = false
for i = 0, 99 do
	local id = Fishing.rollMonster(1, 1, true, seq(0.01, i / 100)) :: string
	if not has(shallows, id) then
		deepOnly = true
	end
end
check("roll: the tide's deeper bites include monsters the shallows don't have", deepOnly)
local never = true
for i = 0, 199 do
	local id = Fishing.rollMonster(1, 1, false, seq(0.01, i / 200)) :: string
	if not has(shallows, id) then
		never = false
	end
end
check("roll: without a tide the shallows only give shallows monsters", never)
check(
	"size: never Titan",
	(function()
		for i = 0, 999 do
			if Fishing.rollSize(i / 1000) == "Titan" then
				return false
			end
		end
		return true
	end)()
)
check(
	"variant: low roll is Rainbow, high roll is none",
	Fishing.rollVariant(0) == "Rainbow" and Fishing.rollVariant(0.99) == nil
)
check("bite: faster rods bite sooner", Fishing.biteDelay(2, 0.5) < Fishing.biteDelay(1, 0.5))

-- value
check(
	"value: base x size x variant",
	Fishing.value({ monsterId = "Gloomlet", size = "Normal" }) == Monsters.Gloomlet.baseValue
		and Fishing.value({ monsterId = "Gloomlet", size = "Normal", variant = "Gold" })
			== Monsters.Gloomlet.baseValue * 5
)
check("value: unknown monster is 0", Fishing.value({ monsterId = "Nope", size = "Normal" }) == 0)
check("shout: Epic yes, Rare no", Fishing.shout("Epic") and not Fishing.shout("Rare"))
check("clock: 65 s is 1:05", Fishing.clock(65) == "1:05")
check(
	"rods: cheapest is free and reach grows",
	Config.Rods[1].price == 0 and Config.Rods[2].reach > Config.Rods[1].reach
)

-- ReelNet: batched payloads that follow Roblox's remote rules
local function fails(value: any): boolean
	local _, why = Net.clean(value)
	return why ~= nil
end
check("net: arrays and string dictionaries pass", not fails({ 1, 2, { a = "x", b = { true } } }))
check("net: mixed keys are refused", fails({ 1, 2, a = 3 }))
check("net: number keys with gaps are refused", fails({ [1] = 1, [3] = 3 }))
check("net: NaN and infinity are refused", fails({ x = 0 / 0 }) and fails(math.huge))
check("net: functions and metatables are refused", fails({ f = print }) and fails(setmetatable({}, {})))
do
	local queue = {}
	Net.push(queue, "Toast", "hi")
	Net.push(queue, "View", { money = 1 })
	Net.push(queue, "Toast", "again")
	Net.push(queue, "View", { money = 2 })
	Net.push(queue, "AskView", nil)
	check(
		"net: View keeps only the newest, others stay in order",
		#queue == 4 and queue[2][2].money == 2 and queue[3][2] == "again"
	)
	check("net: no payload becomes false, so pairs have no nil hole", queue[4][2] == false)
	check("net: bad payload errors before sending", not pcall(Net.push, queue, "Toast", { 1, a = 1 }))
end
do
	local read = Net.readClientBatch({
		{ "Act", 0.4 },
		{ "Sell", "all" },
		{ "AskView", false },
		{ "Act", "fast" }, -- wrong type
		{ "Teleport", 1 }, -- unknown
		{ "Sell", string.rep("x", 200) }, -- too long
		{ "Act", 0 / 0 }, -- NaN
		"junk",
	}, 100)
	check("net: server keeps only known, well-typed messages", #read == 3 and read[2][2] == "all")
	local many = {}
	for i = 1, 50 do
		many[i] = { "Act", i }
	end
	check("net: batch capped at MaxEntries", #Net.readClientBatch(many, 100) == Net.MaxEntries)
	check("net: batch capped by the per-second budget", #Net.readClientBatch(many, 3) == 3)
	check("net: non-table batch reads as nothing", #Net.readClientBatch("x", 10) == 0)
	local budget = { second = 0, used = 0 }
	budget.used = Net.MaxPerSecond
	check(
		"net: budget refills each second",
		Net.allowance(budget, 0.5) == 0 and Net.allowance(budget, 1.2) == Net.MaxPerSecond
	)
end

if failures > 0 then
	error(`{failures} check(s) failed`)
end
print("all checks passed")
