--!strict
-- Reel a Monster: casting, bites, the struggle and landing a monster. The server decides
-- everything; the client only says "cast here" and "tap now" (Act).
--
-- One cast goes:  Idle -> Waiting (bobber in the water) -> Bite ("!", tap within
-- Config.HookSeconds) -> Struggle (the needle from Hunt a Monster, once per Config/Struggles
-- count, Config.MissesAllowed misses and it gets away) -> Reeling (a short pause between
-- struggles) -> landed in your jars, rising out of the water for everyone to see.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Catching = require(ReplicatedStorage.Shared.Util.Catching)
local Config = require(ReplicatedStorage.Shared.Reel.Config)
local Fishing = require(ReplicatedStorage.Shared.Reel.Fishing)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Monsters = require(ReplicatedStorage.Shared.Config.Monsters)
local Struggles = require(ReplicatedStorage.Shared.Config.Struggles)
local Data = require(script.Parent.Data)
local MonsterModel = require(script.Parent.MonsterModel)

local FishingService = {}

type Phase = "Idle" | "Waiting" | "Bite" | "Struggle" | "Reeling"
type State = {
	phase: Phase,
	bobber: Part?,
	at: number, -- os.clock() when the current phase ends (Waiting, Bite, Reeling) or began (Struggle)
	catch: { monsterId: string, rarity: string, size: string, variant: string? }?,
	plan: Catching.StrugglePlan?,
	index: number, -- which struggle (1-based)
	centre: number,
	misses: number,
}

local states: { [Player]: State } = {}
local remotes: Folder
local random = Random.new()

local function send(player: Player, payload: { [string]: any })
	(remotes:FindFirstChild("State") :: RemoteEvent):FireClient(player, payload)
end

local function toast(player: Player?, text: string)
	local event = remotes:FindFirstChild("Toast") :: RemoteEvent
	if player then
		event:FireClient(player, text)
	else
		event:FireAllClients(text)
	end
end

local function clearBobber(state: State)
	if state.bobber then
		state.bobber:Destroy()
		state.bobber = nil
	end
end

local function reset(player: Player, state: State, reason: string?)
	clearBobber(state)
	state.phase = "Idle"
	state.catch = nil
	state.plan = nil
	send(player, { phase = "Idle", reason = reason })
end

local function rodOf(player: Player): Config.Rod
	local save = Data.get(player)
	return (save and Fishing.rod(save.rod)) or Config.Rods[1]
end

-- The rod tool everybody holds; the line is a Beam from its tip to the bobber.
local function giveRod(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack or backpack:FindFirstChild("Rod") then
		return
	end
	local tool = Instance.new("Tool")
	tool.Name = "Rod"
	tool.CanBeDropped = false
	tool.ToolTip = "Tap to cast"
	tool.GripPos = Vector3.new(0, -2.2, 0)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, 6, 0.3)
	handle.Color = Color3.fromRGB(110, 78, 52)
	handle.Material = Enum.Material.Wood
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool
	local tip = Instance.new("Attachment")
	tip.Name = "Tip"
	tip.Position = Vector3.new(0, 3, 0)
	tip.Parent = handle
	tool.Parent = backpack
end

local function rodTip(player: Player): Attachment?
	local character = player.Character
	local tool = character and character:FindFirstChild("Rod")
	local handle = tool and tool:FindFirstChild("Handle")
	return handle and handle:FindFirstChild("Tip") :: Attachment?
end

local function makeBobber(player: Player, position: Vector3): Part
	local bobber = Instance.new("Part")
	bobber.Name = "Bobber"
	bobber.Shape = Enum.PartType.Ball
	bobber.Size = Vector3.one * 0.9
	bobber.Color = Color3.fromRGB(255, 80, 80)
	bobber.Material = Enum.Material.Neon
	bobber.Anchored = true
	bobber.CanCollide = false
	bobber.CanQuery = false
	bobber.CFrame = CFrame.new(position)
	local attachment = Instance.new("Attachment")
	attachment.Parent = bobber
	local tip = rodTip(player)
	if tip then
		local line = Instance.new("Beam")
		line.Attachment0 = tip
		line.Attachment1 = attachment
		line.Width0 = 0.06
		line.Width1 = 0.06
		line.Color = ColorSequence.new(Color3.fromRGB(158, 255, 192))
		line.LightEmission = 1
		line.FaceCamera = true
		line.CurveSize0 = -2
		line.Parent = bobber
	end
	bobber:SetAttribute("Owner", player.UserId)
	bobber.Parent = Workspace
	return bobber
end

-- Where a player may fish from: standing on something (dock or shore, not swimming) close
-- enough to the water.
local function standingSpot(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local floor = humanoid.FloorMaterial
	if floor == Enum.Material.Water or floor == Enum.Material.Air then
		return nil
	end
	if Fishing.depth(root.Position.X, root.Position.Z) > 60 then
		return nil
	end
	if not character:FindFirstChild("Rod") then
		return nil
	end
	return root.Position
end

local function onCast(player: Player, target: unknown)
	local state = states[player]
	local save = Data.get(player)
	if not state or not save or state.phase ~= "Idle" or typeof(target) ~= "Vector3" then
		return
	end
	if #save.jars >= Config.JarSlots then
		toast(player, "Your jars are full! Sell some first.")
		return
	end
	local from = standingSpot(player)
	if not from then
		toast(player, "Stand on the dock or the shore to fish.")
		return
	end
	local rod = rodOf(player)
	local aim = target :: Vector3
	if aim ~= aim then
		return
	end
	local x, z = Fishing.clampCast(from.X, from.Z, aim.X, aim.Z, rod.reach)
	if Fishing.depth(x, z) < 2 then
		toast(player, "Cast into the water.")
		return
	end
	local position = Vector3.new(x, Config.Pond.surfaceY + 0.2, z)
	state.bobber = makeBobber(player, position)
	state.phase = "Waiting"
	state.at = os.clock() + Fishing.biteDelay(rod.speed, random:NextNumber())
	local ring = Config.Rings[Fishing.ringIndex(Fishing.depth(x, z))]
	send(player, { phase = "Waiting", bobber = state.bobber, ring = ring and ring.name })
end

local function rollCatch(player: Player, state: State)
	local rod = rodOf(player)
	local bobber = state.bobber :: Part
	local ringIndex = Fishing.ringIndex(Fishing.depth(bobber.Position.X, bobber.Position.Z))
	local tideOn = Fishing.tide(os.time())
	local monsterId = Fishing.rollMonster(math.max(ringIndex, 1), rod.luck, tideOn, function()
		return random:NextNumber()
	end) or "Gloomlet"
	local monster = Monsters[monsterId]
	state.catch = {
		monsterId = monsterId,
		rarity = monster.rarity,
		size = Fishing.rollSize(random:NextNumber()),
		variant = Fishing.rollVariant(random:NextNumber()),
	}
end

local function startStruggle(player: Player, state: State)
	local plan = state.plan :: Catching.StrugglePlan
	state.phase = "Struggle"
	state.at = os.clock()
	state.centre = Catching.zoneCentre(plan.zone, random)
	send(player, {
		phase = "Struggle",
		index = state.index,
		count = #plan.marks,
		centre = state.centre,
		width = plan.zone,
		speed = plan.speed,
		timeout = Struggles.TimeoutSeconds,
		misses = state.misses,
		missesAllowed = Config.MissesAllowed,
		rarity = (state.catch :: any).rarity,
	})
end

local function hook(player: Player, state: State)
	local catch = state.catch :: { monsterId: string, rarity: string, size: string, variant: string? }
	state.plan = Catching.strugglePlan(catch.rarity, catch.size)
	state.index = 1
	state.misses = 0
	startStruggle(player, state)
end

-- The monster comes out of the water and goes into the jars.
local function land(player: Player, state: State)
	local save = Data.get(player)
	local catch = state.catch
	local bobber = state.bobber
	if not save or not catch or not bobber then
		reset(player, state)
		return
	end
	local entry: Fishing.Catch = {
		uid = tostring(save.nextUid),
		monsterId = catch.monsterId,
		rarity = catch.rarity,
		size = catch.size,
		variant = catch.variant,
		at = os.time(),
	}
	save.nextUid += 1
	save.caught += 1
	table.insert(save.jars, entry)
	Data.touch(player)

	-- Rise out of the water where the bobber was, for a few seconds.
	local ok, model = pcall(MonsterModel.build, {
		monsterId = catch.monsterId,
		rarity = catch.rarity,
		size = catch.size,
		variant = catch.variant,
		owner = player.Name,
		value = Fishing.value(entry),
	})
	if ok and model then
		local from = CFrame.new(bobber.Position - Vector3.new(0, 6, 0))
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			from =
				CFrame.lookAt(from.Position, Vector3.new(root.Position.X, from.Position.Y, root.Position.Z))
		end
		model:PivotTo(from)
		model.Parent = Workspace
		local holder = Instance.new("CFrameValue")
		holder.Value = from
		holder.Changed:Connect(function(value)
			if model.Parent then
				model:PivotTo(value)
			end
		end)
		TweenService:Create(holder, TweenInfo.new(0.9, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Value = from + Vector3.new(0, 9, 0),
		}):Play()
		task.delay(3.5, function()
			model:Destroy()
			holder:Destroy()
		end)
	end

	local name = Format.name(catch.monsterId)
	local variant = if catch.variant then catch.variant .. " " else ""
	send(player, {
		phase = "Landed",
		name = name,
		rarity = catch.rarity,
		size = catch.size,
		variant = catch.variant,
		value = Fishing.value(entry),
	})
	if Fishing.shout(catch.rarity) or catch.variant == "Rainbow" or catch.variant == "Shiny" then
		toast(nil, `{player.DisplayName} reeled in a {variant}{catch.rarity} {name}!`)
	end
	clearBobber(state)
	state.phase = "Idle"
	state.catch = nil
	state.plan = nil
end

local function miss(player: Player, state: State)
	state.misses += 1
	if state.misses >= Config.MissesAllowed then
		local name = if state.catch then Format.name(state.catch.monsterId) else "It"
		reset(player, state, `{name} got away!`)
		return
	end
	send(player, { phase = "Slip", misses = state.misses, missesAllowed = Config.MissesAllowed })
	state.phase = "Reeling"
	state.at = os.clock() + 0.8
	state.index -= 1 -- the same struggle again after the pause
end

local function onAct(player: Player, claimed: unknown)
	local state = states[player]
	if not state then
		return
	end
	if state.phase == "Waiting" then
		reset(player, state) -- reeled in early: nothing on the line
	elseif state.phase == "Bite" then
		hook(player, state)
	elseif state.phase == "Struggle" then
		local plan = state.plan :: Catching.StrugglePlan
		local allowance = Catching.allowance(player:GetNetworkPing() * 2, 0)
		local elapsed = Catching.tapElapsed(claimed, os.clock() - state.at, allowance)
		if Catching.struggleHit(elapsed, plan.speed, state.centre, plan.zone) then
			send(player, { phase = "Hit", index = state.index, count = #plan.marks })
			state.phase = "Reeling"
			state.at = os.clock() + Config.ReelSeconds
		else
			miss(player, state)
		end
	end
end

local function tick()
	local now = os.clock()
	for player, state in states do
		if state.phase == "Waiting" and now >= state.at then
			rollCatch(player, state)
			state.phase = "Bite"
			state.at = now + Config.HookSeconds
			send(player, { phase = "Bite", window = Config.HookSeconds })
		elseif state.phase == "Bite" and now >= state.at then
			reset(player, state, "Too slow, it let go.")
		elseif state.phase == "Struggle" then
			local allowance = Catching.allowance(player:GetNetworkPing() * 2, 0)
			if now - state.at > Struggles.TimeoutSeconds + allowance then
				miss(player, state)
			end
		elseif state.phase == "Reeling" and now >= state.at then
			local plan = state.plan :: Catching.StrugglePlan
			if state.index >= #plan.marks then
				land(player, state)
			else
				state.index += 1
				startStruggle(player, state)
			end
		end
		-- Walked off or put the rod away mid-cast: the line comes back.
		if state.phase ~= "Idle" and not rodTip(player) then
			reset(player, state)
		end
	end
end

local function remote(name: string, class: string): Instance
	local r = Instance.new(class)
	r.Name = name
	r.Parent = remotes
	return r
end

function FishingService.start(folder: Folder)
	remotes = folder
	local cast = remote("Cast", "RemoteEvent") :: RemoteEvent
	local act = remote("Act", "RemoteEvent") :: RemoteEvent
	remote("State", "RemoteEvent")
	remote("Toast", "RemoteEvent")
	cast.OnServerEvent:Connect(onCast)
	act.OnServerEvent:Connect(onAct)

	local function added(player: Player)
		states[player] = { phase = "Idle", at = 0, index = 0, centre = 0.5, misses = 0 }
		player.CharacterAdded:Connect(function()
			local state = states[player]
			if state then
				reset(player, state)
			end
			task.defer(giveRod, player)
		end)
		if player.Character then
			task.defer(giveRod, player)
		end
	end
	Players.PlayerAdded:Connect(added)
	for _, player in Players:GetPlayers() do
		added(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local state = states[player]
		if state then
			clearBobber(state)
		end
		states[player] = nil
	end)
	RunService.Heartbeat:Connect(tick)
end

return FishingService
