--!strict
-- Sends admin commands typed in chat (":money name 500" or "/money name 500") to the server.
-- The server ignores anyone who isn't an admin (see AdminService).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local adminCommand = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("AdminCommand") :: RemoteEvent

local COMMANDS = {
	kick = true, ban = true, unban = true, tp = true, bring = true, team = true,
	jail = true, release = true, money = true, unwant = true, fire = true, announce = true,
}

TextChatService.SendingMessage:Connect(function(message: TextChatMessage)
	local text = message.Text
	local prefix = string.sub(text, 1, 1)
	local name = string.lower(string.match(text, "^[:/](%a+)") or "")
	if (prefix == ":" or prefix == "/") and COMMANDS[name] then
		adminCommand:FireServer(":" .. string.sub(text, 2))
	end
end)
