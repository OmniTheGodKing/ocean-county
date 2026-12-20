--!strict
-- The one place the client reads how much money the player has. Today that is the Cash attribute; when a
-- separate bank balance arrives, only this file changes (HUD, Onboarding and anything else call getMoney).

local Players = game:GetService("Players")

local Money = {}

local player = Players.LocalPlayer

-- Money in hand
function Money.getMoney(): number
	local cash = player:GetAttribute("Cash")
	return if typeof(cash) == "number" then cash else 0
end

-- Calls back whenever the amount may have changed. Returns the connection.
function Money.onChanged(callback: () -> ()): RBXScriptConnection
	return player:GetAttributeChangedSignal("Cash"):Connect(callback)
end

return Money
