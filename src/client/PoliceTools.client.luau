--!strict
-- Taser (click with it out), tickets (T near someone), and WANTED tags over wanted players (police only).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Charges = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Charges"))
local TeamConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeamConfig"))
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

-- Taser ---------------------------------------------------------------------------

local hooked: { [Tool]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local function hookTool(tool: Instance)
	if tool:IsA("Tool") and tool:GetAttribute("TaserTool") and not hooked[tool] then
		hooked[tool] = true
		tool.Activated:Connect(function()
			local target = playerUnderMouse(40)
			if target then
				crimeAction:FireServer("tase", target)
			else
				Toast.show("Aim at someone.")
			end
		end)
	end
end
local function watch(container: Instance)
	for _, c in container:GetChildren() do
		hookTool(c)
	end
	container.ChildAdded:Connect(hookTool)
end
player.CharacterAdded:Connect(function(character)
	watch(character)
	watch(player:WaitForChild("Backpack"))
end)
if player.Character then
	watch(player.Character)
	watch(player:WaitForChild("Backpack"))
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

-- "Ticket" button in the Menu for phones (no T key). It uses the nearest player.
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = UI.PANEL
	b.Text = "Ticket"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 28
	b.Visible = false
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(function()
		if isLaw() then
			openTicket(true)
		end
	end)
	while true do
		b.Visible = UI.isCompact() and player.Character ~= nil and isLaw()
		task.wait(0.5)
	end
end)

-- WANTED tags ------------------------------------------------------------------------

local tags: { [Player]: BillboardGui } = {}

task.spawn(function()
	while true do
		local now = workspace:GetServerTimeNow()
		local law = isLaw()
		for _, other in Players:GetPlayers() do
			local untilTime = other:GetAttribute("WantedUntil")
			local wanted = law and other ~= player and typeof(untilTime) == "number" and untilTime > now
			local head = other.Character and other.Character:FindFirstChild("Head")
			local tag = tags[other]
			if wanted and head then
				if not tag or tag.Parent ~= head then
					if tag then
						tag:Destroy()
					end
					tag = Instance.new("BillboardGui")
					tag.Size = UDim2.fromOffset(100, 26)
					tag.StudsOffset = Vector3.new(0, 4, 0)
					tag.AlwaysOnTop = true
					tag.MaxDistance = 250
					local label = Instance.new("TextLabel")
					label.Size = UDim2.fromScale(1, 1)
					label.BackgroundColor3 = Color3.fromRGB(170, 20, 20)
					label.TextColor3 = Color3.new(1, 1, 1)
					label.Font = Enum.Font.GothamBold
					label.TextSize = 14
					label.Text = "WANTED"
					label.Parent = tag
					UI.corner(label, 6)
					tag.Parent = head
					tags[other] = tag
				end
			elseif tag then
				tag:Destroy()
				tags[other] = nil
			end
		end
		task.wait(1)
	end
end)

Players.PlayerRemoving:Connect(function(other)
	if tags[other] then
		tags[other]:Destroy()
		tags[other] = nil
	end
end)
