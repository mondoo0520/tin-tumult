--!nonstrict
-- THE server entry point (owner: lead). Loads every module under Systems and Run, then runs
-- two phases: init(ctx) for all, then start() for all. A module that fails to load is reported
-- and skipped so one broken part does not take the server down.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local function trace(e)
	return debug.traceback(tostring(e), 2)
end

local ctx = {
	Shared = Shared,
	Config = require(Shared.Config),
	Curves = require(Shared.Curves),
	Net = require(Shared.Net),
	Systems = {},
	Run = {},
}

local function loadFolder(folder, into)
	local children = folder:GetChildren()
	table.sort(children, function(a, b) return a.Name < b.Name end)
	local order = {}
	for _, child in children do
		if child:IsA("ModuleScript") then
			local ok, result = xpcall(require, trace, child)
			if ok and type(result) == "table" then
				into[child.Name] = result
				ctx[child.Name] = result
				table.insert(order, child.Name)
			else
				warn(("[Server] failed to load %s: %s"):format(child:GetFullName(), tostring(result)))
			end
		end
	end
	return order
end

local systemOrder = loadFolder(script.Systems, ctx.Systems)
local runOrder = loadFolder(script.Run, ctx.Run)

local function phase(order, fnName, spawnIt)
	for _, name in order do
		local m = ctx[name]
		local f = m[fnName]
		if type(f) == "function" then
			if spawnIt then
				task.spawn(function()
					local ok, err = xpcall(f, trace)
					if not ok then warn(("[Server] %s.%s failed: %s"):format(name, fnName, tostring(err))) end
				end)
			else
				local ok, err = xpcall(f, trace, ctx)
				if not ok then warn(("[Server] %s.%s failed: %s"):format(name, fnName, tostring(err))) end
			end
		end
	end
end

phase(systemOrder, "init", false)
phase(runOrder, "init", false)
phase(systemOrder, "start", true)
phase(runOrder, "start", true)
print(("[Server] up: %d systems, %d run modules"):format(#systemOrder, #runOrder))
