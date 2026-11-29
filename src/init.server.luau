-- Avatar Studio: avatar shop + avatar editor for Roblox Studio rigs.
-- Build: rojo build -o "%LOCALAPPDATA%\Roblox\Plugins\AvatarStudio.rbxm"
if not plugin then
	return
end

local RunService = game:GetService("RunService")

-- The accessory move/rotate tool loosens an accessory's joint while it's active.
-- If Studio saved, closed or started a play test in that state, put it back.
local function reattachLoosened()
	for _, d in workspace:GetDescendants() do
		if d:GetAttribute("AS_JointOff") then
			pcall(function()
				(d :: any).Enabled = true
				d:SetAttribute("AS_JointOff", nil)
			end)
		end
	end
end

-- Plugins also run inside play-test DataModels. There we show no UI at all; we
-- only clear any preview pose that was copied over from edit mode (e.g. the
-- user pressed Play while an emote was paused), so rigs start at rest.
if RunService:IsRunning() then
	reattachLoosened()
	local Players = game:GetService("Players")
	local function isPlayerCharacter(model: Instance): boolean
		return Players:GetPlayerFromCharacter(model) ~= nil
	end
	for _, d in workspace:GetDescendants() do
		if (d:IsA("Motor6D") or d.ClassName == "AnimationConstraint") then
			local model = d:FindFirstAncestorOfClass("Model")
			if model and not isPlayerCharacter(model) and (d :: any).Transform ~= CFrame.identity then
				pcall(function()
					(d :: any).Transform = CFrame.identity
				end)
			end
		end
	end
	return
end

reattachLoosened()
require(script.App)(plugin)
