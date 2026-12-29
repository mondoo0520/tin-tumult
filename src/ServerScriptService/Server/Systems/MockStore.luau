--!nonstrict
-- In-memory stand-in for DataStore / OrderedDataStore (owner: DATA). Studio only: see Backend.
-- Same method names, argument order and return shapes as the real stores for everything we use.
-- Data lives as long as the play session.
local HttpService = game:GetService("HttpService")

local Mock = {}
Mock.__index = Mock
Mock.failRate = 0     -- raise to 0.3 to rehearse outages
Mock.latency = 0.05

local stores = {}

-- JSON round trip: surfaces unsaveable values in Studio instead of on a live server
local function copy(v)
	if v == nil then return nil end
	return HttpService:JSONDecode(HttpService:JSONEncode({ v = v })).v
end

local function request(key)
	assert(type(key) == "string" and #key >= 1 and #key <= 50, "key must be 1..50 characters")
	task.wait(Mock.latency)
	if math.random() < Mock.failRate then error("MockStore: simulated failure") end
end

function Mock.get(name: string, ordered: boolean)
	assert(#name <= 50, "store name is limited to 50 characters")
	local id = (if ordered then "O/" else "S/") .. name
	local store = stores[id]
	if not store then
		store = setmetatable({ data = {}, ordered = ordered }, Mock)
		stores[id] = store
	end
	return store
end

function Mock.reset()
	table.clear(stores)
end

local function infoOf(store, e)
	if not e or store.ordered then return nil end -- ordered stores never have key info
	return {
		GetMetadata = function() return copy(e.meta) end,
		GetUserIds = function() return copy(e.userIds) end,
	}
end

function Mock:GetAsync(key: string)
	request(key)
	local e = self.data[key]
	if not e then return nil, nil end
	return copy(e.value), infoOf(self, e)
end

function Mock:UpdateAsync(key: string, transform)
	request(key)
	local e = self.data[key]
	local value, userIds, meta = transform(if e then copy(e.value) else nil, infoOf(self, e))
	if value == nil then return nil end
	if self.ordered then
		assert(type(value) == "number" and value % 1 == 0, "ordered values must be integers")
	end
	self.data[key] = { value = copy(value), userIds = copy(userIds or {}), meta = copy(meta or {}) }
	return copy(value), infoOf(self, self.data[key])
end

function Mock:GetSortedAsync(ascending: boolean, pageSize: number, minValue: number?, maxValue: number?)
	request("sorted")
	assert(self.ordered, "GetSortedAsync needs an ordered store")
	assert(pageSize >= 1 and pageSize <= 100, "page size must be 1..100")
	local list = {}
	for key, e in self.data do
		if (not minValue or e.value >= minValue) and (not maxValue or e.value <= maxValue) then
			table.insert(list, { key = key, value = e.value })
		end
	end
	table.sort(list, function(a, b)
		if a.value == b.value then return a.key < b.key end
		if ascending then return a.value < b.value end
		return a.value > b.value
	end)
	local page = table.move(list, 1, math.min(pageSize, #list), 1, {})
	return { IsFinished = true, GetCurrentPage = function() return page end } -- first page only
end

return Mock
