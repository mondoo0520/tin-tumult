--!nonstrict
-- THE client entry point (owner: lead). Loads every controller, then init(ctx) for all, then start() for all.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local function trace(e)
	return debug.traceback(tostring(e), 2)
end

local ctx = {
	Shared = Shared,
	Bus = require(script:WaitForChild("Bus")),
	Net = require(Shared:WaitForChild("Net")),
	Config = require(Shared:WaitForChild("Config")),
	Curves = require(Shared:WaitForChild("Curves")),
	Controllers = {},
}

local children = script:WaitForChild("Controllers"):GetChildren()
table.sort(children, function(a, b) return a.Name < b.Name end)
local order = {}
for _, child in children do
	if child:IsA("ModuleScript") then
		local ok, result = xpcall(require, trace, child)
		if ok and type(result) == "table" then
			ctx.Controllers[child.Name] = result
			ctx[child.Name] = result
			table.insert(order, child.Name)
		else
			warn(("[Client] failed to load %s: %s"):format(child.Name, tostring(result)))
		end
	end
end

for _, name in order do
	local f = ctx[name].init
	if type(f) == "function" then
		local ok, err = xpcall(f, trace, ctx)
		if not ok then warn(("[Client] %s.init failed: %s"):format(name, tostring(err))) end
	end
end
for _, name in order do
	local f = ctx[name].start
	if type(f) == "function" then
		task.spawn(function()
			local ok, err = xpcall(f, trace)
			if not ok then warn(("[Client] %s.start failed: %s"):format(name, tostring(err))) end
		end)
	end
end
