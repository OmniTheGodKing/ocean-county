--!strict
-- Global custom-plate registry: one DataStore key per plate, value = the owner's UserId.
-- A plate can be worn by one player across every server. Only custom (Mod Shop) plates go in here;
-- random plates only use VehicleService's per-server check.
--
--   PlateRegistry.claim(plate, userId)    -> "claimed" | "owned" | "taken" | "error"   (yields)
--   PlateRegistry.release(plate, userId)  -> true if released or it wasn't theirs       (yields)
--   PlateRegistry.keyFor(plate)           -> the DataStore key for a plate
--
-- claim uses UpdateAsync, so two servers claiming the same plate at once can't both win.
-- "owned" = this user already held it (an old claim, or the same plate on another of their cars).
-- "error" = the DataStore couldn't be reached: callers must refuse the purchase and take no money.
--
-- Studio without API access (same test DataService's ProfileStore uses) falls back to a memory table.
--
-- DATA DELETION: keys are plates, not user ids. Each write passes {userId} as the DataStore userIds
-- list, so Roblox's own erasure tooling can find them. To do it by hand: the user's saved plates are
-- the `mods.plate` fields on their profile's vehicleRecords; keyFor(plate) gives the key; call
-- release(plate, userId) (it only removes a key that holds that user's id).

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local ProfileStore = require(ServerScriptService.Vendor.ProfileStore)

local STORE_NAME = "Plates_v1"
local ATTEMPTS = 2
local RETRY_WAIT = 1
local PROBE_SECONDS = 10

export type ClaimResult = "claimed" | "owned" | "taken" | "error"

local PlateRegistry = {}

local memory: { [string]: number } = {}
local store: DataStore? = nil
local useMemory: boolean? = nil -- nil until we know

-- Plates differ only by case/spaces look the same on a bumper, so spaces don't make a new plate
function PlateRegistry.keyFor(plate: string): string
	return (string.gsub(string.upper(plate), "%s+", ""))
end

-- Decides once whether the real DataStore is usable. Live servers always use it.
local function resolveMode(): boolean
	if useMemory ~= nil then
		return useMemory
	end
	if not RunService:IsStudio() then
		useMemory = false
		return false
	end
	local waited = 0
	while ProfileStore.DataStoreState == "NotReady" and waited < PROBE_SECONDS do
		waited += task.wait(0.25)
	end
	if useMemory == nil then -- another caller may have settled it while we waited
		useMemory = ProfileStore.DataStoreState ~= "Access"
		if useMemory then
			print("[PlateRegistry] no Studio API access: plates are only unique inside this session")
		end
	end
	return useMemory :: boolean
end

local function getStore(): DataStore?
	if store then
		return store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result :: DataStore
	else
		warn(`[PlateRegistry] couldn't open {STORE_NAME}: {result}`)
	end
	return store
end

function PlateRegistry.claim(plate: string, userId: number): ClaimResult
	local key = PlateRegistry.keyFor(plate)
	if resolveMode() then
		local holder = memory[key]
		if holder == nil then
			memory[key] = userId
			return "claimed"
		end
		return if holder == userId then "owned" else "taken"
	end

	local ds = getStore()
	if not ds then
		return "error"
	end
	for attempt = 1, ATTEMPTS do
		local outcome: ClaimResult = "error"
		local ok, err = pcall(function()
			ds:UpdateAsync(key, function(current: any)
				if current == nil then
					outcome = "claimed"
					return userId, { userId }
				elseif current == userId then
					outcome = "owned"
					return userId, { userId }
				end
				outcome = "taken"
				return nil -- cancels the write
			end)
		end)
		if ok then
			return outcome
		end
		warn(`[PlateRegistry] claim {key} failed (try {attempt}): {err}`)
		if attempt < ATTEMPTS then
			task.wait(RETRY_WAIT)
		end
	end
	return "error"
end

-- Frees a plate this user holds. Never touches a key held by someone else.
function PlateRegistry.release(plate: string, userId: number): boolean
	local key = PlateRegistry.keyFor(plate)
	if resolveMode() then
		if memory[key] == userId then
			memory[key] = nil
		end
		return true
	end

	local ds = getStore()
	if not ds then
		return false
	end
	for attempt = 1, ATTEMPTS do
		-- Only the holder can change a held key, so read-then-remove can't race a new claim
		local ok, err = pcall(function()
			local holder = ds:GetAsync(key)
			if holder == userId then
				ds:RemoveAsync(key)
			end
		end)
		if ok then
			return true
		end
		warn(`[PlateRegistry] release {key} failed (try {attempt}): {err}`)
		if attempt < ATTEMPTS then
			task.wait(RETRY_WAIT)
		end
	end
	return false
end

return PlateRegistry
