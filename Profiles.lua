local ADDON, ns = ...
local P = {}
ns.Profiles = P

local T = {
	NEW_PROFILE = "New profile",
	NEW_MODE = "New mode",
	COPY = " (copy)",
	BASE = "Base",
}

local FIELDS = { "items", "rebuy", "groups", "buffs", "time", "raids", "trig" }
local OPTS = { "area", "leave", "member" }
local FLAGS = { "group", "raidGroup", "raid", "ready", "start" }
local MODES = { all = true, any = true, none = true }

local function Changed()
	ns.Fire("YANP_NEEDS_CHANGED")
end

local function NewId()
	local id = ns.db.nextId
	ns.db.nextId = id + 1
	return id
end

local function CleanName(name, default)
	name = type(name) == "string" and strtrim(name) or ""
	return name ~= "" and name or default
end

local function Sorted(list)
	local out = {}
	for id, t in pairs(list) do out[#out + 1] = { id = id, name = t.name } end
	table.sort(out, function(a, b)
		local x, y = a.name:lower(), b.name:lower()
		if x ~= y then return x < y end
		return a.id < b.id
	end)
	return out
end

local function IsId(v)
	return type(v) == "number" and v >= 1 and v % 1 == 0
end

local function Minutes(v)
	v = tonumber(v)
	if not v or v ~= v then return nil end
	return math.min(240, math.max(0, math.floor(v)))
end

local function Minute(v)
	if type(v) ~= "number" or v ~= v then return 0 end
	return math.floor(v) % 1440
end

local function CleanItems(items)
	if type(items) ~= "table" then return {} end
	for id, n in pairs(items) do
		if type(id) ~= "number" or type(n) ~= "number" or n ~= n or n < 1 then
			items[id] = nil
		else
			items[id] = math.floor(n)
		end
	end
	return items
end

local function Count(v, min)
	v = tonumber(v)
	if not v or v ~= v then return min end
	return math.max(min, math.floor(v))
end

local function CleanRebuy(rebuy, items)
	local out = {}
	if type(rebuy) == "table" then
		for id, n in pairs(rebuy) do
			if items[id] and type(n) == "number" and math.floor(n) > items[id] then out[id] = math.floor(n) end
		end
	end
	return out
end

-- By gid: a taken or empty name drops the group, an item already in a group stays there.
local function CleanGroups(groups, items)
	local out, gids, names, taken = {}, {}, {}, {}
	if type(groups) ~= "table" then return out end
	for gid, g in pairs(groups) do
		if IsId(gid) and type(g) == "table" then gids[#gids + 1] = gid end
	end
	table.sort(gids)
	for _, gid in ipairs(gids) do
		local g = groups[gid]
		local name = CleanName(g.name)
		if name and not names[name] then
			names[name] = true
			local alarm, members = Count(g.alarm, 1), {}
			for id, on in pairs(type(g.items) == "table" and g.items or {}) do
				if on == true and items[id] and not taken[id] then taken[id], members[id] = true, true end
			end
			out[gid] = { name = name, alarm = alarm, rebuy = Count(g.rebuy, alarm), items = members }
		end
	end
	return out
end

local function CleanBuffs(buffs)
	local out = {}
	if type(buffs) == "table" then
		for key, min in pairs(buffs) do
			if IsId(key) then out[key] = Minutes(min) end
		end
	end
	return out
end

local function CleanRaids(raids)
	local out = {}
	if type(raids) == "table" then
		for id, on in pairs(raids) do
			if IsId(id) and on == true then out[id] = true end
		end
	end
	return out
end

local function CleanDate(x)
	if type(x) ~= "table" then return nil end
	local y, m, d = tonumber(x.y), tonumber(x.m), tonumber(x.d)
	if not (y and m and d and y >= 2000 and y <= 2100 and m >= 1 and m <= 12 and d >= 1 and d <= 31) then return nil end
	local t = date("*t", time({ year = math.floor(y), month = math.floor(m), day = math.floor(d), hour = 12 }))
	return { y = t.year, m = t.month, d = t.day }
end

local function CleanSpan(s)
	if type(s) ~= "table" then return nil end
	local days = {}
	for w = 1, 7 do
		if type(s.days) == "table" and s.days[w] then days[w] = true end
	end
	return { kind = s.kind == "once" and "once" or "weekly", days = days, date = CleanDate(s.date),
		from = Minute(s.from), to = Minute(s.to) }
end

local function CleanTime(t)
	if type(t) ~= "table" then return nil end
	local spans = {}
	for _, s in ipairs(type(t.spans) == "table" and t.spans or { t }) do spans[#spans + 1] = CleanSpan(s) end
	return { on = t.on ~= false, spans = spans }
end

local function CleanOpt(o)
	if type(o) ~= "table" or type(o.zone) ~= "string" or o.zone == "" then return nil end
	local off = {}
	if type(o.off) == "table" then
		for name, v in pairs(o.off) do
			if type(name) == "string" and v then off[name] = true end
		end
	end
	return { zone = o.zone, off = off }
end

local function CleanAreas(list)
	if type(list) ~= "table" then return nil end
	local out, seen = {}, {}
	for _, o in ipairs(list) do
		o = CleanOpt(o)
		if o and not seen[o.zone] then
			seen[o.zone] = true
			out[#out + 1] = o
		end
	end
	return out[1] and out or nil
end

local function CleanTab(t)
	if type(t) ~= "table" then return nil end
	local tab = { mode = MODES[t.mode] and t.mode or "all" }
	local kept = {}
	for _, k in ipairs(OPTS) do
		tab[k] = CleanAreas(t[k])
		if not tab[k] and type(t.kept) == "table" then kept[k] = CleanAreas(t.kept[k]) end
	end
	if next(kept) then tab.kept = kept end
	for _, k in ipairs(FLAGS) do
		if t[k] then tab[k] = true end
	end
	if tab.mode == "none" then tab.leave, tab.ready, tab.start = nil, nil, nil end
	return tab
end

local function CleanTrig(t)
	if type(t) ~= "table" then return nil end
	if t[1] == nil and next(t) ~= nil then
		local tab = { mode = t.any == true and "any" or "all" }
		for _, k in ipairs(OPTS) do tab[k] = { t[k] } end
		for _, k in ipairs(FLAGS) do tab[k] = t[k] end
		t = { tab }
	end
	local out = {}
	for _, tab in ipairs(t) do out[#out + 1] = CleanTab(tab) end
	return out[1] and out or nil
end

local function CleanList(l, base)
	l.items = CleanItems(l.items)
	l.rebuy = CleanRebuy(l.rebuy, l.items)
	l.groups = CleanGroups(l.groups, l.items)
	l.buffs = CleanBuffs(l.buffs)
	if base then
		l.raids, l.time, l.trig = {}, nil, nil
	else
		l.raids, l.time, l.trig = CleanRaids(l.raids), CleanTime(l.time), CleanTrig(l.trig)
	end
end

local function CleanAssign(a, profiles)
	local out = {}
	local function Give(pid, g)
		if profiles[pid] and (g == 1 or g == 2) then
			out[pid] = out[pid] or {}
			out[pid][g] = true
		end
	end
	for k, v in pairs(type(a) == "table" and a or {}) do
		if type(v) == "table" then
			for g = 1, 2 do
				if v[g] then Give(k, g) end
			end
		elseif k == "all" then
			Give(v, 1)
			Give(v, 2)
		else
			Give(v, k)
		end
	end
	return out
end

local function Repair()
	local db = ns.db
	local top = 0
	for pid, p in pairs(db.profiles) do
		if type(pid) ~= "number" or type(p) ~= "table" then
			db.profiles[pid] = nil
		else
			top = math.max(top, pid)
			p.name = CleanName(p.name, T.NEW_PROFILE)
			CleanList(p, true)
			if type(p.modes) ~= "table" then p.modes = {} end
			for mid, m in pairs(p.modes) do
				if type(mid) ~= "number" or type(m) ~= "table" then
					p.modes[mid] = nil
				else
					top = math.max(top, mid)
					m.name = CleanName(m.name, T.NEW_MODE)
					CleanList(m)
				end
			end
		end
	end
	if db.nextId <= top then db.nextId = top + 1 end
	for key, c in pairs(db.chars) do
		if type(c) ~= "table" then
			db.chars[key] = nil
		else
			c.assign = CleanAssign(c.assign, db.profiles)
			if type(c.modes) ~= "table" then c.modes = {} end
			for pid, set in pairs(c.modes) do
				local p = db.profiles[pid]
				if not p or type(set) ~= "table" then
					c.modes[pid] = nil
				else
					for mid in pairs(set) do
						if not p.modes[mid] then set[mid] = nil end
					end
				end
			end
		end
	end
end
ns.OnReady(Repair)

function P.List()
	return Sorted(ns.db.profiles)
end

function P.Get(pid)
	return ns.db.profiles[pid]
end

function P.GetList(pid, mid)
	local p = ns.db.profiles[pid]
	if not p or mid == nil then return p end
	return p.modes[mid]
end

local function Names(kind, pid, mid)
	if kind == "profile" then return ns.db.profiles end
	local list = P.GetList(pid, kind == "group" and mid or nil)
	return list and list[kind == "mode" and "modes" or "groups"]
end

-- Whether a profile, a mode of profile pid or a group of list pid, mid other than own has the name. Base is no mode name.
function P.Taken(kind, name, own, pid, mid)
	name = CleanName(name)
	if not name then return false end
	name = name:lower()
	if kind == "mode" and name == T.BASE:lower() then return true end
	for id, t in pairs(Names(kind, pid, mid) or {}) do
		if id ~= own and t.name:lower() == name then return true end
	end
	return false
end

local function Unique(kind, name, pid, mid)
	local out, n = name, 1
	while P.Taken(kind, out, nil, pid, mid) do
		n = n + 1
		out = name .. " " .. n
	end
	return out
end

function P.Create(name)
	local pid = NewId()
	ns.db.profiles[pid] = { name = Unique("profile", CleanName(name, T.NEW_PROFILE)), items = {}, rebuy = {}, groups = {}, buffs = {}, raids = {},
		modes = {} }
	Changed()
	return pid
end

function P.Rename(pid, name)
	local p = ns.db.profiles[pid]
	name = CleanName(name)
	if not p or not name or P.Taken("profile", name, pid) then return false end
	p.name = name
	Changed()
	return true
end

local function CopyList(src, name)
	local out = { name = name }
	for _, k in ipairs(FIELDS) do
		if src[k] then out[k] = CopyTable(src[k]) end
	end
	return out
end

function P.Copy(pid)
	local src = ns.db.profiles[pid]
	if not src then return nil end
	local new = NewId()
	local p = CopyList(src, Unique("profile", src.name .. T.COPY))
	p.modes = {}
	for _, m in pairs(src.modes) do
		p.modes[NewId()] = CopyList(m, m.name)
	end
	ns.db.profiles[new] = p
	Changed()
	return new
end

function P.Delete(pid)
	if not ns.db.profiles[pid] then return false end
	ns.db.profiles[pid] = nil
	for _, c in pairs(ns.db.chars) do
		c.assign[pid] = nil
		c.modes[pid] = nil
	end
	Changed()
	return true
end

function P.Modes(pid)
	local p = ns.db.profiles[pid]
	return p and Sorted(p.modes) or {}
end

function P.CreateMode(pid, name)
	local p = ns.db.profiles[pid]
	if not p then return nil end
	local mid = NewId()
	p.modes[mid] = { name = Unique("mode", CleanName(name, T.NEW_MODE), pid), items = {}, rebuy = {}, groups = {}, buffs = {}, raids = {} }
	Changed()
	return mid
end

function P.RenameMode(pid, mid, name)
	local p = ns.db.profiles[pid]
	local m = p and p.modes[mid]
	name = CleanName(name)
	if not m or not name or P.Taken("mode", name, mid, pid) then return false end
	m.name = name
	Changed()
	return true
end

function P.DeleteMode(pid, mid)
	local p = ns.db.profiles[pid]
	if not p or not p.modes[mid] then return false end
	p.modes[mid] = nil
	for _, c in pairs(ns.db.chars) do
		local set = c.modes[pid]
		if set then
			set[mid] = nil
			if not next(set) then c.modes[pid] = nil end
		end
	end
	Changed()
	return true
end

function P.Items(pid, mid)
	local list = P.GetList(pid, mid)
	return list and list.items
end

function P.SetItem(pid, mid, itemID, count)
	local list = P.GetList(pid, mid)
	if not list or type(itemID) ~= "number" or itemID <= 0 then return false end
	count = math.floor(tonumber(count) or 0)
	if count > 0 then
		list.items[itemID] = count
		if (list.rebuy[itemID] or 0) <= count then list.rebuy[itemID] = nil end
	else
		list.items[itemID], list.rebuy[itemID] = nil, nil
		for _, g in pairs(list.groups) do g.items[itemID] = nil end
	end
	Changed()
	return true
end

function P.Rebuys(pid, mid)
	local list = P.GetList(pid, mid)
	return list and list.rebuy
end

function P.SetRebuy(pid, mid, itemID, n)
	local list = P.GetList(pid, mid)
	local alarm = list and list.items[itemID]
	if not alarm then return false end
	n = math.floor(tonumber(n) or 0)
	list.rebuy[itemID] = n > alarm and n or nil
	Changed()
	return true
end

function P.Groups(pid, mid)
	local list = P.GetList(pid, mid)
	return list and list.groups
end

function P.GroupOf(pid, mid, itemID)
	for gid, g in pairs(P.Groups(pid, mid) or {}) do
		if g.items[itemID] then return gid end
	end
end

function P.CreateGroup(pid, mid, name)
	local list = P.GetList(pid, mid)
	name = CleanName(name)
	if not list or not name or P.Taken("group", name, nil, pid, mid) then return nil end
	local gid = 1
	for id in pairs(list.groups) do gid = math.max(gid, id + 1) end
	list.groups[gid] = { name = name, alarm = 1, rebuy = 1, items = {} }
	Changed()
	return gid
end

function P.RenameGroup(pid, mid, gid, name)
	local list = P.GetList(pid, mid)
	local g = list and list.groups[gid]
	name = CleanName(name)
	if not g or not name or P.Taken("group", name, gid, pid, mid) then return false end
	g.name = name
	Changed()
	return true
end

function P.DeleteGroup(pid, mid, gid)
	local list = P.GetList(pid, mid)
	local g = list and list.groups[gid]
	if not g then return false end
	for id in pairs(g.items) do list.items[id], list.rebuy[id] = nil, nil end
	list.groups[gid] = nil
	Changed()
	return true
end

function P.SetGroup(pid, mid, gid, alarm, rebuy)
	local list = P.GetList(pid, mid)
	local g = list and list.groups[gid]
	if not g then return false end
	g.alarm = Count(alarm or g.alarm, 1)
	g.rebuy = Count(rebuy or g.rebuy, g.alarm)
	Changed()
	return true
end

function P.MoveItem(pid, mid, itemID, gid)
	local list = P.GetList(pid, mid)
	local to = list and gid and list.groups[gid]
	if not list or not list.items[itemID] or gid and not to then return false end
	for _, g in pairs(list.groups) do g.items[itemID] = nil end
	if to then to.items[itemID] = true end
	Changed()
	return true
end

function P.SetBuff(pid, mid, key, minutes)
	local list = P.GetList(pid, mid)
	if not list or not IsId(key) then return false end
	list.buffs[key] = Minutes(minutes)
	Changed()
	return true
end

function P.SetRaid(pid, mid, mapID, on)
	local list = mid and P.GetList(pid, mid)
	if not list or not IsId(mapID) then return false end
	list.raids[mapID] = on and true or nil
	Changed()
	return true
end

local function Store(pid, mid, key, value)
	local list = mid and P.GetList(pid, mid)
	if not list then return false end
	list[key] = value
	Changed()
	return true
end

function P.SetTime(pid, mid, t)
	return Store(pid, mid, "time", CleanTime(t))
end

function P.SetTrig(pid, mid, t)
	return Store(pid, mid, "trig", CleanTrig(t))
end

function P.Assign(charKey, pid, group, on)
	local c = ns.db.chars[charKey]
	if not c or not ns.db.profiles[pid] or (group ~= 1 and group ~= 2) then return false end
	local set = c.assign[pid] or {}
	set[group] = on and true or nil
	c.assign[pid] = next(set) and set or nil
	Changed()
	return true
end

function P.Assigned(charKey)
	local out, c = {}, ns.db.chars[charKey]
	for pid, set in pairs(c and c.assign or {}) do
		out[pid] = { [1] = set[1] == true, [2] = set[2] == true }
	end
	return out
end

function P.Active()
	local a, g, out = ns.char.assign, ns.SpecGroup(), {}
	for _, e in ipairs(Sorted(ns.db.profiles)) do
		if a[e.id] and a[e.id][g] then out[#out + 1] = e.id end
	end
	return out
end

local function CharModes(charKey)
	local c = ns.db.chars[charKey or ns.charKey]
	return c and c.modes
end

function P.SetModeActive(pid, mid, on, charKey)
	local p, modes = ns.db.profiles[pid], CharModes(charKey)
	if not p or not p.modes[mid] or not modes then return false end
	if on then
		modes[pid] = modes[pid] or {}
		modes[pid][mid] = true
	elseif modes[pid] then
		modes[pid][mid] = nil
		if not next(modes[pid]) then modes[pid] = nil end
	end
	Changed()
	return true
end

function P.IsModeActive(pid, mid, charKey)
	local modes = CharModes(charKey)
	local set = modes and modes[pid]
	return set and set[mid] == true or false
end

function P.Counts(pid, mid, ignoreGate)
	local list, set = P.GetList(pid, mid), ns.char.assign[pid]
	if not list or not set or not set[ns.SpecGroup()] then return false end
	if mid == nil then return true end
	if not P.IsModeActive(pid, mid) or not ns.Schedule.IsOpen(list.time) then return false end
	return ignoreGate or not ns.Triggers.Blocked(pid, mid)
end

function P.ActiveLists(ignoreGate)
	local out = {}
	for _, pid in ipairs(P.Active()) do
		local p = ns.db.profiles[pid]
		out[#out + 1] = { pid = pid, list = p, name = p.name }
		for _, m in ipairs(Sorted(p.modes)) do
			if P.Counts(pid, m.id, ignoreGate) then out[#out + 1] = { pid = pid, mid = m.id, list = p.modes[m.id], name = m.name } end
		end
	end
	return out
end

local function Merge(t, key, n, highest)
	local cur = t[key] or 0
	t[key] = highest and math.max(cur, n) or cur + n
end

-- Alarm and rebuy of the single items; an item in a group of a list does not count from that list.
local function Totals()
	local need, rebuy, highest = {}, {}, ns.db.options.merge == "highest"
	for _, e in ipairs(P.ActiveLists()) do
		local grouped = {}
		for _, g in pairs(e.list.groups) do
			for id in pairs(g.items) do grouped[id] = true end
		end
		for id, n in pairs(e.list.items) do
			if not grouped[id] then
				Merge(need, id, n, highest)
				Merge(rebuy, id, e.list.rebuy[id] or n, highest)
			end
		end
	end
	return need, rebuy
end

function P.Required()
	return (Totals())
end

function P.RequiredRebuy()
	local _, rebuy = Totals()
	return rebuy
end

-- Groups with the same name are one group.
function P.RequiredGroups()
	local out, byName, highest = {}, {}, ns.db.options.merge == "highest"
	for _, e in ipairs(P.ActiveLists()) do
		for _, g in pairs(e.list.groups) do
			if next(g.items) then
				local t = byName[g.name]
				if not t then
					t = { key = g.name, name = g.name, alarm = 0, rebuy = 0, items = {} }
					byName[g.name] = t
					out[#out + 1] = t
				end
				Merge(t, "alarm", g.alarm, highest)
				Merge(t, "rebuy", g.rebuy, highest)
				for id in pairs(g.items) do t.items[id] = true end
			end
		end
	end
	for _, t in ipairs(out) do
		local ids = {}
		for id in pairs(t.items) do ids[#ids + 1] = id end
		table.sort(ids)
		t.items = ids
	end
	table.sort(out, function(a, b)
		local x, y = a.name:lower(), b.name:lower()
		if x ~= y then return x < y end
		return a.name < b.name
	end)
	return out
end

function P.RequiredBuffs()
	local out = {}
	for _, e in ipairs(P.ActiveLists()) do
		for key, min in pairs(e.list.buffs) do
			out[key] = math.max(out[key] or 0, min)
		end
	end
	return out
end

-- In the editor's order, the first counting list that holds a popup row and whose own alarm or minimum is not met,
-- else the first that holds it: its pid and mid.
local function First(test)
	local first
	for _, e in ipairs(P.ActiveLists()) do
		local holds, short = test(e.list)
		if holds and short then return e.pid, e.mid end
		if holds and not first then first = e end
	end
	if first then return first.pid, first.mid end
end

local function Bags(ids)
	local n = 0
	for id in pairs(ids) do n = n + (C_Item.GetItemCount(id) or 0) end
	return n
end

-- An item as Totals counts it, or with group an item of the group of that name.
function P.ListOf(itemID, group)
	return First(function(list)
		for _, g in pairs(list.groups) do
			if g.items[itemID] then return g.name == group, g.alarm > Bags(g.items) end
		end
		local n = list.items[itemID]
		return n ~= nil and not group, n ~= nil and n > (C_Item.GetItemCount(itemID) or 0)
	end)
end

function P.BuffListOf(key)
	return First(function(list)
		local min = list.buffs[key]
		return min ~= nil, min ~= nil and not ns.Buffs.Has(key, min)
	end)
end

function P.RaidLists(charKey)
	local out, c = {}, ns.db.chars[charKey]
	for pid in pairs(c and c.assign or {}) do
		local p = ns.db.profiles[pid]
		for _, m in pairs(p and p.modes or {}) do
			if ns.Schedule.UsedThisWeek(m.time) then
				for id in pairs(m.raids) do out[id] = true end
			end
		end
	end
	return out
end

local cache, prev
local waitingName = {}

local function Compute()
	local list, names = {}, {}
	local need, rebuy = Totals()
	for id, n in pairs(need) do
		local have = C_Item.GetItemCount(id) or 0
		if have < n then
			list[#list + 1] = { id = id, need = n, rebuy = rebuy[id], have = have, missing = n - have }
			local name = C_Item.GetItemNameByID(id)
			if name then
				names[id] = name:lower()
			else
				waitingName[id] = true
				ns.LoadItem(id)
			end
		end
	end
	table.sort(list, function(a, b)
		local x, y = names[a.id], names[b.id]
		if x and y and x ~= y then return x < y end
		if x and not y then return true end
		if y and not x then return false end
		return a.id < b.id
	end)
	return list
end

local function ComputeGroups()
	local out = {}
	for _, t in ipairs(P.RequiredGroups()) do
		local have = 0
		for _, id in ipairs(t.items) do have = have + (C_Item.GetItemCount(id) or 0) end
		if have < t.alarm then
			t.have, t.missing = have, t.alarm - have
			out[#out + 1] = t
		end
	end
	return out
end

local function Fresh()
	if not cache then
		cache = { items = Compute(), groups = ComputeGroups() }
		prev = cache
	end
	return cache
end

function P.Missing()
	return Fresh().items
end

function P.MissingGroups()
	return Fresh().groups
end

local function Same(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do
		local x, y = a[i], b[i]
		if x.id ~= y.id or x.key ~= y.key or x.have ~= y.have or x.need ~= y.need or x.alarm ~= y.alarm then return false end
	end
	return true
end

ns.On("YANP_NEEDS_CHANGED", function() cache = nil end)

ns.On("BAG_UPDATE_DELAYED", function()
	if not ns.char then return end
	local old = prev
	cache = nil
	local new = Fresh()
	if not (old and Same(old.items, new.items) and Same(old.groups, new.groups)) then Changed() end
end)

local function ItemLoaded(_, id)
	if waitingName[id] then
		waitingName[id] = nil
		cache = nil
	end
end
ns.On("ITEM_DATA_LOAD_RESULT", ItemLoaded)
ns.On("GET_ITEM_INFO_RECEIVED", ItemLoaded)
