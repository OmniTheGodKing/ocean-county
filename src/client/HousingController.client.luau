--!strict
-- Home panel: your home, lease time left, spawn / lock toggles, guest list, and (at the Realty
-- office) the buy / rent list. A "Home" button sits on the Dispatch action bar. The server
-- decides everything; this just asks and shows.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UI = require(script.Parent:WaitForChild("UI"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local housing = remotes:WaitForChild("Housing") :: RemoteFunction
local openMenu = remotes:WaitForChild("OpenMenu") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("Housing", 20)
local panel, list = UI.panel(gui, "Home", 420)

local busy = false
local showPicker = false
local pendingTier: string? = nil -- a buy waiting on the "No refund" confirm

local render: () -> ()

local function call(...: any): any
	if busy then
		return nil
	end
	busy = true
	local args = { ... }
	local ok, result = pcall(function()
		return housing:InvokeServer(table.unpack(args))
	end)
	busy = false
	return if ok then result else nil
end

-- Sends an action, shows the server's message if it refused, then redraws
local function act(...: any)
	local result = call(...)
	if typeof(result) == "table" and result.ok == false and typeof(result.message) == "string" then
		Toast.show(result.message)
	end
	render()
end

local function timeLeft(seconds: number): string
	if seconds <= 0 then
		return "expired"
	end
	local days = math.floor(seconds / 86400)
	local hours = math.floor(seconds % 86400 / 3600)
	local minutes = math.floor(seconds % 3600 / 60)
	if days > 0 then
		return `{days}d {hours}h left`
	end
	return `{hours}h {minutes}m left`
end

function render()
	local info = call("info")
	UI.clear(list)
	if typeof(info) ~= "table" or typeof(info.home) ~= "table" then
		UI.label(list, "Couldn't load your home info. Try again in a moment.", 15, UI.TEXT)
		return
	end
	local home = info.home
	local hasHome = home.tier ~= ""

	-- Current home
	if hasHome then
		UI.label(list, home.name, 18, UI.TEXT)
		if home.tier == "apartment" then
			UI.label(list, `Lease: {timeLeft(home.rentUntil - info.now)}`, 14)
		else
			UI.label(list, "Owned", 14)
		end
		if not info.claimed then
			UI.label(list, "No free plot of yours in this server right now. Your home is still yours.", 14, UI.BAD)
		end
		UI.button(list, if home.spawnAtHome then "Spawn at home: ON" else "Spawn at home: OFF", function()
			act("setSpawn", not home.spawnAtHome)
		end, if home.spawnAtHome then UI.GOOD else UI.DARK)
		UI.button(list, if home.locked then "Door: LOCKED" else "Door: unlocked", function()
			act("lock", not home.locked)
		end, if home.locked then UI.BAD else UI.DARK)

		-- Guests
		UI.label(list, "Guests (can enter when locked)", 15, UI.TEXT)
		local guestIds: { [number]: boolean } = {}
		for _, guest in home.guests do
			guestIds[guest.userId] = true
			UI.button(list, `Remove {guest.name}`, function()
				act("guest", guest.userId, false)
			end)
		end
		if next(home.guests) == nil then
			UI.label(list, "None online.", 13)
		end
		UI.button(list, if showPicker then "Hide player list" else "Add a guest", function()
			showPicker = not showPicker
			render()
		end, UI.ACCENT)
		if showPicker then
			local any = false
			for _, other in Players:GetPlayers() do
				if other ~= player and not guestIds[other.UserId] then
					any = true
					UI.button(list, `Add {other.DisplayName}`, function()
						act("guest", other.UserId, true)
					end)
				end
			end
			if not any then
				UI.label(list, "Nobody else is in this server.", 13)
			end
		end
	else
		UI.label(list, "You don't have a home. Visit Ocean County Realty in Greenville to rent or buy one.", 15, UI.TEXT)
	end

	-- Realty
	if info.nearRealty then
		UI.label(list, "Ocean County Realty", 16, UI.TEXT)
		local pending = pendingTier
		if pending then
			local tier: any = nil
			for _, t in info.tiers do
				if t.id == pending then
					tier = t
				end
			end
			if tier then
				UI.label(list, `This replaces your {home.name}. No refund. Continue with the {tier.name} for {UI.money(tier.price)}?`, 15, UI.TEXT)
				UI.button(list, "Confirm", function()
					pendingTier = nil
					act("buy", tier.id)
				end, UI.GOOD)
				UI.button(list, "Cancel", function()
					pendingTier = nil
					render()
				end)
			else
				pendingTier = nil
			end
		else
			for _, tier in info.tiers do
				local text = if tier.rentDays then `{tier.name}: {UI.money(tier.price)} for {tier.rentDays} days` else `{tier.name}: {UI.money(tier.price)}`
				UI.button(list, text, function()
					local replaces = hasHome and home.tier ~= tier.id
					if replaces then
						pendingTier = tier.id
						render()
					else
						act("buy", tier.id)
					end
				end, UI.ACCENT)
			end
		end
	end
end

local function open()
	pendingTier = nil
	showPicker = false
	panel.Visible = true
	render()
end

openMenu.OnClientEvent:Connect(function(name: unknown)
	if name == "Realty" then
		open()
	end
end)

-- Button on the shared action bar
local button: TextButton? = nil
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = UI.PANEL
	b.Text = "Home"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 24
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(function()
		if panel.Visible then
			panel.Visible = false
		else
			open()
		end
	end)
	button = b
end)

task.spawn(function()
	while true do
		local b = button
		if b then
			b.Visible = player.Character ~= nil
		end
		task.wait(0.5)
	end
end)
