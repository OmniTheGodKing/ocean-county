--!strict
-- Vehicle dealer window (system 7): tabs Browse, Purchase, Spawn. Vehicle list, package picker, light option
-- checkboxes and a live ViewportFrame preview that turns slowly (drag to turn it yourself).
-- V and the Vehicles button toggle it (VehicleController fires ToggleDealer); the Greenville Motors desk opens it on
-- Purchase (OpenMenu "Dealership"); the pad prompt opens it on Spawn (OpenMenu "Dealer", "Spawn").
-- The server checks everything (DealerService). Prices and ownership here are just for show.
--
-- The preview uses the code-built stand-in body from Shared/VehiclePackages, the same builder the server uses, with
-- every part anchored and no physics. Blender mesh cars can't be previewed until the meshes are somewhere clients can
-- reach; until then they preview as the stand-in.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local VehiclePackages = require(Shared:WaitForChild("VehiclePackages"))
local Vehicles = require(Shared:WaitForChild("Vehicles"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local dealer = remotes:WaitForChild("Dealer") :: RemoteFunction
local openMenu = remotes:WaitForChild("OpenMenu") :: RemoteEvent

local player = Players.LocalPlayer

type Tab = "Browse" | "Purchase" | "Spawn"
type Draft = { package: string, lights: { [string]: boolean } }

local TABS: { Tab } = { "Browse", "Purchase", "Spawn" }
local GOLD = "#e6c35a"

local tab: Tab = "Browse"
local data: any = nil -- last list reply
local selectedId: string? = nil
local drafts: { [string]: Draft } = {} -- what is ticked on screen, per vehicle
local message = ""
local messageOk = true
local busy = false

-- Frame --------------------------------------------------------------------------------------

local gui = UI.screen("Dealer", 24)
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.BackgroundColor3 = UI.PANEL
panel.Active = true
panel.Visible = false
panel.Parent = gui
UI.corner(panel, 12)
local pad = Instance.new("UIPadding")
for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
	(pad :: any)[side] = UDim.new(0, 12)
end
pad.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -150, 0, 28)
title.BackgroundTransparency = 1
title.Text = "Vehicle Dealer"
title.TextColor3 = UI.TEXT
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = panel

local cashLabel = Instance.new("TextLabel")
cashLabel.AnchorPoint = Vector2.new(1, 0)
cashLabel.Position = UDim2.new(1, -44, 0, 0)
cashLabel.Size = UDim2.fromOffset(100, 28)
cashLabel.BackgroundTransparency = 1
cashLabel.Text = ""
cashLabel.TextColor3 = UI.GOOD
cashLabel.Font = Enum.Font.GothamBold
cashLabel.TextSize = 15
cashLabel.TextXAlignment = Enum.TextXAlignment.Right
cashLabel.Parent = panel

local closeButton = Instance.new("TextButton")
closeButton.Name = "Close"
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.fromScale(1, 0)
closeButton.Size = UDim2.fromOffset(36, 28)
closeButton.BackgroundColor3 = UI.DARK
closeButton.Text = "X"
closeButton.TextColor3 = UI.MUTED
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 14
closeButton.Parent = panel
UI.corner(closeButton, 6)

local tabRow = Instance.new("Frame")
tabRow.Position = UDim2.fromOffset(0, 34)
tabRow.Size = UDim2.new(1, 0, 0, 36)
tabRow.BackgroundTransparency = 1
tabRow.Parent = panel
local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 6)
tabLayout.Parent = tabRow
local tabButtons: { [string]: TextButton } = {}

local function scroller(name: string): ScrollingFrame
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
	local p = Instance.new("UIPadding")
	p.PaddingRight = UDim.new(0, 8)
	p.PaddingLeft = UDim.new(0, 2)
	p.Parent = frame
	return frame
end

local listFrame = scroller("List")
local detail = scroller("Details")

local previewHolder = Instance.new("Frame")
previewHolder.Name = "Preview"
previewHolder.BackgroundColor3 = UI.DARK
previewHolder.BorderSizePixel = 0
previewHolder.ClipsDescendants = true
previewHolder.Parent = panel
UI.corner(previewHolder, 8)

local viewport = Instance.new("ViewportFrame")
viewport.Size = UDim2.fromScale(1, 1)
viewport.BackgroundTransparency = 1
viewport.Ambient = Color3.fromRGB(150, 150, 160)
viewport.LightColor = Color3.fromRGB(255, 244, 230)
viewport.LightDirection = Vector3.new(-1, -1.5, -0.6)
viewport.Parent = previewHolder
local camera = Instance.new("Camera")
camera.FieldOfView = 40
camera.Parent = viewport
viewport.CurrentCamera = camera

local hint = Instance.new("TextLabel")
hint.AnchorPoint = Vector2.new(0.5, 1)
hint.Position = UDim2.fromScale(0.5, 1)
hint.Size = UDim2.new(1, 0, 0, 16)
hint.BackgroundTransparency = 1
hint.Text = "Drag to turn"
hint.TextColor3 = UI.MUTED
hint.Font = Enum.Font.Gotham
hint.TextSize = 12
hint.Parent = previewHolder

local HEADER = 76

local function layoutPanel()
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		local cam = workspace.CurrentCamera :: Camera?
		space = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	end
	local narrow = space.X < 600
	panel.Size = UDim2.fromOffset(math.min(860, space.X - 12), math.min(if narrow then 700 else 580, space.Y - 12))
	if narrow then
		-- Phone: list on top, then preview, then the details
		listFrame.Position = UDim2.fromOffset(0, HEADER)
		listFrame.Size = UDim2.new(1, 0, 0.26, 0)
		previewHolder.Position = UDim2.new(0, 0, 0.26, HEADER + 6)
		previewHolder.Size = UDim2.new(1, 0, 0.24, -6)
		detail.Position = UDim2.new(0, 0, 0.5, HEADER + 6)
		detail.Size = UDim2.new(1, 0, 0.5, -HEADER - 6)
	else
		listFrame.Position = UDim2.fromOffset(0, HEADER)
		listFrame.Size = UDim2.new(0.38, -6, 1, -HEADER)
		previewHolder.Position = UDim2.new(0.38, 6, 0, HEADER)
		previewHolder.Size = UDim2.new(0.62, -6, 0.42, 0)
		detail.Position = UDim2.new(0.38, 6, 0.42, HEADER + 6)
		detail.Size = UDim2.new(0.62, -6, 0.58, -HEADER - 6)
	end
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPanel)
layoutPanel()

-- Preview ------------------------------------------------------------------------------------

local previewModel: Model? = nil
local previewCenter = Vector3.zero
local previewDistance = 40
local previewHeight = 6
local yaw = math.pi + 0.6
local dragging = false
local lastDragX = 0

local function showPreview(config: Vehicles.VehicleConfig, draft: Draft)
	if previewModel then
		previewModel:Destroy()
		previewModel = nil
	end
	-- Every package is previewable (you can look before you buy); the server decides what you can use
	local id, opts = VehiclePackages.sanitize(config, { package = draft.package, lights = draft.lights }, function()
		return true
	end)
	local look = VehiclePackages.resolve(config, id)
	local effective = VehiclePackages.effective(config, look)
	local model = Instance.new("Model")
	VehiclePackages.buildBody(model, function(part: Part, _collides: boolean)
		part.Anchored = true -- no physics in the preview
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		-- Show the light groups that exist, lit, so the options are visible
		local on = part:GetAttribute("OnColor")
		if typeof(on) == "Color3" then
			part.Color = on
			part.Material = Enum.Material.Neon
			part.Transparency = 0
		end
	end, CFrame.new(), effective, VehiclePackages.SHAPES[config.body], look, opts, true)
	model.Parent = viewport
	previewModel = model
	local cf, size = model:GetBoundingBox()
	previewCenter = cf.Position
	previewDistance = size.Magnitude * 0.95
	previewHeight = size.Y * 0.35
end

RunService.RenderStepped:Connect(function(dt: number)
	if not panel.Visible or not previewModel then
		return
	end
	if not dragging then
		yaw += dt * 0.35 -- slow turn
	end
	local offset = CFrame.Angles(0, yaw, 0) * Vector3.new(0, previewHeight, previewDistance)
	camera.CFrame = CFrame.lookAt(previewCenter + offset, previewCenter)
end)

previewHolder.InputBegan:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		lastDragX = input.Position.X
	end
end)
UserInputService.InputChanged:Connect(function(input: InputObject)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		yaw -= (input.Position.X - lastDragX) * 0.01
		lastDragX = input.Position.X
	end
end)
UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

-- Server calls -------------------------------------------------------------------------------

local render: () -> ()

local function call(...: any): any
	if busy then
		return nil
	end
	busy = true
	local args = { ... }
	local ok, result = pcall(function()
		return dealer:InvokeServer(table.unpack(args))
	end)
	busy = false
	return if ok then result else nil
end

local function refresh()
	local result = call("list")
	if typeof(result) == "table" and result.ok == true then
		data = result
		for _, v in result.vehicles do
			if not drafts[v.id] then
				drafts[v.id] = { package = v.package, lights = { grille = v.lights.grille, side = v.lights.side, dash = v.lights.dash } }
			end
		end
	elseif typeof(result) == "table" and typeof(result.message) == "string" then
		message, messageOk = result.message, false
	end
end

-- Runs a server action, shows what it said, then reloads the list
local function act(...: any)
	local result = call(...)
	if typeof(result) == "table" and typeof(result.message) == "string" then
		message = result.message
		messageOk = result.ok == true
	else
		message, messageOk = "Couldn't reach the dealer. Try again.", false
	end
	refresh()
	render()
end

-- Rendering ----------------------------------------------------------------------------------

local function vehicleById(id: string?): any
	if not data or not id then
		return nil
	end
	for _, v in data.vehicles do
		if v.id == id then
			return v
		end
	end
	return nil
end

local function stateText(v: any): string
	if v.owned then
		return if v.price > 0 then "Owned" else "Free"
	end
	return UI.money(v.price)
end

-- Does this vehicle belong on the current tab's list?
local function listed(v: any): boolean
	if tab == "Spawn" then
		return v.owned
	elseif tab == "Purchase" then
		if not v.owned then
			return true
		end
		for _, p in v.packages do
			if not p.owned then
				return true
			end
		end
		return false
	end
	return true
end

local function checkbox(parent: Instance, text: string, value: boolean, callback: (boolean) -> ())
	local b = UI.button(parent, "", function()
		callback(not value)
	end, UI.DARK)
	b.Text = ""
	local box = Instance.new("Frame")
	box.AnchorPoint = Vector2.new(0, 0.5)
	box.Position = UDim2.new(0, 10, 0.5, 0)
	box.Size = UDim2.fromOffset(22, 22)
	box.BackgroundColor3 = if value then UI.GOOD else UI.PANEL
	box.Parent = b
	UI.corner(box, 4)
	local mark = Instance.new("TextLabel")
	mark.Size = UDim2.fromScale(1, 1)
	mark.BackgroundTransparency = 1
	mark.Text = if value then "X" else ""
	mark.TextColor3 = UI.TEXT
	mark.Font = Enum.Font.GothamBold
	mark.TextSize = 14
	mark.Parent = box
	local label = Instance.new("TextLabel")
	label.Position = UDim2.fromOffset(42, 0)
	label.Size = UDim2.new(1, -46, 1, 0)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = UI.TEXT
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 15
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = b
end

local function renderDetails(v: any)
	UI.clear(detail)
	local draft = drafts[v.id]
	local config = Vehicles.byId[v.id]
	showPreview(config, draft)

	local nameLabel = UI.label(detail, v.name, 18, UI.TEXT)
	nameLabel.Font = Enum.Font.GothamBold
	if typeof(v.role) == "string" then
		UI.label(detail, v.role, 14)
	end
	local state = UI.label(detail, "", 14)
	state.RichText = true
	state.Text = if v.owned then (if v.price > 0 then "You own this." else "Free to use.") else `Price <font color="{GOLD}">{UI.money(v.price)}</font>`

	UI.label(detail, if v.lightbar then "Livery" else "Package", 15, UI.TEXT)
	local picked: any = nil
	for _, p in v.packages do
		if p.id == draft.package then
			picked = p
		end
		local cost = if p.price <= 0 then "Free" elseif p.owned then "Owned" else UI.money(p.price)
		UI.button(detail, `{p.name}  ·  {cost}`, function()
			draft.package = p.id
			render()
		end, if p.id == draft.package then UI.ACCENT else UI.DARK)
	end
	if picked then
		UI.label(detail, picked.blurb, 13)
	end

	if v.lightbar then
		UI.label(detail, "Light options (off means the parts aren't on the car)", 14, UI.TEXT)
		for _, option in VehiclePackages.OPTIONS do
			checkbox(detail, option.name, draft.lights[option.id] ~= false, function(on: boolean)
				draft.lights[option.id] = on
				render()
			end)
		end
		UI.label(detail, "Your siren, horn and L key work whatever you pick here.", 13)
	end

	if message ~= "" then
		UI.label(detail, message, 14, if messageOk then UI.GOOD else UI.BAD)
	end

	-- The one action for this tab
	local packageOwned = picked ~= nil and picked.owned
	if tab == "Browse" then
		if v.owned and packageOwned then
			UI.button(detail, "Save as my setup", function()
				act("setup", v.id, draft.package, draft.lights)
			end, UI.ACCENT)
		else
			UI.label(detail, "Preview only. Buy it on the Purchase tab.", 13)
		end
	elseif tab == "Purchase" then
		if not v.owned then
			UI.button(detail, `Buy vehicle ({UI.money(v.price)})`, function()
				act("buy", v.id)
			end, UI.GOOD)
		elseif picked and not picked.owned then
			UI.button(detail, `Buy package ({UI.money(picked.price)})`, function()
				act("buypackage", v.id, draft.package)
			end, UI.GOOD)
		else
			UI.label(detail, "You own everything you have picked.", 13)
		end
		if not data.atDealer then
			UI.label(detail, "Purchases are made at Greenville Motors.", 13)
		end
	else
		local ready = v.owned and packageOwned and data.atPad
		local spawnButton = UI.button(detail, if data.usesDesk then "Take it out" else "Spawn Vehicle", function()
			if ready then
				act("spawn", v.id, draft.package, draft.lights)
				if messageOk then
					panel.Visible = false
				end
			end
		end, if ready then UI.GOOD else UI.DARK)
		if not ready then
			spawnButton.TextColor3 = UI.MUTED
		end
		if not data.atPad then
			UI.label(detail, if data.usesDesk then "Talk to the fleet officer at your station to take one out. You can still browse and set up anywhere." else "Spawning needs one of your vehicle pads. You can still browse and set up anywhere.", 13)
		elseif not packageOwned then
			UI.label(detail, "Buy that package first.", 13)
		end
		UI.button(detail, "Garage tools (keys, fines, tow, recover)", function()
			panel.Visible = false
			local vehiclesGui = player:WaitForChild("PlayerGui"):FindFirstChild("Vehicles")
			local garage = vehiclesGui and vehiclesGui:FindFirstChild("OpenGarage")
			if garage and garage:IsA("BindableEvent") then
				garage:Fire()
			end
		end)
	end
end

function render()
	if not data then
		return
	end
	title.Text = if data.usesDesk then "Fleet Vehicles" else "Vehicle Dealer"
	cashLabel.Text = UI.money(data.cash)
	for _, name in TABS do
		tabButtons[name].BackgroundColor3 = if name == tab then UI.ACCENT else UI.DARK
	end

	UI.clear(listFrame)
	local first: any = nil
	local found = false
	for _, v in data.vehicles do
		if not listed(v) then
			continue
		end
		first = first or v
		found = found or v.id == selectedId
		local button = UI.button(listFrame, "", function()
			selectedId = v.id
			message = ""
			render()
		end, if v.id == selectedId then UI.ACCENT else UI.DARK)
		button.RichText = true
		button.TextXAlignment = Enum.TextXAlignment.Left
		local color = if v.owned then "#78dc82" else GOLD
		button.Text = `  {v.name}   <font color="{color}">{stateText(v)}</font>`
	end
	if not found then
		selectedId = if first then first.id else nil
		if first then
			render() -- paint the list again with the selection marked
			return
		end
	end
	local v = vehicleById(selectedId)
	if v then
		renderDetails(v)
	else
		UI.clear(detail)
		UI.label(detail, if tab == "Spawn" then "You don't have a vehicle to spawn yet. Buy one on the Purchase tab." else "Nothing to show here.", 14)
	end
end

local function openTab(name: Tab)
	tab = name
	message = ""
	render()
end

for _, name in TABS do
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0.333, -4, 1, 0)
	b.BackgroundColor3 = UI.DARK
	b.Text = name
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 15
	b.Parent = tabRow
	UI.corner(b, 6)
	b.Activated:Connect(function()
		openTab(name :: Tab)
	end)
	tabButtons[name] = b
end

local function open(name: Tab)
	tab = name
	message = ""
	panel.Visible = true
	refresh()
	render()
end

closeButton.Activated:Connect(function()
	panel.Visible = false
end)

openMenu.OnClientEvent:Connect(function(name: unknown, arg: unknown)
	if name == "Dealership" then
		open("Purchase")
	elseif name == "Dealer" then
		local wanted: Tab = "Spawn"
		if arg == "Browse" or arg == "Purchase" then
			wanted = arg :: Tab
		end
		open(wanted)
	end
end)

task.spawn(function()
	local vehiclesGui = player:WaitForChild("PlayerGui"):WaitForChild("Vehicles")
	local toggle = vehiclesGui:WaitForChild("ToggleDealer") :: BindableEvent
	toggle.Event:Connect(function()
		if panel.Visible then
			panel.Visible = false
		else
			open("Browse") -- V opens it anywhere; the Spawn tab says if you need a pad
		end
	end)
end)
