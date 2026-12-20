local ADDON, ns = ...
local Search = {}
ns.Search = Search

-- Client names of the items met in game; pool holds those the last Learn found.
local names, lows, asked, pool, queue = {}, {}, {}, {}, {}
local low, dups, buffs, auraOf

-- Asks for the names not loaded yet, 50 at a time.
local function Ask()
	for _ = 1, 50 do
		local id = table.remove(queue)
		if not id then return end
		C_Item.RequestLoadItemDataByID(id)
	end
	if queue[1] then C_Timer.After(0.1, Ask) end
end

local function Learn(id)
	pool[id] = true
	if names[id] or asked[id] then return end
	local name = C_Item.GetItemNameByID(id)
	if name then
		names[id], lows[id] = name, name:lower()
	else
		asked[id] = true
		queue[#queue + 1] = id
	end
end

local function LearnAll(ids)
	if type(ids) ~= "table" then return end
	for id in pairs(ids) do Learn(id) end
end

ns.On("ITEM_DATA_LOAD_RESULT", function(_, id, ok)
	if not (ok and asked[id]) then return end
	asked[id] = nil
	local name = C_Item.GetItemNameByID(id)
	if name then names[id], lows[id] = name, name:lower() end
end)

-- Items in your bags, bank and Account Bank, equipped, in any profile, sold by vendors you visited and, while
-- "Other characters" is on, held by your other characters.
function Search.Learn()
	local idle = not queue[1]
	wipe(pool)
	LearnAll(ns.Stock.Held())
	LearnAll(ns.char.held.bank)
	LearnAll(ns.db.accountItems)
	LearnAll(ns.Stock.Listed())
	for _, v in pairs(ns.db.learned.vendors) do
		if type(v) == "table" then LearnAll(v.items) end
	end
	for _, c in pairs(ns.Stock.Others()) do
		if type(c.held) == "table" then
			LearnAll(c.held.bags)
			LearnAll(c.held.bank)
		end
	end
	if idle then Ask() end
end

-- Calls fn(itemID, name, prefix) for each item of ItemNames whose name holds text, which is in lower case.
local function Scan(text, fn)
	if not low then
		low, dups = ns.ItemNames:lower(), {}
		local prev
		for name in low:gmatch("\n([^\t]*)") do
			if name == prev then dups[name] = true end
			prev = name
		end
	end
	local pos = 1
	while true do
		local a, b = low:find(text, pos, true)
		if not a then return end
		local s = a
		while low:byte(s - 1) ~= 10 do s = s - 1 end
		local tab = low:find("\t", s, true)
		local e = low:find("\n", tab, true) or #low + 1
		if b < tab then fn(tonumber(low:sub(tab + 1, e - 1)), ns.ItemNames:sub(s, tab - 1), a == s) end
		pos = e
	end
end

local function ByName(x, y)
	if x.low ~= y.low then return x.low < y.low end
	return x.id < y.id
end

-- Names that start with the text first, then the rest, each by name; at most max.
local function Top(first, rest, max)
	table.sort(first, ByName)
	table.sort(rest, ByName)
	for _, e in ipairs(rest) do first[#first + 1] = e end
	for i = #first, max + 1, -1 do first[i] = nil end
	return first
end

-- { id, name, label } with the item id in the label when the name is used by more than one item.
function Search.Items(text, max)
	text = text:lower()
	local first, rest, hit = {}, {}, {}
	Scan(text, function(id, name, prefix)
		local t = prefix and first or rest
		if pool[id] and names[id] then
			hit[id] = prefix
		elseif #t < max then
			name = C_Item.GetItemNameByID(id) or name
			t[#t + 1] = { id = id, name = name, low = name:lower() }
		end
	end)
	for id in pairs(pool) do
		local a = lows[id] and lows[id]:find(text, 1, true)
		if a or hit[id] ~= nil then
			table.insert((a == 1 or hit[id]) and first or rest, { id = id, name = names[id], low = lows[id] })
		end
	end
	local out, count = Top(first, rest, max), {}
	for _, e in ipairs(out) do count[e.low] = (count[e.low] or 0) + 1 end
	for _, e in ipairs(out) do e.label = (dups[e.low] or count[e.low] > 1) and ("%s (%d)"):format(e.name, e.id) or e.name end
	return out
end

-- The listed buffs you can get and the buffs of consumables; a rank of a listed buff counts as that buff.
local function Buffs()
	if buffs then return buffs end
	buffs, auraOf = {}, {}
	local keys = {}
	for key, b in pairs(ns.BuffData.buffs) do
		if ns.Buffs.Offered(b) then
			keys[key] = { id = key, name = b.name }
			buffs[#buffs + 1] = keys[key]
		end
	end
	for aura, items in pairs(ns.ItemAuras) do
		local e, item, name = keys[ns.Buffs.Key(aura)], ns.Buffs.Item(aura), C_Spell.GetSpellName(aura)
		if item and name then
			e = { id = aura, name = name, item = item }
			buffs[#buffs + 1] = e
		end
		if e then
			for _, id in ipairs(items) do
				auraOf[id] = auraOf[id] or {}
				table.insert(auraOf[id], e)
			end
		end
	end
	return buffs
end

-- { id, name, item }: item is the consumable that gives the buff, the one whose name matched when found by it.
function Search.Buffs(text, max)
	text = text:lower()
	local first, rest, seen = {}, {}, {}
	local function Add(id, name, prefix, item)
		if seen[id] then return end
		seen[id] = true
		table.insert(prefix and first or rest, { id = id, name = name, item = item, low = (item and name .. " " .. item or name):lower() })
	end
	local function Match(id, name, item)
		local a = name:lower():find(text, 1, true)
		if a then Add(id, name, a == 1, item) end
	end
	for _, e in ipairs(Buffs()) do Match(e.id, e.name, e.item) end
	for _, b in ipairs(ns.Buffs.Current()) do Match(b.key, b.name, ns.Buffs.Item(b.key)) end
	Scan(text, function(id, name, prefix)
		for _, e in ipairs(auraOf[id] or {}) do Add(e.id, e.name, prefix, name) end
	end)
	return Top(first, rest, max)
end
