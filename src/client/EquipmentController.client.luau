--!strict
-- Equipment in the hand (system 8): a ghost preview while a placeable item is out (click to set it down, R to turn it),
-- the flashlight toggle and the radar gun. The server checks everything again; the ghost's color is only a hint.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StoreItems = require(Shared:WaitForChild("StoreItems"))
local InstanceMap = require(Shared:WaitForChild("InstanceMap"))
local UI = require(script.Parent:WaitForChild("UI"))

local action = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("EquipmentAction") :: RemoteEvent
local player = Players.LocalPlayer

local MAX_SLOPE = 0.88
local TURN_STEP = math.rad(15)

local yaw = 0
local ghost: Model? = nil
local ghostId: string? = nil
local ghostHighlight: Highlight? = nil
local hit: { position: Vector3, normal: Vector3 }? = nil
local hooked: { [Tool]: boolean } = InstanceMap() :: any

local gui = UI.screen("EquipmentHUD", 12)

-- Radar readout, bottom center
local readout = Instance.new("TextLabel")
readout.AnchorPoint = Vector2.new(0.5, 1)
readout.Position = UDim2.new(0.5, 0, 1, -150)
readout.Size = UDim2.fromOffset(150, 60)
readout.BackgroundColor3 = Color3.fromRGB(8, 14, 10)
readout.BackgroundTransparency = 0.1
readout.TextColor3 = Color3.fromRGB(80, 255, 120)
readout.Font = Enum.Font.Code
readout.TextSize = 40
readout.Text = "---"
readout.Visible = false
readout.Parent = gui
UI.corner(readout, 8)
local unit = Instance.new("TextLabel")
unit.BackgroundTransparency = 1
unit.AnchorPoint = Vector2.new(1, 1)
unit.Position = UDim2.new(1, -6, 1, -2)
unit.Size = UDim2.fromOffset(40, 16)
unit.Text = "MPH"
unit.TextColor3 = Color3.fromRGB(50, 160, 80)
unit.Font = Enum.Font.Code
unit.TextSize = 14
unit.Parent = readout

local turnButton = UI.button(gui, "Turn", function()
	yaw += TURN_STEP * 6
end, UI.PANEL)
turnButton.AnchorPoint = Vector2.new(1, 1)
turnButton.Position = UDim2.new(1, -16, 1, -166)
turnButton.Size = UDim2.fromOffset(100, 40)
turnButton.Visible = false

local function heldTool(): Tool?
	local tool = player.Character and player.Character:FindFirstChildOfClass("Tool")
	return if tool and typeof(tool:GetAttribute("ItemId")) == "string" then tool else nil
end

local function aimDirection(): Vector3?
	local head = player.Character and player.Character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return nil
	end
	local mouse = UserInputService:GetMouseLocation()
	local ray = workspace.CurrentCamera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local result = workspace:Raycast(ray.Origin, ray.Direction * 500, params)
	local point = if result then result.Position else ray.Origin + ray.Direction * 500
	return (point - head.Position).Unit
end

local function clearGhost()
	if ghost then
		ghost:Destroy()
	end
	ghost, ghostId, ghostHighlight, hit = nil, nil, nil, nil
end

local function makeGhost(itemId: string)
	clearGhost()
	local model = StoreItems.build(itemId)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.Transparency = math.max(d.Transparency, 0.5)
		elseif d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("ParticleEmitter") then
			(d :: any).Enabled = false
		end
	end
	local highlight = Instance.new("Highlight")
	highlight.FillTransparency = 0.6
	highlight.OutlineTransparency = 0.2
	highlight.Parent = model
	model.Parent = workspace.CurrentCamera
	ghost, ghostId, ghostHighlight = model, itemId, highlight
end

local function mouseGround(): (Vector3?, Vector3?)
	local mouse = UserInputService:GetMouseLocation()
	local ray = workspace.CurrentCamera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { workspace.CurrentCamera }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local result = workspace:Raycast(ray.Origin, ray.Direction * 120, params)
	if result then
		return result.Position, result.Normal
	end
	return nil, nil
end

local function hookTool(tool: Instance)
	if not tool:IsA("Tool") or hooked[tool] then
		return
	end
	local itemId = tool:GetAttribute("ItemId")
	if typeof(itemId) ~= "string" or tool:GetAttribute("WeaponTool") then
		return
	end
	hooked[tool] = true
	tool.Activated:Connect(function()
		local item = StoreItems.byId[itemId]
		if item and item.place then
			if hit then
				action:FireServer("place", itemId, hit.position, yaw)
			end
		elseif itemId == "flashlight" then
			action:FireServer("toggle")
		elseif itemId == "radar" then
			local direction = aimDirection()
			if direction then
				action:FireServer("radar", direction)
			end
		end
	end)
end

local function watch(container: Instance)
	for _, c in container:GetChildren() do
		hookTool(c)
	end
	container.ChildAdded:Connect(hookTool)
end
player.CharacterAdded:Connect(function(character)
	watch(character)
	watch(player:WaitForChild("Backpack"))
end)
if player.Character then
	watch(player.Character)
	watch(player:WaitForChild("Backpack"))
end

RunService.RenderStepped:Connect(function()
	local tool = heldTool()
	local itemId = if tool then tool:GetAttribute("ItemId") else nil
	local item = if typeof(itemId) == "string" then StoreItems.byId[itemId] else nil

	readout.Visible = itemId == "radar"
	if tool and itemId == "radar" then
		local reading = tool:GetAttribute("Reading")
		readout.Text = if typeof(reading) == "string" then reading else "---"
	end

	local place = if item then item.place else nil
	turnButton.Visible = place ~= nil and UI.isCompact()
	if not item or not place then
		if ghost then
			clearGhost()
		end
		return
	end
	if ghostId ~= item.id then
		makeGhost(item.id)
	end
	local model = ghost
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local position, normal = mouseGround()
	if not model or not position or not normal or not root or not root:IsA("BasePart") then
		hit = nil
		if model then
			model:PivotTo(CFrame.new(0, -1000, 0))
		end
		return
	end
	local flat = Vector3.new(position.X - root.Position.X, 0, position.Z - root.Position.Z).Magnitude
	local ok = flat <= place.range and normal.Y >= MAX_SLOPE
	hit = if ok then { position = position, normal = normal } else nil
	model:PivotTo(CFrame.new(position + Vector3.new(0, place.lift, 0)) * CFrame.Angles(0, yaw, 0))
	if ghostHighlight then
		local color = if ok then Color3.fromRGB(80, 220, 120) else Color3.fromRGB(230, 80, 70)
		ghostHighlight.FillColor = color
		ghostHighlight.OutlineColor = color
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or input.KeyCode ~= Enum.KeyCode.R or not ghost then
		return
	end
	yaw += TURN_STEP
end)
