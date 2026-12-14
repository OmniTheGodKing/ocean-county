--!strict
-- Sends admin commands typed in chat (":money name 500" or "/money name 500") to the server.
-- The server ignores anyone who isn't an admin (see AdminService).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local adminCommand = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("AdminCommand") :: RemoteEvent

-- Every command AdminService knows. Add new ones here too, or typing them in chat does nothing.
local COMMANDS = {
	kick = true, ban = true, unban = true, log = true, bodycam = true, tp = true, bring = true, team = true,
	arrests = true, jail = true, release = true, money = true, dmg = true, reports = true, flags = true, unwant = true,
	clear = true, rank = true, hours = true, stats = true, cert = true, weather = true, outage = true, debris = true,
	snow = true, clearweather = true, time = true, medical = true, fire = true, collision = true, director = true, camfine = true,
	speed = true, signals = true, evidence = true, announce = true,
}

TextChatService.SendingMessage:Connect(function(message: TextChatMessage)
	local text = message.Text
	local prefix = string.sub(text, 1, 1)
	local name = string.lower(string.match(text, "^[:/](%a+)") or "")
	if (prefix == ":" or prefix == "/") and COMMANDS[name] then
		adminCommand:FireServer(":" .. string.sub(text, 2))
	end
end)
