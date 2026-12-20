--!strict
-- Studio-only, Edit mode: puts uniform gear that is not uploaded yet on a plain R15 avatar.
-- Set up by vehicle_preview.js with the gear .glb. Pieces are named after the body part they sit on
-- (assets/uniforms/<agency>/manifest.json) and welded at the manifest offset.

local Players = game:GetService("Players")

local Stage = {}

export type Node = { bodyPart: string, offset: { number } }

-- nodes = manifest.nodes. shirt/pants = content ids, or nil for flat colors
function Stage.show(at: CFrame, nodes: { [string]: Node }, shirt: string?, pants: string?): Model
	local description = Instance.new("HumanoidDescription")
	local skin = Color3.fromRGB(204, 142, 105)
	for _, limb in { "Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" } do
		(description :: any)[limb .. "Color"] = skin
	end
	local char = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	char.Name = "Uniform stage"
	for _, child in char:GetChildren() do
		if child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") then
			child:Destroy()
		end
	end
	if shirt then
		local made = Instance.new("Shirt")
		made.ShirtTemplate = shirt
		made.Parent = char
	end
	if pants then
		local made = Instance.new("Pants")
		made.PantsTemplate = pants
		made.Parent = char
	end
	char.Parent = workspace
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	root.Anchored = true
	char:PivotTo(at)
	local gear = (require(script.Parent.PropPreview) :: any).build(CFrame.identity) :: Model
	for _, piece in gear:GetChildren() do
		local node = nodes[piece.Name]
		local body = node and char:FindFirstChild(node.bodyPart)
		if piece:IsA("MeshPart") and body and body:IsA("BasePart") then
			piece.Name = "Gear" .. piece.Name
			piece.Anchored, piece.Massless = false, true
			piece.CFrame = body.CFrame * CFrame.new(node.offset[1], node.offset[2], node.offset[3])
			local weld = Instance.new("WeldConstraint")
			weld.Part0, weld.Part1, weld.Parent = body, piece, piece
			piece.Parent = char
		end
	end
	gear:Destroy()
	return char
end

return Stage
