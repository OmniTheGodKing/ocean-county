-- Studio-only: the front desk in a small lit room next to a player, for judging looks and scale.
--   require(game.ServerStorage.DeskStage)("<username>")
return function(username: string)
	local L = game.Lighting
	L.ClockTime = 15
	L.GeographicLatitude = 35
	L.GlobalShadows = true
	L.Brightness = 1.5
	L.Ambient = Color3.fromRGB(118, 114, 108)
	L.OutdoorAmbient = Color3.fromRGB(118, 114, 108)
	L.EnvironmentDiffuseScale = 0
	L.EnvironmentSpecularScale = 0.35
	L.ExposureCompensation = 0.05
	L.LightingStyle = Enum.LightingStyle.Realistic
	L.PrioritizeLightingQuality = true
	local m = (require(script.Parent.PropPreview) :: any).build(CFrame.new())
	local r = Instance.new("Model")
	r.Name = "Room"
	r.Parent = workspace
	local function p(n, s, c, col, mat)
		local q = Instance.new("Part")
		q.Name = n
		q.Size = s
		q.CFrame = CFrame.new(c)
		q.Color = col
		q.Material = mat or Enum.Material.SmoothPlastic
		q.Anchored = true
		q.TopSurface = 0
		q.BottomSurface = 0
		q.Parent = r
		return q
	end
	local wall = Color3.fromRGB(190, 187, 180)
	p("Floor", Vector3.new(60, 1, 50), Vector3.new(0, -0.52, 10), Color3.fromRGB(150, 147, 140))
	p("Ceil", Vector3.new(60, 1, 50), Vector3.new(0, 11.5, 10), Color3.fromRGB(215, 213, 208))
	p("L", Vector3.new(1, 12, 50), Vector3.new(-9.5, 5.5, 18.9), wall)
	p("R", Vector3.new(1, 12, 50), Vector3.new(9.5, 5.5, 18.9), wall)
	p("L2", Vector3.new(1, 12, 50), Vector3.new(-9.5, 5.5, 10), wall)
	p("R2", Vector3.new(1, 12, 50), Vector3.new(9.5, 5.5, 10), wall)
	p("B", Vector3.new(60, 12, 1), Vector3.new(0, 5.5, 30), wall)
	p("F1", Vector3.new(60, 12, 1), Vector3.new(0, 5.5, -7), wall)
	local warm = Color3.fromRGB(255, 236, 208)
	for _, x in { -5, 0, 5 } do
		for _, z in { 4, -2 } do
			local f = p("Can", Vector3.new(0.9, 0.08, 0.9), Vector3.new(x, 10.97, z), warm, Enum.Material.Neon)
			f.CastShadow = false
			local s = Instance.new("SpotLight")
			s.Face = Enum.NormalId.Bottom
			s.Angle = 120
			s.Range = 24
			s.Brightness = 0.55
			s.Color = Color3.fromRGB(255, 238, 216)
			s.Shadows = true
			s.Parent = f
		end
	end
	for _, x in { -3.6, 0, 3.6 } do
		local w = p("Wash", Vector3.new(1.2, 0.08, 0.4), Vector3.new(x, 10.95, -4.2), warm, Enum.Material.Neon)
		w.CastShadow = false
		local s = Instance.new("SpotLight")
		s.Face = Enum.NormalId.Bottom
		s.Angle = 85
		s.Range = 18
		s.Brightness = 1.6
		s.Color = Color3.fromRGB(255, 232, 200)
		s.Parent = w
	end
	for _, x in { -7, 7 } do
		local a = p("Fill", Vector3.one, Vector3.new(x, 7.5, 9), wall)
		a.Transparency = 1
		local pl = Instance.new("PointLight")
		pl.Range = 26
		pl.Brightness = 0.45
		pl.Color = Color3.fromRGB(255, 240, 222)
		pl.Parent = a
	end
	local led = p(
		"Led",
		Vector3.new(11, 0.03, 0.04),
		Vector3.new(0, 3.44, 1.61),
		Color3.fromRGB(255, 214, 160),
		Enum.Material.Neon
	)
	led.CastShadow = false
	local sl = Instance.new("SurfaceLight")
	sl.Face = Enum.NormalId.Bottom
	sl.Angle = 110
	sl.Range = 5
	sl.Brightness = 0.9
	sl.Color = led.Color
	sl.Parent = led
	local function scr(x, turn, kind)
		local q = p("Screen", Vector3.new(2.33, 1.31, 0.01), Vector3.zero, wall)
		q.Transparency = 1
		q.CFrame = CFrame.new(x, 2.78, 0.45) * CFrame.Angles(0, math.rad(turn), 0) * CFrame.new(0, 1.215, -0.1)
		local g = Instance.new("SurfaceGui")
		g.Face = Enum.NormalId.Front
		g.CanvasSize = Vector2.new(1120, 630)
		g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		g.LightInfluence = 0
		g.Brightness = 1.1
		g.Parent = q
		local function f(x0, y0, w, h, c)
			local a = Instance.new("Frame")
			a.Position = UDim2.fromOffset(x0, y0)
			a.Size = UDim2.fromOffset(w, h)
			a.BackgroundColor3 = c
			a.BorderSizePixel = 0
			a.Parent = g
		end
		local function t(x0, y0, w, h, s, txt, c, b)
			local a = Instance.new("TextLabel")
			a.Position = UDim2.fromOffset(x0, y0)
			a.Size = UDim2.fromOffset(w, h)
			a.BackgroundTransparency = 1
			a.Text = txt
			a.TextSize = s
			a.TextColor3 = c
			a.Font = b and Enum.Font.GothamBold or Enum.Font.Gotham
			a.TextXAlignment = Enum.TextXAlignment.Left
			a.Parent = g
		end
		local W = Color3.fromRGB(226, 233, 243)
		local M = Color3.fromRGB(140, 156, 180)
		f(0, 0, 1120, 630, Color3.fromRGB(14, 22, 38))
		f(0, 0, 1120, 64, Color3.fromRGB(26, 48, 92))
		if kind == 1 then
			t(28, 0, 700, 64, 34, "GREENVILLE POLICE  |  FRONT DESK", W, true)
			f(28, 92, 700, 52, Color3.fromRGB(30, 42, 66))
			t(48, 92, 600, 52, 26, "Search reports by name or number", M)
			for i = 0, 6 do
				f(28, 164 + i * 62, 700, 54, i % 2 == 0 and Color3.fromRGB(22, 32, 52) or Color3.fromRGB(18, 27, 45))
				t(48, 164 + i * 62, 300, 54, 26, "Report " .. (1042 - i), W, true)
				t(
					300,
					164 + i * 62,
					400,
					54,
					26,
					({
						"Lost property",
						"Noise complaint",
						"Fingerprint visit",
						"Vehicle release",
						"Found wallet",
						"Records request",
						"Lost property",
					})[i + 1],
					M
				)
			end
			f(756, 92, 336, 506, Color3.fromRGB(22, 32, 52))
			t(780, 104, 280, 44, 28, "Waiting", W, true)
			for i = 0, 3 do
				f(780, 162 + i * 98, 288, 80, Color3.fromRGB(34, 50, 80))
				t(798, 162 + i * 98, 260, 80, 26, "Visitor " .. (i + 1), W)
			end
		else
			t(28, 0, 700, 64, 34, "LOBBY CAMERAS", W, true)
			for i = 0, 3 do
				local x0, y0 = 28 + (i % 2) * 540, 88 + math.floor(i / 2) * 268
				f(x0, y0, 524, 252, Color3.fromRGB(44, 54, 66))
				f(x0, y0 + 160, 524, 92, Color3.fromRGB(70, 78, 86))
				f(x0 + 90 + i * 60, y0 + 96, 30, 74, Color3.fromRGB(24, 28, 36))
				t(
					x0 + 12,
					y0 + 6,
					300,
					34,
					24,
					({ "Front doors", "Waiting area", "Main St", "Parking lot" })[i + 1],
					W,
					true
				)
			end
		end
	end
	scr(-1.35, 7, 2)
	scr(1.3, -7, 1)
	local P = game.Players
	local a = P:CreateHumanoidModelFromUserIdAsync(P:GetUserIdFromNameAsync(username))
	a.Name = "Player"
	a.Parent = workspace
	a:PivotTo(CFrame.lookAt(Vector3.new(3.4, 3, 4.4), Vector3.new(2.6, 3, 0)))
	local cf, sz = a:GetBoundingBox()
	a:PivotTo(a:GetPivot() - Vector3.new(0, cf.Y - sz.Y / 2, 0))
	for _, d in a:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	game:GetService("Selection"):Set({})
	workspace.CurrentCamera.FieldOfView = 60
	local big = {}
	for _, d in workspace:GetDescendants() do
		if d:IsA("Light") then
			big[d.ClassName] = (big[d.ClassName] or 0) + 1
		end
	end
	return #m:GetChildren(), game:GetService("HttpService"):JSONEncode(big)
end
