--!strict
-- Server check that a ProximityPrompt hold really happened: it began on the server, lasted long enough
-- (not released early), and the player is still near the target when it finishes. Leaf module. Shared by
-- robbery, Public Works tasks and job work spots.
--
--   local tracker = HoldCheck.track(prompt)
--   prompt.Triggered:Connect(function(player)
--       local ok, why = tracker.check(player, minSeconds, anchor, range)   -- why: "hold" | "far"
--
-- Triggered and PromptButtonHoldEnded can arrive in either order: a hold that ended before minSeconds is
-- rejected whichever event comes first, and a hold that ends after completing is not held against them.

local Players = game:GetService("Players")

export type Tracker = {
	check: (player: Player, minSeconds: number, anchor: BasePart, range: number) -> (boolean, string?),
}

local HoldCheck = {}

-- Fraction of a prompt's hold that must really have been held (network slack)
HoldCheck.SLACK_FRACTION = 0.7

function HoldCheck.track(prompt: ProximityPrompt): Tracker
	local began: { [Player]: number } = {}
	local ended: { [Player]: number } = {} -- hold length when the player let go (until used or the next hold)
	prompt.PromptButtonHoldBegan:Connect(function(player)
		began[player] = os.clock()
		ended[player] = nil
	end)
	prompt.PromptButtonHoldEnded:Connect(function(player)
		local start = began[player]
		if start then
			ended[player] = os.clock() - start
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		began[player] = nil
		ended[player] = nil
	end)
	return {
		check = function(player, minSeconds, anchor, range)
			local start = began[player]
			local letGo = ended[player]
			began[player] = nil -- one hold, one use
			ended[player] = nil
			if not start or os.clock() - start < minSeconds then
				return false, "hold"
			end
			-- Released before the hold was long enough (HoldEnded came first), then a stray Triggered
			if letGo and letGo < minSeconds then
				return false, "hold"
			end
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not root or not root:IsA("BasePart") or not anchor.Parent or (root.Position - anchor.Position).Magnitude > range then
				return false, "far"
			end
			return true, nil
		end,
	}
end

return HoldCheck
