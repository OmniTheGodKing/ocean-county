--!strict
-- Request ID. Law players press I (or the "Request ID (I)" button) to ask the nearest person within 10 studs.
-- The server decides whether the request is required or optional; this client only shows what it is told.
-- Civilians get a prompt: Provide / Refuse (required) or Provide / Decline (optional).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeamConfig"))
local UI = require(script.Parent:WaitForChild("UI"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local idRequest = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("IDRequest") :: RemoteEvent

local player = Players.LocalPlayer
local REQUEST_RANGE = 10

local function isLawPlayer(p: Player): boolean
	local team = p.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

-- Officer side ----------------------------------------------------------------------

local function nearestCivilian(): Player?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local best: Player? = nil
	local bestDistance = REQUEST_RANGE
	for _, other in Players:GetPlayers() do
		local otherRoot = if other ~= player and other.Character then other.Character:FindFirstChild("HumanoidRootPart") else nil
		if otherRoot and otherRoot:IsA("BasePart") and not isLawPlayer(other) then
			local distance = (otherRoot.Position - root.Position).Magnitude
			if distance < bestDistance then
				best = other
				bestDistance = distance
			end
		end
	end
	return best
end

local function requestId()
	if not isLawPlayer(player) then
		return
	end
	local target = nearestCivilian()
	if not target then
		Toast.show("No one close enough to ask for ID.")
		return
	end
	idRequest:FireServer("request", target)
end

local button: TextButton? = nil
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(120, 36)
	b.BackgroundColor3 = UI.PANEL
	b.Text = "Request ID (I)"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 22
	b.Visible = false
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(requestId)
	button = b
end)

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.I then
		requestId()
	end
end)

task.spawn(function()
	while true do
		local b = button
		if b then
			b.Visible = player.Character ~= nil and isLawPlayer(player)
		end
		task.wait(0.5)
	end
end)

-- Civilian side ---------------------------------------------------------------------

local gui = UI.screen("IDRequest", 30)
local panel, list, heading = UI.panel(gui, "ID request", 340)
panel.AnchorPoint = Vector2.new(0.5, 1)
panel.Position = UDim2.new(0.5, 0, 1, -120)
local currentId: number? = nil

local function respond(provide: boolean)
	local id = currentId
	currentId = nil
	panel.Visible = false
	if id then
		idRequest:FireServer("respond", id, provide)
	end
end

local function showPrompt(data: unknown)
	if typeof(data) ~= "table" then
		return
	end
	local info = data :: { [string]: any }
	if typeof(info.id) ~= "number" or typeof(info.officer) ~= "string" then
		return
	end
	local required = info.required == true
	currentId = info.id
	heading.Text = "ID request"
	UI.clear(list)
	if required then
		UI.label(list, `Officer {info.officer} requests your ID (required)`, 15, UI.TEXT)
	else
		UI.label(list, `Officer {info.officer} asks for your ID (optional)`, 15, UI.TEXT)
	end
	UI.button(list, "Provide", function()
		respond(true)
	end, UI.GOOD)
	UI.button(list, if required then "Refuse" else "Decline", function()
		respond(false)
	end, UI.BAD)
	panel.Visible = true
end

idRequest.OnClientEvent:Connect(function(kind: unknown, data: unknown)
	if kind == "prompt" then
		showPrompt(data)
	elseif kind == "close" and data == currentId then
		currentId = nil
		panel.Visible = false
	end
end)
