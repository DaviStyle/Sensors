--[[
	Store
	A thin, safe wrapper around Roblox DataStores (the game's save system).
	Lives in ServerScriptService.Server.Data.Store.

	Every write goes through UpdateAsync, which lets many servers change the same saved record
	without overwriting each other. Calls are retried a few times if Roblox's servers are busy.

	Testing in Studio: data is saved in separate "Studio_" stores, so test purchases never mix with
	real players' data. DataStores only work in Studio if "Enable Studio Access to API Services" is
	on (Home > Game Settings > Security). If it's off, Store keeps data in memory instead, so you
	can still test, but nothing is kept after you stop.
]]

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Store = {}

local RETRIES = 3

local useMemory = false
local memory: { [string]: { [string]: any } } = {}
local stores: { [string]: DataStore } = {}

local function getStore(name: string): DataStore
	local store = stores[name]
	if not store then
		local fullName = if RunService:IsStudio() then `Studio_{name}` else name
		store = DataStoreService:GetDataStore(fullName)
		stores[name] = store
	end
	return store
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, inner in value do
		copy[key] = deepCopy(inner)
	end
	return copy
end

-- Call once when the server starts.
function Store.init()
	local ok, problem = pcall(function()
		getStore("Probe_v1"):GetAsync("probe")
	end)
	if ok then
		return
	end
	if RunService:IsStudio() then
		useMemory = true
		warn(
			`[Store] Saving isn't available in Studio ({problem}). Using temporary memory, so nothing is kept `
				.. "after you stop. To test real saving, turn on Game Settings > Security > "
				.. "Enable Studio Access to API Services."
		)
	else
		warn(`[Store] DataStores failed their first check: {problem}`)
	end
end

function Store.isTemporary(): boolean
	return useMemory
end

--[[
	Change a saved record. `transform` gets the current value (nil if there is none yet) and returns
	the new value, or nil to cancel. It may be called more than once and must not wait or yield.
	Returns (true, savedValue) on success, (true, nil) if cancelled, (false, nil) if saving failed.
]]
function Store.update(storeName: string, key: string, transform: (any) -> any): (boolean, any)
	if useMemory then
		local bucket = memory[storeName] or {}
		memory[storeName] = bucket
		local result = transform(deepCopy(bucket[key]))
		if result == nil then
			return true, nil
		end
		bucket[key] = deepCopy(result)
		return true, deepCopy(result)
	end

	for attempt = 1, RETRIES do
		local ok, result = pcall(function()
			return getStore(storeName):UpdateAsync(key, function(old)
				return transform(old)
			end)
		end)
		if ok then
			return true, result
		end
		warn(`[Store] Update of {storeName}/{key} failed (try {attempt}): {result}`)
		task.wait(attempt)
	end
	return false, nil
end

-- Read a saved record. Returns (true, value) or (false, nil) if reading failed.
function Store.get(storeName: string, key: string): (boolean, any)
	if useMemory then
		local bucket = memory[storeName]
		return true, deepCopy(bucket and bucket[key])
	end

	for attempt = 1, RETRIES do
		local ok, result = pcall(function()
			return getStore(storeName):GetAsync(key)
		end)
		if ok then
			return true, result
		end
		warn(`[Store] Read of {storeName}/{key} failed (try {attempt}): {result}`)
		task.wait(attempt)
	end
	return false, nil
end

return Store
