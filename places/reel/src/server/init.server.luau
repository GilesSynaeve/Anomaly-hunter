--!strict
-- Reel a Monster (prototype) server entry point. A separate Roblox place from Hunt a Monster
-- that shares its monsters (ReplicatedStorage.Shared is the same folder). See
-- places/reel/README.md for how to open it in Studio.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(script.Data)
local World = require(script.World)
local FishingService = require(script.FishingService)
local ShopService = require(script.ShopService)

World.build()

local remotes = Instance.new("Folder")
remotes.Name = "ReelRemotes"
FishingService.start(remotes)
ShopService.start(remotes)
remotes.Parent = ReplicatedStorage -- after every remote exists, so the client finds them all

Data.start()
