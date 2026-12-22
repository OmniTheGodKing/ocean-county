--!strict
-- One place that decides how much lighting and atmosphere decoration this device runs: low, medium or high.
-- Reads UI.effectsTier() (graphics level 1 to 4 and phones), then the player's own choice, then a test override.
--   player attribute GraphicsTier = "low" | "medium" | "high"   (a settings screen can set this later)
--   workspace attribute DebugTier (client only, for testing; wins over everything)
-- Budgets for each tier live in Shared/LightingProfiles.tiers. Re-checked every few seconds, never per frame.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LightingProfiles = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LightingProfiles"))
local UI = require(script.Parent:WaitForChild("UI"))

local GraphicsQuality = {}

local TIER_BY_EFFECTS: { [number]: string } = { [0] = "low", [1] = "medium", [2] = "high" }
local RECHECK = 4

local current: LightingProfiles.Tier = LightingProfiles.tiers.high
local checkedAt = -math.huge

local function pick(): LightingProfiles.Tier
	local debug = workspace:GetAttribute("DebugTier")
	local chosen = if typeof(debug) == "string" then debug else nil
	if not chosen then
		local own = Players.LocalPlayer:GetAttribute("GraphicsTier")
		if typeof(own) == "string" then
			chosen = own
		end
	end
	if not chosen then
		chosen = TIER_BY_EFFECTS[UI.effectsTier()] or "high"
	end
	return LightingProfiles.tiers[chosen :: string] or LightingProfiles.tiers.high
end

-- Current tier table (budgets). Cheap: re-evaluates at most every RECHECK seconds unless forced.
function GraphicsQuality.tier(force: boolean?): LightingProfiles.Tier
	local now = os.clock()
	if force or now - checkedAt >= RECHECK then
		checkedAt = now
		current = pick()
	end
	return current
end

return GraphicsQuality
