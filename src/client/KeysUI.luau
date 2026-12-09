--!strict
-- Car keys section shared by the V menu and the phone Vehicles app. Server state arrives over CarKeys
-- ("state", { mine = holders of my car, borrowed = cars lent to me }); actions go back as "grant" / "revoke".
-- The server validates everything: this only lists and asks.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UI = require(script.Parent:WaitForChild("UI"))

local carKeys = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CarKeys") :: RemoteEvent
local player = Players.LocalPlayer

local NEARBY_RANGE = 30

local KeysUI = {}

local mine: { any } = {}
local borrowed: { any } = {}
local picking = false
local listeners: { () -> () } = {}

carKeys.OnClientEvent:Connect(function(kind: unknown, data: unknown)
	if kind ~= "state" or typeof(data) ~= "table" then
		return
	end
	local d = data :: { [string]: unknown }
	mine = if typeof(d.mine) == "table" then d.mine :: { any } else {}
	borrowed = if typeof(d.borrowed) == "table" then d.borrowed :: { any } else {}
	for _, fn in listeners do
		fn()
	end
end)

-- Called whenever the key lists change (so an open panel can redraw)
function KeysUI.onChange(fn: () -> ())
	table.insert(listeners, fn)
end

-- Players within range of me, nearest first
local function nearbyPlayers(): { Player }
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local found: { { p: Player, d: number } } = {}
	if root and root:IsA("BasePart") then
		for _, other in Players:GetPlayers() do
			local otherRoot = other ~= player and other.Character and other.Character:FindFirstChild("HumanoidRootPart")
			if otherRoot and otherRoot:IsA("BasePart") then
				local d = (otherRoot.Position - root.Position).Magnitude
				if d <= NEARBY_RANGE then
					table.insert(found, { p = other, d = d })
				end
			end
		end
	end
	table.sort(found, function(a, b)
		return a.d < b.d
	end)
	local list = {}
	for _, item in found do
		table.insert(list, item.p)
	end
	return list
end

-- Adds the Keys section to `list`. `rerender` redraws the host panel (used when the picker opens or closes).
function KeysUI.render(list: Instance, rerender: () -> ())
	UI.label(list, "Keys", 15, UI.TEXT)
	for _, b in borrowed do
		UI.label(list, `You have keys to {tostring(b.owner)}'s {tostring(b.name)} ({tostring(b.plate)})`, 13)
	end
	if #mine == 0 then
		UI.label(list, "Nobody has keys to your spawned car.", 13)
	end
	for _, h in mine do
		local userId = tonumber(h.userId)
		UI.button(list, `Revoke {tostring(h.name)}'s keys`, function()
			if userId then
				carKeys:FireServer("revoke", userId)
			end
		end, UI.BAD)
	end
	if not picking then
		UI.button(list, "Give keys", function()
			picking = true
			rerender()
		end, UI.ACCENT)
		return
	end
	UI.label(list, "Players nearby (30 studs)", 13)
	local near = nearbyPlayers()
	if #near == 0 then
		UI.label(list, "Nobody close. Type a name below instead.", 13)
	end
	for _, other in near do
		UI.button(list, other.DisplayName, function()
			carKeys:FireServer("grant", other.UserId)
			picking = false
			rerender()
		end, UI.DARK)
	end
	local box = UI.textbox(list, "Or type a player name")
	UI.button(list, "Give keys to that name", function()
		local text = box.Text
		if #text >= 2 then
			carKeys:FireServer("grant", text)
			picking = false
			rerender()
		end
	end, UI.ACCENT)
	UI.button(list, "Cancel", function()
		picking = false
		rerender()
	end, UI.PANEL)
end

-- Ask the server for the current lists (a client that loaded late)
function KeysUI.sync()
	carKeys:FireServer("sync")
end

KeysUI.sync()

return KeysUI
