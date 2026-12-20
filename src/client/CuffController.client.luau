--!strict
-- Officer side, handcuffs out: hold E near someone to cuff them (progress bar, the server times it),
-- E on a cuffed person to take hold, E while holding to let go, G to seat. Click a cuffed person to uncuff.
-- Suspect side: hides the backpack while cuffed and stops jumping (the reset button is ResetGuard's).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))

local Toast = require(script.Parent:WaitForChild("Toast"))
local Actions = require(script.Parent:WaitForChild("Actions"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local cuffAction = remotes:WaitForChild("CuffAction") :: RemoteEvent
local notify = remotes:WaitForChild("Notify") :: RemoteEvent
local escortUpdate = remotes:WaitForChild("EscortUpdate") :: RemoteEvent

local player = Players.LocalPlayer

local AIM_RANGE = 60 -- how far the mouse ray reaches
local CUFF_RANGE = 8 -- same as the server
local HOLD_SECONDS = 1.2
local HOLD_SECONDS_SUBDUED = 0.5

-- True while this officer is holding someone. The server tells only this client (EscortUpdate).
local escorting = false
escortUpdate.OnClientEvent:Connect(function(state: unknown)
	escorting = state == true
end)

local hookedTools: { [Tool]: boolean } = InstanceMap() :: any
local cuffsOut = false

-- Hold progress bar: lives in the HUD's tool slot, so it never sits on the radar readout or the context stack
local barBack = Instance.new("Frame")
barBack.Size = UDim2.fromOffset(220, 14)
barBack.BackgroundColor3 = UI.DARK
barBack.BackgroundTransparency = 0.2
barBack.Visible = false
barBack.Parent = UI.slot("tool")
UI.corner(barBack, 7)
local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = UI.SAND
barFill.BorderSizePixel = 0
barFill.Parent = barBack
UI.corner(barFill, 7)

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

local function rootOf(p: Player): BasePart?
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function distanceTo(p: Player): number
	local a, b = myRoot(), rootOf(p)
	if not a or not b then
		return math.huge
	end
	return (a.Position - b.Position).Magnitude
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

-- The player under the cursor if close enough, else the nearest one in range (touch has no cursor in the world)
local function pickTarget(nearOnly: boolean, wantCuffed: boolean?): Player?
	if not nearOnly then
		local aimed = playerUnderMouse()
		if aimed and distanceTo(aimed) <= CUFF_RANGE + 2 and (wantCuffed == nil or (aimed:GetAttribute("Cuffed") == true) == wantCuffed) then
			return aimed
		end
	end
	local best: Player? = nil
	local bestDistance = CUFF_RANGE + 2
	for _, other in Players:GetPlayers() do
		if other ~= player and (wantCuffed == nil or (other:GetAttribute("Cuffed") == true) == wantCuffed) then
			local d = distanceTo(other)
			if d < bestDistance then
				best, bestDistance = other, d
			end
		end
	end
	return best
end

-- Holding E -------------------------------------------------------------------------

local holdTarget: Player? = nil
local holdStart = 0
local holdLength = HOLD_SECONDS

local function endHold(send: boolean)
	if holdTarget and send then
		cuffAction:FireServer("cancel")
	end
	holdTarget = nil
	barBack.Visible = false
	barFill.Size = UDim2.fromScale(0, 1)
end

local function beginHold(nearOnly: boolean)
	if holdTarget then
		return
	end
	local target = pickTarget(nearOnly, false)
	if not target then
		Toast.show("Get close to someone to cuff them.")
		return
	end
	-- Same things the server counts as easier: tased, down or hands up (all visible)
	local easy = target:GetAttribute("Tased") == true or target:GetAttribute("Downed") == true or target:GetAttribute("Surrendered") == true
	holdLength = if easy then HOLD_SECONDS_SUBDUED else HOLD_SECONDS
	holdTarget = target
	holdStart = os.clock()
	barBack.Visible = true
	cuffAction:FireServer("start", target)
end

RunService.RenderStepped:Connect(function()
	local target = holdTarget
	if not target then
		return
	end
	if not cuffsOut or not target.Parent or distanceTo(target) > CUFF_RANGE + 1 then
		endHold(true)
		return
	end
	local progress = (os.clock() - holdStart) / holdLength
	barFill.Size = UDim2.fromScale(math.clamp(progress, 0, 1), 1)
	if progress >= 1 then
		holdTarget = nil
		barBack.Visible = false
		cuffAction:FireServer("finish", target)
	end
end)

-- Tap on E / the Hold button: let go, take hold of a cuffed person, or start cuffing someone else
local function onHandleInput(nearOnly: boolean)
	if escorting then
		cuffAction:FireServer("release")
		return
	end
	local cuffed = pickTarget(nearOnly, true)
	if cuffed then
		cuffAction:FireServer("escort", cuffed)
		return
	end
	beginHold(nearOnly)
end

local function onUncuff(nearOnly: boolean)
	local target = pickTarget(nearOnly, true)
	if not target then
		Toast.show("Aim at a cuffed player.")
		return
	end
	cuffAction:FireServer("uncuff", target)
end

local function hookTool(tool: Instance)
	if not tool:IsA("Tool") or not tool:GetAttribute("CuffTool") or hookedTools[tool] then
		return
	end
	hookedTools[tool] = true
	tool.Activated:Connect(function()
		onUncuff(false) -- clicking no longer cuffs: it only takes cuffs off
	end)
	tool.Equipped:Connect(function()
		cuffsOut = true
	end)
	tool.Unequipped:Connect(function()
		cuffsOut = false
		endHold(true)
		-- Putting the cuffs away does NOT let the suspect go: the server keeps holding them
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
	escorting = false
	endHold(false)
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
		onHandleInput(false)
	elseif input.KeyCode == Enum.KeyCode.G then
		cuffAction:FireServer("seat")
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.E then
		endHold(true)
	end
end)

-- Actions: while the cuffs are out the HUD shows Cuff (hold), Take hold / Let go, Uncuff and Put in car as context
-- buttons (and in the Menu), on every device. Each does what its key does. They act on the nearest player.
local nearCheckAt = 0
local nearCuffed = false
local function cuffedNearby(): boolean
	local now = os.clock()
	if now - nearCheckAt > 0.2 then
		nearCheckAt = now
		nearCuffed = pickTarget(true, true) ~= nil
	end
	return nearCuffed
end

local function takeOrLetGo()
	if escorting then
		cuffAction:FireServer("release")
	else
		local cuffed = pickTarget(true, true)
		if cuffed then
			cuffAction:FireServer("escort", cuffed)
		else
			Toast.show("Get close to a cuffed player.")
		end
	end
end

local function cuffsAvailable(): boolean
	return cuffsOut and player.Character ~= nil
end

Actions.register({
	id = "cuff",
	label = "Cuff (hold)",
	key = "E",
	section = "role",
	order = 50,
	-- Touch and the HUD button hold: press starts the hold, lifting your finger cancels it. The Menu's tap
	-- starts one that runs to the end while the target stays in range.
	run = function()
		beginHold(true)
	end,
	holdBegin = function()
		beginHold(true)
	end,
	holdEnd = function()
		endHold(true)
	end,
	available = cuffsAvailable,
	context = function()
		return if cuffsOut and not escorting and not cuffedNearby() then 60 else nil
	end,
})
Actions.register({
	id = "cuff_hold",
	label = function()
		return if escorting then "Let go" else "Take hold"
	end,
	key = "E",
	section = "role",
	order = 51,
	run = takeOrLetGo,
	available = cuffsAvailable,
	context = function()
		return if cuffsOut and (escorting or cuffedNearby()) then 58 else nil
	end,
})
Actions.register({
	id = "uncuff",
	label = "Uncuff",
	key = "Click",
	section = "role",
	order = 52,
	run = function()
		onUncuff(true)
	end,
	available = cuffsAvailable,
	context = function()
		return if cuffsOut and cuffedNearby() then 50 else nil
	end,
})
Actions.register({
	id = "seat",
	label = "Put in car",
	key = "G",
	section = "role",
	order = 53,
	run = function()
		cuffAction:FireServer("seat")
	end,
	available = cuffsAvailable,
	context = function()
		return if cuffsOut and (escorting or cuffedNearby()) then 54 else nil
	end,
})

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
