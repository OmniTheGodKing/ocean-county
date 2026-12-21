--!strict
-- Icons drawn from UI instances (frames, rounded corners, strokes, rotation), no images. Each icon is a square holder
-- laid out on a 24 x 24 grid, so it scales to any size. Icons.make(name, parent, size, color) returns the holder and
-- a recolor function. Names: menu, lights, siren, tone, scene, mic, cam, head, brake, horn, exit, hazard, left, right.
-- "mic" also takes setSlash(true) for the muted look, so state never relies on color alone.

local Icons = {}

export type Icon = {
	holder: Frame,
	setColor: (Color3) -> (),
	setSlash: (boolean) -> (),
}

local function bar(parent: Instance, cx: number, cy: number, w: number, h: number, rotation: number, radius: number?): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(cx / 24, cy / 24)
	f.Size = UDim2.fromScale(w / 24, h / 24)
	f.Rotation = rotation
	f.BorderSizePixel = 0
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.Parent = parent
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(radius or 0.5, 0)
	c.Parent = f
	return f
end

-- An outlined shape (ring, rounded box): a transparent frame with a stroke the size of the icon grid
local function ring(parent: Instance, cx: number, cy: number, w: number, h: number, thickness: number, round: number): (Frame, UIStroke)
	local f = bar(parent, cx, cy, w, h, 0, round)
	f.BackgroundTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = thickness
	stroke.Color = Color3.new(1, 1, 1)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = f
	return f, stroke
end

-- Half of a ring, opening toward `side` ("right", "down"): a clipped box with a stroked circle in it
local function arc(parent: Instance, cx: number, cy: number, radius: number, thickness: number, side: string): UIStroke
	local clip = Instance.new("Frame")
	clip.BackgroundTransparency = 1
	clip.ClipsDescendants = true
	clip.AnchorPoint = Vector2.new(0.5, 0.5)
	clip.Parent = parent
	local circle = Instance.new("Frame")
	circle.BackgroundTransparency = 1
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.BorderSizePixel = 0
	circle.Parent = clip
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = circle
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = thickness
	stroke.Color = Color3.new(1, 1, 1)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = circle
	if side == "right" then
		-- the right half of the circle: the clip covers x from cx to cx + radius
		clip.Position = UDim2.fromScale((cx + radius / 2) / 24, cy / 24)
		clip.Size = UDim2.fromScale(radius / 24, (radius * 2) / 24)
		circle.Position = UDim2.fromScale(0, 0.5)
		circle.Size = UDim2.new(2, 0, 1, 0)
	else
		-- the lower half
		clip.Position = UDim2.fromScale(cx / 24, (cy + radius / 2) / 24)
		clip.Size = UDim2.fromScale((radius * 2) / 24, radius / 24)
		circle.Position = UDim2.fromScale(0.5, 0)
		circle.Size = UDim2.new(1, 0, 2, 0)
	end
	return stroke
end

function Icons.make(name: string, parent: Instance, size: number, color: Color3): Icon
	local holder = Instance.new("Frame")
	holder.Name = `Icon_{name}`
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromOffset(size, size)
	holder.Parent = parent
	local px = size / 24 -- one grid unit in pixels
	local fills: { Frame } = {}
	local strokes: { UIStroke } = {}
	local function fill(f: Frame): Frame
		table.insert(fills, f)
		return f
	end
	local function line(cx: number, cy: number, w: number, h: number, rotation: number, radius: number?): Frame
		return fill(bar(holder, cx, cy, w, h, rotation, radius))
	end
	local function outline(cx: number, cy: number, w: number, h: number, thickness: number, round: number)
		local _, stroke = ring(holder, cx, cy, w, h, math.max(1, thickness * px), round)
		table.insert(strokes, stroke)
	end
	local function curve(cx: number, cy: number, radius: number, thickness: number, side: string)
		table.insert(strokes, arc(holder, cx, cy, radius, math.max(1, thickness * px), side))
	end
	local slash: Frame? = nil

	if name == "menu" then
		line(12, 7, 14, 2.4, 0)
		line(12, 12, 14, 2.4, 0)
		line(12, 17, 14, 2.4, 0)
	elseif name == "lights" then
		-- a light bar: body, two end caps, and rays above it
		line(12, 15, 18, 6, 0, 0.45)
		line(12, 10.5, 6, 2.5, 0, 0.5)
		line(5.5, 8, 4, 2, -50)
		line(12, 5, 4, 2, 90)
		line(18.5, 8, 4, 2, 50)
	elseif name == "siren" then
		line(6, 12, 4, 4, 0, 0.5)
		curve(7, 12, 6, 2, "right")
		curve(7, 12, 11, 2, "right")
	elseif name == "tone" then
		line(6, 15, 3, 6, 0, 0.4)
		line(10.5, 11, 3, 14, 0, 0.4)
		line(15, 7, 3, 18, 0, 0.4)
		line(19.5, 13, 3, 10, 0, 0.4)
	elseif name == "scene" then
		line(6, 12, 6, 6, 0, 0.5)
		line(14, 6.5, 8, 2.2, -32)
		line(15, 12, 9, 2.2, 0)
		line(14, 17.5, 8, 2.2, 32)
	elseif name == "mic" then
		outline(12, 9, 6.5, 11, 2, 0.5)
		curve(12, 12, 6.5, 2, "down")
		line(12, 20, 2.2, 3, 0, 0.2)
		line(12, 21.5, 8, 2, 0)
		local cut = bar(holder, 12, 12, 2.6, 25, -45, 0.5)
		cut.BackgroundColor3 = color
		cut.Visible = false
		cut.ZIndex = 5
		slash = cut
	elseif name == "cam" then
		outline(12, 12, 18, 12, 2, 0.2)
		line(12, 12, 5, 5, 0, 0.5)
		line(18, 8, 2, 2, 0, 0.5)
	elseif name == "head" then
		line(15, 12, 8, 9, 0, 0.5)
		line(7, 7.5, 6, 2, 10)
		line(7, 12, 6, 2, 0)
		line(7, 16.5, 6, 2, -10)
	elseif name == "brake" then
		outline(12, 12, 18, 18, 2, 0.5)
		line(10, 12, 2.2, 8, 0, 0.2)
		line(13, 9, 5, 2.2, 0)
		line(15, 11, 2.2, 4, 0)
		line(13, 13, 5, 2.2, 0)
	elseif name == "horn" then
		line(7, 12, 5, 6, 0, 0.2)
		line(11, 12, 6, 6, 45, 0.15)
		curve(14, 12, 4.5, 2, "right")
		curve(14, 12, 8, 2, "right")
	elseif name == "exit" then
		line(6, 12, 2.2, 15, 0, 0.3)
		line(9, 5, 6, 2.2, 0)
		line(9, 19, 6, 2.2, 0)
		line(14, 12, 10, 2.4, 0)
		line(17.5, 9.2, 5, 2.4, 45)
		line(17.5, 14.8, 5, 2.4, -45)
	elseif name == "left" or name == "right" then
		local dir = if name == "left" then -1 else 1
		line(12 - dir * 2, 8, 9, 3.2, 45 * dir)
		line(12 - dir * 2, 16, 9, 3.2, -45 * dir)
		line(12 + dir * 1, 12, 8, 3.2, 0)
	elseif name == "hazard" then
		-- two chevrons pointing outward
		line(7, 9, 6, 2.6, -45)
		line(7, 15, 6, 2.6, 45)
		line(17, 9, 6, 2.6, 45)
		line(17, 15, 6, 2.6, -45)
		line(12, 12, 3, 3, 45, 0.15)
	end

	local function setColor(c: Color3)
		for _, f in fills do
			f.BackgroundColor3 = c
		end
		for _, s in strokes do
			s.Color = c
		end
		if slash then
			slash.BackgroundColor3 = c
		end
	end
	setColor(color)

	return {
		holder = holder,
		setColor = setColor,
		setSlash = function(on: boolean)
			if slash then
				slash.Visible = on
			end
		end,
	}
end

return Icons
