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
local MARGIN, VISIT, MEMBER_TICK, MAIL_AGAIN = 5, 30, 2, 600
local EMPTY = {}

local state, around, blocked = {}, {}, {}
local ready, silent, fresh, token = false, false, false, 0
local ticker, memberTicker, queued, hidden, last, sellers, sellersArea, visit, watch, snap, pending, gateChanged, before
local stay, via, warned, Check

local function Opt() return ns.db.options end

-- The mailbox triggers about another character need the Other characters setting.
local function On(k)
	return Opt().triggers[k] and (Opt().otherChars or not OTHERS[k])
end

local function Dist(x1, y1, x2, y2)
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

local function Anything()
	return #ns.Profiles.Missing() > 0 or #ns.Profiles.MissingGroups() > 0 or #ns.Buffs.Missing() > 0
end

local function Mark(near, w)
	for _, id in ipairs(w.items or { w.id }) do near[id] = true end
end

local function NearSource(list, m, x, y, area)
	local range = Opt().range
	for _, w in ipairs(list) do
		if ns.Shop.Near(w, m, x, y, range, area) then return true end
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

-- In a capital, once the popup has opened during the visit, only an open popup is updated.
local function CityShow(reason, info)
	if stay and stay.shown and not ns.Popup.IsShown() then return end
	Show(reason, info)
end

function T.Fire(reason, info)
	if not ready or not Anything() then return false end
	if reason == "flightMaster" or reason == "teleport" then warned = ns.Loc.Capital() end
	Show(reason, info)
	return true
end

function T.Ready()
	return ready
end

local function Flag(v)
	return not ns.IsSecret(v) and v == true
end

-- "flight" on a flight path, "dead" while dead or a ghost.
local function Away()
	return Flag(UnitOnTaxi("player")) and "flight" or Flag(UnitIsDeadOrGhost("player")) and "dead" or nil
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

-- While flying or dead the places stay as they were at take-off or death.
local function Snapshot(withMembers)
	local s = { group = Flag(IsInGroup()), raidGroup = Flag(IsInRaid()) }
	if snap and Away() then
		s.zone, s.sub, s.raid = snap.zone, snap.sub, snap.raid
		s.members = snap.members or withMembers and Members() or nil
	else
		s.zone, s.sub = ns.Area.Player()
		s.raid, s.members = InRaidInstance(), withMembers and Members() or nil
	end
	return s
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

-- The tab keeps its mode from counting: a None tab while one of its options holds, an All tab while one of its place
-- and group options does not, an Any tab without a moment option while none of them does.
local function Off(t, cur)
	local some, held = false, false
	for _, k in ipairs(STATES) do
		if t[k] then
			some = true
			if cur[k] then held = true elseif t.mode == "all" then return true end
		end
	end
	if t.mode == "none" then return held end
	return t.mode == "any" and some and not held and not (t.leave or t.ready or t.start)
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

-- Stores the modes that do not count because of their tabs; a change fires YANP_NEEDS_CHANGED once.
-- What is missing and wanted just before a change is kept, so the change alone fires no trigger.
local function Gate(lists, s)
	local gate = {}
	for _, l in ipairs(lists) do
		for _, t in ipairs(Tabs(l)) do
			if Off(t, States(t, s)) then gate[l.mid] = true end
		end
	end
	if Same(gate, blocked) then return end
	if not before then
		before = {}
		for _, w in ipairs(ns.Shop.Missing()) do before[w.key] = true end
	end
	ns.Buffs.Hold()
	blocked, gateChanged = gate, snap ~= nil
	ns.Fire("YANP_NEEDS_CHANGED", "gate")
end

function T.UpdateGate()
	local lists, need = Counting()
	Gate(lists, Snapshot(need))
end

-- Brings the gate up to date, then returns popup info for the first counting list that warns now, or nil.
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

-- [npc] = { [itemID] = true } for the vendors where what is still to buy is bought in the area.
local function Sellers(m, x, y, area)
	if not sellers or sellersArea ~= area then
		sellers, sellersArea = {}, area
		for _, w in ipairs(ns.Shop.Missing()) do
			for _, id in ipairs(ns.Shop.VendorIds(w, m, x, y, area)) do
				for _, p in ipairs(ns.Sources.VendorsFor(id)) do
					local s = sellers[p.npc] or {}
					sellers[p.npc] = s
					s[id] = true
				end
			end
		end
	end
	return sellers
end

local function SoldBy(s, list)
	local near = {}
	for _, p in ipairs(list) do
		for id in pairs(s[p.npc]) do near[id] = true end
	end
	return near
end

local function LeftVendors(m, x, y, area)
	local range, s = Opt().leaveRange, Sellers(m, x, y, area)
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
	return { near = SoldBy(s, left), context = text }
end

-- Missing items the capital sells, or in the open world those sold by vendors within the leaving distance; nil when
-- there are none.
function T.NearSellers()
	if not ready or Away() then return end
	T.UpdateGate()
	local m, x, y = ns.Loc.Player()
	if not m then return end
	local city, near = ns.Loc.Capital(), {}
	if city then
		for _, w in ipairs(ns.Shop.Missing()) do
			if ns.Shop.InCity(w, m, x, y, city) then Mark(near, w) end
		end
	else
		local s, list = Sellers(m, x, y, ns.Sources.Here()), {}
		for _, p in ipairs(ns.Sources.Near("vendor", m, x, y, Opt().leaveRange)) do
			if s[p.npc] then list[#list + 1] = p end
		end
		near = SoldBy(s, list)
	end
	if next(near) then return near end
end

-- Something missing can still be bought in the city or waits in the mailbox, bank or Account Bank.
local function CityHas(city, m, x, y)
	local St = ns.Stock
	for _, w in ipairs(ns.Shop.Needs()) do
		if w.miss and not w.char then
			if w.left > 0 or w.n > 0 and ns.Shop.InCity(w, m, x, y, city) then return true end
			for _, id in ipairs(w.items or { w.id }) do
				if St.Mail(id) + St.Bank(id) + St.Account(id) > 0 then return true end
			end
		end
	end
	return false
end

-- Another character for a mailbox trigger, when something still to buy can be sent.
local function Alt(k, list, range)
	local ids = {}
	for _, w in ipairs(list) do
		for _, id in ipairs(w.items or { w.id }) do
			if not ns.Sources.Bound(id) then ids[#ids + 1] = id end
		end
	end
	if not ids[1] then return end
	if k == "mailAltCity" then return ns.Loc.AltsInCapital()[1] end
	return ns.Loc.AltsNearSourceAndMail(ids, range)[1]
end

local function NeedTicker()
	local on = false
	for _, k in ipairs(PROXIMITY) do on = on or On(k) end
	return Away() ~= nil or on and ns.Loc.Player() ~= nil
end

local function UpdateTicker()
	if NeedTicker() then
		if not ticker then ticker = C_Timer.NewTicker(1, T.Evaluate) end
	elseif ticker then
		ticker:Cancel()
		ticker = nil
	end
end

function T.Evaluate()
	if not ready then return end
	local hit = Lists()
	UpdateTicker()
	local m, x, y = ns.Loc.Player()
	local away = Away()
	if away == "flight" then via = away end
	if not m or away and not silent then
		around = {}
		if hit then T.Fire("list", hit) end
		return
	end
	local trig, range = Opt().triggers, Opt().range
	local city = ns.Loc.Capital()
	local area, list, left = city or ns.Sources.Here(), ns.Shop.Missing(), nil
	if trig.leaveVendor then left = LeftVendors(m, x, y, area) else around = {} end
	local now = {
		city = city,
		nearMail = ns.Loc.NearMail(range),
		nearSource = trig.nearSource and NearSource(list, m, x, y, area) or false,
	}
	local old, by, told = state, via, warned
	state, via = now, nil
	if city ~= old.city then warned = nil end
	if not stay or stay.city ~= city then stay = city and { city = city } or nil end
	-- Items a mode brings back by its tabs do not count as coming near their source.
	if gateChanged and now.nearSource then
		local kept = {}
		for _, w in ipairs(list) do
			if before[w.key] then kept[#kept + 1] = w end
		end
		if not NearSource(kept, m, x, y, area) then old.nearSource = true end
	end
	gateChanged, before = false, nil
	if silent or hit then
		if silent and stay then stay.shown = true end
		silent = false
		if hit then T.Fire("list", hit) end
		return
	end
	local mail = not city and now.nearMail and not old.nearMail
	local fire = {
		cityEnter = city and city ~= old.city,
		cityLeave = old.city and not city and not (by and told == old.city) and CityHas(old.city, m, x, y),
		mailAltCity = mail,
		mailAltSource = mail,
		nearSource = now.nearSource and not old.nearSource,
	}
	for _, k in ipairs(ORDER) do
		if On(k) and fire[k] then
			if OTHERS[k] then
				local t = ns.char.mailed
				local a = (not t or time() - t >= MAIL_AGAIN) and Alt(k, list, range)
				if a then
					ns.char.mailed = time()
					return Show(k, { alt = a.name, city = a.cityName })
				end
			elseif k == "nearSource" then
				return CityShow(k)
			else
				return T.Fire(k, { area = city or old.city })
			end
		end
	end
	if left then CityShow("leaveVendor", left) end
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
	local area, range, near = city or ns.Sources.Here(), Opt().flightRange, {}
	for _, w in ipairs(ns.Shop.Missing()) do
		if city and ns.Shop.InCity(w, m, x, y, city) or ns.Shop.Near(w, m, x, y, range, area) then Mark(near, w) end
	end
	if not next(near) then return end
	local name = city and ns.Loc.CityName(city)
	T.Fire("flightMaster", { near = near, context = name and L.FLIGHT_CITY:format(name) or L.FLIGHT_NEAR, area = city })
end)

for _, ev in ipairs({ "YANP_NEEDS_CHANGED", "YANP_STOCK_CHANGED", "YANP_SOURCES_CHANGED", "YANP_PRICES_CHANGED",
	"YANP_OPTIONS_CHANGED", "BAG_UPDATE_DELAYED", "UPDATE_FACTION" }) do
	ns.On(ev, function() sellers = nil end)
end

ns.On("YANP_NEEDS_CHANGED", function(_, why)
	if ready and why ~= "gate" then T.UpdateGate() end
end)
ns.On("YANP_NEEDS_CHANGED", Soon)
ns.On("GROUP_ROSTER_UPDATE", Soon)
ns.On("READY_CHECK", function() Check("ready") end)
ns.On("YANP_LIST_STARTED", function(_, _, mid) Check("start", mid) end)

-- On login each open timeframe counts as just started, then a character that was told to help another one hears it.
local function Login()
	for _, l in ipairs(ns.Profiles.ActiveLists(true)) do
		if l.mid and l.list.time and l.list.time.on then Check("start", l.mid) end
	end
	if ns.Others.Arrived() and not (queued or ns.Popup.IsShown()) then Show("errand") end
end

ns.On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
	ready = false
	around = {}
	EndVisit()
	silent = isReload == true
	if isLogin then state, snap, fresh, stay = {}, nil, true, nil end
	if not (isLogin or isReload) then via = "port" end
	T.UpdateGate()
	token = token + 1
	local mine = token
	C_Timer.After(3, function()
		if mine ~= token then return end
		ready = true
		T.Evaluate()
		if isLogin then Login() end
	end)
end)

for _, ev in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_DEAD", "PLAYER_ALIVE",
	"PLAYER_UNGHOST", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED" }) do
	ns.On(ev, function() T.Evaluate() end)
end

ns.On("YANP_OPTIONS_CHANGED", function()
	if ready then UpdateTicker() end
end)

ns.On("PLAYER_REGEN_DISABLED", function()
	if not Opt().hideInCombat or not ns.Popup.IsShown() then return end
	hidden = last or { reason = "manual" }
	ns.Popup.Hide()
end)

-- A warning that came during combat opens as usual; the popup hidden for combat comes back as it was.
ns.On("PLAYER_REGEN_ENABLED", function()
	local show, again = queued or hidden, queued == nil
	queued, hidden = nil, nil
	if not show then return end
	T.UpdateGate()
	if Anything() or ns.Others.Needs()[1] then ns.Popup.Show(show.reason, show.info, again) end
end)

ns.OnReady(function()
	hooksecurefunc(ns.Popup, "Show", function(reason, info)
		last = { reason = reason, info = info }
		if stay and ns.Popup.IsShown() then stay.shown = true end
	end)
end)
