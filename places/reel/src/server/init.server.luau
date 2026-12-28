--!strict
-- Reel a Monster (prototype) server entry point. A separate Roblox place from Hunt a Monster
-- that shares its monsters (ReplicatedStorage.Shared is the same folder). See
-- places/reel/README.md for how to open it in Studio.

local Data = require(script.Data)
local Net = require(script.Net)
local World = require(script.World)
local FishingService = require(script.FishingService)
local ShopService = require(script.ShopService)

World.build()

-- All server <-> client messages go through one batched remote (see Shared/Reel/Net).
FishingService.start()
ShopService.start()
Net.start()

Data.start()
