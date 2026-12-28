--!strict
-- Reel a Monster (prototype) client entry point.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Hud = require(script.Hud)
local Fisher = require(script.Fisher)

local remotes = ReplicatedStorage:WaitForChild("ReelRemotes") :: Folder
Hud.start(remotes)
Fisher.start(remotes)
