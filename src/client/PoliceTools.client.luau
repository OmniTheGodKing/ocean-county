--!strict
-- Tickets (T near someone). The taser and baton live in LessLethal.client.
-- No overhead WANTED tags: officers learn about suspects through dispatch, plates and the MDT (addendum 6).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Charges = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Charges"))
local TeamConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeamConfig"))
local Actions = require(script.Parent:WaitForChild("Actions"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local UI = require(script.Parent:WaitForChild("UI"))

local crimeAction = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CrimeAction") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("PoliceTools")

local function isLaw(): boolean
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

local function rootOf(p: Player): BasePart?
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function playerUnderMouse(range: number): Player?
	local mouse = UserInputService:GetMouseLocation()
	local ray = workspace.CurrentCamera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local result = workspace:Raycast(ray.Origin, ray.Direction * (range + 30), params)
	if not result then
		return nil
	end
	local model = result.Instance:FindFirstAncestorOfClass("Model")
	while model do
		local owner = Players:GetPlayerFromCharacter(model)
		if owner then
			return owner
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil
end

local function nearest(range: number): Player?
	local me = rootOf(player)
	if not me then
		return nil
	end
	local best, bestDistance = nil, range
	for _, other in Players:GetPlayers() do
		local r = other ~= player and rootOf(other)
		if r then
			local d = (r.Position - me.Position).Magnitude
			if d < bestDistance then
				best, bestDistance = other, d
			end
		end
	end
	return best
end

-- Tickets -------------------------------------------------------------------------

local ticket, ticketList, ticketTitle = UI.panel(gui, "Write a ticket")
local ticketTarget: Player? = nil

local function openTicket(nearOnly: boolean?)
	ticketTarget = if nearOnly then nearest(14) else (playerUnderMouse(14) or nearest(14))
	if not ticketTarget or ticketTarget == player then
		Toast.show("Stand next to someone to write a ticket.")
		return
	end
	ticketTitle.Text = `Ticket: {ticketTarget.DisplayName}`
	UI.clear(ticketList)
	for _, violation in Charges.citations do
		UI.button(ticketList, `{violation.name}  ·  ${violation.fine}`, function()
			crimeAction:FireServer("cite", ticketTarget, violation.id)
			ticket.Visible = false
		end)
	end
	ticket.Visible = true
end

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.T and isLaw() then
		if ticket.Visible then
			ticket.Visible = false
		else
			openTicket()
		end
	end
end)

-- Menu row for police (T does the same). It shows on the HUD when another player is within range on foot.
Actions.register({
	id = "ticket",
	label = "Ticket",
	key = "T",
	section = "role",
	order = 61,
	run = function()
		if ticket.Visible then
			UI.closePanel(ticket)
		else
			openTicket(true)
		end
	end,
	available = function()
		return player.Character ~= nil and isLaw()
	end,
	context = function()
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.SeatPart == nil and nearest(14) ~= nil then
			return 38
		end
		return nil
	end,
})
