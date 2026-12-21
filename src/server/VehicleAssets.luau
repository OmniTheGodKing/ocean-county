--!strict
-- Downloads the uploaded vehicle models into ServerStorage.VehicleModels when the server starts.
-- VehicleDressing builds cars from that folder. Until a model is in (or if it fails) the car is code-built,
-- so nothing here can stop a vehicle from spawning. A model already in the folder (placed in Studio) wins.

local AssetService = game:GetService("AssetService")
local ServerStorage = game:GetService("ServerStorage")

local VehicleAssets = {}

-- model id = uploaded Roblox model. Uploads are permanent: ids also live in assets/vehicles/uploaded.json
local ASSETS: { [string]: number } = {
	danton_striker = 136666872549855,
	keystone_guardian = 82564576375231,
	forge_medix = 72046687358968,
	forge_regent = 70630401264477,
	danton_mesa = 81284935937212,
}

local NEEDED = { "MarkFront", "MarkRear", "Paint", "Wheel" }
local ATTEMPTS = 4
local RETRY_SECONDS = 3

local function load(id: string, asset: number): Instance?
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
	warn(`[VehicleAssets] {id} ({asset}) did not load: {message}`)
	return nil
end

-- One flat Model holding only the meshes, so nothing else in an asset can reach the game
local function template(id: string, loaded: Instance): Model?
	local model = Instance.new("Model")
	model.Name = id
	for _, item in loaded:GetDescendants() do
		if item:IsA("MeshPart") then
			item.Anchored = true
			item.Parent = model
		end
	end
	for _, name in NEEDED do
		if not model:FindFirstChild(name) then
			warn(`[VehicleAssets] {id} has no {name} mesh; keeping the code-built car`)
			model:Destroy()
			return nil
		end
	end
	return model
end

-- Doesn't wait: each model appears when its download finishes.
function VehicleAssets.start()
	local existing = ServerStorage:FindFirstChild("VehicleModels")
	local folder: Instance = existing or Instance.new("Folder")
	folder.Name = "VehicleModels"
	folder.Parent = ServerStorage
	for id, asset in ASSETS do
		if folder:FindFirstChild(id) then
			continue
		end
		task.spawn(function()
			local loaded = load(id, asset)
			if not loaded then
				return
			end
			local model = template(id, loaded)
			loaded:Destroy()
			if model then
				model.Parent = folder
				print(`[VehicleAssets] {id} is ready`)
			end
		end)
	end
end

return VehicleAssets
