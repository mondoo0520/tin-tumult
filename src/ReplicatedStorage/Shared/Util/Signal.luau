--!nonstrict
-- Tiny signal. Connect / Once / Fire. Handlers run in their own threads.
local Signal = {}
Signal.__index = Signal

function Signal.new()
	return setmetatable({ _list = {} }, Signal)
end

function Signal:Connect(fn)
	local list = self._list
	local conn = { Connected = true }
	function conn:Disconnect()
		if not self.Connected then return end
		self.Connected = false
		local i = table.find(list, conn)
		if i then table.remove(list, i) end
	end
	conn._fn = fn
	table.insert(list, conn)
	return conn
end

function Signal:Once(fn)
	local conn
	conn = self:Connect(function(...)
		conn:Disconnect()
		fn(...)
	end)
	return conn
end

function Signal:Fire(...)
	for _, conn in table.clone(self._list) do
		if conn.Connected then task.spawn(conn._fn, ...) end
	end
end

return Signal
