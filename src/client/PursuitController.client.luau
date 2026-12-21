--!strict
-- Dart-tag pursuit (blueprint 10.2). Law players get a "Tag" row in the Menu (and on the HUD) while
-- driving a patrol car. Tagged cars (listed by the server's TagUpdate event, sent to law only) get a
-- billboard marker showing distance and time left. The server decides everything; this only displays.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Actions = require(script.Parent:WaitForChild("Actions"))
local UI = require(script.Parent:WaitForChild("UI"))
local VehicleAhead = require(script.Parent:WaitForChild("VehicleAhead"))

local vehicleTag = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("VehicleTag") :: RemoteEvent
local tagUpdate = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TagUpdate") :: RemoteEvent

local player = Players.LocalPlayer

local function isLaw(): boolean
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

-- True while sitting in the driver seat of a patrol car
local function inPatrolCar(): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if not seat or not seat:IsA("VehicleSeat") then
		return false
	end
	local model = seat:FindFirstAncestorWhichIsA("Model")
	while model and model:GetAttribute("Police") ~= true do
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return model ~= nil
end

-- Button + key ----------------------------------------------------------------------

local function tryTag()
	if isLaw() and inPatrolCar() then
		vehicleTag:FireServer("tag")
	end
end

-- Always usable by key (Y). Menu row for police; on the HUD only while a car is ahead of your patrol car. Nothing here says
-- whether anyone is wanted: the server decides what a tag does.
Actions.register({
	id = "tag",
	label = "Tag",
	key = "Y",
	section = "role",
	order = 71,
	run = tryTag,
	available = function()
		return isLaw() and player.Character ~= nil
	end,
	context = function()
		-- Only when a car is ahead of yours (cone check, 4 Hz); the Y key and the Menu row always work
		return if isLaw() and inPatrolCar() and VehicleAhead.check() then 30 else nil
	end,
})

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.Y then
		tryTag()
	end
end)

-- Markers ---------------------------------------------------------------------------

type Marker = { gui: BillboardGui, label: TextLabel }
local markers: { [Model]: Marker } = {}

-- Tagged vehicles and their expiry times, pushed by the server to law players only
-- (TagUpdate). Nothing about tags lives on the vehicles, so suspects can't see them.
local activeTags: { [Model]: number } = {}
tagUpdate.OnClientEvent:Connect(function(list: unknown)
	local fresh: { [Model]: number } = {}
	if typeof(list) == "table" then
		for _, entry in list :: { unknown } do
			if typeof(entry) == "table" then
				local vehicle = (entry :: { [string]: unknown }).vehicle
				local expires = (entry :: { [string]: unknown }).expires
				if typeof(vehicle) == "Instance" and vehicle:IsA("Model") and typeof(expires) == "number" then
					fresh[vehicle] = expires
				end
			end
		end
	end
	activeTags = fresh
end)

local function makeMarker(vehicle: Model): Marker
	local gui = Instance.new("BillboardGui")
	gui.Name = "PursuitTag"
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(120, 44)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 8, 0)
	gui.MaxDistance = math.huge
	gui.ResetOnSpawn = false
	gui.Adornee = vehicle

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = UI.BAD
	label.BackgroundTransparency = 0.25
	label.TextColor3 = UI.TEXT
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.Text = "TAGGED"
	label.Parent = gui
	UI.corner(label)

	gui.Parent = player:WaitForChild("PlayerGui")
	return { gui = gui, label = label }
end

local function dropMarker(vehicle: Model)
	local marker = markers[vehicle]
	if marker then
		markers[vehicle] = nil
		marker.gui:Destroy()
	end
end

local function refresh()
	local law = isLaw()
	local t = workspace:GetServerTimeNow()
	local seen: { [Model]: boolean } = {}
	if law then
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		for item, until_ in activeTags do
			if item.Parent and item:IsDescendantOf(workspace) and until_ > t then
				seen[item] = true
				local marker = markers[item]
				if not marker then
					marker = makeMarker(item)
					markers[item] = marker
				end
				local distance = if root and root:IsA("BasePart") then (item:GetPivot().Position - root.Position).Magnitude else 0
				marker.label.Text = `TAGGED\n{math.floor(distance)} studs | {math.ceil(until_ - t)}s`
			end
		end
	end
	for vehicle in markers do
		if not seen[vehicle] then
			dropMarker(vehicle)
		end
	end
end

-- Throttled: markers don't need frame-rate updates
local elapsed = 0
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed >= 0.25 then
		elapsed = 0
		refresh()
	end
end)
