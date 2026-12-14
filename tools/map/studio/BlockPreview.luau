--!strict
-- Studio-only preview of mesh-built city blocks. No asset uploads: every
-- piece is merged into in-memory EditableMeshes. Review tool, not game code.
--
-- Run (edit mode, command bar or execute_luau):
--   require(game.ServerStorage.BlockPreview).build()                        all of downtown
--   require(game.ServerStorage.BlockPreview).build({ only = "main_cedar" })  one block file

local AssetService = game:GetService("AssetService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BlockPreview = {}

local TRI_SOFT_CAP = 19500 -- engine hard cap is 20000 tris / 60000 verts
local VERT_SOFT_CAP = 59000
local YIELD_EVERY = 1500 -- faces between task.wait()
local TAG = "BlockPreview"

-- Keep EditableMeshes referenced so the MeshParts keep their geometry.
local liveMeshes: { EditableMesh } = {}

export type Report = {
	buildings: number,
	meshParts: number,
	triangles: number,
	maxChunk: number,
	partsRemoved: number,
	perBuilding: { [string]: { tris: number, parts: number } },
}

type Bucket = { quads: { number }, tris: { number }, triCount: number, vertCount: number }
type Piece = { buckets: { [string]: Bucket }, slotNames: { string } }
type Chunk = {
	em: EditableMesh,
	index: number,
	tris: number,
	verts: number,
	min: Vector3,
	max: Vector3,
	normals: { [Vector3]: number }, -- one per direction: a mesh holds 60,000 normals and every face also makes its own
}

-- Blender (x, y, z), z up, to Roblox (x, z, -y). Det = +1, so winding is kept.
local function toRoblox(x: number, y: number, z: number): Vector3
	return Vector3.new(x, z, -y)
end

-- Quarter turns counter-clockwise about Blender +Z.
local function rotateZ(x: number, y: number, turns: number): (number, number)
	local r = turns % 4
	if r == 0 then
		return x, y
	elseif r == 1 then
		return -y, x
	elseif r == 2 then
		return -x, -y
	end
	return y, -x
end

local function color3(c: any): Color3
	local r, g, b = c[1], c[2], c[3]
	if r > 1 or g > 1 or b > 1 then
		return Color3.fromRGB(r, g, b)
	end
	return Color3.new(r, g, b)
end

-- Group each kit piece's faces by slot name, once.
local function prepKit(kit: any): { [string]: Piece }
	local out: { [string]: Piece } = {}
	for name, p in kit.pieces do
		local slots: { string } = p.slots
		local buckets: { [string]: Bucket } = {}
		local function bucket(idx: number): Bucket
			local s = slots[idx + 1] or "Default"
			local b = buckets[s]
			if not b then
				b = { quads = {}, tris = {}, triCount = 0, vertCount = 0 }
				buckets[s] = b
			end
			return b
		end
		local q = p.q or {}
		for i = 1, #q, 5 do
			local b = bucket(q[i + 4])
			table.move(q, i, i + 3, #b.quads + 1, b.quads)
			b.triCount += 2
			b.vertCount += 4
		end
		local t = p.t or {}
		for i = 1, #t, 4 do
			local b = bucket(t[i + 3])
			table.move(t, i, i + 2, #b.tris + 1, b.tris)
			b.triCount += 1
			b.vertCount += 3
		end
		out[name] = { buckets = buckets, slotNames = slots }
	end
	return out
end

local function newChunk(index: number): Chunk
	return {
		em = AssetService:CreateEditableMesh(),
		index = index,
		tris = 0,
		verts = 0,
		min = Vector3.new(math.huge, math.huge, math.huge),
		max = Vector3.new(-math.huge, -math.huge, -math.huge),
		normals = {},
	}
end

-- Add one flat-shaded face (own verts, own normal). Winding follows input.
local function addFace(chunk: Chunk, pts: { Vector3 })
	local em = chunk.em
	local ids = {}
	for i, p in pts do
		ids[i] = em:AddVertex(p)
		chunk.min = chunk.min:Min(p)
		chunk.max = chunk.max:Max(p)
	end
	local n: Vector3
	if #pts == 4 then
		n = (pts[3] - pts[1]):Cross(pts[4] - pts[2])
	else
		n = (pts[2] - pts[1]):Cross(pts[3] - pts[1])
	end
	local dir = if n.Magnitude > 1e-9 then n.Unit else Vector3.yAxis
	local key = Vector3.new(math.round(dir.X * 1000), math.round(dir.Y * 1000), math.round(dir.Z * 1000))
	local nid = chunk.normals[key]
	if not nid then
		nid = em:AddNormal(dir)
		chunk.normals[key] = nid
	end
	local fid
	if #pts == 4 then
		fid = em:AddFace(ids[1], ids[2], ids[3], ids[4])
		em:SetFaceNormals(fid, { nid, nid, nid, nid })
	else
		fid = em:AddTriangle(ids[1], ids[2], ids[3])
		em:SetFaceNormals(fid, { nid, nid, nid })
	end
	chunk.verts += #pts
	chunk.tris += if #pts == 4 then 2 else 1
end

local function applyPalette(part: MeshPart, pal: any?)
	if pal then
		part.Color = color3(pal.color or { 0.6, 0.6, 0.6 })
		local ok, mat = pcall(function()
			return (Enum.Material :: any)[pal.material or "Plastic"]
		end)
		part.Material = if ok and mat then mat else Enum.Material.Plastic
		part.Reflectance = pal.reflectance or 0
	else
		part.Color = Color3.fromRGB(160, 160, 160)
		part.Material = Enum.Material.Plastic
	end
end

-- Chunk vertices are building-relative. CreateMeshPartAsync does not recenter
-- them (Size is the bbox, but the mesh draws around its own origin), so move
-- the vertices to the bbox center and put the part at origin + center.
local function closeChunk(chunk: Chunk, slot: string, origin: Vector3, pal: any?, model: Model): MeshPart
	local center = (chunk.min + chunk.max) / 2
	local lo, hi = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, id in chunk.em:GetVertices() do
		local p = chunk.em:GetPosition(id) - center
		chunk.em:SetPosition(id, p)
		lo, hi = lo:Min(p), hi:Max(p)
	end
	assert((lo + hi).Magnitude < 0.01, `{slot}: mesh is not centered`)
	task.wait()
	local part = AssetService:CreateMeshPartAsync(
		Content.fromObject(chunk.em),
		{ CollisionFidelity = Enum.CollisionFidelity.Box }
	)
	part.Name = if chunk.index == 1 then slot else `{slot}_{chunk.index}`
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	applyPalette(part, pal)
	part.CFrame = CFrame.new(origin + center)
	part.Parent = model
	table.insert(liveMeshes, chunk.em)
	return part
end

local function makeSign(s: any, model: Model)
	local size = s.size or { 8, 2 }
	local p = Instance.new("Part")
	p.Name = "Sign"
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Size = Vector3.new(size[1], size[2], 0.2)
	local pos = Vector3.new(s.pos[1], s.pos[2], s.pos[3])
	local dir = s.dir or { 0, 1 }
	local look = Vector3.new(dir[1], 0, dir[2])
	if look.Magnitude < 1e-6 then
		look = Vector3.new(0, 0, 1)
	end
	-- Front face (-Z) looks along dir, so the text reads from outside.
	p.CFrame = CFrame.lookAt(pos, pos + look.Unit)
	p.Transparency = 1 -- letters only, the storefront fascia is the board

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.Parent = p

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = s.text or ""
	label.TextScaled = true
	label.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
	label.TextColor3 = color3(s.color or { 1, 1, 1 })
	label.Parent = gui
	p.Parent = model
end

local function getParent(withMap: boolean, replaces: { string }): (Instance, number)
	local removed = 0
	if not withMap then
		local f = Instance.new("Folder")
		f.Name = "BlockPreview"
		f:SetAttribute(TAG, true)
		f.Parent = Workspace
		return f, 0
	end
	local mapSrc = ServerStorage:FindFirstChild("Maps")
	local src = mapSrc and mapSrc:FindFirstChild("Downtown")
	if not src then
		error("ServerStorage.Maps.Downtown not found")
	end
	local map = src:Clone()
	map.Name = "Map"
	map:SetAttribute(TAG, true)
	map.Parent = Workspace
	local buildings = map:FindFirstChild("Buildings")
	if not buildings then
		warn("BlockPreview: Map has no Buildings folder")
		return map, 0
	end
	local names = {}
	for _, n in replaces do
		names[n] = true
	end
	-- Exact names only: several buildings share names like "Apartments".
	for _, b in buildings:GetChildren() do
		if names[b.Name] then
			for _, d in b:GetDescendants() do
				if d:IsA("BasePart") then
					removed += 1
				end
			end
			if b:IsA("BasePart") then
				removed += 1
			end
			b:Destroy()
		end
	end
	return buildings, removed
end

function BlockPreview.clear()
	for _, name in { "Map", "BlockPreview" } do
		local f = Workspace:FindFirstChild(name)
		if f and f:GetAttribute(TAG) then
			f:Destroy()
		end
	end
	for _, em in liveMeshes do
		em:Destroy()
	end
	table.clear(liveMeshes)
end

-- Data modules are created by Rojo, so the static require check cannot see them.
local function loadData(m: Instance): any
	return (require :: any)(m)
end

function BlockPreview.build(opts: { map: boolean?, only: string? }?): Report
	local withMap = not (opts and opts.map == false)
	local data = ServerStorage:WaitForChild("BlockData")
	local kit: any = loadData(data:WaitForChild("kit"))
	local only = opts and opts.only
	local todo, replaces = {}, {}
	for _, m in data:GetChildren() do
		if m:IsA("ModuleScript") and m.Name ~= "kit" and (not only or only == m.Name) then
			local block: any = loadData(m)
			table.move(block.replaces or {}, 1, #(block.replaces or {}), #replaces + 1, replaces)
			table.move(block.buildings, 1, #block.buildings, #todo + 1, todo)
		end
	end
	assert(#todo > 0, "no blocks to build")

	BlockPreview.clear()
	for _, name in { "Map", "BlockPreview" } do
		if Workspace:FindFirstChild(name) then
			error(`workspace.{name} exists and was not made by BlockPreview`)
		end
	end

	local pieces = prepKit(kit)
	local parent, removed = getParent(withMap, replaces)
	local report: Report = {
		buildings = 0,
		meshParts = 0,
		triangles = 0,
		maxChunk = 0,
		partsRemoved = removed,
		perBuilding = {},
	}
	local faces = 0
	local function tick()
		faces += 1
		if faces % YIELD_EVERY == 0 then
			task.wait()
		end
	end

	for _, b in todo do
		local origin = Vector3.new(b.origin[1], b.origin[2], b.origin[3])
		local palette = b.palette or {}
		local model = Instance.new("Model")
		model.Name = b.name
		local stat = { tris = 0, parts = 0 }
		local chunks: { [string]: Chunk } = {}
		local order: { string } = {}

		local function close(slot: string)
			local c = chunks[slot]
			if c and c.tris > 0 then
				closeChunk(c, slot, origin, palette[slot], model)
				stat.parts += 1
				stat.tris += c.tris
				report.meshParts += 1
				report.triangles += c.tris
				report.maxChunk = math.max(report.maxChunk, c.tris)
			end
		end

		for _, entry in b.pieces do
			local piece = pieces[entry[1]]
			if not piece then
				warn(`BlockPreview: {b.name}: unknown piece {entry[1]}`)
				continue
			end
			local px, py, pz, rot = entry[2], entry[3], entry[4], entry[5] or 0
			local src = (kit.pieces[entry[1]] :: any).v
			local function pt(i: number): Vector3
				local x, y, z = src[i * 3 + 1], src[i * 3 + 2], src[i * 3 + 3]
				x, y = rotateZ(x, y, rot)
				return toRoblox(x + px, y + py, z + pz)
			end
			for slot, bk in piece.buckets do
				local c = chunks[slot]
				if c and (c.tris + bk.triCount > TRI_SOFT_CAP or c.verts + bk.vertCount > VERT_SOFT_CAP) then
					close(slot)
					c = newChunk(c.index + 1)
					chunks[slot] = c
				elseif not c then
					c = newChunk(1)
					chunks[slot] = c
					table.insert(order, slot)
				end
				assert(c, "chunk")
				for i = 1, #bk.quads, 4 do
					addFace(c, { pt(bk.quads[i]), pt(bk.quads[i + 1]), pt(bk.quads[i + 2]), pt(bk.quads[i + 3]) })
					tick()
				end
				for i = 1, #bk.tris, 3 do
					addFace(c, { pt(bk.tris[i]), pt(bk.tris[i + 1]), pt(bk.tris[i + 2]) })
					tick()
				end
			end
		end
		for _, slot in order do
			if palette[slot] == nil then
				warn(`BlockPreview: {b.name}: slot {slot} has no palette entry`)
			end
			close(slot)
		end

		for _, c in b.collision or {} do
			local p = Instance.new("Part")
			p.Name = "Collision"
			p.Anchored = true
			p.Transparency = 1
			p.CanCollide = true
			p.Size = Vector3.new(c[4], c[5], c[6])
			p.CFrame = CFrame.new(c[1], c[2], c[3])
			p.Parent = model
		end
		for _, s in b.signs or {} do
			makeSign(s, model)
		end

		model.Parent = parent
		report.buildings += 1
		report.perBuilding[b.name] = stat
		task.wait()
	end
	return report
end

return BlockPreview
