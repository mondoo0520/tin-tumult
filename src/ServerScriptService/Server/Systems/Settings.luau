--!nonstrict
-- Settings (owner: SETTINGS): keeps each player's own game settings in profile.settings.
-- They only change what that player sees and hears, so the server checks the values and stores them, nothing more.
local Settings = {}
local ctx, Defs

local SAVE_DELAY = 5

-- payload: { [id] = value }. Only known ids are looked up, so the size of the table does not matter.
local function onSave(player, payload)
	if type(payload) ~= "table" then return end
	local profile = ctx.PlayerData.get(player)
	if not profile then return end -- still loading: the client sends its changes again after SettingsSync
	if type(profile.settings) ~= "table" then profile.settings = {} end
	local store, changed = profile.settings, false
	for _, def in Defs.list do
		local value = Defs.clean(def.id, payload[def.id])
		if value ~= nil and store[def.id] ~= value then
			store[def.id] = value
			changed = true
		end
	end
	if changed then ctx.PlayerData.saveSoon(player, SAVE_DELAY) end
end
Settings._onSave = onSave

local function onLoaded(player, profile)
	if not player.Parent or type(profile) ~= "table" then return end
	local out = {}
	if type(profile.settings) == "table" then
		for _, def in Defs.list do
			out[def.id] = Defs.clean(def.id, profile.settings[def.id])
		end
	end
	ctx.Net.fire("SettingsSync", player, out)
end
Settings._onLoaded = onLoaded

function Settings.init(c)
	ctx = c
	Defs = require(ctx.Shared.Defs.Settings)
	ctx.PlayerData.Loaded:Connect(onLoaded)
	ctx.Net.onServer("SettingsSave", onSave, { rate = 1, burst = 3 })
end

return Settings
