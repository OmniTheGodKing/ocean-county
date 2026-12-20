--!strict
-- Request ID. Law players press I (or the Menu) to ask the nearest person within 10 studs.
-- The server decides whether the request is required or optional; this client only shows what it is told.
-- Civilians get a prompt: Provide / Refuse (required) or Provide / Decline (optional).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeamConfig"))
local Actions = require(script.Parent:WaitForChild("Actions"))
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

local function onFoot(): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.SeatPart == nil
end

-- Menu row for police; on the HUD when someone is within range on foot (the server still decides what an
-- ask means, and nothing here says who is wanted)
Actions.register({
	id = "request_id",
	label = "Request ID",
	key = "I",
	section = "role",
	order = 60,
	run = requestId,
	available = function()
		return player.Character ~= nil and isLawPlayer(player)
	end,
	context = function()
		return if onFoot() and nearestCivilian() ~= nil then 40 else nil
	end,
})

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.I then
		requestId()
	end
end)

-- Civilian side ---------------------------------------------------------------------

local gui = UI.screen("IDRequest", 30)
local panel, list, heading = UI.panel(gui, "ID request", 340, { prompt = true })
panel.AnchorPoint = Vector2.new(0.5, 0)
panel.Position = UDim2.new(0.5, 0, 0, 120) -- under the objective card and toasts, clear of the dash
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
