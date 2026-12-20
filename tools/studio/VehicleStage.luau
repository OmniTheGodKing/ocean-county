--!strict
-- Studio-only, Edit mode: dresses a vehicle that is not uploaded yet with the game's own VehicleDressing code.
-- Set up by vehicle_preview.js. Wheels are placed but nothing is driven: physics needs the uploaded model in Play.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Stage = {}

-- ground = a point on the road, looking where the car should face
-- options = light options as the dealer saves them, e.g. { side = true, dash = true, grille = true }
function Stage.show(configId: string, ground: CFrame, options: any?, package: string?): Model
	local Vehicles = require(ReplicatedStorage.Shared.Vehicles) :: any
	local Dressing = require((ServerScriptService :: any).Server.VehicleDressing) :: any
	local config = assert(Vehicles.byId[configId], "no such vehicle")
	local look = nil
	if package then -- a package id, e.g. "unmarked"
		local Packages = require(ReplicatedStorage.Shared.VehiclePackages) :: any
		look = Packages.resolve(config, package)
		config = Packages.effective(config, look)
	end
	local folder = ServerStorage:FindFirstChild("VehicleModels") or Instance.new("Folder")
	folder.Name = "VehicleModels"
	folder.Parent = ServerStorage
	if not folder:FindFirstChild(config.model) then
		local held = (require(script.Parent.PropPreview) :: any).build(CFrame.identity)
		held.Name = config.model
		held.Parent = folder
	end
	local meta, template = Dressing.lookup(config)
	assert(meta, "model did not pass lookup")
	local at = ground * CFrame.new(0, meta.wheelRadius - Dressing.WHEEL_Y, 0)
	local model = Instance.new("Model")
	model.Name = "Stage " .. configId
	local chassis = Instance.new("Part")
	chassis.Name, chassis.Size, chassis.CFrame = "Chassis", Dressing.chassisSize(meta), at
	chassis.Transparency, chassis.Anchored, chassis.Parent = 1, true, model
	local dressed = Dressing.dress(model, chassis, config, meta, template, at, look, options)
	local wheels = {}
	for i, z in Dressing.wheelAxles(meta) do
		for _, side in { -1, 1 } do
			local position = Vector3.new(side * meta.trackHalf, Dressing.WHEEL_Y, z)
			local wheel = Instance.new("Part")
			wheel.Anchored, wheel.CFrame, wheel.Parent = true, at * CFrame.new(position), model
			table.insert(wheels, { part = wheel, position = position, side = side, rear = i == 2 })
		end
	end
	Dressing.addWheelVisuals(model, dressed, meta, at, wheels)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
		end
	end
	model.Parent = workspace
	return model
end

return Stage
