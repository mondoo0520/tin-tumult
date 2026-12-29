--!nonstrict
-- Social (owner: SOCIAL, contract 15.4): invite prompt, friend marks, chat name styling, server announcements.
-- Other screens read two attributes that exist on this client only (they never replicate):
--   LocalPlayer.TT_CanInvite = true    an invite can be sent, so the roster may show its button
--   <any player>.TT_Friend = true      a friend of the local player, as told by the server
-- Bus "InviteFriends" opens the prompt.
local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local TextChatService = game:GetService("TextChatService")

local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))

local Social = {}

local INVITE_TEXT = "친구랑 같이 뛰면 고철과 경험치가 더 나와요!"
local ANNOUNCE_COLOR = "#FFB74A"
local VIP_COLOR = Color3.fromRGB(255, 207, 66)

local ctx
local player
local friends = {} -- [userId] = true

local function escape(s: string): string
	return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function paint(text: string, color: Color3): string
	return ('<font color="#%s">%s</font>'):format(color:ToHex(), text)
end

-- friends -----------------------------------------------------------------------------------------

-- Pure: marks one player object
function Social.mark(p, set)
	p:SetAttribute("TT_Friend", set[p.UserId] == true or nil)
end

local function onSync(data)
	if type(data) ~= "table" or type(data.friends) ~= "table" then return end
	table.clear(friends)
	for _, id in data.friends do friends[id] = true end
	for _, p in Players:GetPlayers() do Social.mark(p, friends) end
end

-- invites -----------------------------------------------------------------------------------------

-- Yields. service is a parameter only for tests.
function Social.canInvite(p, service): boolean
	local ok, can = pcall(function() return (service or SocialService):CanSendGameInviteAsync(p) end)
	return ok and can == true
end

local asking = false
local function invite()
	if asking then return end
	asking = true
	if Social.canInvite(player) then
		pcall(function()
			local options = Instance.new("ExperienceInviteOptions")
			options.PromptMessage = Kit.translate(INVITE_TEXT)
			SocialService:PromptGameInvite(player, options)
		end)
	else
		player:SetAttribute("TT_CanInvite", nil)
	end
	asking = false
end

-- chat --------------------------------------------------------------------------------------------

-- Pure, never yields: the chat name with VIP mark, title and name colour, or nil when nothing changes.
-- styles = { title = { text, color }?, nameColor = { color }? } (Nameplates.styles). Gradients use their first colour.
function Social.prefix(prefixText: string, styles, vip: boolean): string?
	local out = {}
	if vip then table.insert(out, paint("[VIP]", VIP_COLOR)) end
	if styles.title then table.insert(out, paint("[" .. escape(Kit.translate(styles.title.text)) .. "]", styles.title.color)) end
	if styles.nameColor then
		prefixText = paint(prefixText, styles.nameColor.color)
	elseif #out == 0 then
		return nil
	end
	table.insert(out, prefixText)
	return table.concat(out, " ")
end

-- Runs for every message, so an error here must never reach the chat.
local function onMessage(message)
	local ok, properties = pcall(function()
		local source = message.TextSource
		local sender = source and Players:GetPlayerByUserId(source.UserId)
		if not sender then return nil end
		local styles = ctx.Nameplates.styles(sender:GetAttribute("Cosmetics"), ctx.Shared)
		local text = Social.prefix(message.PrefixText, styles, sender:GetAttribute("Vip") == true)
		if not text then return nil end
		local p = Instance.new("TextChatMessageProperties")
		p.PrefixText = text
		return p
	end)
	return ok and properties or nil
end

local function onAnnounce(text)
	if type(text) ~= "string" or text == "" then return end
	pcall(function()
		local channels = TextChatService:WaitForChild("TextChannels", 10)
		local general = channels and channels:WaitForChild("RBXGeneral", 10)
		if general then
			general:DisplaySystemMessage(('<font color="%s">%s %s</font>'):format(ANNOUNCE_COLOR, escape(Kit.translate("[고물장 방송]")), escape(Kit.translate(text))), "TT_Announce")
		end
	end)
end

-- lifecycle ---------------------------------------------------------------------------------------

function Social.init(c)
	ctx = c
	player = Players.LocalPlayer
	ctx.Net.on("SocialSync", onSync)
	ctx.Net.on("Announce", onAnnounce)
	ctx.Bus.on("InviteFriends", invite)
	Players.PlayerAdded:Connect(function(p) Social.mark(p, friends) end)
	pcall(function() TextChatService.OnIncomingMessage = onMessage end)
end

function Social.start()
	for i = 1, 3 do -- the first request can fail right after joining
		if Social.canInvite(player) then
			player:SetAttribute("TT_CanInvite", true)
			return
		end
		task.wait(10 * i)
	end
end

return Social
