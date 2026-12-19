--!strict
-- Loads the generated downtown map (tools/map/build_downtown.js -> assets/map/downtown.model.json).
-- The model already has the streets, buildings and tagged gameplay parts. This adds what needs code:
-- team spawns, housing plots, river water and the Jail folder JailService looks for.
--
-- The template is tagged, and CollectionService sees tags in ServerStorage too. So it is always moved out (take)
-- or destroyed (discard) at startup, never cloned and left behind.

local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")

local MeshBlocks = require(script.Parent.MeshBlocks)
local PropMeshes = require(script.Parent.PropMeshes)

export type Kit = {
	setMap: (Folder) -> (),
	spawnPad: (teamId: string, position: Vector3) -> (),
	propertyPlot: (id: string, tierId: string, bx: number, bz: number, scale: number?) -> (),
}

local DowntownMap = {}

-- River box, matches RIVER and WATER in build_downtown.js (on the 4-stud terrain grid)
local RIVER_CENTER = Vector3.new(0, -12, 1036)
local RIVER_SIZE = Vector3.new(1808, 16, 264)
local PLOT_SCALE = 4 / 3 -- S in build_downtown.js
local LABEL_DISTANCE = 90

local function template(): Folder?
	local maps = ServerStorage:FindFirstChild("Maps")
	local found = if maps then maps:FindFirstChild("Downtown") else nil
	return if found and found:IsA("Folder") then found else nil
end

function DowntownMap.discard()
	local found = template()
	if found then
		found:Destroy()
	end
end

-- Tags what the client animates: leaf balls (WindSway), flags hinged at their pole (WindFlag), the fountain (Fountain)
local function tagMoving(map: Folder)
	local trees = map:FindFirstChild("Trees")
	if trees then
		for _, part in trees:GetChildren() do
			if part.Name == "Leaves" and part:IsA("BasePart") then
				CollectionService:AddTag(part, "WindSway")
			end
		end
	end
	local top = map:FindFirstChild("FountainTop", true)
	if top then
		CollectionService:AddTag(top, "Fountain")
	end
	local hq = map:FindFirstChild("GPD HQ", true)
	if hq then
		local poles: { BasePart } = {}
		for _, item in hq:GetDescendants() do
			if item.Name == "FlagPole" and item:IsA("BasePart") then
				table.insert(poles, item)
			end
		end
		for _, item in hq:GetDescendants() do
			if item.Name ~= "Flag" or not item:IsA("BasePart") then
				continue
			end
			local hinge: Vector3? = nil
			local best = item.Size.Z
			for _, pole in poles do
				local offset = item.CFrame:PointToObjectSpace(Vector3.new(pole.Position.X, item.Position.Y, pole.Position.Z))
				if offset.Magnitude < best then
					best = offset.Magnitude
					hinge = offset
				end
			end
			if hinge then -- no pole beside it: leave it still
				item:SetAttribute("WindHinge", hinge)
				CollectionService:AddTag(item, "WindFlag")
			end
		end
	end
end

-- True if the map was built. On any problem it cleans up and returns false, so the old map can be used instead.
function DowntownMap.build(kit: Kit): boolean
	local map = template()
	if not map then
		warn("[DowntownMap] ServerStorage.Maps.Downtown is missing (is Rojo connected?)")
		return false
	end
	map.Name = "Map"
	map.Parent = nil
	local jail = map:FindFirstChild("Jail")
	local ok, err = pcall(function()
		tagMoving(map)
		kit.setMap(map)
		local hooks = map:FindFirstChild("Hooks")
		assert(hooks and jail, "Hooks or Jail folder missing")
		for _, hook in hooks:GetChildren() do
			if not hook:IsA("BasePart") then
				continue
			end
			if hook.Name == "TeamSpawn" then
				kit.spawnPad(hook:GetAttribute("Team") :: string, Vector3.new(hook.Position.X, 0.45, hook.Position.Z))
				hook:Destroy()
			elseif hook.Name == "PropertyPlot" then
				kit.propertyPlot(
					hook:GetAttribute("PropertyId") :: string,
					hook:GetAttribute("Tier") :: string,
					hook.Position.X,
					hook.Position.Z,
					PLOT_SCALE
				)
				hook:Destroy()
			end
		end
		-- The plots reuse the old map's labels, which show from 400 studs. Too much clutter in town.
		for _, item in map:GetDescendants() do
			if item:IsA("BillboardGui") then
				item.MaxDistance = math.min(item.MaxDistance, LABEL_DISTANCE)
			end
		end
		workspace.Terrain:FillBlock(CFrame.new(RIVER_CENTER), RIVER_SIZE, Enum.Material.Water)
		jail.Parent = workspace
		map.Parent = workspace
	end)
	if not ok then
		warn(`[DowntownMap] failed, using the old map: {err}`)
		if jail then
			jail:Destroy()
		end
		map:Destroy()
		workspace.Terrain:FillBlock(CFrame.new(RIVER_CENTER), RIVER_SIZE, Enum.Material.Air)
	end
	if ok then
		-- The mesh buildings download from Roblox, so players start on the Part ones and each block swaps when it's ready
		task.spawn(function()
			local done, total = MeshBlocks.run(map)
			print(`[DowntownMap] {done} of {total} mesh blocks in place`)
		end)
		task.spawn(function()
			local done, plain = PropMeshes.run(map)
			print(`[DowntownMap] {done} pieces of furniture have their model, {plain} are still plain`)
		end)
	end
	return ok
end

return DowntownMap
