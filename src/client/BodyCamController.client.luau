--!strict
-- Body camera (blueprint 10.9). Display only: the server owns the Player attribute BodyCam.
-- Eligible players (law, OCFD, OCEMS) get a "Cam" row in the Menu (U). While your cam is on, the HUD's REC badge on the map ring
-- shows a REC chip; other players with a cam on get a small red dot over their head within 60 studs.
-- No video is recorded anywhere.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Actions = require(script.Parent:WaitForChild("Actions"))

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

-- Menu row + key ----------------------------------------------------------------------

Actions.register({
	id = "bodycam",
	icon = "cam",
	label = "Body cam",
	key = "U",
	section = "role",
	order = 40,
	run = toggle,
	available = function()
		return player.Character ~= nil and eligible()
	end,
	active = function()
		return isOn(player)
	end,
})

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.U then
		toggle()
	end
end)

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

-- Own state is drawn by the HUD (REC chip). Keep the Menu row's ON state fresh.
player:GetAttributeChangedSignal("BodyCam"):Connect(Actions.refresh)
