--!nonstrict
-- Picks a detail tier (1 low, 2 medium, 3 high) from measured frame time, not from the device name.
local UserInputService = game:GetService("UserInputService")

local Quality = { tier = 3 }
if UserInputService.PreferredInput == Enum.PreferredInput.Touch then Quality.tier = 2 end

local SLOW, FAST = 0.022, 0.0175
local acc, frames = 0, 0
local goodFor, upgradeAfter, lastUp = 0, 10, -1e9
local clock = 0
local FIXED = { low = 1, mid = 2, high = 3 }
local fixed = false -- game setting "quality"; false = measure ("auto")

function Quality.setMode(mode: string)
	fixed = FIXED[mode] ~= nil
	if fixed then Quality.tier = FIXED[mode] end
	acc, frames, goodFor = 0, 0, 0
end

function Quality.step(dt: number)
	if fixed then return end
	acc += dt
	frames += 1
	clock += dt
	if acc < 2 then return end
	local avg = acc / frames
	if avg > SLOW then
		goodFor = 0
		if Quality.tier > 1 then
			Quality.tier -= 1
			-- an upgrade that did not hold makes the next one wait longer
			if clock - lastUp < 20 then upgradeAfter = math.min(upgradeAfter * 2, 120) end
		end
	elseif avg < FAST then
		goodFor += acc
		if goodFor >= upgradeAfter and Quality.tier < 3 then
			Quality.tier += 1
			goodFor = 0
			lastUp = clock
		end
	else
		goodFor = 0
	end
	acc, frames = 0, 0
end

return Quality
