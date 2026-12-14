--!strict
-- Puts the uploaded furniture and the GPD lobby over the plain stand-ins in every interior.
-- A stand-in with a mesh turns see-through but keeps its collision and seats. If a mesh doesn't load, its stand-in stays visible.
-- Meshes, sizes and places come from PropMeshData (tools/map/build_props.js).

local AssetService = game:GetService("AssetService")

local PropMeshData = require(script.Parent.PropMeshData)

local PropMeshes = {}

local ATTEMPTS = 3
local RETRY_SECONDS = 4
local SIZE_SLACK = 0.1 -- studs a loaded mesh may differ from its data
local IMPORT_TURN = CFrame.Angles(0, math.pi, 0) -- Roblox's importer stores every mesh facing backwards
local LOBBY_BACK = 37.8 -- the lobby model's origin, studs in front of the middle of GPD HQ

type Ready = { part: MeshPart, data: PropMeshData.Mesh }

-- PropId -> the mesh to use. stretch = the model's own width, height and depth, fitted to the stand-in (0 = leave it). unit = width of one piece that stands in a row, from = the stand-in part that gives the full width
type Rule = { meshes: { string }, unit: number?, from: string?, stretch: { number }?, only: number? }
local RULES: { [string]: Rule } = {
	office_desk = { meshes = { "office_desk", "office_desk_b" }, from = "Top", stretch = { 6.5 } },
	office_chair = { meshes = { "office_chair" } },
	side_chair = { meshes = { "side_chair" } },
	filing_cabinet = { meshes = { "filing_cabinet", "filing_cabinet_b", "filing_cabinet" }, unit = 1.6, from = "Case" },
	locker_bank = { meshes = { "locker_bank" }, unit = 1.5, from = "Case" },
	storage_shelf = { meshes = { "storage_shelf" }, unit = 4.4, from = "Block" },
	bench = { meshes = { "bench" }, unit = 2, from = "Seat" },
	vending_machine = { meshes = { "vending_machine" } },
	cork_board = { meshes = { "cork_board" }, from = "Face", stretch = { 9, 4.6 } },
	whiteboard = { meshes = { "whiteboard" }, from = "Face", stretch = { 9, 4.4 } },
	waiting_seats = { meshes = { "Bench" }, only = 3 }, -- the bench model has three seats
	plant = { meshes = { "Plant" } },
	gun_rack = { meshes = { "gun_rack" }, unit = 4.4, from = "Back" },
	evidence_table = { meshes = { "evidence_table" } },
	radio_charger = { meshes = { "radio_charger" }, from = "Shelf", stretch = { 6 } },
	booking_desk = { meshes = { "booking_desk" }, from = "Body", stretch = { 14 } },
	height_chart = { meshes = { "height_chart" } },
	interview_table = { meshes = { "interview_table" } },
	cell_bunk = { meshes = { "cell_bunk" } },
	cell_toilet = { meshes = { "cell_toilet" } },
	table = { meshes = { "table" }, from = "Top", stretch = { 6, 0, 3.2 } },
	podium = { meshes = { "podium" } },
	sofa = { meshes = { "sofa" }, from = "Frame", stretch = { 6.4 } },
	kitchen_run = { meshes = { "kitchen_run" }, from = "Cabinets", stretch = { 11 } },
	workbench = { meshes = { "workbench" }, from = "Top", stretch = { 9 } },
	tool_chest = { meshes = { "tool_chest" } },
	extinguisher = { meshes = { "extinguisher" } },
}
-- Stand-ins for things that are part of the lobby model
local IN_LOBBY = { "front_desk", "lobby_table" }

local function vector(list: { number }): Vector3
	return Vector3.new(list[1], list[2], list[3])
end

local function load(asset: number): Instance?
	local message: unknown
	for attempt = 1, ATTEMPTS do
		local ok, result = pcall(AssetService.LoadAssetAsync, AssetService, asset)
		if ok and typeof(result) == "Instance" then
			return result
		end
		message = result
		if attempt < ATTEMPTS then
			task.wait(RETRY_SECONDS * attempt)
		end
	end
	warn(`[PropMeshes] asset {asset} did not load: {message}`)
	return nil
end

local function prepare(part: MeshPart, data: PropMeshData.Mesh): Ready
	part.Anchored = true
	part.CanCollide = false -- the stand-ins do that
	part.CanTouch = false
	part.CanQuery = false
	local color = data.color
	part.Color = if color then Color3.fromRGB(color[1], color[2], color[3]) else Color3.new(1, 1, 1)
	part.Material = if data.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.CastShadow = not data.neon and data.kind == "piece"
	return { part = part, data = data }
end

local function loadAll(): { [string]: Ready }
	local ready: { [string]: Ready } = {}
	for _, source in PropMeshData do
		local loaded = load(source.asset)
		if not loaded then
			continue
		end
		local found: { [string]: MeshPart } = {}
		for _, item in loaded:GetDescendants() do
			if item:IsA("MeshPart") then
				found[item.Name] = item
			end
		end
		for _, data in source.meshes do
			local part = found[data.name]
			if not part then
				warn(`[PropMeshes] {data.name} is missing from asset {source.asset}`)
			elseif (part.Size - vector(data.size)).Magnitude > SIZE_SLACK then
				warn(`[PropMeshes] {data.name} is {part.Size}, expected {vector(data.size)}`)
			else
				part.Parent = nil
				ready[data.name] = prepare(part, data)
			end
		end
		loaded:Destroy()
	end
	return ready
end

-- frame = the prop's own origin, front toward +z
local function place(item: Ready, frame: CFrame, parent: Instance, scale: Vector3?): MeshPart
	local by = scale or Vector3.one
	local part = item.part:Clone()
	part.Size *= by
	part.CFrame = frame * CFrame.new(vector(item.data.mid) * by) * IMPORT_TURN
	part.Parent = parent
	return part
end

local function hide(root: Instance)
	for _, item in root:GetDescendants() do
		if item:IsA("BasePart") and not item:IsA("MeshPart") then
			item.Transparency = 1
			item.CastShadow = false
		end
	end
end

local count = 0 -- alternates looks between pieces of the same kind
local function swap(piece: Instance, ready: { [string]: Ready }): boolean
	local rule = RULES[tostring(piece:GetAttribute("PropId"))]
	local at, facing = piece:GetAttribute("At"), piece:GetAttribute("Facing")
	if not rule or typeof(at) ~= "Vector3" or typeof(facing) ~= "Vector3" then
		return false
	end
	local pool: { Ready } = {}
	for _, name in rule.meshes do
		if not ready[name] then
			return false
		end
		table.insert(pool, ready[name])
	end
	local size, seats = Vector3.zero, 0
	for _, item in piece:GetChildren() do
		if item:IsA("Seat") then
			seats += 1
		end
		if item:IsA("BasePart") and item.Name == rule.from then
			size = if rule.from == "Seat" then size + item.Size else size:Max(item.Size)
		end
	end
	if rule.only and seats ~= rule.only then
		return false
	end
	hide(piece)
	local frame = CFrame.new(at) * CFrame.Angles(0, math.atan2(facing.X, facing.Z), 0)
	local stretch, unit = rule.stretch, rule.unit
	if unit then
		local amount = math.max(1, math.round(size.X / unit - 0.15))
		local step = math.max(unit, size.X / amount)
		for i = 1, amount do
			count += 1
			place(pool[count % #pool + 1], frame * CFrame.new((i - (amount + 1) / 2) * step, 0, 0), piece)
		end
	else
		count += 1
		local scale = if stretch
			then Vector3.new(
				size.X / stretch[1],
				if (stretch[2] or 0) > 0 then size.Y / stretch[2] else 1,
				if (stretch[3] or 0) > 0 then size.Z / stretch[3] else 1
			)
			else nil
		place(pool[count % #pool + 1], frame, piece, scale)
	end
	return true
end

-- GPD HQ only: the modeled lobby, carpet and tiled ceilings
local function station(interior: Instance, ready: { [string]: Ready })
	local folder = Instance.new("Folder")
	folder.Name = "Meshes"
	local lobby, furniture = interior:FindFirstChild("lobby"), interior:FindFirstChild("Furniture")
	local whole = lobby ~= nil and furniture ~= nil
	for _, source in PropMeshData do
		for _, data in source.meshes do
			if data.kind == "lobby" and not ready[data.name] then
				whole = false -- half a lobby looks worse than the plain one
			elseif data.kind == "world" and ready[data.name] then
				place(ready[data.name], CFrame.identity, folder)
			end
		end
	end
	local fitting = ready.troffer
	for _, item in interior:GetDescendants() do
		if fitting and item:IsA("BasePart") and item:GetAttribute("Troffer") then
			place(fitting, CFrame.new(item.Position - Vector3.new(0, 0.05, 0)), folder)
		end
	end
	if whole and lobby and furniture then
		-- Room frame: floor level at the middle of the building, +x to the right walking out. GPD HQ faces east
		local floor = lobby:FindFirstChild("Floor") :: BasePart
		local center = interior:GetAttribute("Center")
		if typeof(center) == "Vector3" and floor then
			local frame = CFrame.lookAlong(center, Vector3.xAxis) * CFrame.new(0, 0, -LOBBY_BACK) * IMPORT_TURN
			hide(lobby)
			for _, piece in furniture:GetChildren() do
				if table.find(IN_LOBBY, tostring(piece:GetAttribute("PropId"))) then
					hide(piece)
				end
			end
			for _, item in ready do
				local spots: { { number } } = item.data.at or {}
				for _, spot in spots do
					local turn = CFrame.new(spot[1], spot[2], spot[3]) * CFrame.Angles(0, math.rad(spot[4]), 0)
					place(item, frame * turn, folder)
				end
			end
			for _, spot in { { -11.5, -2 }, { 11.5, -2 }, { -11.5, 7 }, { 11.5, 7 }, { 0, 2 } } do -- under the wood ceiling
				local lamp = Instance.new("Attachment")
				lamp.Name = "Downlight"
				lamp.WorldCFrame = frame * CFrame.new(spot[1], 11.5, spot[2])
				local light = Instance.new("PointLight")
				light.Range = 18
				light.Brightness = 0.12
				light.Color = Color3.fromRGB(255, 232, 204)
				light.Shadows = false
				light.Parent = lamp
				lamp.Parent = floor
				lamp.WorldCFrame = frame * CFrame.new(spot[1], 11.5, spot[2])
			end
		end
	end
	folder.Parent = interior
end

-- Yields while the models download. Returns how many stand-ins got a mesh and how many have none yet.
function PropMeshes.run(map: Instance): (number, number)
	local interiors = map:FindFirstChild("Interiors")
	if not interiors then
		return 0, 0
	end
	local ready = loadAll()
	local done, plain = 0, 0
	for _, interior in interiors:GetChildren() do
		local furniture = interior:FindFirstChild("Furniture")
		if interior.Name == "GPD HQ Interior" then
			station(interior, ready)
		end
		local pieces: { Instance } = if furniture then furniture:GetChildren() else {}
		for _, piece in pieces do
			if swap(piece, ready) then
				done += 1
			else
				plain += 1
			end
		end
		task.wait()
	end
	return done, plain
end

return PropMeshes
