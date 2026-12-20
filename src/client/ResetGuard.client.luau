--!strict
-- Roblox's own reset button is off while this player is cuffed or wanted (blueprint: no resetting in either state)
-- and comes back when neither is true, including when the wanted timer simply runs out. The server enforces it too
-- (this only takes the button away). Wanted comes from my own PrivateStatus, never from other players.

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local PrivateState = require(script.Parent:WaitForChild("PrivateState"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local player = Players.LocalPlayer

local blocked: boolean? = nil -- what the button was last set to (nil = not set yet)
local applying = false

local function shouldBlock(): boolean
	return player:GetAttribute("Cuffed") == true or PrivateState.isWanted()
end

-- SetCore can fail for a moment after joining, so retry until it registers
local function apply()
	if applying then
		return
	end
	applying = true
	task.spawn(function()
		while true do
			local want = shouldBlock()
			if want == blocked then
				break
			end
			local ok = pcall(function()
				StarterGui:SetCore("ResetButtonCallback", not want)
			end)
			if ok then
				local before = blocked
				blocked = want
				if want and before ~= true then
					Toast.show("You can't reset while wanted or cuffed.")
				end
			else
				task.wait(0.5)
			end
		end
		applying = false
	end)
end

player:GetAttributeChangedSignal("Cuffed"):Connect(apply)
PrivateState.onChanged(apply)

-- The timer running out sends no event, so check it now and then
task.spawn(function()
	while true do
		if shouldBlock() ~= blocked then
			apply()
		end
		task.wait(1)
	end
end)
apply()
