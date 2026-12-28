--!strict
-- Server side of ReelNet (rules in Shared/Reel/Net): messages to a player are queued and
-- sent as one batch per frame; batches from a player are checked, capped and handed to
-- the handler for each message name.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NetRules = require(ReplicatedStorage.Shared.Reel.Net)

local Net = {}

local remote: RemoteEvent
local queues: { [Player]: { NetRules.Entry } } = {}
local budgets: { [Player]: NetRules.Budget } = {}
local handlers: { [string]: (Player, any) -> () } = {}

-- Queue a message for one player.
function Net.send(player: Player, name: string, payload: any)
	if player.Parent ~= Players then
		return
	end
	local queue = queues[player]
	if not queue then
		queue = {}
		queues[player] = queue
	end
	NetRules.push(queue, name, payload)
end

-- Queue a message for everyone in the server.
function Net.sendAll(name: string, payload: any)
	for _, player in Players:GetPlayers() do
		Net.send(player, name, payload)
	end
end

function Net.on(name: string, handler: (Player, any) -> ())
	assert(NetRules.FromClient[name], `ReelNet: {name} isn't a client message`)
	handlers[name] = handler
end

-- Creates the remote (in ReplicatedStorage, so call before clients look for it).
function Net.start()
	remote = Instance.new("RemoteEvent")
	remote.Name = NetRules.RemoteName
	remote.Parent = ReplicatedStorage

	remote.OnServerEvent:Connect(function(player, batch)
		local budget = budgets[player]
		if not budget then
			budget = { second = 0, used = 0 }
			budgets[player] = budget
		end
		local entries = NetRules.readClientBatch(batch, NetRules.allowance(budget, os.clock()))
		budget.used += #entries
		for _, entry in entries do
			local handler = handlers[entry[1]]
			if handler then
				local payload = if entry[2] == false then nil else entry[2]
				local ok, err = pcall(handler, player, payload)
				if not ok then
					warn(`[ReelNet] {entry[1]} from {player.Name}: {err}`)
				end
			end
		end
	end)

	-- One FireClient per player per frame, after everything else this frame has queued.
	RunService.Heartbeat:Connect(function()
		for player, queue in queues do
			if #queue > 0 then
				queues[player] = {}
				remote:FireClient(player, queue)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		queues[player] = nil
		budgets[player] = nil
	end)
end

return Net
