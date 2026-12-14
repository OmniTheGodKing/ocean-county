--!strict
-- Swaps downtown's Part buildings for the uploaded mesh ones, one city block at a time, after the map is up.
-- Roblox's importer turns models and drops their colors, so every mesh is placed, sized and colored here from
-- MeshBlockData. If a block fails to load or doesn't match its data, its Part buildings simply stay.

local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")

local MeshBlockData = require(script.Parent.MeshBlockData)

local MeshBlocks = {}

local ATTEMPTS = 3
local RETRY_SECONDS = 4
local SIZE_SLACK = 0.1 -- studs a loaded mesh may differ from its data
local IMPORT_TURN = CFrame.Angles(0, math.pi, 0) -- the importer stores every mesh facing backwards (checked on all 418)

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
	warn(`[MeshBlocks] asset {asset} did not load: {message}`)
	return nil
end

local function sign(spec: MeshBlockData.Sign, parent: Instance)
	local board = Instance.new("Part")
	board.Name = "Sign"
	board.Anchored = true
	board.CanCollide = false
	board.CanTouch = false
	board.CanQuery = false
	board.CastShadow = false
	board.Transparency = 1 -- letters only, the shopfront is the board
	board.Size = Vector3.new(spec.size[1], spec.size[2], 0.2)
	local at = vector(spec.at)
	board.CFrame = CFrame.lookAt(at, at + Vector3.new(spec.face[1], 0, spec.face[2]))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.MaxDistance = 600
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = spec.text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(spec.color[1], spec.color[2], spec.color[3])
	label.Parent = gui
	board.Parent = parent
end

-- Buildings with real rooms (tools/map/interiors): collision starts above them, and the painted-on doors are left out
local function hollowHeight(interiors: Instance?, name: string): number
	local interior = interiors and interiors:FindFirstChild(name .. " Interior")
	local height = interior and interior:GetAttribute("Hollow")
	return if typeof(height) == "number" then height else 0
end

-- The finished building, or nil and why
local function assemble(spec: MeshBlockData.Building, found: { [string]: MeshPart }, hollow: number): (Model?, string?)
	local model = Instance.new("Model")
	model.Name = spec.name
	for _, mesh in spec.meshes do
		local part = found[mesh.name]
		local size = vector(mesh.size)
		if not part then
			return nil, `{mesh.name} is missing`
		elseif (part.Size - size).Magnitude > SIZE_SLACK then
			return nil, `{mesh.name} is {part.Size}, expected {size}`
		end
		part.Name = mesh.name
		part.Anchored = true
		part.CanCollide = false -- the collision boxes do that
		part.CanTouch = false
		part.CanQuery = false
		part.CFrame = CFrame.new(vector(mesh.at)) * IMPORT_TURN
		part.Color = Color3.fromRGB(mesh.color[1], mesh.color[2], mesh.color[3])
		part.Material = (Enum.Material :: any)[mesh.material]
		part.Reflectance = mesh.shine
		if hollow > 0 and string.find(mesh.name, "_Door", 1, true) then
			continue
		end
		part.Parent = model
	end
	for _, box in spec.collision do
		local top = box[2] + box[5] / 2
		local bottom = math.max(box[2] - box[5] / 2, hollow)
		if top - bottom < 0.5 then
			continue
		end
		local part = Instance.new("Part")
		part.Name = "Collision"
		part.Anchored = true
		part.Transparency = 1
		part.CastShadow = false
		part.Size = Vector3.new(box[4], top - bottom, box[6])
		part.Position = Vector3.new(box[1], (top + bottom) / 2, box[3])
		part.Parent = model
	end
	local sets: { MeshBlockData.Boxes } = spec.boxes or {}
	for _, set in sets do
		for _, box in set.list do
			local part = Instance.new("Part")
			part.Name = set.name
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.CastShadow = false
			part.Size = Vector3.new(box[4], box[5], box[6])
			part.Position = Vector3.new(box[1], box[2], box[3])
			part.Color = Color3.fromRGB(set.color[1], set.color[2], set.color[3])
			part.Material = (Enum.Material :: any)[set.material]
			part.Reflectance = set.shine
			part.Parent = model
		end
	end
	for _, spec2 in spec.signs do
		sign(spec2, model)
	end
	return model, nil
end

local function swap(block: MeshBlockData.Block, buildings: Instance, interiors: Instance?): boolean
	local loaded = load(block.asset)
	if not loaded then
		return false
	end
	local found: { [string]: MeshPart } = {}
	for _, item in loaded:GetDescendants() do
		if item:IsA("MeshPart") then
			found[item.Name] = item
		end
	end
	local models: { [string]: Model } = {}
	for _, spec in block.buildings do
		local model, problem = assemble(spec, found, hollowHeight(interiors, spec.name))
		if not model then
			warn(`[MeshBlocks] {block.name} kept its old buildings: {problem}`)
			for _, done in models do
				done:Destroy()
			end
			loaded:Destroy()
			return false
		end
		models[spec.name] = model
	end
	for _, old in buildings:GetChildren() do -- not FindFirstChild: a few old buildings share a name
		local name = old.Name
		if not table.find(block.replaces, name) then
			continue
		end
		-- Gameplay tags (EssentialFacility for the power grid) move to the new building's collision box
		local new = models[name]
		local box = if new then new:FindFirstChild("Collision") else nil
		for _, item in old:GetDescendants() do
			for _, tag in CollectionService:GetTags(item) do
				if box then
					CollectionService:AddTag(box, tag)
				else
					warn(`[MeshBlocks] {name} lost its {tag} tag`)
				end
			end
		end
		old:Destroy()
	end
	for _, model in models do
		model.Parent = buildings
	end
	loaded:Destroy()
	return true
end

-- Yields until every block is swapped or given up on. Returns how many made it and how many there are.
function MeshBlocks.run(map: Instance): (number, number)
	local buildings = map:FindFirstChild("Buildings")
	if not buildings then
		warn("[MeshBlocks] the map has no Buildings folder")
		return 0, #MeshBlockData
	end
	local done = 0
	for _, block in MeshBlockData do
		if swap(block, buildings, map:FindFirstChild("Interiors")) then
			done += 1
		end
		task.wait()
	end
	return done, #MeshBlockData
end

return MeshBlocks
