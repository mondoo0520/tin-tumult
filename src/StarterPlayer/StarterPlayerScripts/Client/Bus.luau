--!nonstrict
-- Client-side named events so controllers never require each other (owner: lead).
-- Bus.on(name, fn) -> { Disconnect }, Bus.fire(name, ...). Event names are listed in docs/CONTRACT.md.
local Bus = {}
local handlers = {}

function Bus.on(name: string, fn)
	local list = handlers[name]
	if not list then
		list = {}
		handlers[name] = list
	end
	table.insert(list, fn)
	return {
		Disconnect = function()
			local i = table.find(list, fn)
			if i then table.remove(list, i) end
		end,
	}
end

function Bus.fire(name: string, ...)
	local list = handlers[name]
	if not list then return end
	for _, fn in table.clone(list) do
		task.spawn(fn, ...)
	end
end

return Bus
