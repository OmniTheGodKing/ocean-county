--!strict
-- The Store menu: items on the left (with a Firearm / Equipment chip), the selected item on the right with a 3D preview of
-- the same model you hold, flavor text, live price and a Purchase or Take button. Opens from the counter prompt.
-- The server decides everything (StoreService); prices and reasons here are what it last told us.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StoreItems = require(Shared:WaitForChild("StoreItems"))
local Money = require(script.Parent:WaitForChild("Money"))
local UI = require(script.Parent:WaitForChild("UI"))
local storeRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Store") :: RemoteFunction
local openMenu = ReplicatedStorage.Remotes:WaitForChild("OpenMenu") :: RemoteEvent

local player = Players.LocalPlayer

type Entry = { id: string, price: number, state: string, can: boolean, reason: string? }

local FIREARM = Color3.fromRGB(170, 60, 60)
local EQUIPMENT = Color3.fromRGB(50, 110, 190)
local ERROR = Color3.fromRGB(255, 120, 110)
local GOOD_TEXT = Color3.fromRGB(120, 220, 130)

local entries: { [string]: Entry } = {}
local selected: StoreItems.Item = StoreItems.list[1]
local near = false
local busy = false
local message = ""

-- Frame ----------------------------------------------------------------------------------

local gui = UI.screen("StoreMenu", 31)
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = UI.DARK
backdrop.BackgroundTransparency = 0.25
backdrop.Active = true
backdrop.Visible = false
backdrop.Parent = gui
UI.registerPanel(backdrop)

local panel = Instance.new("Frame")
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

local title = UI.label(panel, "STORE", 24, UI.TEXT)
title.Font = Enum.Font.GothamBold
title.Size = UDim2.new(1, -48, 0, 28)
local cashLabel = UI.label(panel, "", 15)
cashLabel.Position = UDim2.fromOffset(0, 28)
cashLabel.Size = UDim2.new(1, -48, 0, 20)

local closeButton = UI.button(panel, "X", function() end)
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

-- Side by side normally; list above details on a phone or a narrow window
local function layoutPanel()
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		space = workspace.CurrentCamera.ViewportSize
	end
	local narrow = space.X < 560
	panel.Size = UDim2.fromOffset(math.min(820, space.X - 16), math.min(if narrow then 720 else 580, space.Y - 16))
	if narrow then
		left.Position = UDim2.fromOffset(0, HEADER)
		left.Size = UDim2.new(1, 0, 0.38, -HEADER / 2)
		right.Position = UDim2.new(0, 0, 0.38, HEADER / 2 + 6)
		right.Size = UDim2.new(1, 0, 0.62, -HEADER / 2 - 6)
	else
		left.Position = UDim2.fromOffset(0, HEADER)
		left.Size = UDim2.new(0.42, -8, 1, -HEADER)
		right.Position = UDim2.new(0.42, 8, 0, HEADER)
		right.Size = UDim2.new(0.58, -8, 1, -HEADER)
	end
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPanel)
layoutPanel()

-- Selected item ------------------------------------------------------------------------------

local function chip(parent: Instance, tier: string): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = 0
	l.Size = UDim2.fromOffset(0, 18)
	l.AutomaticSize = Enum.AutomaticSize.X
	l.BackgroundColor3 = if tier == "Firearm" then FIREARM else EQUIPMENT
	l.Text = string.upper(tier)
	l.TextColor3 = UI.TEXT
	l.Font = Enum.Font.GothamBold
	l.TextSize = 12
	l.Parent = parent
	UI.corner(l, 4)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.Parent = l
	return l
end

local nameLabel = UI.label(right, "", 20, UI.TEXT)
nameLabel.Font = Enum.Font.GothamBold
local chipHolder = Instance.new("Frame")
chipHolder.LayoutOrder = nameLabel.LayoutOrder + 1
chipHolder.Size = UDim2.new(1, 0, 0, 20)
chipHolder.BackgroundTransparency = 1
chipHolder.Parent = right
local tierChip = chip(chipHolder, "Firearm")

local viewport = Instance.new("ViewportFrame")
viewport.LayoutOrder = chipHolder.LayoutOrder + 1
viewport.Size = UDim2.new(1, 0, 0, 170)
viewport.BackgroundColor3 = UI.DARK
viewport.Ambient = Color3.fromRGB(140, 140, 150)
viewport.LightColor = Color3.fromRGB(255, 250, 240)
viewport.LightDirection = Vector3.new(-1, -1.2, -0.6)
viewport.Parent = right
UI.corner(viewport, 8)
local camera = Instance.new("Camera")
camera.FieldOfView = 30
viewport.CurrentCamera = camera
camera.Parent = viewport

local blurbLabel = UI.label(right, "", 15, UI.TEXT)
local statsLabel = UI.label(right, "", 14)
local statusLabel = UI.label(right, "", 14, ERROR)
statusLabel.Visible = false
statusLabel:GetPropertyChangedSignal("Text"):Connect(function()
	statusLabel.Visible = statusLabel.Text ~= ""
end)
local actionButton = UI.button(right, "Purchase", function() end, UI.GOOD)
actionButton.Size = UDim2.new(1, 0, 0, 44)
actionButton.Font = Enum.Font.GothamBold

-- Preview: the same builder the held model uses, turning slowly
local previewModel: Model? = nil
local previewCenter = Vector3.zero
local previewDistance = 6

local function setPreview(itemId: string)
	if previewModel then
		previewModel:Destroy()
	end
	local model = StoreItems.build(itemId)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		elseif d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("ParticleEmitter") then
			(d :: any).Enabled = false
		end
	end
	model.Parent = viewport
	previewModel = model
	local cf, size = model:GetBoundingBox()
	previewCenter = cf.Position
	previewDistance = size.Magnitude * 1.05 + 1
end

RunService.RenderStepped:Connect(function()
	if backdrop.Visible and previewModel then
		local a = math.sin(os.clock() * 0.6) * 0.9 + 0.5
		local offset = Vector3.new(math.cos(a), 0.22, math.sin(a)) * previewDistance
		camera.CFrame = CFrame.lookAt(previewCenter + offset, previewCenter)
	end
end)

-- List ------------------------------------------------------------------------------------------

type Row = { button: TextButton, info: TextLabel, stroke: UIStroke }
local rows: { [string]: Row } = {}
local draw: () -> ()

local function priceText(entry: Entry?, item: StoreItems.Item): string
	if not entry then
		return ""
	end
	if entry.state == "owned" then
		return "Owned"
	elseif entry.state == "take" then
		return "Free"
	end
	return UI.money(entry.price)
end

local function selectItem(item: StoreItems.Item)
	selected = item
	message = ""
	right.CanvasPosition = Vector2.zero
	setPreview(item.id)
	draw()
end

local function addRow(item: StoreItems.Item)
	local button = UI.button(left, "", function()
		selectItem(item)
	end)
	button.LayoutOrder = item.order
	button.Name = item.id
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
	stripe.BackgroundColor3 = if item.tier == "Firearm" then FIREARM else EQUIPMENT
	stripe.BorderSizePixel = 0
	stripe.Parent = button
	UI.corner(stripe, 3)
	local name = UI.label(button, item.name, 15, UI.TEXT)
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
	rows[item.id] = { button = button, info = info, stroke = stroke }
end

for _, item in StoreItems.list do
	addRow(item)
end

draw = function()
	cashLabel.Text = `You have {UI.money(Money.getMoney())}`
	for _, item in StoreItems.list do
		local row = rows[item.id]
		local entry = entries[item.id]
		row.button.Visible = entry ~= nil
		row.info.Text = `{item.tier} · {priceText(entry, item)}`
		row.stroke.Enabled = item == selected
	end

	local entry = entries[selected.id]
	nameLabel.Text = selected.name
	tierChip.Text = string.upper(selected.tier)
	tierChip.BackgroundColor3 = if selected.tier == "Firearm" then FIREARM else EQUIPMENT
	blurbLabel.Text = selected.blurb
	local stats = selected.stats
	if stats then
		local pellets = if stats.pellets > 1 then ` · {stats.pellets} pellets` else ""
		statsLabel.Text = `Damage {stats.damage}{pellets} · Magazine {stats.magazine} · Reload {stats.reload}s · Range {stats.range} studs · Semi-auto`
	elseif selected.place then
		statsLabel.Text = "Click to place, R to turn. Pick it up with F."
	else
		statsLabel.Text = ""
	end
	statsLabel.Visible = statsLabel.Text ~= ""

	local text, open, why = "Unavailable", false, nil :: string?
	if entry then
		if entry.state == "owned" then
			text = "Owned"
		elseif entry.state == "buy" and entry.price > 0 then
			text = `Purchase ({UI.money(entry.price)})`
		else
			text = "Take"
		end
		open = entry.can and not busy
		why = entry.reason
	end
	if busy then
		text = "Working..."
	end
	actionButton.Text = text
	actionButton.Active = open
	actionButton.AutoButtonColor = open
	actionButton.BackgroundColor3 = if open then UI.GOOD else UI.DARK
	actionButton.TextColor3 = if open then UI.TEXT else UI.MUTED
	if message ~= "" then
		statusLabel.Text = message
		statusLabel.TextColor3 = GOOD_TEXT
	else
		statusLabel.Text = if why then why else if not near and entry then "Go to a counter to buy." else ""
		statusLabel.TextColor3 = ERROR
	end
end

-- Server talk --------------------------------------------------------------------------------------

local function refresh()
	local ok, result = pcall(function()
		return storeRemote:InvokeServer("list")
	end)
	if not ok or typeof(result) ~= "table" then
		return
	end
	entries = {}
	for _, e in result.items do
		entries[e.id] = e
	end
	near = result.near == true
	if not entries[selected.id] then
		for _, item in StoreItems.list do
			if entries[item.id] then
				selected = item
				setPreview(item.id)
				break
			end
		end
	end
	draw()
end

actionButton.Activated:Connect(function()
	local entry = entries[selected.id]
	if busy or not entry or not entry.can then
		return
	end
	busy = true
	draw()
	local mode = if entry.state == "take" or entry.price == 0 then "take" else "buy"
	local ok, result = pcall(function()
		return storeRemote:InvokeServer(mode, selected.id)
	end)
	busy = false
	message = if ok and typeof(result) == "table" then tostring(result.message) else "Couldn't reach the server. Try again."
	refresh()
	if ok and typeof(result) == "table" and result.ok ~= true then
		statusLabel.Text = message
		statusLabel.TextColor3 = ERROR
		message = ""
	end
end)

local function setOpen(open: boolean)
	local was = backdrop.Visible
	backdrop.Visible = open
	if open and not was then
		message = ""
		setPreview(selected.id)
		task.spawn(refresh)
	end
end

closeButton.Activated:Connect(function()
	setOpen(false)
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	if prompt:GetAttribute("StorePrompt") then
		setOpen(true)
	end
end)

-- "Select Weapons" on a vehicle pad
openMenu.OnClientEvent:Connect(function(name: unknown)
	if name == "Store" then
		setOpen(true)
	end
end)

player.CharacterAdded:Connect(function()
	setOpen(false)
end)
player:GetAttributeChangedSignal("Cash"):Connect(function()
	if backdrop.Visible then
		draw()
	end
end)

-- Keep prices, ownership and the counter check live while it's open
task.spawn(function()
	while true do
		task.wait(1.5)
		if backdrop.Visible then
			refresh()
			if not near then
				setOpen(false) -- walked away from the counter
			end
		end
	end
end)
