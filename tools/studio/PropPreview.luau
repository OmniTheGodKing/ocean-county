--!strict
-- Studio-only: shows a baked Blender prop (mesh + color, normal, roughness, metal) straight from memory.
-- Nothing is uploaded and the place never needs saving. Data comes from tools/blender/props/*.py via pack_preview.js.
--   require(game.ServerStorage.PropPreview).build(CFrame.new())   (DeskStage and LobbyStage add a room, lights and a player)

local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")
local HttpService = game:GetService("HttpService")

local SIZE = 1024
-- keeps the in-memory meshes and images alive
-- selene: allow(unused_variable)
local live: { any } = {}

local function unpackData(value: StringValue): buffer
	return EncodingService:DecompressBuffer(
		EncodingService:Base64Decode(buffer.fromstring(value.Value)),
		Enum.CompressionAlgorithm.Zstd
	)
end

-- channels: 3 = color or normal, 1 = gray, 0 = black with the byte as opacity
local function image(data: buffer, offset: number, channels: number): EditableImage
	local pixels = buffer.create(SIZE * SIZE * 4)
	for i = 0, SIZE * SIZE - 1 do
		local from, to = offset + i * math.max(channels, 1), i * 4
		local v = buffer.readu8(data, from)
		if channels == 3 then
			buffer.writeu32(
				pixels,
				to,
				0xFF000000 + v + buffer.readu8(data, from + 1) * 256 + buffer.readu8(data, from + 2) * 65536
			)
		elseif channels == 1 then
			buffer.writeu32(pixels, to, 0xFF000000 + v * 0x010101)
		else
			buffer.writeu32(pixels, to, v * 0x1000000)
		end
	end
	local img = AssetService:CreateEditableImage({ Size = Vector2.new(SIZE, SIZE) })
	img:WritePixelsBuffer(Vector2.zero, Vector2.new(SIZE, SIZE), pixels)
	table.insert(live, img)
	return img
end

-- raw RGBA with a w,h header (vehicle_preview.js): any size up to 1024, uv-mapped meshes
local function rawImage(data: buffer): EditableImage
	local w, h = buffer.readu32(data, 0), buffer.readu32(data, 4)
	local pixels = buffer.create(w * h * 4)
	buffer.copy(pixels, 0, data, 8, w * h * 4)
	local img = AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
	img:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), pixels)
	table.insert(live, img)
	return img
end

local function surface(data: buffer, shade: boolean): SurfaceAppearance
	if shade then
		local look = AssetService:CreateSurfaceAppearanceAsync({ ColorMap = Content.fromObject(image(data, 0, 0)) })
		look.AlphaMode = Enum.AlphaMode.Transparency
		return look
	end
	local count = SIZE * SIZE
	return AssetService:CreateSurfaceAppearanceAsync({
		ColorMap = Content.fromObject(image(data, 0, 3)),
		NormalMap = Content.fromObject(image(data, count * 3, 3)),
		RoughnessMap = Content.fromObject(image(data, count * 6, 1)),
		MetalnessMap = Content.fromObject(image(data, count * 7, 1)),
	})
end

local function mesh(data: buffer): (EditableMesh, Vector3)
	local nv, nn, nu, nf =
		buffer.readu32(data, 0), buffer.readu32(data, 4), buffer.readu32(data, 8), buffer.readu32(data, 12)
	local at = 16
	local function vec3(): Vector3
		local v = Vector3.new(buffer.readf32(data, at), buffer.readf32(data, at + 4), buffer.readf32(data, at + 8))
		at += 12
		return v
	end
	local em = AssetService:CreateEditableMesh()
	local points, lo, hi = table.create(nv), Vector3.one * math.huge, Vector3.one * -math.huge
	for i = 1, nv do
		points[i] = vec3()
		lo, hi = lo:Min(points[i]), hi:Max(points[i])
	end
	local center = (lo + hi) / 2
	local v, n, u = table.create(nv), table.create(nn), table.create(nu)
	for i = 1, nv do
		v[i] = em:AddVertex(points[i] - center)
	end
	for i = 1, nn do
		n[i] = em:AddNormal(vec3())
	end
	for i = 1, nu do
		u[i] = em:AddUV(Vector2.new(buffer.readf32(data, at), buffer.readf32(data, at + 4)))
		at += 8
	end
	for f = 1, nf do
		local c = table.create(9)
		for k = 0, 8 do
			c[k + 1] = buffer.readu32(data, at + k * 4) + 1
		end
		at += 36
		local face = em:AddTriangle(v[c[1]], v[c[4]], v[c[7]])
		em:SetFaceNormals(face, { n[c[2]], n[c[5]], n[c[8]] })
		em:SetFaceUVs(face, { u[c[3]], u[c[6]], u[c[9]] })
		if f % 2500 == 0 then
			task.wait()
		end
	end
	table.insert(live, em)
	return em, center
end

type Maps = { c: string, n: string?, r: string?, m: string? }
type Group = {
	at: { { number } },
	tex: string?,
	shade: string?,
	neon: { number }?,
	color: { number }?,
	maps: Maps?,
	cutout: boolean?,
}

local PropPreview = {}

function PropPreview.build(origin: CFrame): Model
	local store = script.Parent:WaitForChild("PropData")
	local scene = HttpService:JSONDecode((store:FindFirstChild("scene") :: StringValue).Value)
	local meshes, textures = store:FindFirstChild("mesh") :: Instance, store:FindFirstChild("tex") :: Instance
	local model = Instance.new("Model")
	model.Name = "PropPreview"
	local looks: { [string]: SurfaceAppearance } = {}
	local pictures: { [string]: EditableImage } = {}
	local images = store:FindFirstChild("img")
	local function picture(name: string): Content
		if not pictures[name] then
			pictures[name] = rawImage(unpackData((images :: Instance):FindFirstChild(name) :: StringValue))
			task.wait()
		end
		return Content.fromObject(pictures[name])
	end
	for name, group: Group in scene.groups do
		local em, center = mesh(unpackData(meshes:FindFirstChild(name) :: StringValue))
		local part =
			AssetService:CreateMeshPartAsync(Content.fromObject(em), { CollisionFidelity = Enum.CollisionFidelity.Box })
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		local tex = group.tex or group.shade
		if tex then
			if not looks[tex] then
				looks[tex] = surface(unpackData(textures:FindFirstChild(tex) :: StringValue), group.shade ~= nil)
				task.wait()
			end
			looks[tex]:Clone().Parent = part
		end
		local maps = group.maps
		if maps then
			local key = maps.c .. (maps.n or "") .. (maps.r or "") .. tostring(group.cutout)
			if not looks[key] then
				local look = AssetService:CreateSurfaceAppearanceAsync({
					ColorMap = picture(maps.c),
					NormalMap = if maps.n then picture(maps.n) else nil,
					RoughnessMap = if maps.r then picture(maps.r) else nil,
					MetalnessMap = if maps.m then picture(maps.m) else nil,
				})
				if group.cutout then
					look.AlphaMode = Enum.AlphaMode.Transparency
				end
				looks[key] = look
			end
			looks[key]:Clone().Parent = part
		end
		local flat = group.neon or group.color
		if flat then
			part.Color = Color3.fromRGB(flat[1], flat[2], flat[3])
			part.Material = if group.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
		if group.shade then
			part.Transparency = 0.02 -- at 0 Studio draws the soft shadows as hard black cutouts
		end
		part.CastShadow = group.neon == nil and group.shade == nil
		for i, p in group.at do
			local copy = if i == 1 then part else part:Clone()
			copy.CFrame = origin
				* CFrame.new(p[1], p[2], p[3])
				* CFrame.Angles(0, math.rad(p[4]), 0)
				* CFrame.new(center)
			copy.Parent = model
		end
		task.wait()
	end
	model.Parent = workspace
	return model
end

return PropPreview
