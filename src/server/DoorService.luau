--!strict
-- Working doors. The map generator (tools/map/interior.js) makes one Model tagged "Door" per door:
--   Move    swing | slide | roll        Auto   opens by itself for anyone allowed (false = cell doors, which use a prompt)
--   Access  "public" or team ids ("GPD,OCSO")
--   Free    1 or -1: anyone standing on that side (slab's local z) can open it, so nobody gets locked in
--   Reach   studs from the middle of the door that count as "at the door"
--
-- The server decides who gets through: it sets Open and Side on the model and turns the slab's collision on or off.
-- The movement itself is drawn by DoorController on each client, so it's smooth and costs the server nothing.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local CustodyState = require(script.Parent.CustodyState)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(game:GetService("ReplicatedStorage").Shared.Util)

local DoorService = {}

local TICK = 0.2
local CLOSE_SLACK = 2 -- closes this much farther out than it opens, so it doesn't flap
local MIN_OPEN = 1.2 -- seconds
local MAX_RISE = 9 -- studs above or below that still count (upper floors don't open ground floor doors)

type Door = {
	model: Model,
	slabs: { BasePart },
	center: CFrame, -- middle of the doorway, at slab height. Local z points through the door
	width: number,
	auto: boolean,
	public: boolean,
	teams: { [string]: boolean },
	free: number,
	reach: number,
	open: boolean,
	openedAt: number,
}

local doors: { [Model]: Door } = {}

local function setOpen(door: Door, open: boolean, side: number?)
	if door.open == open then
		return
	end
	door.open = open
	door.openedAt = os.clock()
	if open then
		door.model:SetAttribute("Side", side or 1)
	end
	door.model:SetAttribute("Open", open)
	for _, slab in door.slabs do
		slab.CanCollide = not open
		slab.CanQuery = not open -- the server's copy never moves, so bullets and line of sight must ignore it
	end
end

-- Team members always. Anyone on the free side too, unless they're in custody.
local function mayOpen(door: Door, player: Player, side: number): boolean
	if door.public then
		return true
	end
	local teamId = Util.teamIdOf(player)
	if teamId and door.teams[teamId] then
		return true
	end
	return door.free ~= 0 and door.free == side and player:GetAttribute("Cuffed") ~= true and not CustodyState.isJailed(player)
end

local function addPrompt(door: Door)
	local slab = door.slabs[1]
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DoorPrompt"
	prompt.ActionText = if door.open then "Close" else "Open"
	prompt.ObjectText = "Cell door"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = door.reach
	prompt.RequiresLineOfSight = false
	prompt.Parent = slab
	prompt.Triggered:Connect(function(player)
		if not RateLimit.allow(player, "Door", 2) then
			return
		end
		local root = Util.rootOf(player)
		if not root or (root.Position - door.center.Position).Magnitude > door.reach + 4 then
			return
		end
		local side = if door.center:PointToObjectSpace(root.Position).Z >= 0 then 1 else -1
		if mayOpen(door, player, side) then
			setOpen(door, not door.open, side)
			prompt.ActionText = if door.open then "Close" else "Open"
		end
	end)
end

local function add(instance: Instance)
	if not instance:IsA("Model") or doors[instance] or not instance:IsDescendantOf(workspace) then
		return
	end
	local slabs: { BasePart } = {}
	local middle = Vector3.zero
	for _, child in instance:GetChildren() do
		if child.Name == "Slab" and child:IsA("BasePart") then
			table.insert(slabs, child)
			middle += child.Position
		end
	end
	if #slabs == 0 then
		warn(`[DoorService] {instance:GetFullName()} has no Slab`)
		return
	end
	middle /= #slabs
	local access = instance:GetAttribute("Access")
	local teams: { [string]: boolean } = {}
	if typeof(access) == "string" then
		for _, id in string.split(access, ",") do
			teams[id] = true
		end
	end
	local door: Door = {
		model = instance,
		slabs = slabs,
		center = slabs[1].CFrame.Rotation + middle,
		width = slabs[1].Size.X * #slabs,
		auto = instance:GetAttribute("Auto") ~= false,
		public = teams.public == true,
		teams = teams,
		free = (instance:GetAttribute("Free") :: number?) or 0,
		reach = (instance:GetAttribute("Reach") :: number?) or 7,
		open = false,
		openedAt = 0,
	}
	doors[instance] = door
	if instance:GetAttribute("StartOpen") == true then
		setOpen(door, true, 1)
	end
	if not door.auto then
		addPrompt(door)
	end
end

local function step()
	local people: { { player: Player, position: Vector3 } } = {}
	for _, player in Players:GetPlayers() do
		local root = Util.rootOf(player)
		if root then
			table.insert(people, { player = player, position = root.Position })
		end
	end
	for _, door in doors do
		if not door.auto then
			continue
		end
		local wanted = false
		local side = 1
		for _, person in people do
			local offset = person.position - door.center.Position
			local distance = Vector2.new(offset.X, offset.Z).Magnitude
			local limit = if door.open then door.reach + CLOSE_SLACK else door.reach
			if distance > limit or math.abs(offset.Y) > MAX_RISE then
				continue
			end
			local away = door.center:VectorToObjectSpace(offset)
			local theirSide = if away.Z >= 0 then 1 else -1
			-- Anyone already in the doorway keeps it open, so it never shuts on a person
			local inDoorway = door.open and math.abs(away.Z) < 2 and math.abs(away.X) < door.width / 2 + 1
			if inDoorway or mayOpen(door, person.player, theirSide) then
				wanted = true
				side = theirSide
				break
			end
		end
		if wanted then
			setOpen(door, true, side)
		elseif door.open and os.clock() - door.openedAt > MIN_OPEN then
			setOpen(door, false)
		end
	end
end

function DoorService.start()
	for _, instance in CollectionService:GetTagged("Door") do
		add(instance)
	end
	CollectionService:GetInstanceAddedSignal("Door"):Connect(function(instance)
		task.defer(add, instance) -- let the whole model arrive first
	end)
	CollectionService:GetInstanceRemovedSignal("Door"):Connect(function(instance)
		doors[instance :: Model] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(TICK)
			step()
		end
	end)
end

return DoorService
