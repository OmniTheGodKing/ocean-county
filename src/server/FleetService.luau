--!strict
-- Fleet officers: one per station. Agency vehicles are handed out here and nowhere else (Kendrick, 2026-12-14).
-- Talk to them (E, tap or click) and the vehicle window opens on Spawn. The car comes out on that station's pad
-- and the player is put in the driver's seat. The rules are in VehicleService.spawnVehicle (tag FleetDesk).
-- Civilian cars still use the yellow pads.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Outfits = require(ReplicatedStorage.Shared.Outfits)
local RateLimit = require(script.Parent.RateLimit)
local VehicleService = require(script.Parent.VehicleService)

local openMenu = ReplicatedStorage.Remotes.OpenMenu :: RemoteEvent

type Desk = { team: string, name: string, title: string, outfit: string, at: Vector3, face: Vector3, skin: Color3, counter: boolean? }

-- at = floor point under their feet in the downtown map
local DESKS: { Desk } = {
	{ team = "GPD", name = "Sgt. Mercer", title = "GPD Fleet", outfit = "gpd_classb_short", at = Vector3.new(-77, 0.62, -456), face = Vector3.new(-1, 0, 0), skin = Color3.fromRGB(141, 99, 72), counter = true },
	{ team = "OCSO", name = "Deputy Harlan", title = "OCSO Fleet", outfit = "ocso_classb_short", at = Vector3.new(227.5, 0.62, 1374), face = Vector3.new(-1, 0, 0), skin = Color3.fromRGB(224, 178, 145) },
	{ team = "CSHP", name = "Trooper Vance", title = "CSHP Fleet", outfit = "cshp_classb_short", at = Vector3.new(-155, 0.62, 1711), face = Vector3.new(0, 0, 1), skin = Color3.fromRGB(92, 62, 45) },
	{ team = "SBI", name = "Agent Whitlock", title = "SBI Motor Pool", outfit = "sbi_polo", at = Vector3.new(99, 0.62, -441), face = Vector3.new(0, 0, 1), skin = Color3.fromRGB(205, 154, 118) },
	{ team = "OCFD", name = "Lt. Brannigan", title = "OCFD Apparatus", outfit = "fd_tee", at = Vector3.new(-428, 0.62, 207), face = Vector3.new(0, 0, 1), skin = Color3.fromRGB(230, 190, 160) },
	{ team = "OCEMS", name = "Medic Okafor", title = "OCEMS Fleet", outfit = "ems_classb_short", at = Vector3.new(-773.5, 0.62, -315.5), face = Vector3.new(1, 0, 0), skin = Color3.fromRGB(80, 54, 40) },
}

local IDLE = "rbxassetid://507766388" -- Roblox's own default R15 idle
local TALK_RANGE = 14

local FleetService = {}

local function block(parent: Instance, name: string, size: Vector3, at: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = at
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A plain service counter for a station that has no front desk where the officer stands
local function counter(parent: Instance, at: CFrame)
	block(parent, "CounterBody", Vector3.new(7, 3.1, 1.8), at * CFrame.new(0, 1.55, -3), Color3.fromRGB(44, 52, 70), Enum.Material.Metal)
	block(parent, "CounterKick", Vector3.new(7.1, 0.35, 1.5), at * CFrame.new(0, 0.18, -3), Color3.fromRGB(22, 22, 24), Enum.Material.SmoothPlastic)
	block(parent, "CounterTop", Vector3.new(7.5, 0.22, 2.3), at * CFrame.new(0, 3.2, -3), Color3.fromRGB(70, 72, 76), Enum.Material.SmoothPlastic)
end

local function nameTag(head: BasePart, desk: Desk)
	local gui = Instance.new("BillboardGui")
	gui.Name = "FleetTag"
	gui.Size = UDim2.fromOffset(190, 44)
	gui.StudsOffset = Vector3.new(0, 2.1, 0)
	gui.MaxDistance = 60
	gui.Parent = head
	for i, text in { desk.title, desk.name } do
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 0.5)
		label.Position = UDim2.fromScale(0, (i - 1) * 0.5)
		label.BackgroundTransparency = 1
		label.Text = text
		label.TextColor3 = if i == 1 then Color3.new(1, 1, 1) else Color3.fromRGB(205, 210, 220)
		label.TextStrokeTransparency = 0.5
		label.Font = if i == 1 then Enum.Font.GothamBold else Enum.Font.GothamMedium
		label.TextSize = if i == 1 then 17 else 14
		label.Parent = gui
	end
end

local function talk(player: Player, desk: BasePart)
	if not RateLimit.allow(player, "FleetDesk", 2, 2) then
		return
	end
	if VehicleService.atFleetDesk(player, desk) then
		openMenu:FireClient(player, "Dealer", "Spawn")
	elseif VehicleService.deskTeam(player) ~= desk:GetAttribute("Team") then
		(ReplicatedStorage.Remotes.Notify :: RemoteEvent):FireClient(player, "They only hand vehicles to their own agency.")
	end
end

local function build(parent: Instance, desk: Desk)
	-- The desk anchor goes in first: if the body can't be made the desk still works
	local feet = CFrame.lookAt(desk.at, desk.at + desk.face)
	local anchor = block(parent, "FleetDesk", Vector3.new(3, 5.5, 2), feet * CFrame.new(0, 2.75, 0), Color3.new(), Enum.Material.SmoothPlastic)
	anchor.Transparency = 1
	anchor.CanCollide = false
	anchor:SetAttribute("Team", desk.team)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = desk.name
	prompt.ActionText = "Get a vehicle"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = TALK_RANGE
	prompt.Parent = anchor
	prompt.Triggered:Connect(function(player)
		talk(player, anchor)
	end)
	local click = Instance.new("ClickDetector")
	click.MaxActivationDistance = TALK_RANGE + 6
	click.Parent = anchor
	click.MouseClick:Connect(function(player)
		talk(player, anchor)
	end)
	CollectionService:AddTag(anchor, "FleetDesk")

	if desk.counter then
		counter(parent, feet)
	end

	local ok, made = pcall(function()
		local description = Instance.new("HumanoidDescription")
		for _, limb in { "HeadColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor", "TorsoColor" } do
			(description :: any)[limb] = desk.skin
		end
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not made then
		warn(`[FleetService] no body for {desk.name}: {made}`)
		return
	end
	local body = made :: Model
	body.Name = desk.name
	local humanoid = body:FindFirstChildOfClass("Humanoid")
	local root = body:FindFirstChild("HumanoidRootPart")
	local head = body:FindFirstChild("Head")
	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid.EvaluateStateMachine = false
	root.Anchored = true
	body:PivotTo(feet * CFrame.new(0, humanoid.HipHeight + root.Size.Y / 2, 0))
	body.Parent = parent
	local outfit = Outfits.byId[desk.outfit]
	if outfit then
		Outfits.apply(body, outfit)
	else
		warn(`[FleetService] no outfit {desk.outfit}`)
	end
	for _, d in body:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false -- clicks go to the desk anchor, shots pass through
			d.CanTouch = false
		end
	end
	if head and head:IsA("BasePart") then
		nameTag(head, desk)
	end
	local animator: Animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local idle = Instance.new("Animation")
	idle.AnimationId = IDLE
	pcall(function()
		local track = animator:LoadAnimation(idle)
		track.Looped = true
		track:Play()
	end)
end

function FleetService.start()
	if #CollectionService:GetTagged("FleetDesk") > 0 then
		return -- a hand-placed map brings its own
	end
	local folder = Instance.new("Folder")
	folder.Name = "FleetDesks"
	folder.Parent = workspace
	-- Only on the downtown map: a desk needs one of its team's pads nearby. Without a desk the pads work as before.
	for _, desk in DESKS do
		if VehicleService.teamPadNear(desk.team, desk.at) then
			build(folder, desk)
		end
	end
	for _, pad in CollectionService:GetTagged("VehicleSpawn") do
		if VehicleService.padHasDesk(pad) then
			for _, label in pad:GetDescendants() do
				if label:IsA("TextLabel") then
					label.Text = "Vehicle Pickup"
				end
			end
		end
	end
end

return FleetService
