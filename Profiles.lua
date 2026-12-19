local ADDON, ns = ...
local P = {}
ns.Profiles = P

local T = {
	NEW_PROFILE = "New profile",
	NEW_MODE = "New mode",
	COPY = " (copy)",
}

local SLOTS = { "all", 1, 2 }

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

local function Repair()
	local db = ns.db
	local top = 0
	for pid, p in pairs(db.profiles) do
		if type(pid) ~= "number" or type(p) ~= "table" then
			db.profiles[pid] = nil
		else
			top = math.max(top, pid)
			p.name = CleanName(p.name, T.NEW_PROFILE)
			p.items = CleanItems(p.items)
			if type(p.modes) ~= "table" then p.modes = {} end
			for mid, m in pairs(p.modes) do
				if type(mid) ~= "number" or type(m) ~= "table" then
					p.modes[mid] = nil
				else
					top = math.max(top, mid)
					m.name = CleanName(m.name, T.NEW_MODE)
					m.items = CleanItems(m.items)
				end
			end
		end
	end
	if db.nextId <= top then db.nextId = top + 1 end
	for key, c in pairs(db.chars) do
		if type(c) ~= "table" then
			db.chars[key] = nil
		else
			if type(c.assign) ~= "table" then c.assign = {} end
			if type(c.modes) ~= "table" then c.modes = {} end
			for slot, pid in pairs(c.assign) do
				if not db.profiles[pid] then c.assign[slot] = nil end
			end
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

function P.Create(name)
	local pid = NewId()
	ns.db.profiles[pid] = { name = CleanName(name, T.NEW_PROFILE), items = {}, modes = {} }
	Changed()
	return pid
end

function P.Rename(pid, name)
	local p = ns.db.profiles[pid]
	name = CleanName(name)
	if not p or not name then return false end
	p.name = name
	Changed()
	return true
end

function P.Copy(pid)
	local src = ns.db.profiles[pid]
	if not src then return nil end
	local new = NewId()
	local p = { name = src.name .. T.COPY, items = CopyTable(src.items), modes = {} }
	for _, m in pairs(src.modes) do
		p.modes[NewId()] = { name = m.name, items = CopyTable(m.items) }
	end
	ns.db.profiles[new] = p
	Changed()
	return new
end

function P.Delete(pid)
	if not ns.db.profiles[pid] then return false end
	ns.db.profiles[pid] = nil
	for _, c in pairs(ns.db.chars) do
		for _, slot in ipairs(SLOTS) do
			if c.assign[slot] == pid then c.assign[slot] = nil end
		end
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
	p.modes[mid] = { name = CleanName(name, T.NEW_MODE), items = {} }
	Changed()
	return mid
end

function P.RenameMode(pid, mid, name)
	local p = ns.db.profiles[pid]
	local m = p and p.modes[mid]
	name = CleanName(name)
	if not m or not name then return false end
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
	local p = ns.db.profiles[pid]
	if not p then return nil end
	if mid == nil then return p.items end
	local m = p.modes[mid]
	return m and m.items
end

function P.SetItem(pid, mid, itemID, count)
	local items = P.Items(pid, mid)
	if not items or type(itemID) ~= "number" or itemID <= 0 then return false end
	count = math.floor(tonumber(count) or 0)
	items[itemID] = count > 0 and count or nil
	Changed()
	return true
end

function P.Assign(charKey, slot, pid)
	if slot ~= "all" and slot ~= 1 and slot ~= 2 then return false end
	if pid ~= nil and not ns.db.profiles[pid] then return false end
	local c = ns.db.chars[charKey]
	if not c then return false end
	c.assign[slot] = pid
	Changed()
	return true
end

function P.Assigned(charKey)
	local c = ns.db.chars[charKey]
	return c and c.assign or {}
end

function P.Active()
	local a, out = ns.char.assign, {}
	local all, spec = a.all, a[ns.SpecGroup()]
	if all and ns.db.profiles[all] then out[#out + 1] = all end
	if spec and spec ~= all and ns.db.profiles[spec] then out[#out + 1] = spec end
	return out
end

function P.SetModeActive(pid, mid, on)
	local p = ns.db.profiles[pid]
	if not p or not p.modes[mid] then return false end
	local modes = ns.char.modes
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

function P.IsModeActive(pid, mid)
	local set = ns.char.modes[pid]
	return set and set[mid] == true or false
end

function P.Required()
	local out, highest = {}, ns.db.options.merge == "highest"
	local function add(items)
		for id, n in pairs(items) do
			local cur = out[id] or 0
			out[id] = highest and math.max(cur, n) or cur + n
		end
	end
	for _, pid in ipairs(P.Active()) do
		local p = ns.db.profiles[pid]
		add(p.items)
		local set = ns.char.modes[pid]
		if set then
			for mid in pairs(set) do
				if p.modes[mid] then add(p.modes[mid].items) end
			end
		end
	end
	return out
end

local cache, prev
local waitingName = {}

local function Compute()
	local list, names = {}, {}
	for id, need in pairs(P.Required()) do
		local have = C_Item.GetItemCount(id) or 0
		if have < need then
			list[#list + 1] = { id = id, need = need, have = have, missing = need - have }
			local name = C_Item.GetItemNameByID(id)
			if name then
				names[id] = name:lower()
			else
				waitingName[id] = true
				C_Item.RequestLoadItemDataByID(id)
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

function P.Missing()
	if not cache then
		cache = Compute()
		prev = cache
	end
	return cache
end

local function Same(a, b)
	if not a or #a ~= #b then return false end
	for i = 1, #a do
		if a[i].id ~= b[i].id or a[i].have ~= b[i].have or a[i].need ~= b[i].need then return false end
	end
	return true
end

ns.On("YANP_NEEDS_CHANGED", function() cache = nil end)

ns.On("BAG_UPDATE_DELAYED", function()
	if not ns.char then return end
	local old = prev
	cache = nil
	if not Same(old, P.Missing()) then Changed() end
end)

local function ItemLoaded(_, id)
	if waitingName[id] then
		waitingName[id] = nil
		cache = nil
	end
end
ns.On("ITEM_DATA_LOAD_RESULT", ItemLoaded)
ns.On("GET_ITEM_INFO_RECEIVED", ItemLoaded)
