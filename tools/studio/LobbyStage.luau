--!strict
-- Studio-only: the GPD lobby with its lights, glass and a player, for judging looks and scale.
--   require(game.ServerStorage.LobbyStage)("<username>")
-- Same axes as lobby.py turned for Roblox: x right, y up, -z toward the back wall.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")

local WARM = Color3.fromRGB(255, 232, 204)
local DAY = Color3.fromRGB(226, 236, 255)

return function(username: string)
	Lighting.ClockTime = 14
	Lighting.GeographicLatitude = 35
	Lighting.GlobalShadows = true
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(112, 108, 102)
	Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 130)
	Lighting.EnvironmentDiffuseScale = 0
	Lighting.EnvironmentSpecularScale = 0.35
	Lighting.ExposureCompensation = 0.05
	Lighting.LightingStyle = Enum.LightingStyle.Realistic
	Lighting.PrioritizeLightingQuality = true

	require(script.Parent.PropPreview).build(CFrame.new())
	local room = Instance.new("Model")
	room.Name = "Room"

	local function part(name: string, size: Vector3, at: Vector3, color: Color3, clear: number): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Position = at
		p.Color = color
		p.Material = Enum.Material.SmoothPlastic
		p.Transparency = clear
		p.CastShadow = clear == 0
		p.Anchored = true
		p.Parent = room
		return p
	end
	local function spot(
		at: Vector3,
		angle: number,
		range: number,
		bright: number,
		color: Color3,
		aim: Vector3?,
		shadows: boolean?
	)
		local p = part("Light", Vector3.one * 0.2, at, color, 1)
		p.CFrame = CFrame.lookAt(at, aim or at - Vector3.yAxis, Vector3.zAxis)
		local s = Instance.new("SpotLight")
		s.Face = Enum.NormalId.Front
		s.Angle = angle
		s.Range = range
		s.Brightness = bright
		s.Color = color
		s.Shadows = shadows == true
		s.Parent = p
	end
	local function glow(at: Vector3, range: number, bright: number, color: Color3)
		local l = Instance.new("PointLight")
		l.Range = range
		l.Brightness = bright
		l.Color = color
		l.Parent = part("Light", Vector3.one * 0.2, at, color, 1)
	end

	-- low ceiling: downlights, the back row also washes the wall
	for _, x in { -16.2, -9.8, -3.2, 3.2, 9.8, 16.2 } do
		spot(Vector3.new(x, 14, -3.2), 100, 20, 0.58, WARM, Vector3.new(x, 3, -5.6))
		spot(Vector3.new(x, 14, 5.6), 110, 22, 0.46, WARM, nil, true)
	end
	-- tall hall: the rings, wall lights and daylight from the entrance
	spot(Vector3.new(0, 25, 21), 130, 45, 0.75, WARM, nil, true)
	glow(Vector3.new(0, 28, 22), 42, 0.3, WARM)
	for _, x in { -18.5, 18.5 } do
		for _, z in { 16.9, 25.2 } do
			glow(Vector3.new(x, 25, z), 18, 0.35, WARM)
		end
	end
	for _, x in { -15, 15 } do -- from the sides, so the big seal has no glare from the doors
		spot(Vector3.new(x, 32, 24), 75, 40, 0.4, WARM, Vector3.new(0, 21, 12))
	end
	glow(Vector3.new(0, 9, 34), 30, 0.35, DAY)

	-- outside of the shell, so the sun only comes in through the glass
	local shell = Color3.fromRGB(120, 66, 52)
	part("Shell", Vector3.new(1, 37, 54), Vector3.new(-21, 18.5, 14), shell, 0)
	part("Shell", Vector3.new(1, 37, 54), Vector3.new(21, 18.5, 14), shell, 0)
	part("Shell", Vector3.new(43, 1, 54), Vector3.new(0, 37.5, 14), shell, 0)
	part("Shell", Vector3.new(43, 37, 1), Vector3.new(0, 18.5, -8.6), shell, 0)
	part("Walk", Vector3.new(400, 1, 400), Vector3.new(0, -0.8, 100), Color3.fromRGB(150, 148, 142), 0)
	local glass =
		part("Glass", Vector3.new(33, 27.6, 0.1), Vector3.new(0, 22.6, 39.8), Color3.fromRGB(190, 212, 222), 0.75)
	glass.Material = Enum.Material.Glass
	for _, s in { -1, 1 } do
		local side = part("Glass", Vector3.new(9.9, 8.6, 0.1), Vector3.new(s * 11.6, 4.5, 39.8), glass.Color, 0.75)
		side.Material = Enum.Material.Glass
	end
	local doors = part("Glass", Vector3.new(12.6, 8.2, 0.06), Vector3.new(0, 4.3, 39.8), glass.Color, 0.8)
	doors.Material = Enum.Material.Glass

	local function screen(frame: CFrame, w: number, h: number, fill: (Frame) -> ())
		local p = part("Screen", Vector3.new(w, h, 0.01), Vector3.zero, WARM, 1)
		p.CFrame = frame
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(1120, math.round(1120 * h / w))
		gui.LightInfluence = 0
		gui.Parent = p
		local back = Instance.new("Frame")
		back.Size = UDim2.fromScale(1, 1)
		back.BackgroundColor3 = Color3.fromRGB(14, 22, 38)
		back.BorderSizePixel = 0
		back.Parent = gui
		fill(back)
	end
	local function block(to: Frame, x: number, y: number, w: number, h: number, color: Color3)
		local f = Instance.new("Frame")
		f.Position = UDim2.fromOffset(x, y)
		f.Size = UDim2.fromOffset(w, h)
		f.BackgroundColor3 = color
		f.BorderSizePixel = 0
		f.Parent = to
	end
	local function label(to: Frame, x: number, y: number, size: number, text: string, color: Color3, bold: boolean)
		local t = Instance.new("TextLabel")
		t.Position = UDim2.fromOffset(x, y)
		t.Size = UDim2.fromOffset(1000, size * 1.4)
		t.BackgroundTransparency = 1
		t.Text = text
		t.TextSize = size
		t.TextColor3 = color
		t.FontFace = Font.fromName("GothamSSm", if bold then Enum.FontWeight.Bold else Enum.FontWeight.Medium)
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.Parent = to
	end
	local white, dim, bar = Color3.fromRGB(226, 233, 243), Color3.fromRGB(150, 168, 194), Color3.fromRGB(26, 48, 92)
	-- waiting area screen
	screen(CFrame.lookAt(Vector3.new(-19.82, 8.2, 3.9), Vector3.new(0, 8.2, 3.9)), 6.2, 3.5, function(to)
		block(to, 0, 0, 1120, 110, bar)
		label(to, 44, 24, 44, "WELCOME TO GREENVILLE POLICE", white, true)
		label(to, 44, 160, 56, "Please check in at the front desk", white, true)
		label(to, 44, 270, 38, "Reports, records and fingerprints", dim, false)
		label(to, 44, 330, 38, "Vehicle release and found property", dim, false)
		block(to, 44, 440, 1032, 4, Color3.fromRGB(196, 160, 70))
		label(to, 44, 480, 46, "Emergency? Call 911", Color3.fromRGB(240, 205, 120), true)
	end)
	-- the two desk monitors
	local desk = CFrame.new(11.5, 0, 0)
	for _, m in { { x = -1.35, turn = 7, title = "LOBBY CAMERAS" }, { x = 1.3, turn = -7, title = "FRONT DESK" } } do
		screen(
			desk * CFrame.new(m.x, 2.78, 0.45) * CFrame.Angles(0, math.rad(m.turn), 0) * CFrame.new(0, 1.215, -0.1),
			2.33,
			1.31,
			function(to)
				block(to, 0, 0, 1120, 80, bar)
				label(to, 30, 14, 38, m.title, white, true)
				if m.x < 0 then
					for i = 0, 3 do
						local x, y = 28 + (i % 2) * 540, 100 + math.floor(i / 2) * 264
						block(to, x, y, 524, 250, Color3.fromRGB(44, 54, 66))
						block(to, x, y + 160, 524, 90, Color3.fromRGB(70, 78, 86))
						label(
							to,
							x + 12,
							y + 6,
							28,
							({ "Front doors", "Waiting area", "Main St", "Parking lot" })[i + 1],
							white,
							true
						)
					end
				else
					for i = 0, 6 do
						block(
							to,
							28,
							100 + i * 74,
							1064,
							64,
							if i % 2 == 0 then Color3.fromRGB(22, 32, 52) else Color3.fromRGB(18, 27, 45)
						)
						label(
							to,
							48,
							112 + i * 74,
							30,
							({
								"Lost property",
								"Noise complaint",
								"Fingerprint visit",
								"Vehicle release",
								"Found wallet",
								"Records request",
								"Lost property",
							})[i + 1],
							white,
							false
						)
					end
				end
			end
		)
	end
	room.Parent = workspace

	local who = Players:CreateHumanoidModelFromUserIdAsync(Players:GetUserIdFromNameAsync(username))
	who.Name = "Player"
	who.Parent = workspace
	who:PivotTo(CFrame.lookAt(Vector3.new(2, 3, 13), Vector3.new(10, 3, 0)))
	local box, size = who:GetBoundingBox()
	who:PivotTo(who:GetPivot() - Vector3.new(0, box.Y - size.Y / 2 - 0.04, 0))
	for _, d in who:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	for _, d in workspace:GetDescendants() do
		if d:IsA("BasePart") then
			d.Locked = true -- keeps Studio's hover lines out of screenshots
		end
	end
end
