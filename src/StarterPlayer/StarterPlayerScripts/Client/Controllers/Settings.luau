--!nonstrict
-- Settings store (owner: SETTINGS). Values start at the defaults, so the game never waits for the server.
-- A change applies at once through Bus "SettingChanged"(id, value) and is saved 1.5 s after the last one.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Defs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Defs"):WaitForChild("Settings"))

local SAVE_AFTER, MIN_GAP = 1.5, 1

local Settings = {}
local ctx
local values = Defs.defaults()
local touched = {}   -- [id] = true: changed by the player in this session
local pending = {}   -- [id] = value the server has not been sent yet
local saveToken, sentAt = 0, -math.huge

-- modules without a Bus of their own
local hooks = {}
local function childHook(id, owner, child, fn)
	local ok, m = pcall(function()
		return require(script.Parent:WaitForChild(owner):WaitForChild(child))
	end)
	if ok and type(m) == "table" and type(m[fn]) == "function" then hooks[id] = m[fn] end
end

local function apply(id, value)
	if values[id] == value then return false end
	values[id] = value
	if hooks[id] then
		local ok, err = pcall(hooks[id], value)
		if not ok then warn(("[Settings] %s: %s"):format(id, tostring(err))) end
	end
	ctx.Bus.fire("SettingChanged", id, value)
	return true
end

local function send()
	if next(pending) == nil then return end
	saveToken += 1
	sentAt = os.clock()
	local payload = pending
	pending = {}
	ctx.Net.send("SettingsSave", payload)
end

local function saveLater()
	saveToken += 1
	local mine = saveToken
	task.delay(SAVE_AFTER, function()
		if mine == saveToken then send() end
	end)
end

function Settings.get(id: string)
	return values[id]
end

-- A change made by the player. Returns true when the value really changed.
function Settings.set(id: string, value): boolean
	local v = Defs.clean(id, value)
	if v == nil or not apply(id, v) then return false end
	touched[id] = true
	pending[id] = v
	saveLater()
	return true
end

function Settings.reset()
	for id, v in Defs.defaults() do Settings.set(id, v) end
end

-- Send now instead of waiting (the panel was closed).
function Settings.flush()
	if os.clock() - sentAt >= MIN_GAP then send() end
end

-- What the profile holds. Anything the player changed before it arrived wins and is sent again.
local function onSync(saved)
	if type(saved) ~= "table" then return end
	local again = false
	for _, def in Defs.list do
		local v = Defs.clean(def.id, saved[def.id])
		if touched[def.id] then
			if v ~= values[def.id] then
				pending[def.id] = values[def.id]
				again = true
			end
		elseif v ~= nil then
			apply(def.id, v)
		end
	end
	if again then saveLater() end
end
Settings._onSync = onSync

function Settings.init(c)
	ctx = c
	childHook("uiScale", "HUD", "UiKit", "setUiScale")
	childHook("quality", "RunClient", "Quality", "setMode")
	ctx.Net.on("SettingsSync", onSync)
end

return Settings
