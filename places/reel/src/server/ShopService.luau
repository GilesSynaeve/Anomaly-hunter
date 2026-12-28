--!strict
-- Reel a Monster: selling from your jars (anywhere, no walking) and buying rods at the Rod
-- Shop. Also keeps each client's view (money, rods, jars) up to date.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fishing = require(ReplicatedStorage.Shared.Reel.Fishing)
local Data = require(script.Parent.Data)
local Net = require(script.Parent.Net)

local ShopService = {}

local function toast(player: Player, text: string)
	Net.send(player, "Toast", text)
end

-- A full view each time something changes; several changes in one frame send one view.
local function push(player: Player)
	local view = Data.view(player)
	if view then
		Net.send(player, "View", view)
	end
end

local function sell(player: Player, which: unknown)
	local save = Data.get(player)
	if not save then
		return
	end
	local total, count = 0, 0
	for index = #save.jars, 1, -1 do
		local catch = save.jars[index]
		if which == "all" or catch.uid == which then
			total += Fishing.value(catch)
			count += 1
			table.remove(save.jars, index)
		end
	end
	if count > 0 then
		Data.addMoney(player, total)
	end
end

local function owns(save: Data.Save, rodId: string): boolean
	return table.find(save.rods, rodId) ~= nil
end

local function buyRod(player: Player, rodId: unknown)
	local save = Data.get(player)
	local rod = if typeof(rodId) == "string" then Fishing.rod(rodId) else nil
	if not save or not rod then
		return
	end
	if owns(save, rod.id) then
		save.rod = rod.id
		Data.touch(player)
		return
	end
	if not Data.addMoney(player, -rod.price) then
		toast(player, "Not enough money yet.")
		return
	end
	table.insert(save.rods, rod.id)
	save.rod = rod.id
	Data.touch(player)
	toast(player, `{rod.name}! You can cast {rod.reach} studs now.`)
end

function ShopService.start()
	Net.on("Sell", sell)
	Net.on("BuyRod", buyRod)
	Net.on("AskView", push)
	Data.changed:Connect(push)
end

return ShopService
