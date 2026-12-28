--!strict
-- Builds the prototype map when the server starts, so the place needs nothing made by hand:
-- a round haunted pond of terrain water, a T-shaped dock reaching into it (you spawn at its
-- foot), the Rod Shop stand right next to the spawn, and some graves, dead trees and lamps
-- around the shore. Delete Workspace.Baseplate in the place; the ground is terrain.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Reel.Config)

local World = {}

local Wood = Color3.fromRGB(110, 78, 52)
local DarkWood = Color3.fromRGB(70, 50, 34)
local Stone = Color3.fromRGB(120, 118, 132)

local folder: Folder

local function part(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = folder
	return p
end

local function lamp(x: number, z: number)
	local y = Config.Pond.surfaceY
	part("LampPost", Vector3.new(0.6, 8, 0.6), CFrame.new(x, y + 4, z), Color3.fromRGB(40, 40, 46))
	local light = part(
		"Lamp",
		Vector3.new(1.2, 1.4, 1.2),
		CFrame.new(x, y + 8.6, z),
		Color3.fromRGB(255, 200, 110),
		Enum.Material.Neon
	)
	light.CanCollide = false
	local point = Instance.new("PointLight")
	point.Color = Color3.fromRGB(255, 190, 100)
	point.Range = 28
	point.Brightness = 1.6
	point.Parent = light
end

local function grave(x: number, z: number, random: Random)
	local y = Config.Pond.surfaceY
	local turn = CFrame.Angles(0, random:NextNumber(-0.4, 0.4), random:NextNumber(-0.12, 0.12))
	part("Grave", Vector3.new(2, 2.6, 0.6), CFrame.new(x, y + 1.2, z) * turn, Stone)
end

local function deadTree(x: number, z: number, random: Random)
	local y = Config.Pond.surfaceY
	local color = Color3.fromRGB(48, 38, 34)
	local h = random:NextNumber(10, 16)
	part("Tree", Vector3.new(1.2, h, 1.2), CFrame.new(x, y + h / 2, z), color)
	for i = 1, 3 do
		local branch = random:NextNumber(3, 6)
		local at = CFrame.new(x, y + h * random:NextNumber(0.5, 0.9), z)
			* CFrame.Angles(0, random:NextNumber(0, math.pi * 2), 0)
			* CFrame.Angles(0, 0, math.rad(50 + i * 10))
			* CFrame.new(0, branch / 2, 0)
		part("Branch", Vector3.new(0.6, branch, 0.6), at, color)
	end
end

-- The dock: a walkway from the shore into the pond and a cross platform at its end.
local function dock()
	local pond = Config.Pond
	local y = pond.surfaceY + 1.2
	local shoreZ = pond.centre.z + pond.radius
	local fromZ, toZ = shoreZ + 14, shoreZ - 38
	local length = fromZ - toZ
	part(
		"DockWalk",
		Vector3.new(10, 1, length),
		CFrame.new(pond.centre.x, y, (fromZ + toZ) / 2),
		Wood,
		Enum.Material.WoodPlanks
	)
	part(
		"DockEnd",
		Vector3.new(46, 1, 10),
		CFrame.new(pond.centre.x, y, toZ - 4),
		Wood,
		Enum.Material.WoodPlanks
	)
	for _, x in { -22, -11, 0, 11, 22 } do
		for _, dz in { -8.5, 0.5 } do
			part(
				"Post",
				Vector3.new(0.8, 8, 0.8),
				CFrame.new(pond.centre.x + x, y - 3, toZ - 4 + dz),
				DarkWood
			)
		end
	end
	for z = toZ, fromZ, 10 do
		for _, x in { -5.2, 5.2 } do
			part("Post", Vector3.new(0.8, 8, 0.8), CFrame.new(pond.centre.x + x, y - 3, z), DarkWood)
		end
	end
	lamp(pond.centre.x - 22, toZ - 8)
	lamp(pond.centre.x + 22, toZ - 8)

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = CFrame.new(pond.centre.x, pond.surfaceY + 0.5, fromZ + 6) * CFrame.Angles(0, 0, 0)
	spawn.Anchored = true
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = folder
end

-- The Rod Shop: a small booth beside the spawn. Its prompt opens the shop on the client.
local function rodShop()
	local pond = Config.Pond
	local x, z = pond.centre.x - 14, pond.centre.z + pond.radius + 22
	local y = pond.surfaceY
	part("ShopCounter", Vector3.new(8, 3.5, 3), CFrame.new(x, y + 1.75, z), Color3.fromRGB(90, 60, 120))
	part("ShopRoof", Vector3.new(10, 0.6, 6), CFrame.new(x, y + 8, z + 1), Color3.fromRGB(255, 154, 61))
	for _, dx in { -4.5, 4.5 } do
		part("ShopPole", Vector3.new(0.5, 8, 0.5), CFrame.new(x + dx, y + 4, z + 3.5), DarkWood)
	end
	local sign =
		part("ShopSign", Vector3.new(8, 2, 0.4), CFrame.new(x, y + 6.4, z - 1.2), Color3.fromRGB(28, 24, 48))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "RODS"
	label.TextScaled = true
	label.Font = Enum.Font.LuckiestGuy
	label.TextColor3 = Color3.fromRGB(125, 255, 156)
	label.Parent = gui
	gui.Parent = sign
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RodShop"
	prompt.ActionText = "Rods"
	prompt.ObjectText = ""
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent =
		part("ShopPromptSpot", Vector3.new(1, 1, 1), CFrame.new(x, y + 3, z - 2), Color3.new(), nil)
	prompt.Parent.Transparency = 1
	prompt.Parent.CanCollide = false
end

local function terrain()
	local pond = Config.Pond
	local t = Workspace.Terrain
	local y = pond.surfaceY
	t:FillBlock(
		CFrame.new(pond.centre.x, y - 8, pond.centre.z),
		Vector3.new(700, 16, 700),
		Enum.Material.Ground
	)
	t:FillCylinder(CFrame.new(pond.centre.x, y - 16, pond.centre.z), 8, pond.radius + 2, Enum.Material.Mud)
	t:FillCylinder(CFrame.new(pond.centre.x, y - 6, pond.centre.z), 12, pond.radius, Enum.Material.Water)
	t.WaterColor = Color3.fromRGB(20, 60, 90)
	t.WaterTransparency = 0.35
	t.WaterWaveSize = 0.08
	t.WaterReflectance = 0.6
end

function World.build()
	local old = Workspace:FindFirstChild("Baseplate")
	if old then
		old:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "ReelWorld"
	folder.Parent = Workspace
	terrain()
	dock()
	rodShop()
	local random = Random.new(7)
	local pond = Config.Pond
	for _ = 1, 90 do
		local angle = random:NextNumber(0, math.pi * 2)
		local r = pond.radius + random:NextNumber(12, 120)
		local x, z = pond.centre.x + math.cos(angle) * r, pond.centre.z + math.sin(angle) * r
		local nearSpawn = math.abs(x - pond.centre.x) < 30 and z > pond.centre.z + pond.radius - 10
		if not nearSpawn then
			if random:NextNumber() < 0.6 then
				grave(x, z, random)
			else
				deadTree(x, z, random)
			end
		end
	end
	for i = 0, 11 do
		local angle = i / 12 * math.pi * 2 + 0.2
		local r = pond.radius + 6
		lamp(pond.centre.x + math.cos(angle) * r, pond.centre.z + math.sin(angle) * r)
	end
end

return World
