local ADDON, ns = ...
local T = {}; ns.Triggers = T

local L = {
	FLIGHT_CITY = "Missing items are sold in %s.",
	FLIGHT_NEAR = "Missing items are sold near this flight master.",
	LEAVE = "%s sells missing items.",
	LEAVE_TWO = "%s and one more vendor sell missing items.",
	LEAVE_MORE = "%s and %d more vendors sell missing items.",
	A_VENDOR = "A vendor",
	IN = "%s: you are in %s.",
	LEFT = "%s: you left %s.",
	MEMBER = "%s: %s is in %s.",
	SOMEONE = "a group member",
	GROUP = "%s: you are in a group.",
	RAID_GROUP = "%s: you are in a raid group.",
	RAID = "%s: you are in a raid.",
	READY = "%s: a ready check started.",
	START = "%s starts now.",
}

local SAY = { group = L.GROUP, raidGroup = L.RAID_GROUP, raid = L.RAID, ready = L.READY, start = L.START }
local ORDER = { "cityEnter", "cityLeave", "mailAltCity", "mailAltSource", "nearSource" }
local PROXIMITY = { "mailAltCity", "mailAltSource", "nearSource", "leaveVendor" }
local OTHERS = { mailAltCity = true, mailAltSource = true }
local STATES = { "area", "member", "group", "raidGroup", "raid" }
local KEYS = { "area", "leave", "member", "group", "raidGroup", "raid", "ready", "start" }
-- Vesprystus in Rut'theran Village flies to Darnassus.
local GATES = { [3838] = 1457 }
local MARGIN, VISIT, MEMBER_TICK = 5, 30, 2
local EMPTY = {}

local state, around, blocked = {}, {}, {}
local ready, silent, fresh, token = false, false, false, 0
local ticker, memberTicker, queued, hidden, last, sellers, visit, watch, snap, pending, gateChanged, before, Check

local function Opt() return ns.db.options end

-- The mailbox triggers about another character need the Other characters setting.
local function On(k)
	return Opt().triggers[k] and (Opt().otherChars or not OTHERS[k])
end

local function Dist(x1, y1, x2, y2)
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

-- Missing items and every member of a missing group.
local function MissingIDs()
	local ids = {}
	for i, e in ipairs(ns.Profiles.Missing()) do ids[i] = e.id end
	for _, g in ipairs(ns.Profiles.MissingGroups()) do
		for _, id in ipairs(g.items) do ids[#ids + 1] = id end
	end
	return ids
end

local function Anything()
	return #ns.Profiles.Missing() > 0 or #ns.Profiles.MissingGroups() > 0 or #ns.Buffs.Missing() > 0
end

local function NearSource(ids, m, x, y)
	local range = Opt().range
	for _, id in ipairs(ids) do
		if ns.Sources.HasNearby(id, m, x, y, range) then return true end
	end
	return false
end

local function Show(reason, info)
	if Opt().hideInCombat and ns.InCombat() then
		queued = { reason = reason, info = info }
		return
	end
	ns.Popup.Show(reason, info)
end

function T.Fire(reason, info)
	if not ready or not Anything() then return false end
	Show(reason, info)
	return true
end

local function Flag(v)
	return not ns.IsSecret(v) and v == true
end

local function InRaidInstance()
	local inside, kind = IsInInstance()
	return Flag(inside) and not ns.IsSecret(kind) and kind == "raid"
end

local function Members()
	local out, n = {}, GetNumGroupMembers()
	if ns.IsSecret(n) or type(n) ~= "number" then return out end
	local raid = Flag(IsInRaid())
	for i = 1, raid and n or n - 1 do
		local unit = (raid and "raid" or "party") .. i
		local me = UnitIsUnit(unit, "player")
		if not ns.IsSecret(me) and not me then
			local zone, sub = ns.Area.Unit(unit)
			if zone then out[#out + 1] = { unit = unit, zone = zone, sub = sub } end
		end
	end
	return out
end

local function Snapshot(withMembers)
	local zone, sub = ns.Area.Player()
	return { zone = zone, sub = sub, group = Flag(IsInGroup()), raidGroup = Flag(IsInRaid()), raid = InRaidInstance(),
		members = withMembers and Members() or nil }
end

-- The place name when one of the areas matches: the sub area if some are left out, else the main area.
local function At(areas, zone, sub)
	local opt = ns.Area.Find(areas, zone, sub)
	if not opt then return false end
	return strtrim(opt.off and next(opt.off) and sub ~= "" and sub or zone)
end

local function States(t, s)
	local cur = {
		zone = s.zone,
		area = t.area and At(t.area, s.zone, s.sub),
		leave = t.leave and At(t.leave, s.zone, s.sub),
		group = t.group and s.group,
		raidGroup = t.raidGroup and s.raidGroup,
		raid = t.raid and s.raid,
	}
	if t.member and s.members then
		cur.member = false
		for _, m in ipairs(s.members) do
			local place = At(t.member, m.zone, m.sub)
			if place then
				cur.member, cur.unit = place, m.unit
				break
			end
		end
	end
	return cur
end

local function Prev(t, cur)
	if not snap then return fresh and EMPTY or cur end
	local prev = States(t, snap)
	if not snap.members then prev.member = cur.member end
	return prev
end

-- Whether the tab holds now, and the state or event that fired it now (nil when it did not fire).
local function Tab(t, prev, cur, event)
	local happened = prev.leave and not cur.leave and "leave" or event and t[event] and event or nil
	if t.mode == "any" then
		local holds = happened ~= nil
		for _, k in ipairs(STATES) do
			if cur[k] then
				if not prev[k] then return true, k end
				holds = true
			end
		end
		return holds, happened
	end
	local rose
	for _, k in ipairs(STATES) do
		if t[k] then
			if not cur[k] then return false end
			if not prev[k] then rose = rose or k end
		end
	end
	if t.leave or t.ready or t.start then return happened ~= nil, happened end
	return true, rose
end

local function Used(t)
	for _, k in ipairs(KEYS) do
		if t[k] then return true end
	end
	return false
end

-- Only modes have triggers.
local function Tabs(l)
	return l.mid and l.list.trig or EMPTY
end

-- Ungrouped items by ID, groups with members by name.
local function ListMissing(list)
	local grouped, names = {}, {}
	for _, g in pairs(list.groups) do
		for id in pairs(g.items) do grouped[id], names[g.name] = true, true end
	end
	for _, e in ipairs(ns.Profiles.Missing()) do
		if list.items[e.id] and not grouped[e.id] then return true end
	end
	for _, g in ipairs(ns.Profiles.MissingGroups()) do
		if names[g.name] then return true end
	end
	for _, b in ipairs(ns.Buffs.Missing()) do
		if list.buffs[b.key] then return true end
	end
	return false
end

local function Name(unit)
	local name = UnitName(unit)
	if ns.IsSecret(name) or type(name) ~= "string" or name == "" then return L.SOMEONE end
	return name
end

local function Info(l, what, prev, cur, s)
	local name = l.name
	if what == "area" then return { context = L.IN:format(name, cur.area) } end
	if what == "leave" then
		return { context = L.LEFT:format(name, prev.leave), area = ns.Loc.CapitalByName(prev.zone) }
	end
	if what == "member" then return { context = L.MEMBER:format(name, Name(cur.unit), cur.member) } end
	if what == "raid" and s.zone then return { context = L.IN:format(name, strtrim(s.zone)) } end
	return { context = SAY[what]:format(name) }
end

local function WatchMembers(on)
	if on and not memberTicker then
		memberTicker = C_Timer.NewTicker(MEMBER_TICK, function() Check() end)
	elseif not on and memberTicker then
		memberTicker:Cancel()
		memberTicker = nil
	end
end

-- Popup info when every positive tab of the list holds and one of them fired now, or nil.
local function Warn(l, now, event)
	local info
	for _, t in ipairs(Tabs(l)) do
		if t.mode ~= "none" and Used(t) then
			local cur = States(t, now)
			local prev = Prev(t, cur)
			local holds, what = Tab(t, prev, cur, event)
			if not holds then return end
			if what and not info then info = Info(l, what, prev, cur, now) end
		end
	end
	if info and ListMissing(l.list) then return info end
end

local function Same(a, b)
	for k in pairs(a) do
		if not b[k] then return false end
	end
	for k in pairs(b) do
		if not a[k] then return false end
	end
	return true
end

function T.Blocked(pid, mid)
	return blocked[mid] == true
end

-- The lists that count apart from the gate, and whether one of them has a group member option.
local function Counting()
	local lists, need = ns.Profiles.ActiveLists(true), false
	for _, l in ipairs(lists) do
		for _, t in ipairs(Tabs(l)) do
			if t.member then need = true end
		end
	end
	return lists, need
end

-- Stores the modes turned off by a ticked state of one of their None tabs; a change fires YANP_NEEDS_CHANGED once.
-- What is missing and wanted just before a change is kept, so the change alone fires no trigger.
local function Gate(lists, s)
	local gate = {}
	for _, l in ipairs(lists) do
		for _, t in ipairs(Tabs(l)) do
			if t.mode == "none" then
				local cur = States(t, s)
				for _, k in ipairs(STATES) do
					if cur[k] then gate[l.mid] = true end
				end
			end
		end
	end
	if Same(gate, blocked) then return end
	if not before then
		before = {}
		for _, id in ipairs(MissingIDs()) do before[id] = true end
	end
	ns.Buffs.Hold()
	blocked, gateChanged = gate, snap ~= nil
	ns.Fire("YANP_NEEDS_CHANGED", "gate")
end

function T.UpdateGate()
	local lists, need = Counting()
	Gate(lists, Snapshot(need))
end

-- Brings the None gate up to date, then returns popup info for the first counting list that warns now, or nil.
local function Lists(event, key)
	local lists, need = Counting()
	WatchMembers(need)
	local now, found = Snapshot(need), nil
	Gate(lists, now)
	for _, l in ipairs(lists) do
		if not found and not blocked[l.mid] then found = Warn(l, now, (event == "ready" or key == l.mid) and event) end
	end
	snap, fresh = now, false
	return found
end

function Check(event, key)
	if not ready then return end
	local hit = Lists(event, key)
	if hit then T.Fire("list", hit) end
end

local function Soon()
	if pending or not ready then return end
	pending = true
	C_Timer.After(0, function()
		pending = false
		Check()
	end)
end

-- [npc] = { [itemID] = true } for usable vendors that sell missing items.
local function Sellers()
	if not sellers then
		sellers = {}
		for _, id in ipairs(MissingIDs()) do
			for _, p in ipairs(ns.Sources.VendorsFor(id)) do
				local s = sellers[p.npc] or {}
				sellers[p.npc] = s
				s[id] = true
			end
		end
	end
	return sellers
end

local function Away()
	local taxi, dead = UnitOnTaxi("player"), UnitIsDeadOrGhost("player")
	if ns.IsSecret(taxi) or ns.IsSecret(dead) then return true end
	return taxi or dead
end

local function SoldBy(list)
	local s, near = Sellers(), {}
	for _, p in ipairs(list) do
		for id in pairs(s[p.npc]) do near[id] = true end
	end
	return near
end

local function LeftVendors(m, x, y)
	if Away() then around = {}; return end
	local range, s = Opt().leaveRange, Sellers()
	local now, left = {}, {}
	for _, p in ipairs(ns.Sources.Near("vendor", m, x, y, range)) do
		if s[p.npc] and (around[p.npc] or Dist(x, y, p.x, p.y) <= range - MARGIN) then now[p.npc] = p end
	end
	for npc, p in pairs(around) do
		if not now[npc] and s[npc] then left[#left + 1] = p end
	end
	around = now
	if #left == 0 then return end
	local name = left[1].name or L.A_VENDOR
	local text = #left == 1 and L.LEAVE:format(name) or #left == 2 and L.LEAVE_TWO:format(name) or L.LEAVE_MORE:format(name, #left - 1)
	return { near = SoldBy(left), context = text }
end

-- Items sold by vendors within the leaving distance, or nil when there are none.
function T.NearSellers()
	if not ready then return end
	T.UpdateGate()
	local m, x, y = ns.Loc.Player()
	if not m then return end
	local s, list = Sellers(), {}
	for _, p in ipairs(ns.Sources.Near("vendor", m, x, y, Opt().leaveRange)) do
		if s[p.npc] then list[#list + 1] = p end
	end
	if #list > 0 then return SoldBy(list) end
end

function T.Evaluate()
	if not ready then return end
	local hit = Lists()
	local m, x, y = ns.Loc.Player()
	if not m then
		around = {}
		if hit then T.Fire("list", hit) end
		return
	end
	local trig, range = Opt().triggers, Opt().range
	local ids = MissingIDs()
	local left
	if trig.leaveVendor then left = LeftVendors(m, x, y) else around = {} end
	local now = {
		city = ns.Loc.Capital(),
		nearMail = ns.Loc.NearMail(range),
		nearSource = trig.nearSource and #ids > 0 and NearSource(ids, m, x, y) or false,
	}
	local old = state
	state = now
	-- Items a None tab brings back do not count as coming near their source.
	if gateChanged and now.nearSource then
		local kept = {}
		for _, id in ipairs(ids) do
			if before[id] then kept[#kept + 1] = id end
		end
		if not NearSource(kept, m, x, y) then old.nearSource = true end
	end
	gateChanged, before = false, nil
	if silent or hit then
		silent = false
		if hit then T.Fire("list", hit) end
		return
	end
	local rose = function(k) return now[k] and not old[k] end
	local fire = {
		cityEnter = rose("city"),
		cityLeave = old.city and not now.city,
		mailAltCity = #ids > 0 and rose("nearMail"),
		mailAltSource = #ids > 0 and rose("nearMail"),
		nearSource = rose("nearSource"),
	}
	for _, k in ipairs(ORDER) do
		if On(k) and fire[k] then
			if k == "mailAltCity" then
				local a = ns.Loc.AltsInCapital()[1]
				if a then return Show(k, { alt = a.name, city = a.cityName }) end
			elseif k == "mailAltSource" then
				local a = ns.Loc.AltsNearSourceAndMail(ids, range)[1]
				if a then return Show(k, { alt = a.name }) end
			elseif k == "nearSource" then
				return Show(k)
			else
				return T.Fire(k, { area = now.city or old.city })
			end
		end
	end
	if left then Show("leaveVendor", left) end
end

local function NeedTicker()
	local on = false
	for _, k in ipairs(PROXIMITY) do on = on or On(k) end
	return on and ns.Loc.Player() ~= nil
end

local function UpdateTicker()
	if NeedTicker() then
		if not ticker then ticker = C_Timer.NewTicker(1, T.Evaluate) end
	elseif ticker then
		ticker:Cancel()
		ticker = nil
	end
end

local function EndVisit()
	visit = nil
	if watch then watch:Cancel(); watch = nil end
end

local function AtVisit(m, x, y)
	return visit ~= nil and m == visit.m and Dist(x, y, visit.x, visit.y) <= VISIT
end

ns.On("TAXIMAP_OPENED", function()
	if not ready or not Opt().triggers.flightMaster then return end
	local m, x, y = ns.Loc.Player()
	if not m or AtVisit(m, x, y) then return end
	EndVisit()
	visit = { m = m, x = x, y = y }
	watch = C_Timer.NewTicker(2, function()
		local m2, x2, y2 = ns.Loc.Player()
		if not (m2 and AtVisit(m2, x2, y2)) then EndVisit() end
	end)
	T.UpdateGate()
	local city = ns.Loc.Capital() or GATES[ns.Sources.NpcID()]
	local near, any = {}, false
	for _, id in ipairs(MissingIDs()) do
		if (city and ns.Sources.HasInMap(id, m, city)) or ns.Sources.HasNearby(id, m, x, y, Opt().flightRange) then
			near[id], any = true, true
		end
	end
	if not any then return end
	local name = city and ns.Loc.CityName(city)
	T.Fire("flightMaster", { near = near, context = name and L.FLIGHT_CITY:format(name) or L.FLIGHT_NEAR, area = city })
end)

for _, ev in ipairs({ "YANP_NEEDS_CHANGED", "YANP_SOURCES_CHANGED", "UPDATE_FACTION" }) do
	ns.On(ev, function() sellers = nil end)
end

ns.On("YANP_NEEDS_CHANGED", function(_, why)
	if ready and why ~= "gate" then T.UpdateGate() end
end)
ns.On("YANP_NEEDS_CHANGED", Soon)
ns.On("GROUP_ROSTER_UPDATE", Soon)
ns.On("READY_CHECK", function() Check("ready") end)
ns.On("YANP_LIST_STARTED", function(_, _, mid) Check("start", mid) end)

ns.On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
	ready = false
	around = {}
	EndVisit()
	if isReload then silent = true end
	if isLogin then state, snap, fresh = {}, nil, true end
	T.UpdateGate()
	token = token + 1
	local mine = token
	C_Timer.After(3, function()
		if mine ~= token then return end
		ready = true
		UpdateTicker()
		T.Evaluate()
	end)
end)

for _, ev in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }) do
	ns.On(ev, function()
		if not ready then return end
		UpdateTicker()
		T.Evaluate()
	end)
end

ns.On("YANP_OPTIONS_CHANGED", function()
	if ready then UpdateTicker() end
end)

ns.On("PLAYER_REGEN_DISABLED", function()
	if not Opt().hideInCombat or not ns.Popup.IsShown() then return end
	hidden = last or { reason = "manual" }
	ns.Popup.Hide()
end)

ns.On("PLAYER_REGEN_ENABLED", function()
	local show = queued or hidden
	queued, hidden = nil, nil
	if not show then return end
	T.UpdateGate()
	if Anything() then ns.Popup.Show(show.reason, show.info) end
end)

ns.OnReady(function()
	hooksecurefunc(ns.Popup, "Show", function(reason, info)
		last = { reason = reason, info = info }
	end)
end)
