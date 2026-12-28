--!strict
-- Reel a Monster saves (prototype): money, rods and the monsters in your jars, through the
-- same ProfileStore as Hunt a Monster but in a store of its own. Studio uses a separate store
-- (a mock one unless API access is on), so testing never touches live saves.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Reel.Config)
local Fishing = require(ReplicatedStorage.Shared.Reel.Fishing)
local ProfileStore = require(script.Parent.Vendor.ProfileStore)

local Data = {}

export type Save = {
	money: number,
	rod: string,
	rods: { string },
	jars: { Fishing.Catch },
	nextUid: number,
	caught: number,
}

local Template: Save = {
	money = 0,
	rod = "TwigRod",
	rods = { "TwigRod" },
	jars = {},
	nextUid = 1,
	caught = 0,
}

local store = ProfileStore.New(if RunService:IsStudio() then "ReelStudio1" else "ReelPrototype1", Template)
local profiles: { [Player]: any } = {}
local moneyValues: { [Player]: NumberValue } = {}
local changed = Instance.new("BindableEvent")

-- Fires (player) whenever money, rods or jars change, so the client view can be resent.
Data.changed = changed.Event

function Data.get(player: Player): Save?
	local profile = profiles[player]
	return if profile then profile.Data else nil
end

function Data.touch(player: Player)
	local save = Data.get(player)
	local value = moneyValues[player]
	if save and value then
		value.Value = save.money
	end
	changed:Fire(player)
end

-- Adds (or takes, if negative) money. False and no change if not loaded or can't afford it.
function Data.addMoney(player: Player, delta: number): boolean
	local save = Data.get(player)
	if not save or delta ~= delta or math.abs(delta) == math.huge then
		return false
	end
	if save.money + delta < 0 then
		return false
	end
	save.money += delta
	Data.touch(player)
	return true
end

-- What the client shows: money, rods and every jar with its price.
function Data.view(player: Player): { [string]: any }?
	local save = Data.get(player)
	if not save then
		return nil
	end
	local jars = {}
	for _, catch in save.jars do
		table.insert(jars, {
			uid = catch.uid,
			monsterId = catch.monsterId,
			rarity = catch.rarity,
			size = catch.size,
			variant = catch.variant,
			value = Fishing.value(catch),
		})
	end
	return {
		money = save.money,
		rod = save.rod,
		rods = table.clone(save.rods),
		jars = jars,
		slots = Config.JarSlots,
	}
end

local function load(player: Player)
	local profile = store:StartSessionAsync(`Player_{player.UserId}`, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})
	if profile == nil then
		if player.Parent == Players then
			player:Kick("Your save couldn't be loaded. Please rejoin.")
		end
		return
	end
	profile:AddUserId(player.UserId)
	profile:Reconcile()
	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		moneyValues[player] = nil
		if player.Parent == Players then
			player:Kick("Your save was opened on another server. Please rejoin.")
		end
	end)
	if player.Parent ~= Players then
		profile:EndSession()
		return
	end
	local save = profile.Data :: Save
	if typeof(save.money) ~= "number" or save.money ~= save.money or save.money < 0 then
		save.money = 0
	end
	if not Fishing.rod(save.rod) then
		save.rod = "TwigRod"
	end
	profiles[player] = profile

	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local money = Instance.new("NumberValue")
	money.Name = "Money"
	money.Value = save.money
	money.Parent = stats
	stats.Parent = player
	moneyValues[player] = money
	player:SetAttribute("ReelLoaded", true)
	changed:Fire(player)
end

function Data.start()
	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local profile = profiles[player]
		if profile then
			profile:EndSession()
		end
	end)
end

return Data
