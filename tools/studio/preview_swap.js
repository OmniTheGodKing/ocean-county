// node tools/studio/preview_swap.js <temp folder> <bake folder> <glb name without .glb>
// Throwaway place that runs the real PropMeshes swap with a set that has NOT been uploaded yet, held in memory.
// Build it with rojo, then in Edit mode: require(game.ServerScriptService.Server.PropMeshes).run(workspace.Downtown)
const fs = require("fs"), path = require("path"), { execFileSync } = require("child_process");
const [to, bake, name] = process.argv.slice(2), root = path.join(__dirname, "../..");
execFileSync("node", [path.join(__dirname, "pack_preview.js"), to, bake]);
const server = path.join(to, "server");
fs.cpSync(path.join(root, "src/server"), server, { recursive: true });
execFileSync("node", [path.join(root, "tools/map/build_props.js")], { env: { ...process.env, EXTRA: name, OUT: path.join(server, "PropMeshData.luau") } });
const file = path.join(server, "PropMeshes.luau");
let code = fs.readFileSync(file, "utf8");
const swap = (a, b) => { if (code.split(a).length !== 2) throw Error("PropMeshes changed, can't find: " + a); code = code.replace(a, () => b); };
swap("local function load(asset: number): Instance?\n", `local function load(asset: number): Instance?
	if asset == 1 then
		local held = require(game:GetService("ServerStorage").PropPreview).build(CFrame.identity)
		for _, part in held:GetChildren() do
			part:SetAttribute("Memory", true)
		end
		return held
	end
`);
swap("CFrame.new(vector(item.data.mid) * by) * IMPORT_TURN", `CFrame.new(vector(item.data.mid) * by) * (if item.part:GetAttribute("Memory") then CFrame.identity else IMPORT_TURN)`);
fs.writeFileSync(file, code);
const project = JSON.parse(fs.readFileSync(path.join(root, "default.project.json"), "utf8"));
(function abs(t) { for (const [k, v] of Object.entries(t)) if (k === "$path") t[k] = v === "src/server" ? server : path.join(root, v); else if (v && typeof v === "object") abs(v); })(project.tree);
project.tree.ServerStorage = { $className: "ServerStorage", ...(project.tree.ServerStorage || {}), PropData: { $path: path.resolve(to, "data") }, PropPreview: { $path: path.join(__dirname, "PropPreview.luau") } };
fs.writeFileSync(path.join(to, "default.project.json"), JSON.stringify(project));
