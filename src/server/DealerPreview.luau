--!strict
-- Static dressed previews of the real mesh cars for the dealer window (DealerService calls this).
-- Real models stay in ServerStorage.VehicleModels. A player who browses a car gets ONE dressed copy, built here and
-- parented in a folder in their own PlayerGui, so only they receive it. The client clones it into its ViewportFrame
-- and sends "close", or it goes on the next request, on leave, or after TIMEOUT seconds.
-- The copy is static: anchored meshes only. No scripts, seats, welds, constraints, lights, sounds, GUIs or hidden
-- helper parts. It can't change money or ownership: DealerService validates who may browse what before calling build().

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Dressing = require(script.Parent.VehicleDressing)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)
local VehiclePackages = require(ReplicatedStorage.Shared.VehiclePackages)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local DealerPreview = {}

local FOLDER = "DealerPreview"
local TIMEOUT = 45 -- seconds a copy may sit in PlayerGui without the client closing it

type Entry = { serial: number, model: Model? }
local entries: any = InstanceMap() -- Player -> Entry

local function entryOf(player: Player): Entry
	local e: Entry? = entries[player]
	if not e then
		e = { serial = 0, model = nil }
		entries[player] = e
	end
	return e :: Entry
end

local function drop(entry: Entry)
	if entry.model then
		entry.model:Destroy()
		entry.model = nil
	end
end

-- Removes this player's copy. serial = only if it is still that request (a late close must not kill a newer copy)
function DealerPreview.clear(player: Player, serial: number?)
	local entry = entries[player] :: Entry?
	if entry and (serial == nil or serial == entry.serial) then
		drop(entry)
	end
end

function DealerPreview.forget(player: Player)
	DealerPreview.clear(player, nil)
	entries[player] = nil
end

local function folderFor(player: Player): Folder?
	local gui = player:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return nil
	end
	local folder = gui:FindFirstChild(FOLDER)
	if folder and folder:IsA("Folder") then
		return folder
	end
	local made = Instance.new("Folder")
	made.Name = FOLDER
	made.Parent = gui
	return made
end

-- Everything that makes the car move, think or cost: gone. Hidden helper parts (chassis, collision body, light and
-- decal holders) go too, so the client's bounds are the visible car.
local function strip(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d.Transparency >= 1 and not d:IsA("MeshPart") then
				d:Destroy()
				continue
			end
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
		elseif d:IsA("WeldConstraint") or d:IsA("Constraint") or d:IsA("Light") or d:IsA("SurfaceGui") or d:IsA("Sound") or d:IsA("LuaSourceContainer") or d:IsA("Seat") then
			d:Destroy()
		end
	end
end

-- Builds the dressed car for this config (a visible one the caller already checked). Returns serial, part count, or nil when
-- the vehicle has no real model here (the client keeps its stand-in). `request` is the raw client table.
function DealerPreview.build(player: Player, config: Vehicles.VehicleConfig, request: unknown): (number?, number?)
	local entry = entryOf(player)
	drop(entry) -- one at a time

	local meta, template = Dressing.lookup(config)
	if not meta or not template then
		return nil, nil
	end
	-- Browsing is free, so every package shows. Only ids and booleans are read from the request.
	local id, opts = VehiclePackages.sanitize(config, request, function()
		return true
	end)
	local look = VehiclePackages.resolve(config, id)
	local effective = VehiclePackages.effective(config, look)

	local at = CFrame.new(0, meta.wheelRadius - Dressing.WHEEL_Y, 0)
	local model = Instance.new("Model")
	model.Name = "Preview"
	local chassis = Instance.new("Part")
	chassis.Name, chassis.Size, chassis.CFrame = "Chassis", Dressing.chassisSize(meta), at
	chassis.Transparency, chassis.Anchored, chassis.Parent = 1, true, model
	local ok, err = pcall(function()
		local dressed = Dressing.dress(model, chassis, effective, meta, template, at, look, opts)
		local wheels: { Dressing.WheelSpec } = {}
		for i, z in Dressing.wheelAxles(meta) do
			for _, side in { -1, 1 } do
				local position = Vector3.new(side * meta.trackHalf, Dressing.WHEEL_Y, z)
				local wheel: BasePart = Instance.new("Part")
				wheel.Anchored, wheel.CFrame, wheel.Parent = true, at * CFrame.new(position), model
				table.insert(wheels, { part = wheel, position = position, side = side, rear = i == 2 })
			end
		end
		Dressing.addWheelVisuals(model, dressed, meta, at, wheels)
	end)
	if not ok then
		warn(`[DealerPreview] {config.id}: {err}`)
		model:Destroy()
		return nil, nil
	end
	strip(model)

	local count = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			count += 1
		end
	end
	if count == 0 then
		model:Destroy()
		return nil, nil
	end

	entry.serial += 1
	local serial = entry.serial
	model:SetAttribute("Serial", serial)
	model:SetAttribute("Parts", count)
	local folder = folderFor(player)
	if not folder or not player:IsDescendantOf(Players) then
		model:Destroy()
		return nil, nil
	end
	model.Parent = folder -- one parent set: the client gets the whole tree at once
	entry.model = model
	task.delay(TIMEOUT, function()
		DealerPreview.clear(player, serial) -- no-op when the client closed it or a newer one replaced it
	end)
	return serial, count
end

return DealerPreview
