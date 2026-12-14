--!strict
-- Draws doors opening and closing. DoorService (server) decides when: it sets Open and Side on the door's Model and handles
-- collision. Here the leaves just move, on this client only, so it stays smooth.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))

local player = Players.LocalPlayer

local SWING = math.rad(95)
local SECONDS: { [string]: number } = { swing = 0.45, slide = 0.5, roll = 1.6 }

type Leaf = { parts: { BasePart }, slab: BasePart?, hinge: number }
type Door = { model: Model, move: string, amount: number, target: number, side: number }

local moving: { [Model]: Door } = {}
local known: { [Model]: Door } = {}
-- Where each part sits when the door is shut. Parts arrive from the server shut, so the first look is the truth.
local shut: { [BasePart]: CFrame } = InstanceMap() :: any

local function leavesOf(model: Model): { [number]: Leaf }
	local leaves: { [number]: Leaf } = {}
	for _, child in model:GetChildren() do
		local id = child:GetAttribute("Leaf")
		if child:IsA("BasePart") and typeof(id) == "number" then
			if not shut[child] then
				shut[child] = child.CFrame
			end
			local leaf = leaves[id]
			if not leaf then
				leaf = { parts = {}, slab = nil, hinge = -1 }
				leaves[id] = leaf
			end
			table.insert(leaf.parts, child)
			if child.Name == "Slab" then
				leaf.slab = child
				leaf.hinge = (child:GetAttribute("Hinge") :: number?) or -1
			end
		end
	end
	return leaves
end

local function draw(door: Door)
	local eased = TweenService:GetValue(door.amount, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
	for _, leaf in leavesOf(door.model) do
		local slab = leaf.slab
		if not slab then
			continue
		end
		local home = shut[slab]
		local change: CFrame
		if door.move == "roll" then
			change = CFrame.new(0, slab.Size.Y * 0.96 * eased, 0)
		elseif door.move == "slide" then
			change = CFrame.new(leaf.hinge * slab.Size.X * 0.95 * eased, 0, 0)
		else
			-- Turn on the hinge edge, away from whoever opened it
			local edge = CFrame.new(leaf.hinge * slab.Size.X / 2, 0, 0)
			change = edge * CFrame.Angles(0, -door.side * leaf.hinge * SWING * eased, 0) * edge:Inverse()
		end
		local moved = home * change
		for _, part in leaf.parts do
			part.CFrame = moved * home:ToObjectSpace(shut[part])
		end
	end
end

local function refresh(door: Door, instantly: boolean)
	local open = door.model:GetAttribute("Open") == true
	door.target = if open then 1 else 0
	if open and door.amount == 0 then
		door.side = (door.model:GetAttribute("Side") :: number?) or 1
	end
	if instantly then
		door.amount = door.target
		draw(door)
	elseif door.amount ~= door.target then
		moving[door.model] = door
	end
end

-- Only people who can work a cell door see its prompt
local function refreshPrompts()
	local team = player.Team
	local teamId = team and team:GetAttribute("TeamId")
	for model in known do
		local access = model:GetAttribute("Access")
		for _, item in model:GetDescendants() do
			if item:IsA("ProximityPrompt") then
				item.Enabled = typeof(access) == "string"
					and (access == "public" or (typeof(teamId) == "string" and table.find(string.split(access, ","), teamId) ~= nil))
			end
		end
	end
end

local function add(instance: Instance)
	if not instance:IsA("Model") or known[instance] or not instance:IsDescendantOf(workspace) then
		return
	end
	local door: Door = { model = instance, move = (instance:GetAttribute("Move") :: string?) or "swing", amount = 0, target = 0, side = 1 }
	known[instance] = door
	instance:GetAttributeChangedSignal("Open"):Connect(function()
		refresh(door, false)
	end)
	-- Parts can arrive after the model (streaming), already open on the server
	instance.ChildAdded:Connect(function()
		if door.amount > 0 then
			task.defer(draw, door)
		end
	end)
	instance.DescendantAdded:Connect(function(item)
		if item:IsA("ProximityPrompt") then
			task.defer(refreshPrompts)
		end
	end)
	refresh(door, true)
end

CollectionService:GetInstanceAddedSignal("Door"):Connect(function(instance)
	task.defer(add, instance)
end)
CollectionService:GetInstanceRemovedSignal("Door"):Connect(function(instance)
	known[instance :: Model] = nil
	moving[instance :: Model] = nil
end)
for _, instance in CollectionService:GetTagged("Door") do
	add(instance)
end
player:GetPropertyChangedSignal("Team"):Connect(refreshPrompts)
refreshPrompts()

RunService.RenderStepped:Connect(function(dt: number)
	for model, door in moving do
		local pace = dt / (SECONDS[door.move] or 0.5)
		door.amount = if door.target > door.amount then math.min(1, door.amount + pace) else math.max(0, door.amount - pace)
		draw(door)
		if door.amount == door.target then
			moving[model] = nil
		end
	end
end)
