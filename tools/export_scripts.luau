-- Script export, Studio side. Run this once with execute_luau (Edit datamodel) to define shared.TT_EXPORT,
-- then call `return shared.TT_EXPORT(i)` for i = 1..of (the header line of each result says `of`).
-- Each result is padded past the size where the client saves it to a file, so script text stays out of the chat.
-- Give the saved files to tools/write_src.js.
-- `only` (optional): list of path fragments, e.g. { "Defs/Badges", "Controllers/HUD/UiKit" }. Leave out for all scripts.
-- Studio cannot post to localhost (not in the HTTP allowlist, private addresses refused), hence this route.
shared.TT_EXPORT = function(want, only)
	local HttpService = game:GetService("HttpService")
	local PIECE, CHUNK = 30000, 80000 -- one result over about 100 KB is cut off
	local roots = { game.ReplicatedStorage, game.ServerScriptService, game.StarterPlayer, game.ServerStorage, game.ReplicatedFirst, game.StarterGui }
	local function clean(name) return (name:gsub("[^%w_%.%-]", "_")) end
	local items, total = {}, 0
	for _, root in roots do
		for _, d in root:GetDescendants() do
			if d:IsA("LuaSourceContainer") then
				local segs = {}
				local a = d.Parent
				while a and a ~= game do
					table.insert(segs, 1, clean(a.Name))
					a = a.Parent
				end
				local suffix = d:IsA("LocalScript") and ".client" or (d:IsA("Script") and ".server" or "")
				local hasKids = false
				for _, k in d:GetDescendants() do if k:IsA("LuaSourceContainer") then hasKids = true break end end
				-- a script with script children becomes <Name>/init.luau
				local rel = table.concat(segs, "/") .. "/" .. clean(d.Name) .. (hasKids and ("/init" .. suffix) or suffix) .. ".luau"
				local keep = only == nil
				if only then
					for _, frag in only do if rel:find(frag, 1, true) then keep = true break end end
				end
				if keep then
					total += #d.Source
					table.insert(items, { rel = rel, class = d.ClassName, src = d.Source })
				end
			end
		end
	end
	if #items == 0 then return "TTEXPORT: no script matched" end
	table.sort(items, function(a, b) return a.rel < b.rel end)
	local pieces = {}
	for _, it in items do
		local src, parts = it.src, {}
		if #src <= PIECE then
			parts[1] = src
		else
			-- long scripts are cut at line ends
			local pos, n = 1, #src
			while pos <= n do
				local stop = math.min(pos + PIECE - 1, n)
				if stop < n then stop = src:find("\n", stop, true) or n end
				table.insert(parts, src:sub(pos, stop))
				pos = stop + 1
			end
		end
		for k, s in parts do table.insert(pieces, HttpService:JSONEncode({ p = it.rel, c = it.class, k = k, n = #parts, s = s })) end
	end
	local chunks, cur, size = {}, {}, 0
	for _, line in pieces do
		if size > 0 and size + #line + 1 > CHUNK then table.insert(chunks, cur) cur, size = {}, 0 end
		table.insert(cur, line)
		size += #line + 1
	end
	if #cur > 0 then table.insert(chunks, cur) end
	if not chunks[want] then return ("TTEXPORT: chunk %d does not exist (of=%d)"):format(want, #chunks) end
	local body = table.concat(chunks[want], "\n")
	local head = ("TTEXPORT v2 chunk=%d of=%d scripts=%d pieces=%d bytes=%d lines_in_chunk=%d%s"):format(
		want, #chunks, #items, #pieces, total, #chunks[want], only and " filtered=1" or "")
	-- first pad line fills the preview shown in chat, second pad forces the save-to-file path
	local pad = #body < 60000 and ("\n#" .. string.rep("-", 60000 - #body)) or ""
	return head .. "\n#" .. string.rep("-", 2100) .. "\n" .. body .. pad .. "\nTTEND"
end
return "defined: " .. tostring(shared.TT_EXPORT ~= nil)
