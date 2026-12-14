--!strict
-- Officer side: Arrest button (B) for the person you hold or the nearest cuffed one, then a charge menu.
-- Inmate side: countdown timer while jailed.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Charges = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Charges"))
local TeamConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeamConfig"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local UI = require(script.Parent:WaitForChild("UI"))

local jailAction = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("JailAction") :: RemoteEvent

local player = Players.LocalPlayer

-- My own jail time and reason come from the private status remote (not replicated to others)
local myJail: { untilTime: number, reason: string }? = nil
;(ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PrivateStatus") :: RemoteEvent).OnClientEvent:Connect(function(status: unknown)
	myJail = nil
	if typeof(status) ~= "table" then
		return
	end
	local j = (status :: { [string]: unknown }).jail
	if typeof(j) == "table" then
		local info = j :: { [string]: unknown }
		if typeof(info.untilTime) == "number" then
			myJail = { untilTime = info.untilTime, reason = if typeof(info.reason) == "string" then info.reason else "" }
		end
	end
end)

local ARREST_RANGE = 18 -- nearest cuffed person when nobody is held (server allows 20)

-- Who I am holding right now (the server tells only me, via EscortUpdate)
local heldSuspect: Player? = nil
;(ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("EscortUpdate") :: RemoteEvent).OnClientEvent:Connect(function(state: unknown, who: unknown)
	heldSuspect = if state == true and typeof(who) == "Instance" and who:IsA("Player") then who else nil
end)

local DARK = Color3.fromRGB(18, 22, 30)
local PANEL = Color3.fromRGB(30, 36, 48)
local TEXT = Color3.fromRGB(235, 238, 245)
local MUTED = Color3.fromRGB(150, 158, 175)
local ACCENT = Color3.fromRGB(60, 120, 255)

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function formatTime(seconds: number): string
	seconds = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local gui = Instance.new("ScreenGui")
gui.Name = "Jail"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

-- Inmate timer ------------------------------------------------------------

local timer = Instance.new("TextLabel")
timer.AnchorPoint = Vector2.new(0.5, 0)
timer.Position = UDim2.new(0.5, 0, 0, 56)
timer.Size = UDim2.fromOffset(0, 40)
timer.AutomaticSize = Enum.AutomaticSize.X
timer.BackgroundColor3 = Color3.fromRGB(60, 20, 20)
timer.BackgroundTransparency = 0.15
timer.TextColor3 = TEXT
timer.Font = Enum.Font.GothamBold
timer.TextSize = 18
timer.Visible = false
timer.Parent = gui
corner(timer, 8)
local timerPad = Instance.new("UIPadding")
timerPad.PaddingLeft = UDim.new(0, 18)
timerPad.PaddingRight = UDim.new(0, 18)
timerPad.Parent = timer
UI.fitWidth(timer)

-- Book button -------------------------------------------------------------

local bookButton = Instance.new("TextButton")
bookButton.AnchorPoint = Vector2.new(0.5, 1)
bookButton.Position = UDim2.new(0.5, 0, 1, -130)
bookButton.Size = UDim2.fromOffset(240, 44)
bookButton.BackgroundColor3 = ACCENT
bookButton.TextColor3 = TEXT
bookButton.Font = Enum.Font.GothamBold
bookButton.TextSize = 16
bookButton.Visible = false
bookButton.Parent = gui
corner(bookButton, 8)
UI.dockInBar(bookButton, 29) -- phones: joins the Menu grid (no B key)

-- Charge menu -------------------------------------------------------------

local menu = Instance.new("Frame")
menu.AnchorPoint = Vector2.new(0.5, 0.5)
menu.Position = UDim2.fromScale(0.5, 0.5)
menu.Size = UDim2.fromOffset(380, 0)
menu.AutomaticSize = Enum.AutomaticSize.Y
menu.BackgroundColor3 = PANEL
menu.Visible = false
menu.Parent = gui
corner(menu, 12)

local menuPad = Instance.new("UIPadding")
menuPad.PaddingTop = UDim.new(0, 16)
menuPad.PaddingBottom = UDim.new(0, 16)
menuPad.PaddingLeft = UDim.new(0, 16)
menuPad.PaddingRight = UDim.new(0, 16)
menuPad.Parent = menu
UI.fitWidth(menu)

local menuLayout = Instance.new("UIListLayout")
menuLayout.Padding = UDim.new(0, 6)
menuLayout.SortOrder = Enum.SortOrder.LayoutOrder
menuLayout.Parent = menu

local menuTitle = Instance.new("TextLabel")
menuTitle.LayoutOrder = 1
menuTitle.Size = UDim2.new(1, 0, 0, 28)
menuTitle.BackgroundTransparency = 1
menuTitle.TextColor3 = TEXT
menuTitle.Font = Enum.Font.GothamBold
menuTitle.TextSize = 20
menuTitle.TextXAlignment = Enum.TextXAlignment.Left
menuTitle.Parent = menu

local selected: { [string]: boolean } = {}
local chargeButtons: { [string]: TextButton } = {}

local totalLabel = Instance.new("TextLabel")
totalLabel.LayoutOrder = 900
totalLabel.Size = UDim2.new(1, 0, 0, 24)
totalLabel.BackgroundTransparency = 1
totalLabel.TextColor3 = MUTED
totalLabel.Font = Enum.Font.GothamMedium
totalLabel.TextSize = 15
totalLabel.TextXAlignment = Enum.TextXAlignment.Left
totalLabel.Parent = menu

local function refreshTotal()
	local total = 0
	for id in selected do
		total += Charges.byId[id].seconds
	end
	local capped = math.min(total, Charges.MAX_SENTENCE)
	totalLabel.Text = `Sentence: {formatTime(capped)}` .. (if total > capped then " (max)" else "")
	for id, button in chargeButtons do
		button.BackgroundColor3 = if selected[id] then ACCENT else DARK
	end
end

-- The charges scroll, so a long list still leaves room for the title and the Arrest / Cancel row
local chargeScroll = Instance.new("ScrollingFrame")
chargeScroll.LayoutOrder = 11
chargeScroll.Size = UDim2.new(1, 0, 0, 200)
chargeScroll.BackgroundTransparency = 1
chargeScroll.BorderSizePixel = 0
chargeScroll.CanvasSize = UDim2.new()
chargeScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
chargeScroll.ScrollingDirection = Enum.ScrollingDirection.Y
chargeScroll.ScrollBarThickness = 4
chargeScroll.Parent = menu
local chargeLayout = Instance.new("UIListLayout")
chargeLayout.Padding = UDim.new(0, 6)
chargeLayout.SortOrder = Enum.SortOrder.LayoutOrder
chargeLayout.Parent = chargeScroll

local function fitCharges()
	local space = gui.AbsoluteSize
	if space.Y < 100 then
		space = workspace.CurrentCamera.ViewportSize
	end
	local chrome = 32 + 28 + 24 + 44 + 18 -- padding, title, total, buttons, gaps
	local room = math.max(space.Y - 16 - chrome, 80)
	chargeScroll.Size = UDim2.new(1, 0, 0, math.min(chargeLayout.AbsoluteContentSize.Y, room))
end
chargeLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitCharges)
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitCharges)

for index, charge in Charges.list do
	local button = Instance.new("TextButton")
	button.LayoutOrder = 10 + index
	button.Size = UDim2.new(1, 0, 0, 36)
	button.BackgroundColor3 = DARK
	button.TextColor3 = TEXT
	button.Font = Enum.Font.Gotham
	button.TextSize = 14
	button.TextXAlignment = Enum.TextXAlignment.Left
	button.Text = `   {charge.name}   ({formatTime(charge.seconds)})`
	button.Parent = chargeScroll
	corner(button, 6)
	chargeButtons[charge.id] = button
	button.Activated:Connect(function()
		selected[charge.id] = if selected[charge.id] then nil else true
		refreshTotal()
	end)
end

local actions = Instance.new("Frame")
actions.LayoutOrder = 1000
actions.Size = UDim2.new(1, 0, 0, 44)
actions.BackgroundTransparency = 1
actions.Parent = menu

local function actionButton(text: string, color: Color3, x: number): TextButton
	local b = Instance.new("TextButton")
	b.Position = UDim2.new(x, x > 0 and 4 or 0, 0, 0)
	b.Size = UDim2.new(0.5, -4, 1, 0)
	b.BackgroundColor3 = color
	b.TextColor3 = TEXT
	b.Font = Enum.Font.GothamBold
	b.TextSize = 16
	b.Text = text
	b.Parent = actions
	corner(b, 8)
	return b
end
local cancelButton = actionButton("Cancel", DARK, 0)
local confirmButton = actionButton("Arrest", ACCENT, 0.5)

-- Logic -------------------------------------------------------------------

local suspect: Player? = nil

local function isLaw(): boolean
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function arrestTarget(): Player?
	if heldSuspect and heldSuspect.Parent and heldSuspect:GetAttribute("Cuffed") then
		return heldSuspect
	end
	local root = rootOf(player)
	if not root then
		return nil
	end
	local best: Player? = nil
	local bestDistance = ARREST_RANGE
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("Cuffed") then
			local otherRoot = rootOf(other)
			if otherRoot then
				local distance = (otherRoot.Position - root.Position).Magnitude
				if distance < bestDistance then
					best = other
					bestDistance = distance
				end
			end
		end
	end
	return best
end

local function openMenu()
	if not suspect then
		return
	end
	table.clear(selected)
	refreshTotal()
	menuTitle.Text = `Arrest {suspect.DisplayName}`
	menu.Visible = true
	bookButton.Visible = false
end

local function closeMenu()
	menu.Visible = false
end

bookButton.Activated:Connect(openMenu)
cancelButton.Activated:Connect(closeMenu)
confirmButton.Activated:Connect(function()
	if not suspect then
		closeMenu()
		return
	end
	local ids = {}
	for id in selected do
		table.insert(ids, id)
	end
	if #ids == 0 then
		Toast.show("Pick at least one charge.")
		return
	end
	jailAction:FireServer("arrest", suspect, ids)
	closeMenu()
end)

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.B and bookButton.Visible then
		openMenu()
	end
end)

-- Refresh the book button and the inmate timer a few times a second
task.spawn(function()
	while true do
		-- Book button
		if isLaw() and not menu.Visible then
			suspect = arrestTarget()
			if suspect then
				bookButton.Text = `Arrest {suspect.DisplayName} (B)`
			end
			bookButton.Visible = suspect ~= nil
		elseif not menu.Visible then
			bookButton.Visible = false
		end
		-- Close the menu if the suspect walked off or got uncuffed
		if menu.Visible and (not suspect or not suspect.Parent or not suspect:GetAttribute("Cuffed")) then
			closeMenu()
		end

		-- Inmate timer
		local jailInfo = myJail
		if jailInfo then
			local left = jailInfo.untilTime - workspace:GetServerTimeNow()
			timer.Text = `Jailed: {formatTime(left)}` .. (if jailInfo.reason ~= "" then `  ·  {jailInfo.reason}` else "")
			timer.Visible = true
		else
			timer.Visible = false
		end

		task.wait(0.25)
	end
end)
