--!nonstrict
-- SelfMark (owner: POLISH): a thin outline on the player's own character during a run, drawn over
-- everything, so the character can be found inside a crowd of big enemies. One Highlight, nothing per frame.
local Players = game:GetService("Players")

local SelfMark = {}
local player = Players.LocalPlayer
local mark

local function refresh()
	local char = player.Character
	local on = char ~= nil and (player:GetAttribute("RunId") or 0) ~= 0
	if mark and (not on or mark.Parent ~= char) then
		mark:Destroy()
		mark = nil
	end
	if not on or mark then return end
	local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))
	mark = Instance.new("Highlight")
	mark.Name = "TT_SelfMark"
	mark.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	mark.FillColor, mark.OutlineColor = Kit.C.teal, Kit.C.teal
	mark.FillTransparency, mark.OutlineTransparency = 0.82, 0.1
	mark.Adornee = char
	mark.Parent = char
end

function SelfMark.start()
	player.CharacterAdded:Connect(refresh)
	player:GetAttributeChangedSignal("RunId"):Connect(refresh)
	refresh()
end

return SelfMark
