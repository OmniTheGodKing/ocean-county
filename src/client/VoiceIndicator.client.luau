--!strict
-- Proximity voice bubble. The server can't hear audio, so your own client measures your mic
-- (AudioAnalyzer on your AudioDeviceInput) and reports "talking" to RadioService, which sets the Talking
-- attribute (never while you transmit on the radio). Every client draws a small bubble over the head of
-- anyone nearby whose Talking attribute is on.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local voiceMode = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("VoiceMode") :: RemoteEvent
local player = Players.LocalPlayer

local BUBBLE_RANGE = 60 -- same as the end of the proximity voice rolloff, roughly
local LEVEL = 0.015 -- RMS above this counts as speaking
local HOLD = 0.5 -- keep "talking" this long after the level drops
local KEEPALIVE = 2

-- Own mic -> talking flag ------------------------------------------------------------------------

local analyzer: AudioAnalyzer? = nil
local talking = false
local lastLoud = 0
local lastSent = 0

local function setupAnalyzer(input: AudioDeviceInput)
	if analyzer then
		analyzer:Destroy()
	end
	local a = Instance.new("AudioAnalyzer")
	a.Name = "VoiceLevel"
	a.SpectrumEnabled = false
	a.Parent = SoundService
	local w = Instance.new("Wire")
	w.SourceInstance = input
	w.TargetInstance = a
	w.Parent = a
	analyzer = a
end

local function watchInput(child: Instance)
	if child:IsA("AudioDeviceInput") and child.Name == "AudioDeviceInput" then
		setupAnalyzer(child)
	end
end
for _, child in player:GetChildren() do
	watchInput(child)
end
player.ChildAdded:Connect(watchInput)

RunService.Heartbeat:Connect(function()
	local a = analyzer
	if not a or not a.Parent then
		return
	end
	local now = os.clock()
	if a.RmsLevel > LEVEL then
		lastLoud = now
	end
	local nowTalking = now - lastLoud < HOLD
	if nowTalking ~= talking or (talking and now - lastSent > KEEPALIVE) then
		talking = nowTalking
		lastSent = now
		voiceMode:FireServer("talking", talking)
	end
end)

-- Bubbles over other players ---------------------------------------------------------------------

local bubbles: { [Player]: BillboardGui } = {}

local function removeBubble(other: Player)
	local b = bubbles[other]
	if b then
		b:Destroy()
		bubbles[other] = nil
	end
end

local function makeBubble(other: Player, head: BasePart): BillboardGui
	local board = Instance.new("BillboardGui")
	board.Name = "VoiceBubble"
	board.Adornee = head
	board.Size = UDim2.fromOffset(46, 28)
	board.StudsOffset = Vector3.new(0, 2.4, 0)
	board.MaxDistance = BUBBLE_RANGE
	board.LightInfluence = 0
	board.Parent = head

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(245, 247, 252)
	frame.BackgroundTransparency = 0.1
	frame.BorderSizePixel = 0
	frame.Parent = board
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = frame
	local dots = Instance.new("TextLabel")
	dots.Size = UDim2.fromScale(1, 1)
	dots.BackgroundTransparency = 1
	dots.Text = "..."
	dots.TextColor3 = Color3.fromRGB(30, 36, 48)
	dots.Font = Enum.Font.GothamBold
	dots.TextSize = 20
	dots.Parent = frame
	-- Little tail so it reads as a speech bubble
	local tail = Instance.new("Frame")
	tail.AnchorPoint = Vector2.new(0.5, 0.5)
	tail.Position = UDim2.new(0.5, 0, 1, 0)
	tail.Size = UDim2.fromOffset(10, 10)
	tail.Rotation = 45
	tail.BackgroundColor3 = frame.BackgroundColor3
	tail.BackgroundTransparency = 0.1
	tail.BorderSizePixel = 0
	tail.Parent = frame
	bubbles[other] = board
	return board
end

local function refresh(other: Player)
	local show = other ~= player and other:GetAttribute("Talking") == true and other:GetAttribute("OnRadio") ~= true
	local character = other.Character
	local head = character and character:FindFirstChild("Head")
	if show and head and head:IsA("BasePart") then
		local existing = bubbles[other]
		if not existing or existing.Adornee ~= head then
			removeBubble(other)
			makeBubble(other, head)
		end
	else
		removeBubble(other)
	end
end

local function track(other: Player)
	other:GetAttributeChangedSignal("Talking"):Connect(function()
		refresh(other)
	end)
	other:GetAttributeChangedSignal("OnRadio"):Connect(function()
		refresh(other)
	end)
	other.CharacterAdded:Connect(function()
		removeBubble(other)
	end)
	other.CharacterRemoving:Connect(function()
		removeBubble(other)
	end)
	refresh(other)
end

for _, other in Players:GetPlayers() do
	track(other)
end
Players.PlayerAdded:Connect(track)
Players.PlayerRemoving:Connect(removeBubble)

-- Leaving the world or respawning: stop reporting talking
player.CharacterRemoving:Connect(function()
	if talking then
		talking = false
		voiceMode:FireServer("talking", false)
	end
end)
