--!strict
-- Body camera (blueprint 10.9). Display only: the server owns the Player attribute BodyCam.
-- Eligible players (law, OCFD, OCEMS) get a "Cam (U)" button on the action bar. While your cam is
-- on you see a blinking REC indicator with the time; other players with a cam on get a small red
-- dot over their head within 60 studs. No video is recorded anywhere.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local UI = require(script.Parent:WaitForChild("UI"))

local bodyCam = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BodyCam") :: RemoteEvent

local player = Players.LocalPlayer

local function eligible(): boolean
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	if typeof(id) ~= "string" then
		return false
	end
	local config = TeamConfig.byId[id]
	return (config ~= nil and config.isLaw) or id == "OCFD" or id == "OCEMS"
end

local function isOn(target: Player): boolean
	return target:GetAttribute("BodyCam") == true
end

local function toggle()
	if eligible() then
		bodyCam:FireServer("toggle")
	end
end

-- Button + key ----------------------------------------------------------------------

local button: TextButton? = nil
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = UI.PANEL
	b.Text = "Cam (U)"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 23
	b.Visible = eligible()
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(toggle)
	button = b
end)

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.U then
		toggle()
	end
end)

-- Own REC indicator -----------------------------------------------------------------

local screen = UI.screen("BodyCam", 11)
local rec = Instance.new("Frame")
rec.Name = "Rec"
rec.Position = UDim2.fromOffset(12, 12)
rec.Size = UDim2.fromOffset(150, 44)
rec.BackgroundColor3 = UI.DARK
rec.BackgroundTransparency = 0.35
rec.Visible = false
rec.Parent = screen
UI.corner(rec, 6)

local recLabel = Instance.new("TextLabel")
recLabel.BackgroundTransparency = 1
recLabel.Position = UDim2.fromOffset(8, 2)
recLabel.Size = UDim2.new(1, -16, 0, 22)
recLabel.Font = Enum.Font.GothamBold
recLabel.TextSize = 16
recLabel.TextXAlignment = Enum.TextXAlignment.Left
recLabel.TextColor3 = Color3.new(1, 1, 1)
recLabel.RichText = true
recLabel.Text = '<font color="#ff3b3b">●</font> REC'
recLabel.Parent = rec

local timeLabel = Instance.new("TextLabel")
timeLabel.BackgroundTransparency = 1
timeLabel.Position = UDim2.fromOffset(8, 22)
timeLabel.Size = UDim2.new(1, -16, 0, 18)
timeLabel.Font = Enum.Font.Gotham
timeLabel.TextSize = 14
timeLabel.TextXAlignment = Enum.TextXAlignment.Left
timeLabel.TextColor3 = Color3.new(1, 1, 1)
timeLabel.Text = ""
timeLabel.Parent = rec

-- Gentle blink on the whole indicator while it is showing
local blink = TweenService:Create(recLabel, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
	TextTransparency = 0.6,
})
local blinking = false

-- Dots over other players ----------------------------------------------------------

local dots: { [Player]: BillboardGui } = {}

local function dropDot(other: Player)
	local gui = dots[other]
	if gui then
		dots[other] = nil
		gui:Destroy()
	end
end

local function makeDot(other: Player)
	dropDot(other)
	local character = other.Character
	local head = character and character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "BodyCamDot"
	gui.Adornee = head
	gui.Size = UDim2.fromOffset(10, 10)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 2, 0)
	gui.MaxDistance = 60
	gui.AlwaysOnTop = true
	gui.ResetOnSpawn = false

	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromScale(1, 1)
	dot.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
	dot.BorderSizePixel = 0
	dot.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot

	gui.Parent = player:WaitForChild("PlayerGui")
	dots[other] = gui
end

local function refreshDot(other: Player)
	if other ~= player and isOn(other) then
		makeDot(other)
	else
		dropDot(other)
	end
end

local function track(other: Player)
	if other == player then
		return
	end
	other:GetAttributeChangedSignal("BodyCam"):Connect(function()
		refreshDot(other)
	end)
	other.CharacterAdded:Connect(function()
		refreshDot(other) -- the old head is gone; the dot follows the new one
	end)
	refreshDot(other)
end

for _, other in Players:GetPlayers() do
	track(other)
end
Players.PlayerAdded:Connect(track)
Players.PlayerRemoving:Connect(dropDot)

-- Own state --------------------------------------------------------------------------

local function refreshSelf()
	local on = isOn(player)
	rec.Visible = on
	if on and not blinking then
		blinking = true
		blink:Play()
	elseif not on and blinking then
		blinking = false
		blink:Cancel()
		recLabel.TextTransparency = 0
	end
	local b = button
	if b then
		b.Visible = eligible()
		b.BackgroundColor3 = if on then UI.BAD else UI.PANEL
	end
end

player:GetAttributeChangedSignal("BodyCam"):Connect(refreshSelf)
player:GetPropertyChangedSignal("Team"):Connect(refreshSelf)

-- Clock text and button visibility don't need frame-rate updates
local elapsed = 0
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < 0.5 then
		return
	end
	elapsed = 0
	if rec.Visible then
		timeLabel.Text = os.date("%H:%M:%S")
	end
	local b = button
	if b then
		b.Visible = eligible()
	end
end)

refreshSelf()
