--!strict
-- Client side of ReelNet (rules in Shared/Reel/Net): messages to the server are queued and
-- sent as one batch per frame; each batch from the server is unpacked to the listeners of
-- each message name, in the order the server queued them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NetRules = require(ReplicatedStorage.Shared.Reel.Net)

local Net = {}

local remote = ReplicatedStorage:WaitForChild(NetRules.RemoteName) :: RemoteEvent
local queue: { NetRules.Entry } = {}
local listeners: { [string]: { (any) -> () } } = {}

function Net.send(name: string, payload: any)
	assert(NetRules.FromClient[name], `ReelNet: {name} isn't a client message`)
	NetRules.push(queue, name, payload)
end

function Net.on(name: string, listener: (any) -> ())
	local list = listeners[name]
	if not list then
		list = {}
		listeners[name] = list
	end
	table.insert(list, listener)
end

remote.OnClientEvent:Connect(function(batch)
	if typeof(batch) ~= "table" then
		return
	end
	for _, entry in batch do
		if typeof(entry) == "table" and type(entry[1]) == "string" then
			local payload = if entry[2] == false then nil else entry[2]
			for _, listener in listeners[entry[1]] or {} do
				local ok, err = pcall(listener, payload)
				if not ok then
					warn(`[ReelNet] {entry[1]}: {err}`)
				end
			end
		end
	end
end)

RunService.Heartbeat:Connect(function()
	if #queue > 0 then
		local batch = queue
		queue = {}
		remote:FireServer(batch)
	end
end)

return Net
