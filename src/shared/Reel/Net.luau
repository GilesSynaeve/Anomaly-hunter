--!strict
-- Reel a Monster: the shape of every message between server and client. Both sides send at
-- most one batch per frame on a single RemoteEvent ("ReelNet"), instead of one remote call
-- per message. A batch is an array of { name, payload } pairs.
--
-- Roblox's remote rules (create.roblox.com/docs/scripting/events/remote, checked 2026-12):
--   * a table is either an array or a string-keyed dictionary, never both;
--   * no nil holes in arrays (a missing dictionary key is fine);
--   * no functions, metatables or Instance keys; Instances the receiver can't see arrive nil;
--   * client -> server is throttled per client, shared by every RemoteEvent (~500/s), so
--     the client batches and the server caps what it accepts.
-- Net.clean enforces those rules before sending, so a bad payload fails here, in tests, and
-- not silently on the wire.

local Net = {}

Net.RemoteName = "ReelNet"
Net.MaxEntries = 16 -- most messages the server reads from one client batch
Net.MaxPerSecond = 40 -- most messages the server reads from one client per second
Net.MaxString = 64 -- longest string a client may send (rod ids, uids, "all")

-- Messages where only the newest one in a frame matters (a full view replaces the last).
Net.LatestOnly = { View = true }

-- Client -> server messages and the payload type each must have.
Net.FromClient = {
	Cast = "Vector3",
	Act = "number",
	Sell = "string",
	BuyRod = "string",
	AskView = "nil",
}

export type Entry = { any } -- { name: string, payload: any? }

local function isArray(t: { [any]: any }): (boolean, number)
	local count = 0
	for _ in t do
		count += 1
	end
	return count == #t, count
end

-- A copy of `value` that follows the remote rules, or nil and a reason it can't be sent.
function Net.clean(value: any, depth: number?): (any, string?)
	local d = depth or 0
	local kind = typeof(value)
	if kind == "number" then
		if value ~= value or math.abs(value) == math.huge then
			return nil, "NaN or infinite number"
		end
		return value
	elseif kind == "string" or kind == "boolean" or kind == "nil" or kind == "Vector3" then
		return value
	elseif kind == "table" then
		if d > 6 then
			return nil, "table nested too deep"
		end
		if getmetatable(value) ~= nil then
			return nil, "table with a metatable"
		end
		local array, count = isArray(value)
		local out = {}
		if array then
			for i = 1, count do
				local item, why = Net.clean(value[i], d + 1)
				if why then
					return nil, why
				end
				out[i] = item
			end
		else
			for key, item in value do
				if type(key) ~= "string" then
					return nil, "mixed or non-string table keys"
				end
				local cleaned, why = Net.clean(item, d + 1)
				if why then
					return nil, why
				end
				out[key] = cleaned
			end
		end
		return out
	end
	return nil, `can't send a {kind}`
end

-- Adds a message to a queue (an array of entries). A LatestOnly message replaces the queued
-- one with the same name instead of piling up.
function Net.push(queue: { Entry }, name: string, payload: any)
	local cleaned, why = Net.clean(payload)
	if why then
		error(`[ReelNet] {name}: {why}`, 2)
	end
	if Net.LatestOnly[name] then
		for _, entry in queue do
			if entry[1] == name then
				entry[2] = cleaned
				return
			end
		end
	end
	-- `false` stands in for "no payload" so the pair never has a nil hole.
	table.insert(queue, { name, if cleaned == nil then false else cleaned })
end

-- The messages of a batch the server got from a client that are safe to handle: known
-- names, the right payload type, at most `limit` of them. Anything else is dropped.
function Net.readClientBatch(batch: unknown, limit: number): { Entry }
	local out: { Entry } = {}
	if typeof(batch) ~= "table" then
		return out
	end
	local list = batch :: { any }
	for i = 1, math.min(#list, Net.MaxEntries, math.max(limit, 0)) do
		local entry = list[i]
		if typeof(entry) == "table" then
			local name, payload = entry[1], entry[2]
			local want = if type(name) == "string" then Net.FromClient[name] else nil
			if want == "nil" then
				table.insert(out, { name, false })
			elseif want and typeof(payload) == want then
				local ok = true
				if want == "string" then
					ok = #payload <= Net.MaxString
				elseif want == "number" then
					ok = payload == payload and math.abs(payload) ~= math.huge
				elseif want == "Vector3" then
					ok = payload.X == payload.X and payload.Y == payload.Y and payload.Z == payload.Z
				end
				if ok then
					table.insert(out, { name, payload })
				end
			end
		end
	end
	return out
end

-- A per-player budget: how many messages they may still send this second.
export type Budget = { second: number, used: number }

function Net.allowance(budget: Budget, now: number): number
	local second = math.floor(now)
	if budget.second ~= second then
		budget.second = second
		budget.used = 0
	end
	return Net.MaxPerSecond - budget.used
end

return Net
