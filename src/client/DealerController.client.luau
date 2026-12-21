--!strict
-- Vehicle dealer window (system 7): tabs Browse, Purchase, Spawn, but only when there is something to buy (a fleet
-- desk where every car is free is one list, a big preview, a livery picker and Take it out). Vehicle list, livery picker, light option
-- checkboxes and a live ViewportFrame preview that turns slowly (drag to turn it yourself).
-- V and the Vehicles button toggle it (VehicleController fires ToggleDealer); the Greenville Motors desk opens it on
-- Purchase (OpenMenu "Dealership"); the pad prompt opens it on Spawn (OpenMenu "Dealer", "Spawn").
-- The server checks everything (DealerService). Prices and ownership here are just for show.
--
-- The preview shows the real mesh car. Those models only exist on the server (ServerStorage.VehicleModels), so for a
-- vehicle with a model this asks the server (DealerPreview remote, one request per pick, debounced). The server dresses
-- ONE static copy in this player's PlayerGui; once every part has arrived it is cloned into the ViewportFrame and the
-- server copy is closed. While that loads, and if it fails or the vehicle has no mesh, the code-built stand-in from
-- Shared/VehiclePackages shows (anchored, no physics). Replies for a car you already flipped past are ignored.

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
UI.registerPanel(panel)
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
closeButton.Size = UDim2.fromOffset(UI.TOUCH_MIN, 32)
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

-- The one action for the selected vehicle (Take it out, Buy, Save) is pinned here, outside the scrolling details
local footer = Instance.new("Frame")
footer.Name = "Footer"
footer.AnchorPoint = Vector2.new(0, 1)
footer.BackgroundTransparency = 1
footer.Visible = false
footer.Parent = panel
local footerLayout = Instance.new("UIListLayout")
footerLayout.SortOrder = Enum.SortOrder.LayoutOrder
footerLayout.Padding = UDim.new(0, 6)
footerLayout.Parent = footer
local FOOTER_HEIGHT = UI.TOUCH_MIN + 4
local footerHeight = 0
local layoutPanel: () -> ()

local previewHolder = Instance.new("Frame")
previewHolder.Name = "Preview"
previewHolder.BackgroundColor3 = Color3.new(1, 1, 1) -- the gradient below sets the colors
previewHolder.BorderSizePixel = 0
previewHolder.ClipsDescendants = true
previewHolder.Parent = panel
UI.corner(previewHolder, 8)
local backdrop = Instance.new("UIGradient") -- a soft studio backdrop: lighter at the top, dark at the floor
backdrop.Rotation = 90
backdrop.Color = ColorSequence.new(Color3.fromRGB(126, 138, 160), Color3.fromRGB(58, 66, 82))
backdrop.Parent = previewHolder

local viewport = Instance.new("ViewportFrame")
viewport.Size = UDim2.fromScale(1, 1)
viewport.BackgroundTransparency = 1
viewport.Ambient = Color3.fromRGB(172, 177, 190)
viewport.LightColor = Color3.fromRGB(255, 246, 232)
viewport.LightDirection = Vector3.new(-1, -1.5, -0.6) -- turned with the camera every frame (key light from above left)
viewport.Parent = previewHolder
local camera = Instance.new("Camera")
camera.FieldOfView = 24
camera.Parent = viewport
viewport.CurrentCamera = camera

local hint = Instance.new("TextLabel")
hint.AnchorPoint = Vector2.new(0.5, 1)
hint.Position = UDim2.new(0.5, 0, 1, -2)
hint.Size = UDim2.new(1, -12, 0, 18)
hint.BackgroundTransparency = 1
hint.Text = "Drag to turn"
hint.TextColor3 = UI.MUTED
hint.TextTransparency = 0.25
hint.Font = Enum.Font.Gotham
hint.TextSize = 13
hint.Parent = previewHolder

local HEADER_TABS = 76 -- title row plus the tab row
local HEADER_PLAIN = 44 -- title row only (nothing to buy, so no tabs)
local header = HEADER_TABS

function layoutPanel()
	local footerSpace = if footerHeight > 0 then footerHeight + 6 else 0
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		local cam = workspace.CurrentCamera :: Camera?
		space = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	end
	local narrow = space.X < 600
	panel.Size = UDim2.fromOffset(math.min(860, space.X - 12), math.min(if narrow then 700 else 580, space.Y - 12))
	if narrow then
		-- Phone: list on top, then preview, then the details
		listFrame.Position = UDim2.fromOffset(0, header)
		listFrame.Size = UDim2.new(1, 0, 0.22, 0)
		previewHolder.Position = UDim2.new(0, 0, 0.22, header + 6)
		previewHolder.Size = UDim2.new(1, 0, 0.3, -6)
		detail.Position = UDim2.new(0, 0, 0.52, header + 6)
		detail.Size = UDim2.new(1, 0, 0.48, -header - 6 - footerSpace)
		footer.AnchorPoint = Vector2.new(0, 1)
		footer.Position = UDim2.fromScale(0, 1)
		footer.Size = UDim2.new(1, 0, 0, footerHeight)
	else
		listFrame.Position = UDim2.fromOffset(0, header)
		listFrame.Size = UDim2.new(0.38, -6, 1, -header)
		previewHolder.Position = UDim2.new(0.38, 6, 0, header)
		previewHolder.Size = UDim2.new(0.62, -6, 0.5, 0)
		detail.Position = UDim2.new(0.38, 6, 0.5, header + 6)
		detail.Size = UDim2.new(0.62, -6, 0.5, -header - 6 - footerSpace)
		footer.Position = UDim2.fromScale(1, 1)
		footer.AnchorPoint = Vector2.new(1, 1)
		footer.Size = UDim2.new(0.62, -6, 0, footerHeight)
	end
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPanel)
layoutPanel()

-- Preview ------------------------------------------------------------------------------------

local TURN_SPEED = 0.35 -- radians a second while nobody is dragging
local RESUME_TURN = 1.5 -- seconds after letting go before the slow turn starts again
local DEBOUNCE = 0.25 -- seconds a pick has to stay put before the server is asked for the real model
local ARRIVE_TIMEOUT = 10 -- seconds to wait for every part of the server copy to arrive

local subject: Model? = nil -- what the viewport shows: the stand-in or the real car
local stand: Part? = nil -- round floor under the car
local previewCenter = Vector3.zero
local previewSize = Vector3.new(10, 5, 20)
local yaw = math.pi + 0.6
local pitch = 0.2
local dragging = false
local dragInput: InputObject? = nil
local lastDrag = Vector2.zero
local lastTouch = 0
local shownKey: string? = nil -- which pick the viewport is showing or loading
local requestId = 0 -- bumped on every pick and on close; older replies are dropped
local asked = false -- the server may be holding a copy for us
local previewRemote: RemoteFunction? = nil

task.spawn(function()
	previewRemote = remotes:WaitForChild("DealerPreview", 30) :: RemoteFunction?
end)

local function clearViewport()
	if subject then
		subject:Destroy()
		subject = nil
	end
end

-- Puts a car in the viewport and frames it from its own bounds
local function setSubject(model: Model)
	clearViewport()
	model.Parent = viewport
	subject = model
	local cf, size = model:GetBoundingBox()
	previewCenter = cf.Position
	previewSize = size
	if not stand then
		local floor = Instance.new("Part")
		floor.Name = "Floor"
		floor.Shape = Enum.PartType.Cylinder
		floor.Anchored = true
		floor.CanCollide = false
		floor.CanQuery = false
		floor.CastShadow = false
		floor.Material = Enum.Material.SmoothPlastic
		floor.Color = Color3.fromRGB(84, 92, 108)
		floor.Parent = viewport
		stand = floor
	end
	if stand then
		local width = math.sqrt(size.X * size.X + size.Z * size.Z) * 1.3
		stand.Size = Vector3.new(0.25, width, width) -- a cylinder lies along X: this is a flat disc
		stand.CFrame = CFrame.new(cf.Position.X, cf.Position.Y - size.Y / 2 - 0.125, cf.Position.Z) * CFrame.Angles(0, 0, math.pi / 2)
	end
end

-- Code-built body, shown at once and whenever there is no real model to show
local function showStandIn(config: Vehicles.VehicleConfig, draft: Draft)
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
	setSubject(model)
end

local function tellServerClose(serial: number?)
	local remote = previewRemote
	if remote then
		task.spawn(function()
			pcall(function()
				remote:InvokeServer("close", serial)
			end)
		end)
	end
end

local function countParts(model: Instance): number
	local n = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return n
end

-- Waits until the server copy with this serial is in our PlayerGui with every part, then returns it
local function awaitCopy(serial: number, parts: number, id: number): Model?
	local deadline = os.clock() + ARRIVE_TIMEOUT
	while os.clock() < deadline and id == requestId do
		local gui = player:FindFirstChildOfClass("PlayerGui")
		local folder = gui and gui:FindFirstChild("DealerPreview")
		local model = folder and folder:FindFirstChild("Preview")
		if model and model:IsA("Model") and model:GetAttribute("Serial") == serial and countParts(model) >= parts then
			return model
		end
		task.wait(0.1)
	end
	return nil
end

-- Asks for the real car. id says which pick this was for: if the player moved on, the answer is thrown away.
local function fetchReal(config: Vehicles.VehicleConfig, draft: Draft, id: number, attempt: number)
	local remote = previewRemote
	if not remote or id ~= requestId or not panel.Visible then
		return
	end
	asked = true
	local lights = { bar = draft.lights.bar, grille = draft.lights.grille, side = draft.lights.side, dash = draft.lights.dash }
	local ok, reply = pcall(function()
		return remote:InvokeServer("show", config.id, draft.package, lights)
	end)
	if id ~= requestId then
		return -- stale: a newer pick owns the server copy now
	end
	if not ok or typeof(reply) ~= "table" or reply.ok ~= true or typeof(reply.serial) ~= "number" or typeof(reply.parts) ~= "number" then
		if ok and typeof(reply) == "table" and reply.retry == true and attempt < 2 then
			task.delay(1.2, fetchReal, config, draft, id, attempt + 1) -- the server asked for a moment
			return
		end
		hint.Text = "Simple preview (the full model isn't available)"
		return
	end
	local copy = awaitCopy(reply.serial, reply.parts, id)
	if not copy then
		if id == requestId then
			hint.Text = "Simple preview (the full model didn't load)"
			tellServerClose(reply.serial)
		end
		return
	end
	-- Our own copy goes in the viewport; the replicated one is dropped here and closed on the server
	local mine = copy:Clone()
	copy:Destroy()
	tellServerClose(reply.serial)
	for _, d in mine:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			-- Show the light groups that exist, lit, so the options are visible
			local on = d:GetAttribute("OnColor")
			if typeof(on) == "Color3" then
				d.Color = on
				d.Material = Enum.Material.Neon
				d.Transparency = 0
			end
		end
	end
	setSubject(mine)
	hint.Text = "Drag to turn"
end

local function pickKey(config: Vehicles.VehicleConfig, draft: Draft): string
	local key = `{config.id}|{draft.package}`
	for _, option in VehiclePackages.OPTIONS do
		key ..= if draft.lights[option.id] ~= false then "|1" else "|0"
	end
	return key
end

-- Called on every render: does nothing unless the pick (vehicle, package, light options) actually changed
local function showPreview(config: Vehicles.VehicleConfig, draft: Draft)
	local key = pickKey(config, draft)
	if key == shownKey then
		return
	end
	shownKey = key
	requestId += 1
	local id = requestId
	showStandIn(config, draft)
	if config.model and previewRemote then
		hint.Text = "Loading the full model..."
		local snapshot: Draft = { package = draft.package, lights = table.clone(draft.lights) }
		task.delay(DEBOUNCE, fetchReal, config, snapshot, id, 0)
	else
		hint.Text = "Drag to turn"
	end
end

-- The window closed: free the viewport and the server copy
panel:GetPropertyChangedSignal("Visible"):Connect(function()
	if panel.Visible then
		return
	end
	requestId += 1
	shownKey = nil
	clearViewport()
	if asked then
		asked = false
		tellServerClose(nil)
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	local model = subject
	if not panel.Visible or not model then
		return
	end
	if not dragging and os.clock() - lastTouch > RESUME_TURN then
		yaw += dt * TURN_SPEED -- slow turn
	end
	-- Pull the camera back until the car's footprint (it turns, so a circle) and height fit the frame
	local holder = previewHolder.AbsoluteSize
	local aspect = if holder.Y > 0 then holder.X / holder.Y else 1.6
	local vHalf = math.rad(camera.FieldOfView) / 2
	local hHalf = math.atan(math.tan(vHalf) * aspect)
	local radius = math.sqrt(previewSize.X * previewSize.X + previewSize.Z * previewSize.Z) / 2
	local fitW = radius / math.tan(hHalf)
	local fitH = (previewSize.Y / 2 + radius * math.sin(pitch)) / math.tan(vHalf)
	local distance = math.max(fitW, fitH) * 1.08 + radius * 0.4
	local aim = previewCenter - Vector3.new(0, previewSize.Y * 0.06, 0)
	local offset = CFrame.Angles(0, yaw, 0) * Vector3.new(0, math.sin(pitch) * distance, math.cos(pitch) * distance)
	camera.CFrame = CFrame.lookAt(aim + offset, aim)
	-- Key light follows the camera (above, a little to the left), so the paint reads from every side
	viewport.LightDirection = camera.CFrame.LookVector + camera.CFrame.RightVector * 0.5 + Vector3.new(0, -1.1, 0)
end)

previewHolder.InputBegan:Connect(function(input: InputObject)
	if dragging then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragInput = input
		lastDrag = Vector2.new(input.Position.X, input.Position.Y)
		lastTouch = os.clock()
	end
end)
UserInputService.InputChanged:Connect(function(input: InputObject)
	if not dragging then
		return
	end
	-- Mouse: any movement. Touch: only the finger that started the drag
	if input.UserInputType == Enum.UserInputType.MouseMovement or (input.UserInputType == Enum.UserInputType.Touch and input == dragInput) then
		local now = Vector2.new(input.Position.X, input.Position.Y)
		yaw -= (now.X - lastDrag.X) * 0.01
		pitch = math.clamp(pitch + (now.Y - lastDrag.Y) * 0.006, 0.05, 0.6)
		lastDrag = now
		lastTouch = os.clock()
	end
end)
UserInputService.InputEnded:Connect(function(input: InputObject)
	if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = false
		dragInput = nil
		lastTouch = os.clock()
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

-- Is there anything here to buy (a vehicle or a package that costs money and isn't owned)? Tabs only show if so.
local function hasPurchasable(): boolean
	if not data then
		return true
	end
	for _, v in data.vehicles do
		if not v.owned and v.price > 0 then
			return true
		end
		for _, p in v.packages do
			if not p.owned and p.price > 0 then
				return true
			end
		end
	end
	return false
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
	UI.clear(footer)
	local hasFooter = false
	local function mainButton(text: string, callback: () -> (), color: Color3?): TextButton
		local b = UI.button(footer, text, callback, color)
		b.Size = UDim2.new(1, 0, 0, UI.TOUCH_MIN)
		hasFooter = true
		return b
	end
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

	local liveryHeading = UI.label(detail, if v.lightbar then "Livery" else "Package", 15, UI.TEXT)
	liveryHeading.Font = Enum.Font.GothamBold
	-- One wrapped row of chips (name, plus the price when it costs something), the picked one lit
	local picked: any = nil
	local chipsRow = Instance.new("Frame")
	chipsRow.LayoutOrder = liveryHeading.LayoutOrder -- created after the heading, so it sits right under it
	chipsRow.Size = UDim2.new(1, 0, 0, 0)
	chipsRow.AutomaticSize = Enum.AutomaticSize.Y
	chipsRow.BackgroundTransparency = 1
	chipsRow.Parent = detail
	local chipsLayout = Instance.new("UIListLayout")
	chipsLayout.FillDirection = Enum.FillDirection.Horizontal
	chipsLayout.Wraps = true
	chipsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	chipsLayout.Padding = UDim.new(0, 6)
	chipsLayout.Parent = chipsRow
	for i, p in v.packages do
		local isPicked = p.id == draft.package
		if isPicked then
			picked = p
		end
		local chipButton = Instance.new("TextButton")
		chipButton.LayoutOrder = i
		chipButton.AutomaticSize = Enum.AutomaticSize.X
		chipButton.Size = UDim2.fromOffset(0, if UI.isCompact() then UI.TOUCH_MIN else 34)
		chipButton.BackgroundColor3 = if isPicked then UI.EDGE else UI.QUIET
		chipButton.Text = if p.price <= 0 or p.owned then p.name else `{p.name}  ·  {UI.money(p.price)}`
		chipButton.TextColor3 = UI.TEXT
		chipButton.Font = if isPicked then UI.FONT_BOLD else UI.FONT
		chipButton.TextSize = UI.SIZE.body
		chipButton.Parent = chipsRow
		UI.corner(chipButton, UI.RADIUS.pill)
		local chipPad = Instance.new("UIPadding")
		chipPad.PaddingLeft = UDim.new(0, 14)
		chipPad.PaddingRight = UDim.new(0, 14)
		chipPad.Parent = chipButton
		chipButton.Activated:Connect(function()
			draft.package = p.id
			render()
		end)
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
			mainButton("Save as my setup", function()
				act("setup", v.id, draft.package, draft.lights)
			end, UI.ACCENT)
		else
			UI.label(detail, "Preview only. Buy it on the Purchase tab.", 13)
		end
	elseif tab == "Purchase" then
		if not v.owned then
			mainButton(`Buy vehicle ({UI.money(v.price)})`, function()
				act("buy", v.id)
			end, UI.GOOD)
		elseif picked and not picked.owned then
			mainButton(`Buy package ({UI.money(picked.price)})`, function()
				act("buypackage", v.id, draft.package)
			end, UI.GOOD)
		else
			UI.label(detail, "You own everything you have picked.", 13)
		end
		if not data.atDealer then
			UI.label(detail, "Purchases are made at Greenville Motors.", 13)
		end
	else
		local ready = v.owned and packageOwned and v.here
		local spawnButton = mainButton(if data.usesDesk then "Take it out" else "Spawn Vehicle", function()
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
		if not v.here then
			UI.label(detail, `{v.where or "You can't take this out here."} You can still browse and set up anywhere.`, 13)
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
	footerHeight = if hasFooter then FOOTER_HEIGHT else 0
	footer.Visible = hasFooter
	layoutPanel()
end

function render()
	if not data then
		return
	end
	title.Text = if data.usesDesk then "Fleet Vehicles" else "Vehicle Dealer"
	cashLabel.Text = UI.money(data.cash)
	-- Tabs only when there is something to buy; otherwise it is one list of the cars you can take out
	local showTabs = hasPurchasable()
	if not showTabs and tab ~= "Spawn" then
		tab = "Spawn"
	end
	tabRow.Visible = showTabs
	cashLabel.Visible = showTabs
	local wantedHeader = if showTabs then HEADER_TABS else HEADER_PLAIN
	if header ~= wantedHeader then
		header = wantedHeader
		layoutPanel()
	end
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
		button.Size = UDim2.new(1, 0, 0, if UI.isCompact() then 56 else 52)
		local color = if v.owned then "#78dc82" else GOLD
		local role = if typeof(v.role) == "string" then v.role else ""
		button.Text = `  <b>{v.name}</b>   <font color="{color}">{stateText(v)}</font>\n  <font size="13" color="#96a2b6">{role}</font>`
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
		UI.clear(footer)
		footerHeight = 0
		footer.Visible = false
		layoutPanel()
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
