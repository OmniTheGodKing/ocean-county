--!strict
-- Taser and baton clicks, the taser ammo readout, and surrender (apostrophe key, or the Menu).
-- The hands-up pose is drawn here for everyone who has the Surrendered attribute, so it needs no
-- uploaded animation. Works on Motor6D rigs and AnimationConstraint rigs (both have .Transform).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))

local Actions = require(script.Parent:WaitForChild("Actions"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local lessLethal = remotes:WaitForChild("LessLethal") :: RemoteEvent
local surrender = remotes:WaitForChild("Surrender") :: RemoteEvent

local player = Players.LocalPlayer

local TASER_RANGE = 18
local BATON_RANGE = 6
local ARM_RAISE = math.rad(165) -- tuning: how far the arms go up

-- Click handling -------------------------------------------------------------------

local function rootOf(p: Player): BasePart?
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function playerUnderMouse(range: number): Player?
	local mouse = UserInputService:GetMouseLocation()
	local ray = workspace.CurrentCamera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local result = workspace:Raycast(ray.Origin, ray.Direction * (range + 20), params)
	if not result then
		return nil
	end
	local model = result.Instance:FindFirstAncestorOfClass("Model")
	while model do
		local owner = Players:GetPlayerFromCharacter(model)
		if owner then
			return owner
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil
end

local function nearest(range: number): Player?
	local me = rootOf(player)
	if not me then
		return nil
	end
	local best, bestDistance = nil, range
	for _, other in Players:GetPlayers() do
		local r = if other ~= player then rootOf(other) else nil
		if r then
			local d = (r.Position - me.Position).Magnitude
			if d < bestDistance then
				best, bestDistance = other, d
			end
		end
	end
	return best
end

local hooked: { [Tool]: boolean } = InstanceMap() :: any

local ammoLabel = Instance.new("TextLabel")
ammoLabel.Size = UDim2.fromOffset(176, 30)
ammoLabel.BackgroundColor3 = UI.DARK
ammoLabel.BackgroundTransparency = 0.25
ammoLabel.TextColor3 = UI.TEXT
ammoLabel.Font = Enum.Font.GothamMedium
ammoLabel.TextSize = 14
ammoLabel.Visible = false
ammoLabel.Parent = UI.slot("tool") -- the HUD's tool slot: never over the dash or the context stack
UI.corner(ammoLabel, 6)

local taserShots = 2
local reloadEnds: number? = nil -- os.clock
local taserOut = false

lessLethal.OnClientEvent:Connect(function(kind: unknown, shots: unknown, reloadIn: unknown)
	if kind == "taser" and typeof(shots) == "number" then
		taserShots = shots
		reloadEnds = if typeof(reloadIn) == "number" then os.clock() + reloadIn else nil
	end
end)

local function hookTool(tool: Instance)
	if not tool:IsA("Tool") or hooked[tool] then
		return
	end
	local kind = tool:GetAttribute("LessLethal")
	if kind ~= "taser" and kind ~= "baton" then
		return
	end
	hooked[tool] = true
	local range = if kind == "taser" then TASER_RANGE else BATON_RANGE
	tool.Activated:Connect(function()
		local aimed = playerUnderMouse(range)
		local target = aimed or nearest(range)
		if not target then
			Toast.show("Aim at someone.")
			return
		end
		lessLethal:FireServer(kind, target)
	end)
	if kind == "taser" then
		tool.Equipped:Connect(function()
			taserOut = true
		end)
		tool.Unequipped:Connect(function()
			taserOut = false
		end)
	end
end
local function watch(container: Instance)
	for _, c in container:GetChildren() do
		hookTool(c)
	end
	container.ChildAdded:Connect(hookTool)
end
player.CharacterAdded:Connect(function(character)
	taserOut = false
	watch(character)
	watch(player:WaitForChild("Backpack"))
end)
if player.Character then
	watch(player.Character)
	watch(player:WaitForChild("Backpack"))
end

task.spawn(function()
	while true do
		ammoLabel.Visible = taserOut
		if taserOut then
			local ends = reloadEnds
			if ends and ends > os.clock() then
				ammoLabel.Text = `Taser reloading {math.ceil(ends - os.clock())}s`
			else
				ammoLabel.Text = `Taser {if ends then 2 else taserShots}/2`
			end
		end
		task.wait(0.25)
	end
end)

-- Surrender --------------------------------------------------------------------------

local function toggleSurrender()
	surrender:FireServer(player:GetAttribute("Surrendered") ~= true)
end

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == Enum.KeyCode.Quote then
		toggleSurrender()
	end
end)

-- Surrender: on the HUD only while surrendered ("Hands down"); otherwise a row in the Menu. The key always works.
Actions.register({
	id = "surrender",
	label = function()
		return if player:GetAttribute("Surrendered") == true then "Hands down" else "Surrender"
	end,
	key = "'",
	section = "you",
	order = 6,
	run = toggleSurrender,
	available = function()
		return player.Character ~= nil
	end,
	context = function()
		return if player:GetAttribute("Surrendered") == true then 90 else nil
	end,
	active = function()
		return player:GetAttribute("Surrendered") == true
	end,
})

-- Hands-up pose. The animator rewrites Transform each frame, so we add our offset after it.
local armCache: { [Model]: { { joint: any, offset: CFrame } } } = InstanceMap() :: any

local function armsOf(character: Model): { { joint: any, offset: CFrame } }
	local cached = armCache[character]
	if cached then
		return cached
	end
	local list = {}
	for _, d in character:GetDescendants() do
		if d:IsA("Motor6D") or d:IsA("AnimationConstraint") then
			local name = string.gsub(d.Name, " ", "")
			if name == "RightShoulder" then
				table.insert(list, { joint = d, offset = CFrame.Angles(0, 0, ARM_RAISE) })
			elseif name == "LeftShoulder" then
				table.insert(list, { joint = d, offset = CFrame.Angles(0, 0, -ARM_RAISE) })
			end
		end
	end
	armCache[character] = list
	return list
end

RunService.PreSimulation:Connect(function()
	for _, other in Players:GetPlayers() do
		if other:GetAttribute("Surrendered") == true then
			local character = other.Character
			if character then
				for _, arm in armsOf(character) do
					if arm.joint.Parent then
						arm.joint.Transform = arm.offset * arm.joint.Transform
					end
				end
			end
		end
	end
end)
