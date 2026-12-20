--!strict
-- The Clothing Locker menu (system 6): outfits for your job on the left, the selected one on the right with a
-- preview, description, state and the Equip or Buy button. Opens from the prompt on a locker (WardrobeService
-- makes them). The server decides everything; this only asks and draws. The preview is a clone of your own
-- character with the outfit put on by the same Shared/Outfits code the server uses.
-- Looks like the Jobs menu (TeamMenu) and stacks list over details on phones.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Outfits = require(Shared:WaitForChild("Outfits"))
local UI = require(script.Parent:WaitForChild("UI"))
local locker = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Locker") :: RemoteFunction

local player = Players.LocalPlayer

local ERROR = Color3.fromRGB(255, 120, 110)
local DONE = Color3.fromRGB(120, 220, 130)
local LOCKED = Color3.fromRGB(100, 106, 120)
local CLOSE_DISTANCE = 45 -- studs from the locker before the menu shuts itself

type Lock = { met: boolean, list: { { text: string, met: boolean } } }
type State = {
	entry: string,
	entryName: string,
	ids: { string },
	owned: { [string]: boolean },
	locks: { [string]: Lock },
	equipped: string?,
	last: string?,
	cash: number,
}

local state: State? = nil
local selectedId: string? = nil
local busy = false
local openedAt: BasePart? = nil

-- Frame ---------------------------------------------------------------------------------------

local gui = UI.screen("Locker", 31)
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local backdrop = Instance.new("Frame")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = UI.DARK
backdrop.BackgroundTransparency = 0.25
backdrop.Active = true
backdrop.Visible = false
backdrop.Parent = gui
UI.registerPanel(backdrop)

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.BackgroundColor3 = UI.PANEL
panel.Parent = backdrop
UI.corner(panel, 12)
local padding = Instance.new("UIPadding")
for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
	(padding :: any)[side] = UDim.new(0, 16)
end
padding.Parent = panel

local title = UI.label(panel, "CLOTHING LOCKER", 24, UI.TEXT)
title.Font = Enum.Font.GothamBold
title.Size = UDim2.new(1, -48, 0, 28)
local subtitle = UI.label(panel, "Clothing and gear for your team", 15)
subtitle.Position = UDim2.fromOffset(0, 28)
subtitle.Size = UDim2.new(1, -48, 0, 20)

local closeButton = UI.button(panel, "X", function() end)
closeButton.Name = "Close"
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.fromScale(1, 0)
closeButton.Size = UDim2.fromOffset(36, 36)
closeButton.TextColor3 = UI.MUTED

local function column(name: string): ScrollingFrame
	local frame = Instance.new("ScrollingFrame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.CanvasSize = UDim2.new()
	frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	frame.ScrollingDirection = Enum.ScrollingDirection.Y
	frame.ScrollBarThickness = 4
	frame.ScrollBarImageTransparency = 0.4
	frame.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingRight = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 2)
	pad.Parent = frame
	return frame
end

local left = column("List")
local right = column("Selected")
local HEADER = 60

local function layoutPanel()
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		space = workspace.CurrentCamera.ViewportSize
	end
	local narrow = space.X < 560
	panel.Size = UDim2.fromOffset(math.min(820, space.X - 16), math.min(if narrow then 720 else 580, space.Y - 16))
	if narrow then
		-- Phone: list on top (short), details underneath
		left.Position = UDim2.fromOffset(0, HEADER)
		left.Size = UDim2.new(1, 0, 0.32, -HEADER / 2)
		right.Position = UDim2.new(0, 0, 0.32, HEADER / 2 + 6)
		right.Size = UDim2.new(1, 0, 0.68, -HEADER / 2 - 6)
	else
		left.Position = UDim2.fromOffset(0, HEADER)
		left.Size = UDim2.new(0.42, -8, 1, -HEADER)
		right.Position = UDim2.new(0.42, 8, 0, HEADER)
		right.Size = UDim2.new(0.58, -8, 1, -HEADER)
	end
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPanel)
layoutPanel()

-- Selected item --------------------------------------------------------------------------------

local preview = Instance.new("ViewportFrame")
preview.Name = "Preview"
preview.LayoutOrder = 0
preview.Size = UDim2.new(1, 0, 0, 230)
preview.BackgroundColor3 = UI.DARK
preview.BorderSizePixel = 0
preview.Ambient = Color3.fromRGB(150, 150, 160)
preview.LightColor = Color3.fromRGB(255, 250, 240)
preview.LightDirection = Vector3.new(-0.4, -0.6, 0.8)
preview.Parent = right
UI.corner(preview, 8)
local previewCamera = Instance.new("Camera")
previewCamera.FieldOfView = 28
previewCamera.Parent = preview
preview.CurrentCamera = previewCamera
local previewNote = UI.label(preview, "", 14)
previewNote.AnchorPoint = Vector2.new(0.5, 0.5)
previewNote.Position = UDim2.fromScale(0.5, 0.5)
previewNote.Size = UDim2.new(1, -20, 0, 40)
previewNote.TextXAlignment = Enum.TextXAlignment.Center
previewNote.Visible = false

local nameLabel = UI.label(right, "", 20, UI.TEXT)
nameLabel.Font = Enum.Font.GothamBold
local stateLabel = UI.label(right, "", 15)
stateLabel.RichText = true
local descriptionLabel = UI.label(right, "", 15, UI.TEXT)
local requirementsLabel = UI.label(right, "", 15)
requirementsLabel.RichText = true
local statusLabel = UI.label(right, "", 14, ERROR)
statusLabel.Name = "Status"
statusLabel.Visible = false
statusLabel:GetPropertyChangedSignal("Text"):Connect(function()
	statusLabel.Visible = statusLabel.Text ~= ""
end)
local actionButton = UI.button(right, "Equip", function() end, UI.GOOD)
actionButton.Name = "Action"
actionButton.Size = UDim2.new(1, 0, 0, 44)
actionButton.Font = Enum.Font.GothamBold

-- Preview rig ------------------------------------------------------------------------------------

local previewModel: Model? = nil
local previewSpin = 0

local function clearPreview()
	if previewModel then
		previewModel:Destroy()
		previewModel = nil
	end
end

local function showPreview(outfit: Outfits.Outfit)
	clearPreview()
	local character = player.Character
	if not character then
		previewNote.Text = "Spawn in to see a preview."
		previewNote.Visible = true
		return
	end
	local archivable = character.Archivable
	character.Archivable = true
	local clone = character:Clone()
	character.Archivable = archivable
	if not clone then
		previewNote.Visible = false
		return
	end
	-- Only the look matters: no scripts, sounds or effects from the live character
	for _, d in clone:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("ForceField") or d:IsA("BillboardGui") then
			d:Destroy()
		end
	end
	Outfits.clear(clone)
	local worn = Outfits.apply(clone, outfit)
	previewNote.Text = "No preview for this character."
	previewNote.Visible = not worn
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	clone:PivotTo(CFrame.new(0, 0, 0))
	clone.Parent = preview
	previewModel = clone
	local box, size = clone:GetBoundingBox()
	local center = box.Position
	local distance = math.max(size.Y, size.X) * 1.75 + 2
	previewCamera.CFrame = CFrame.lookAt(center + Vector3.new(0, size.Y * 0.05, -distance), center)
end

RunService.RenderStepped:Connect(function(dt)
	local model = previewModel
	if model and backdrop.Visible then
		previewSpin += dt
		-- Swing a little each way so gear on the back shows too
		model:PivotTo(CFrame.new(0, 0, 0) * CFrame.Angles(0, math.sin(previewSpin * 0.8) * 0.9, 0))
	end
end)

-- List --------------------------------------------------------------------------------------------

type Row = { button: TextButton, info: TextLabel, name: TextLabel, stroke: UIStroke }
local rows: { [string]: Row } = {}

local function stateText(outfit: Outfits.Outfit): (string, Color3)
	local s = state
	if not s then
		return "", UI.MUTED
	end
	local lock = s.locks[outfit.id]
	if lock and not lock.met then
		return "Requirements not met", LOCKED
	end
	if s.equipped == outfit.id then
		return "Equipped", DONE
	end
	if outfit.price <= 0 then
		return if lock then "Unlocked" else "Free", UI.MUTED
	end
	if s.owned[outfit.id] then
		return "Owned", UI.MUTED
	end
	return UI.money(outfit.price), UI.MUTED
end

local draw: () -> ()

local function selectOutfit(id: string)
	selectedId = id
	statusLabel.Text = ""
	right.CanvasPosition = Vector2.zero
	local outfit = Outfits.byId[id]
	if outfit then
		showPreview(outfit)
	end
	draw()
end

local function rebuildList()
	UI.clear(left)
	rows = {}
	local s = state
	if not s then
		return
	end
	if #s.ids == 0 then
		UI.label(left, "Nothing in the locker for this job yet. Your own clothes stay on.", 15)
		return
	end
	local head = UI.label(left, string.upper(s.entryName), 14)
	head.Font = Enum.Font.GothamBold
	for _, id in s.ids do
		local outfit = Outfits.byId[id]
		if not outfit then
			continue
		end
		local button = UI.button(left, "", function()
			selectOutfit(id)
		end)
		button.Name = id
		button.Size = UDim2.new(1, 0, 0, 52)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = UI.ACCENT
		stroke.Thickness = 2
		stroke.Enabled = false
		stroke.Parent = button
		local stripe = Instance.new("Frame")
		stripe.Position = UDim2.fromOffset(6, 8)
		stripe.Size = UDim2.new(0, 5, 1, -16)
		stripe.BackgroundColor3 = outfit.look.shirt
		stripe.BorderSizePixel = 0
		stripe.Parent = button
		UI.corner(stripe, 3)
		local name = UI.label(button, outfit.name, 15, UI.TEXT)
		name.AutomaticSize = Enum.AutomaticSize.None
		name.Position = UDim2.fromOffset(20, 6)
		name.Size = UDim2.new(1, -28, 0, 20)
		name.Font = Enum.Font.GothamMedium
		name.TextWrapped = false
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local info = UI.label(button, "", 14)
		info.AutomaticSize = Enum.AutomaticSize.None
		info.Position = UDim2.fromOffset(20, 26)
		info.Size = UDim2.new(1, -28, 0, 18)
		info.TextWrapped = false
		rows[id] = { button = button, info = info, name = name, stroke = stroke }
	end
end

draw = function()
	local s = state
	for id, row in rows do
		local outfit = Outfits.byId[id]
		local text, color = stateText(outfit)
		row.info.Text = text
		row.info.TextColor3 = color
		local locked = text == "Requirements not met"
		row.name.TextColor3 = if locked then LOCKED else UI.TEXT
		row.stroke.Enabled = id == selectedId
	end
	local outfit = if selectedId then Outfits.byId[selectedId] else nil
	local visible = s ~= nil and outfit ~= nil
	preview.Visible = visible
	nameLabel.Visible = visible
	stateLabel.Visible = visible
	descriptionLabel.Visible = visible
	actionButton.Visible = visible
	if not s or not outfit then
		requirementsLabel.Visible = false
		return
	end
	nameLabel.Text = outfit.name
	descriptionLabel.Text = outfit.description
	local text, color = stateText(outfit)
	local price = if outfit.price > 0 and not s.owned[outfit.id] then `  ·  You have {UI.money(s.cash)}` else ""
	stateLabel.Text = `<font color="#{color:ToHex()}">{text}</font>{price}`

	local lock = s.locks[outfit.id]
	requirementsLabel.Visible = lock ~= nil
	if lock then
		-- Your own progress only. Which of the bars you've cleared, never any numbers
		local lines = {}
		for _, item in lock.list do
			local c = if item.met then DONE else ERROR
			table.insert(lines, `<font color="#{c:ToHex()}">{if item.met then "Done" else "Needed"}: {item.text}</font>`)
		end
		requirementsLabel.Text = table.concat(lines, "\n")
	end

	local label = "Equip"
	local open = true
	if lock and not lock.met then
		label, open = "Requirements not met", false
	elseif s.equipped == outfit.id then
		label = "Take Off"
	elseif outfit.price > 0 and not s.owned[outfit.id] then
		label = `Buy ({UI.money(outfit.price)})`
		open = s.cash >= outfit.price
		if not open then
			label = `Buy ({UI.money(outfit.price)}) - not enough cash`
		end
	end
	actionButton.Text = if busy then "..." else label
	actionButton.Active = open and not busy
	actionButton.AutoButtonColor = open
	actionButton.BackgroundColor3 = if open then (if s.equipped == outfit.id then UI.BAD else UI.GOOD) else UI.DARK
	actionButton.TextColor3 = if open then UI.TEXT else UI.MUTED
end

-- Server calls -------------------------------------------------------------------------------------

local function ask(action: string, arg: string?)
	if busy then
		return
	end
	busy = true
	draw()
	local ok, reply = pcall(function()
		return locker:InvokeServer(action, arg)
	end)
	busy = false
	if not ok or typeof(reply) ~= "table" then
		statusLabel.TextColor3 = ERROR
		statusLabel.Text = "Couldn't reach the server. Try again."
		draw()
		return
	end
	if reply.state then
		state = reply.state
		rebuildList()
		if not selectedId or not Outfits.byId[selectedId] or not table.find((state :: State).ids, selectedId) then
			local s = state :: State
			selectedId = s.equipped or s.last or s.ids[1]
			local outfit = if selectedId then Outfits.byId[selectedId] else nil
			if outfit then
				showPreview(outfit)
			else
				clearPreview()
			end
		end
	end
	statusLabel.TextColor3 = if reply.ok then DONE else ERROR
	statusLabel.Text = reply.message or ""
	draw()
end

actionButton.Activated:Connect(function()
	local s = state
	local id = selectedId
	if busy or not actionButton.Active or not s or not id then
		return
	end
	local outfit = Outfits.byId[id]
	if not outfit then
		return
	end
	if s.equipped == id then
		ask("remove", nil)
	elseif outfit.price > 0 and not s.owned[id] then
		ask("buy", id)
	else
		ask("equip", id)
	end
end)

-- Open and close -----------------------------------------------------------------------------------

local function setOpen(open: boolean, at: BasePart?)
	backdrop.Visible = open
	if open then
		openedAt = at
		statusLabel.Text = ""
		selectedId = nil
		previewNote.Visible = false
		task.spawn(ask, "list", nil)
	else
		openedAt = nil
		clearPreview()
	end
end

closeButton.Activated:Connect(function()
	setOpen(false)
end)

-- Prompts only show for the teams they were made for
local function myTeamId(): string?
	local team = player.Team
	local id = if team then team:GetAttribute("TeamId") else nil
	return if typeof(id) == "string" then id else nil
end

local function updatePrompt(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") then
		return
	end
	local teams = prompt:GetAttribute("LockerTeams")
	local mine = myTeamId()
	local allowed = false
	if typeof(teams) == "string" and mine then
		for id in string.gmatch(teams, "[^,]+") do
			if id == mine then
				allowed = true
			end
		end
	end
	prompt.Enabled = allowed
end

local function updateAllPrompts()
	for _, prompt in CollectionService:GetTagged("LockerPrompt") do
		updatePrompt(prompt)
	end
end
CollectionService:GetInstanceAddedSignal("LockerPrompt"):Connect(function(prompt)
	task.defer(updatePrompt, prompt)
end)
player:GetPropertyChangedSignal("Team"):Connect(updateAllPrompts)
updateAllPrompts()

ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who ~= player or not CollectionService:HasTag(prompt, "LockerPrompt") then
		return
	end
	local parent = prompt.Parent
	setOpen(true, if parent and parent:IsA("BasePart") then parent else nil)
end)

-- Walking away, dying or changing jobs shuts it
task.spawn(function()
	while true do
		task.wait(0.5)
		if backdrop.Visible then
			local at = openedAt
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not root or not root:IsA("BasePart") or (at and (root.Position - at.Position).Magnitude > CLOSE_DISTANCE + at.Size.Magnitude / 2) then
				setOpen(false)
			end
		end
	end
end)
player.CharacterAdded:Connect(function()
	setOpen(false)
end)
