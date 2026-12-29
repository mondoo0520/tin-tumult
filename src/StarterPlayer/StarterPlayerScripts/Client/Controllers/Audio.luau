--!nonstrict
-- Pooled one-shots and the music bed (owner: UI). AudioPlayer + Wire API; every failure is silent on purpose.
-- Asset ids come from docs/research/03 section 7.3. Nobody has listened to them yet: swap ids here, nowhere else.
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

local Audio = {}
local ctx

local CLICK_A, CLICK_B = 88442833509532, 87437544236708
local CRUNCH, JINGLE, COIN = 9113723699, 3422389728, 127645268874265

-- id, vol, speed, gap = minimum seconds between two plays, max = cut the sound off after this many seconds
-- minor = combat chatter that shares one budget, climb = pitch step for quick repeats, vary = pitch spread (default 0.05)
local SFX = {
	hit =        { id = CLICK_B, vol = 0.10, speed = 0.70, gap = 0.07, max = 0.4, minor = true, vary = 0.12 },
	crit =       { id = CLICK_A, vol = 0.20, speed = 0.62, gap = 0.09, max = 0.4, minor = true, vary = 0.08 },
	kill =       { id = CRUNCH,  vol = 0.16, speed = 1.25, gap = 0.09, max = 0.5, minor = true, vary = 0.12 },
	explosion =  { id = CRUNCH,  vol = 0.35, speed = 0.45, gap = 0.12, max = 1.2, vary = 0.1 },
	pickup =     { id = CLICK_A, vol = 0.14, speed = 1.45, gap = 0.06, max = 0.4, minor = true, climb = 0.04, vary = 0.01 },
	streak =     { id = COIN,    vol = 0.40, speed = 1.45, gap = 0.25, max = 1.0, vary = 0.02 },
	magnet =     { id = COIN,    vol = 0.40, speed = 0.70, gap = 0.50, max = 1.4 },
	elite_die =  { id = CRUNCH,  vol = 0.45, speed = 0.60, gap = 0.30, max = 1.4 },
	stamp =      { id = CRUNCH,  vol = 0.42, speed = 0.95, gap = 0.08, max = 0.35 },
	coin =       { id = COIN,    vol = 0.24, speed = 1.60, gap = 0.05, max = 0.6, climb = 0.04, vary = 0.01 },
	buy =        { id = COIN,    vol = 0.45, speed = 1.10, gap = 0.15, max = 1.5 },
	equip =      { id = CLICK_B, vol = 0.38, speed = 0.80, gap = 0.10, max = 0.5 },
	deny =       { id = CLICK_B, vol = 0.40, speed = 0.45, gap = 0.12, max = 0.5, vary = 0.01 },
	tick =       { id = CLICK_A, vol = 0.20, speed = 1.25, gap = 0.05, max = 0.3, vary = 0.02 },
	chest =      { id = COIN,    vol = 0.45, speed = 1.00, gap = 0.30, max = 2.5 },
	levelup =    { id = JINGLE,  vol = 0.35, speed = 1.20, gap = 0.80, max = 2.0 },
	hurt =       { id = CRUNCH,  vol = 0.40, speed = 0.70, gap = 0.20, max = 0.6 },
	down =       { id = JINGLE,  vol = 0.35, speed = 0.55, gap = 1.00, max = 2.0 },
	revive =     { id = JINGLE,  vol = 0.35, speed = 1.40, gap = 1.00, max = 1.5 },
	boss_spawn = { id = JINGLE,  vol = 0.50, speed = 0.45, gap = 2.00, max = 3.5 },
	boss_die =   { id = JINGLE,  vol = 0.50, speed = 1.00, gap = 2.00, max = 4.0 },
	ui_click =   { id = CLICK_A, vol = 0.40, speed = 1.00, gap = 0.04, max = 0.5 },
	ui_open =    { id = CLICK_B, vol = 0.35, speed = 1.00, gap = 0.10, max = 0.5 },
	card_pick =  { id = COIN,    vol = 0.35, speed = 1.25, gap = 0.15, max = 1.2 },
	dash =       { id = CLICK_B, vol = 0.22, speed = 0.50, gap = 0.20, max = 0.5 },
	jump =       { id = CLICK_B, vol = 0.12, speed = 1.40, gap = 0.12, max = 0.4 },
}
local MUSIC = { lobby = 1848275378, run = 1841461968 }
local MUSIC_VOLUME = 0.12
local WIND, WIND_VOLUME = 88113568272089, 0.5 -- loop that follows the player's own speed (SpeedFx)
local VOICES, HEAR_RANGE = 4, 110

local root, output, master, musicFader, host
local pools = {}      -- [name .. "2D"|"3D"] = { next, voices }
local lastPlayed = {} -- [name] = clock
local climbs = {}     -- [name] = steps so far
local muted = false
local vol = { volMaster = 1, volMusic = 1, volSfx = 1 } -- game settings (Bus SettingChanged)

-- one budget for all combat chatter: about 16 sounds a second, short bursts of 6
local BUDGET_RATE, BUDGET_MAX = 16, 6
local budget, budgetAt = BUDGET_MAX, 0

local function wire(from, to)
	local w = Instance.new("Wire")
	w.SourceInstance, w.TargetInstance = from, to
	w.Parent = from
end

local function newPlayer(assetId, parent)
	local p = Instance.new("AudioPlayer")
	p.Asset = "rbxassetid://" .. assetId
	p.Parent = parent
	return p
end

local function setup()
	root = Instance.new("Folder")
	root.Name = "TT_Audio"
	output = Instance.new("AudioDeviceOutput")
	output.Player = Players.LocalPlayer
	output.Parent = root
	master = Instance.new("AudioFader")
	master.Parent = root
	musicFader = Instance.new("AudioFader")
	musicFader.Parent = root
	wire(musicFader, master)
	-- a limiter keeps stacked sounds from clipping; without it the direct wire still works
	local ok, limiter = pcall(function()
		local l = Instance.new("AudioLimiter")
		l.MaxLevel = -2
		l.Parent = root
		return l
	end)
	if ok and limiter then
		wire(master, limiter)
		wire(limiter, output)
	else
		wire(master, output)
	end
	root.Parent = SoundService
	host = Instance.new("Part")
	host.Name = "TT_AudioHost"
	host.Anchored, host.CanCollide, host.CanTouch, host.CanQuery = true, false, false, false
	host.Transparency, host.Size = 1, Vector3.one
	host.Parent = workspace
end

local function getVoice(name, def, positional)
	local key = name .. (positional and "3D" or "2D")
	local pool = pools[key]
	if not pool then
		pool = { next = 0, voices = {} }
		for i = 1, VOICES do
			local v = { token = 0 }
			if positional then
				v.at = Instance.new("Attachment")
				v.at.Parent = host
				local emitter = Instance.new("AudioEmitter")
				emitter.DistanceAttenuationMode = Enum.DistanceAttenuationMode.InverseTapered
				emitter.DistanceAttenuationBounds = NumberRange.new(14, HEAR_RANGE)
				emitter.Parent = v.at
				v.player = newPlayer(def.id, v.at)
				wire(v.player, emitter)
			else
				v.player = newPlayer(def.id, root)
				wire(v.player, master)
			end
			pool.voices[i] = v
		end
		pools[key] = pool
	end
	pool.next = pool.next % #pool.voices + 1
	return pool.voices[pool.next]
end

local function play(name, worldPos)
	if muted or not root or vol.volMaster * vol.volSfx <= 0 then return end
	local def = SFX[name]
	if not def then return end
	local now = os.clock()
	if now - (lastPlayed[name] or 0) < def.gap then return end
	local positional = typeof(worldPos) == "Vector3"
	if positional then
		local cam = workspace.CurrentCamera
		if cam and (cam.CFrame.Position - worldPos).Magnitude > HEAR_RANGE then return end
	end
	if def.minor then
		budget = math.min(BUDGET_MAX, budget + (now - budgetAt) * BUDGET_RATE)
		budgetAt = now
		if budget < 1 then return end
		budget -= 1
	end
	local climb = 0
	if def.climb then
		climb = now - (lastPlayed[name] or 0) < 0.45 and math.min((climbs[name] or 0) + 1, 12) or 0
		climbs[name] = climb
	end
	lastPlayed[name] = now
	local v = getVoice(name, def, positional)
	if positional then v.at.WorldPosition = worldPos end
	local p = v.player
	v.token += 1
	local token = v.token
	p:Stop()
	p.TimePosition = 0
	p.Volume = def.vol * vol.volSfx * (if positional then vol.volMaster else 1) -- 3D sounds do not pass the master fader
	p.PlaybackSpeed = def.speed * (1 + climb * (def.climb or 0)) * (1 + (math.random() * 2 - 1) * (def.vary or 0.05))
	p:Play()
	task.delay(def.max, function()
		if v.token == token then pcall(p.Stop, p) end
	end)
end

----------------------------------------------------------------- music: one looping deck per place, cross-faded
local decks = {}
local playing
local function music(which)
	if playing == which then return end
	playing = which
	for name, id in MUSIC do
		local deck = decks[name]
		if name == which then
			if not deck then
				deck = newPlayer(id, root)
				deck.Looping = true
				deck.Volume = 0
				wire(deck, musicFader)
				decks[name] = deck
			end
			deck:Play()
			TweenService:Create(deck, TweenInfo.new(2, Enum.EasingStyle.Linear), { Volume = MUSIC_VOLUME }):Play()
		elseif deck then
			TweenService:Create(deck, TweenInfo.new(1.5, Enum.EasingStyle.Linear), { Volume = 0 }):Play()
			task.delay(1.6, function()
				if playing ~= name then pcall(deck.Stop, deck) end
			end)
		end
	end
end

-- k = 0 (silent) .. 1 (full speed). Called every frame; touches the player only when the level really moved.
local wind
local windShown = 0
function Audio.setWind(k: number)
	if not root then return end
	k = if muted then 0 else math.clamp(k, 0, 1) * vol.volSfx
	if k > 0.02 and not wind then
		wind = newPlayer(WIND, root)
		wind.Looping, wind.Volume = true, 0
		wire(wind, master)
	end
	if not wind or math.abs(k - windShown) < 0.015 and not (k <= 0 and windShown > 0) then return end
	if windShown <= 0 and k > 0 then wind:Play() elseif k <= 0 then wind:Stop() end
	windShown = k
	wind.Volume = WIND_VOLUME * k * k
	wind.PlaybackSpeed = 0.8 + 0.5 * k
end

local function applyVolume()
	pcall(function()
		if master then master.Volume = muted and 0 or vol.volMaster end
		if musicFader then musicFader.Volume = vol.volMusic end
	end)
end

function Audio.init(c)
	ctx = c
	local ok = pcall(setup)
	if not ok then root = nil end
	ctx.Bus.on("Sfx", function(name, worldPos) pcall(play, name, worldPos) end)
	-- extra Bus event of ours: the sound buttons in the lobby strip and the run menu
	ctx.Bus.on("AudioMute", function(on)
		muted = on == true
		applyVolume()
	end)
	ctx.Bus.on("SettingChanged", function(id, value)
		if not vol[id] then return end
		vol[id] = value
		applyVolume()
	end)
end

function Audio.start()
	if not root then return end
	local player = Players.LocalPlayer
	local function pick() pcall(music, (player:GetAttribute("RunId") or 0) ~= 0 and "run" or "lobby") end
	player:GetAttributeChangedSignal("RunId"):Connect(pick)
	pick()
end

return Audio
