--!nonstrict
-- Enemy and puppet definitions (authored by lead; DIRECTOR may add fields, never rename or renumber).
-- typeId is the number that travels in snapshots. hp/contact/speed are the 0:00 solo values.
-- radius: body radius in studs (hit tests are 2D circles). kbResist: 0 = full knockback, 1 = immune.
-- size/color/shape are hints for the client visuals only.
-- attack: 0:00 damage of a telegraphed special attack (falls back to contact).
local V = Vector3.new
local C = Color3.fromRGB

local list = {
	{ typeId = 1,  id = "clunker",         name = "덜컹이",       role = "fodder",   hp = 10,    contact = 4,  speed = 10, radius = 2.0,  xp = 1,   bolts = 0.14, from = 0,   kbResist = 0,    size = V(3, 4, 3),      color = C(150, 120, 90),  shape = "box" },
	{ typeId = 2,  id = "zoomwheel",       name = "쌩바퀴",       role = "fast",     hp = 7,     contact = 3.5, speed = 19, radius = 1.6,  xp = 1,   bolts = 0.14, from = 0,   kbResist = 0,    size = V(1.5, 3, 3),    color = C(60, 60, 70),    shape = "wheel" },
	{ typeId = 3,  id = "chonk_fridge",    name = "뚱냉장",       role = "tank",     hp = 40,    contact = 5,  speed = 7,  radius = 3.2,  xp = 4,   bolts = 0.3,  from = 75,  kbResist = 0.8,  size = V(5, 8, 5),      color = C(200, 215, 220), shape = "tall" },
	{ typeId = 4,  id = "spitshot",        name = "퉤퉤포",       role = "ranged",   hp = 16,    contact = 4,  speed = 10, radius = 1.8,  xp = 2,   bolts = 0.17, from = 200, kbResist = 0.2,  size = V(3, 3.5, 3),    color = C(110, 150, 90),  shape = "turret" },
	{ typeId = 5,  id = "screw_swarm",     name = "나사떼",       role = "swarm",    hp = 4,     contact = 2,  speed = 15, radius = 1.0,  xp = 0.5, bolts = 0.05, from = 165, kbResist = 0,    size = V(1.6, 1.6, 1.6), color = C(170, 170, 180), shape = "ball" },
	{ typeId = 6,  id = "bubble_boiler",   name = "부글통",       role = "exploder", hp = 14,    contact = 4,  speed = 14, radius = 1.8,  xp = 2,   bolts = 0.17, from = 300, kbResist = 0.1,  size = V(3, 4, 3),      color = C(210, 90, 60),   shape = "barrel" },
	{ typeId = 7,  id = "lidkeeper",       name = "뚜껑지기",     role = "shield",   hp = 35,    contact = 5,  speed = 10, radius = 2.2,  xp = 4,   bolts = 0.3,  from = 390, kbResist = 0.5,  size = V(4, 5, 3),      color = C(90, 110, 150),  shape = "shield" },
	{ typeId = 8,  id = "flash_captain",   name = "번쩍대장",     role = "elite",    hp = 260,   contact = 7,  speed = 12, radius = 3.5,  xp = 25,  bolts = 15,   from = 150, kbResist = 0.9,  size = V(6, 9, 6),      color = C(250, 210, 60),  shape = "captain", elite = true },
	{ typeId = 9,  id = "lady_clamp",      name = "집게마님",     role = "boss",     hp = 1800,  contact = 12, speed = 9,  radius = 7,    xp = 120, bolts = 60,   from = 240, kbResist = 1,    size = V(12, 16, 12),   color = C(190, 60, 90),   shape = "boss_clamp", boss = true, attack = 26 },
	{ typeId = 10, id = "laundry_cyclone", name = "빨래태풍",     role = "boss",     hp = 8000,  contact = 9,  speed = 8,  radius = 8,    xp = 250, bolts = 60,   from = 480, kbResist = 1,    size = V(14, 18, 14),   color = C(80, 170, 220),  shape = "boss_cyclone", boss = true, attack = 27 },
	{ typeId = 11, id = "napjak",          name = "폐차왕 납작",  role = "boss",     hp = 19000, contact = 4.7, speed = 7,  radius = 10,   xp = 500, bolts = 60,   from = 720, kbResist = 1,    size = V(18, 20, 18),   color = C(110, 110, 120), shape = "boss_crusher", boss = true, attack = 25 },

	-- puppets: server-moved visuals that ride the enemy snapshot. No AI, no contact damage, never returned by queries.
	{ typeId = 20, id = "rattlebuddy", name = "털털이",   puppet = true, radius = 1.2, size = V(2, 1.5, 2),     color = C(90, 200, 160),  shape = "buddy" },
	{ typeId = 21, id = "spit_glob",   name = "나사 덩이", puppet = true, radius = 1.0, size = V(1.6, 1.6, 1.6), color = C(160, 200, 80),  shape = "glob",  hover = 3 },
	{ typeId = 22, id = "thrown_can",  name = "깡통",     puppet = true, radius = 1.0, size = V(1.5, 2, 1.5),   color = C(200, 200, 210), shape = "can",   hover = 4 },
	{ typeId = 23, id = "boss_orb",    name = "보스 탄",   puppet = true, radius = 1.6, size = V(3, 3, 3),       color = C(255, 90, 90),   shape = "orb",   hover = 3 },
	{ typeId = 24, id = "hubcap",      name = "바퀴덮개", puppet = true, radius = 1.2, size = V(3, 0.5, 3),     color = C(220, 220, 230), shape = "disc",  hover = 3 },
}

-- The numbers above are the first version's. Config.ENEMY_SCALE makes every hostile body bigger (radius
-- and visuals together); enemy shots grow by Config.SHOT_SCALE; the player's buddy keeps its size.
local Config = require(script.Parent.Parent:WaitForChild("Config"))
local byId, byType = {}, {}
for _, d in list do
	local k = if not d.puppet then Config.ENEMY_SCALE or 1 elseif d.id ~= "rattlebuddy" then Config.SHOT_SCALE or 1 else 1
	if k ~= 1 then
		d.radius *= k
		d.size *= k
	end
	byId[d.id] = d
	byType[d.typeId] = d
end

-- snapshot state values (3 bits): the client picks an animation/tint from these
local STATE = { Walk = 0, Windup = 1, Attack = 2, Stunned = 3, Special1 = 4, Special2 = 5, Shielded = 6, Hidden = 7 }

return { list = list, byId = byId, byType = byType, STATE = STATE }
