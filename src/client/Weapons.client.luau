--!strict
-- Pistol: click to shoot where the mouse points. Also hides "Revive" prompts from anyone who isn't EMS or fire,
-- and shows a "You're down" screen while downed.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local UI = require(script.Parent:WaitForChild("UI"))

local weaponFire = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WeaponFire") :: RemoteEvent
local player = Players.LocalPlayer

local hooked: { [Tool]: boolean } = setmetatable({}, { __mode = "k" }) :: any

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
