--!strict
-- Guns: click to shoot where the mouse points, R to reload, ammo counter and reload bar. The server owns ammo and rate. Also hides "Revive" prompts from anyone who isn't EMS or fire,
-- and shows a "You're down" screen while downed.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))

local UI = require(script.Parent:WaitForChild("UI"))

local weaponFire = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WeaponFire") :: RemoteEvent
local player = Players.LocalPlayer

local hooked: { [Tool]: boolean } = InstanceMap() :: any

local function aimDirection(): Vector3?
	local head = player.Character and player.Character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return nil
	end
	local mouse = UserInputService:GetMouseLocation()
	local ray = workspace.CurrentCamera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local result = workspace:Raycast(ray.Origin, ray.Direction * 400, params)
	local aimPoint = if result then result.Position else ray.Origin + ray.Direction * 400
	return (aimPoint - head.Position).Unit
end

local function hookTool(tool: Instance)
	if tool:IsA("Tool") and tool:GetAttribute("WeaponTool") and not hooked[tool] then
		hooked[tool] = true
		tool.Activated:Connect(function()
			if tool:GetAttribute("Ammo") == 0 and not tool:GetAttribute("Reloading") then
				weaponFire:FireServer("reload") -- empty click reloads
				return
			end
			local direction = aimDirection()
			if direction then
				weaponFire:FireServer(direction)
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

ProximityPromptService.PromptShown:Connect(function(prompt)
	if prompt:GetAttribute("MedicOnly") then
		local id = player.Team and player.Team:GetAttribute("TeamId")
		if id ~= "OCEMS" and id ~= "OCFD" then
			prompt.Enabled = false
		end
	end
end)

-- Downed overlay
local gui = UI.screen("Downed", 20)
local overlay = Instance.new("TextLabel")
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.fromRGB(80, 0, 0)
overlay.BackgroundTransparency = 0.6
overlay.TextColor3 = UI.TEXT
overlay.Font = Enum.Font.GothamBold
overlay.TextSize = 28
overlay.Text = "You're down. Wait for EMS."
overlay.Visible = false
overlay.Parent = gui
player:GetAttributeChangedSignal("Downed"):Connect(function()
	overlay.Visible = player:GetAttribute("Downed") == true
end)

-- Ammo counter and reload bar -------------------------------------------------------------------------------

local hud = UI.screen("WeaponHUD", 12)
local box = Instance.new("Frame")
box.AnchorPoint = Vector2.new(1, 1)
box.Position = UDim2.new(1, -16, 1, -96)
box.Size = UDim2.fromOffset(150, 62)
box.BackgroundColor3 = UI.PANEL
box.BackgroundTransparency = 0.15
box.Visible = false
box.Parent = hud
UI.corner(box, 8)
local nameLabel = Instance.new("TextLabel")
nameLabel.BackgroundTransparency = 1
nameLabel.Position = UDim2.fromOffset(10, 4)
nameLabel.Size = UDim2.new(1, -20, 0, 16)
nameLabel.Font = Enum.Font.Gotham
nameLabel.TextSize = 14
nameLabel.TextColor3 = UI.MUTED
nameLabel.TextXAlignment = Enum.TextXAlignment.Left
nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
nameLabel.Parent = box
local ammoLabel = Instance.new("TextLabel")
ammoLabel.BackgroundTransparency = 1
ammoLabel.Position = UDim2.fromOffset(10, 20)
ammoLabel.Size = UDim2.new(1, -20, 0, 28)
ammoLabel.Font = Enum.Font.GothamBold
ammoLabel.TextSize = 24
ammoLabel.TextColor3 = UI.TEXT
ammoLabel.TextXAlignment = Enum.TextXAlignment.Left
ammoLabel.Parent = box
local barBack = Instance.new("Frame")
barBack.Position = UDim2.new(0, 10, 1, -10)
barBack.Size = UDim2.new(1, -20, 0, 5)
barBack.BackgroundColor3 = UI.DARK
barBack.BorderSizePixel = 0
barBack.Visible = false
barBack.Parent = box
UI.corner(barBack, 3)
local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = UI.ACCENT
barFill.BorderSizePixel = 0
barFill.Parent = barBack
UI.corner(barFill, 3)

local function heldGun(): Tool?
	local tool = player.Character and player.Character:FindFirstChildOfClass("Tool")
	return if tool and tool:GetAttribute("WeaponTool") then tool else nil
end

local function requestReload()
	local tool = heldGun()
	if tool and not tool:GetAttribute("Reloading") and tool:GetAttribute("Ammo") ~= tool:GetAttribute("Mag") then
		weaponFire:FireServer("reload")
	end
end

local reloadButton = UI.button(hud, "Reload", requestReload, UI.PANEL)
reloadButton.AnchorPoint = Vector2.new(1, 1)
reloadButton.Position = UDim2.new(1, -16, 1, -166)
reloadButton.Size = UDim2.fromOffset(100, 40)
reloadButton.Visible = false

RunService.RenderStepped:Connect(function()
	local tool = heldGun()
	box.Visible = tool ~= nil
	reloadButton.Visible = tool ~= nil and UI.isCompact()
	if not tool then
		return
	end
	nameLabel.Text = tool.Name
	local ammo, mag = tool:GetAttribute("Ammo"), tool:GetAttribute("Mag")
	local reloading = tool:GetAttribute("Reloading") == true
	ammoLabel.Text = if reloading then "Reloading" else `{ammo or 0} / {mag or 0}`
	ammoLabel.TextColor3 = if not reloading and ammo == 0 then UI.BAD else UI.TEXT
	barBack.Visible = reloading
	if reloading then
		local s, e = tool:GetAttribute("ReloadStart"), tool:GetAttribute("ReloadEnd")
		if typeof(s) == "number" and typeof(e) == "number" and e > s then
			barFill.Size = UDim2.fromScale(math.clamp((workspace:GetServerTimeNow() - s) / (e - s), 0, 1), 1)
		end
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == Enum.KeyCode.R then
		requestReload()
	end
end)
