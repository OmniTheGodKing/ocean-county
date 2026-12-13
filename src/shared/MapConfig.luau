--!strict
-- Which map the server builds.
--   "downtown"    the new downtown Greenville (tools/map, stored in ServerStorage.Maps.Downtown)
--   "placeholder" the old blocky county (MapBuilder)
-- Studio play tests get downtown. Published servers stay on the old map until downtown is tested.

local RunService = game:GetService("RunService")

local STUDIO_MAP = "downtown"
local LIVE_MAP = "placeholder"

return {
	ACTIVE = if RunService:IsStudio() then STUDIO_MAP else LIVE_MAP,
}
