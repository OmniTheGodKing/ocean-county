--!strict
-- Officer side: aim at a player with Handcuffs out and click to cuff or uncuff, E to escort.
-- Suspect side: hides the backpack and reset button while cuffed.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Toast = require(script.Parent:WaitForChild("Toast"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local cuffAction = remotes:WaitForChild("CuffAction") :: RemoteEvent
local notify = remotes:WaitForChild("Notify") :: RemoteEvent
local escortUpdate = remotes:WaitForChild("EscortUpdate") :: RemoteEvent

local player = Players.LocalPlayer

local AIM_RANGE = 60 -- how far the mouse ray reaches
local NEAR_RANGE = 8 -- fallback when not aiming at anyone (helps on mobile)

-- True while this officer is escorting someone. The server tells only this client (EscortUpdate);
-- nothing about who escorts whom is stored on players, where every client could read it.
local escorting = false
escortUpdate.OnClientEvent:Connect(function(state: unknown)
	escorting = state == true
end)

local hookedTools:{ [Tool]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local cuffsOut = false

-- Hint shown while holding cuffs
local hintGui = Instance.new("ScreenGui")
hintGui.Name = "CuffHint"
hintGui.ResetOnSpawn = false
hintGui.Parent = player:WaitForChild("PlayerGui")

local hint = Instance.new("TextLabel")
hint.AnchorPoint = Vector2.new(0.5, 1)
hint.Position = UDim2.new(0.5, 0, 1, -90)
hint.Size = UDim2.fromOffset(380, 28)
hint.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
hint.BackgroundTransparency = 0.25
hint.TextColor3 = Color3.fromRGB(220, 225, 235)
hint.Font = Enum.Font.Gotham
hint.TextSize = 14
hint.Text = "Click: cuff/uncuff   E: escort   G: put in car"
hint.Visible = false
hint.Parent = hintGui
local hintCorner = Instance.new("UICorner")
hintCorner.CornerRadius = UDim.new(0, 6)
hintCorner.Parent = hint
UI.fitWidth(hint)

local function playerFromPart(part: Instance): Player?
	local model = part:FindFirstAncestorOfClass("Model")
	while model do
		local owner = Players:GetPlayerFromCharacter(model)
		if owner then
			return owner
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil
end

local function myRoot(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function playerUnderMouse(): Player?
	local camera = workspace.CurrentCamera
	local mouse = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local result = workspace:Raycast(ray.Origin, ray.Direction * AIM_RANGE, params)
	if not result then
		return nil
	end
	return playerFromPart(result.Instance)
end

local function nearestPlayer(cuffedOnly: boolean?): Player?
	local root = myRoot()
	if not root then
		return nil
	end
	local best: Player? = nil
	local bestDistance = NEAR_RANGE
	for _, other in Players:GetPlayers() do
		if other ~= player and other.Character and (not cuffedOnly or other:GetAttribute("Cuffed")) then
			local otherRoot = other.Character:FindFirstChild("HumanoidRootPart")
			if otherRoot and otherRoot:IsA("BasePart") then
				local distance = (otherRoot.Position - root.Position).Magnitude
				if distance < bestDistance then
					best = other
					bestDistance = distance
				end
			end
		end
	end
	return best
end

local function pickTarget(nearOnly: boolean?, cuffedOnly: boolean?): Player?
	if nearOnly then
		return nearestPlayer(cuffedOnly) -- button taps: the touch point is on the button, not in the world
	end
	return playerUnderMouse() or nearestPlayer()
end

local function onActivated(nearOnly: boolean?)
	local target = pickTarget(nearOnly)
	if not target then
		Toast.show("Aim at a player.")
		return
	end
	local action = if target:GetAttribute("Cuffed") then "uncuff" else "cuff"
	cuffAction:FireServer(action, target)
end

local function onEscortKey(nearOnly: boolean?)
	-- Already escorting someone? Let go.
	if escorting then
		cuffAction:FireServer("release")
		return
	end
	local target = pickTarget(nearOnly, true)
	if not target then
		Toast.show("Aim at a cuffed player.")
		return
	end
	if not target:GetAttribute("Cuffed") then
		Toast.show("They need to be cuffed first.")
		return
	end
	cuffAction:FireServer("escort", target)
end

local function hookTool(tool: Instance)
	if not tool:IsA("Tool") or not tool:GetAttribute("CuffTool") or hookedTools[tool] then
		return
	end
	hookedTools[tool] = true
	tool.Activated:Connect(function()
		onActivated(false)
	end)
	tool.Equipped:Connect(function()
		cuffsOut = true
		hint.Visible = true
	end)
	tool.Unequipped:Connect(function()
		cuffsOut = false
		hint.Visible = false
	end)
end

local function watchContainer(container: Instance)
	for _, child in container:GetChildren() do
		hookTool(child)
	end
	container.ChildAdded:Connect(hookTool)
end

player.CharacterAdded:Connect(function(character)
	cuffsOut = false
	hint.Visible = false
	watchContainer(character)
	watchContainer(player:WaitForChild("Backpack"))
end)
if player.Character then
	watchContainer(player.Character)
	watchContainer(player:WaitForChild("Backpack"))
end

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not cuffsOut then
		return
	end
	if input.KeyCode == Enum.KeyCode.E then
		onEscortKey(false)
	elseif input.KeyCode == Enum.KeyCode.G then
		cuffAction:FireServer("seat")
	end
end)

-- Phones have no E / G keys: while the cuffs are out, the Menu gets Cuff, Escort and Seat buttons.
-- They act on the nearest player (the touch point is on the button, not in the world).
local touchButtons: { TextButton } = {}
local escortButton: TextButton? = nil
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local function addButton(text: string, order: number, color: Color3, callback: () -> ()): TextButton
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(100, 36)
		b.BackgroundColor3 = color
		b.Text = text
		b.TextColor3 = UI.TEXT
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 14
		b.LayoutOrder = order
		b.Visible = false
		b.Parent = bar
		UI.corner(b)
		b.Activated:Connect(callback)
		table.insert(touchButtons, b)
		return b
	end
	addButton("Cuff / Uncuff", 25, UI.ACCENT, function()
		onActivated(true)
	end)
	escortButton = addButton("Escort", 26, UI.PANEL, function()
		onEscortKey(true)
	end)
	addButton("Put in car", 27, UI.PANEL, function()
		cuffAction:FireServer("seat")
	end)
end)

task.spawn(function()
	while true do
		local show = cuffsOut and UI.isCompact()
		for _, b in touchButtons do
			b.Visible = show
		end
		local escort = escortButton
		if escort and show then
			escort.Text = if escorting then "Release" else "Escort"
		end
		hint.Text = if UI.isCompact() then "Menu: cuff, escort, put in car" else "Click: cuff/uncuff   E: escort   G: put in car"
		task.wait(0.3)
	end
end)

-- Being cuffed
local function setCoreSafe(method: () -> ())
	-- SetCore can fail for a moment right after joining, so retry a few times
	for _ = 1, 5 do
		if pcall(method) then
			return
		end
		task.wait(0.5)
	end
end

local function onCuffedChanged()
	local cuffed = player:GetAttribute("Cuffed") == true
	setCoreSafe(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, not cuffed)
	end)
	setCoreSafe(function()
		StarterGui:SetCore("ResetButtonCallback", not cuffed)
	end)
	-- No jumping, which also means no climbing out of a car seat
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, not cuffed)
	end
end
player:GetAttributeChangedSignal("Cuffed"):Connect(onCuffedChanged)
player.CharacterAdded:Connect(function(character)
	character:WaitForChild("Humanoid")
	onCuffedChanged()
end)
onCuffedChanged()

notify.OnClientEvent:Connect(function(message: unknown, duration: unknown)
	if typeof(message) == "string" then
		Toast.show(message, if typeof(duration) == "number" then duration else nil)
	end
end)
