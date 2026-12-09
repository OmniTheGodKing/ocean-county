--!strict
-- Short messages at the top of the screen. Toast.show("Get closer.")

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Toast = {}

local label: TextLabel? = nil
local showId = 0
local limit: UISizeConstraint? = nil

local function getLabel(): TextLabel
	if label and label.Parent then
		return label
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "Toast"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0)
	l.Position = UDim2.new(0.5, 0, 0, 12)
	l.Size = UDim2.fromOffset(0, 36)
	l.AutomaticSize = Enum.AutomaticSize.XY
	l.TextWrapped = true
	l.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
	l.TextColor3 = Color3.fromRGB(235, 238, 245)
	l.Font = Enum.Font.GothamMedium
	l.TextSize = 16
	l.Visible = false
	l.Parent = gui

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 16)
	pad.PaddingRight = UDim.new(0, 16)
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = l
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = l

	local constraint = Instance.new("UISizeConstraint")
	limit = constraint
	constraint.MinSize = Vector2.new(0, 36)
	constraint.Parent = l
	label = l
	return l
end

function Toast.show(text: string, duration: number?)
	local l = getLabel()
	showId += 1
	local myId = showId
	l.Text = text
	if limit then
		limit.MaxSize = Vector2.new(math.max(workspace.CurrentCamera.ViewportSize.X - 24, 200), math.huge)
	end
	l.BackgroundTransparency = 0.1
	l.TextTransparency = 0
	l.Visible = true
	task.delay(duration or 2.5, function()
		if showId ~= myId then
			return
		end
		local fade = TweenInfo.new(0.3)
		TweenService:Create(l, fade, { BackgroundTransparency = 1, TextTransparency = 1 }):Play()
		task.wait(0.3)
		if showId == myId then
			l.Visible = false
		end
	end)
end

return Toast
