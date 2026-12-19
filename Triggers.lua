local ADDON, ns = ...
local T = {}; ns.Triggers = T

local L = {
	FLIGHT_CITY = "Missing items are sold in %s.",
	FLIGHT_NEAR = "Missing items are sold near this flight master.",
	LEAVE = "%s sells missing items.",
	LEAVE_TWO = "%s and one more vendor sell missing items.",
	LEAVE_MORE = "%s and %d more vendors sell missing items.",
	A_VENDOR = "A vendor",
}

local ORDER = { "cityEnter", "cityLeave", "mailAltCity", "mailAltSource", "nearSource" }
local PROXIMITY = { "mailAltCity", "mailAltSource", "nearSource", "leaveVendor" }
-- Vesprystus in Rut'theran Village flies to Darnassus.
local GATES = { [3838] = 1457 }
local MARGIN, VISIT = 5, 30

local state, around = {}, {}
local ready, silent, token = false, false, 0
local ticker, queued, hidden, last, sellers, visit, watch

local function Opt() return ns.db.options end

local function Dist(x1, y1, x2, y2)
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

local function MissingIDs()
	local ids = {}
	for i, e in ipairs(ns.Profiles.Missing()) do ids[i] = e.id end
	return ids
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
	if not ready or #ns.Profiles.Missing() == 0 then return false end
	Show(reason, info)
	return true
end

-- [npc] = { [itemID] = true } for usable vendors that sell missing items.
local function Sellers()
	if not sellers then
		sellers = {}
		for _, e in ipairs(ns.Profiles.Missing()) do
			for _, p in ipairs(ns.Sources.VendorsFor(e.id)) do
				local s = sellers[p.npc] or {}
				sellers[p.npc] = s
				s[e.id] = true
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
	local m, x, y = ns.Loc.Player()
	if not m then around = {}; return end
	local trig, range = Opt().triggers, Opt().range
	local ids = MissingIDs()
	local left
	if trig.leaveVendor then left = LeftVendors(m, x, y) else around = {} end
	local city = ns.Loc.Capital()
	local now = {
		inCapital = city ~= nil,
		nearMail = ns.Loc.NearMail(range),
		nearSource = trig.nearSource and #ids > 0 and NearSource(ids, m, x, y) or false,
	}
	local old = state
	state = now
	if silent then silent = false; return end
	if #ids == 0 then return end
	local rose = function(k) return now[k] and not old[k] end
	local fire = {
		cityEnter = rose("inCapital"),
		cityLeave = old.inCapital and not now.inCapital,
		mailAltCity = rose("nearMail"),
		mailAltSource = rose("nearMail"),
		nearSource = rose("nearSource"),
	}
	for _, k in ipairs(ORDER) do
		if trig[k] and fire[k] then
			if k == "mailAltCity" then
				local a = ns.Loc.AltsInCapital()[1]
				if a then return Show(k, { alt = a.name, city = a.cityName }) end
			elseif k == "mailAltSource" then
				local a = ns.Loc.AltsNearSourceAndMail(ids, range)[1]
				if a then return Show(k, { alt = a.name }) end
			else
				return Show(k)
			end
		end
	end
	if left then Show("leaveVendor", left) end
end

local function NeedTicker()
	local trig = Opt().triggers
	local on = false
	for _, k in ipairs(PROXIMITY) do on = on or trig[k] end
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
	local city = ns.Loc.Capital() or GATES[ns.Sources.NpcID()]
	local near, any = {}, false
	for _, id in ipairs(MissingIDs()) do
		if (city and ns.Sources.HasInMap(id, m, city)) or ns.Sources.HasNearby(id, m, x, y, Opt().flightRange) then
			near[id], any = true, true
		end
	end
	if not any then return end
	local name = city and ns.Loc.CityName(city)
	T.Fire("flightMaster", { near = near, context = name and L.FLIGHT_CITY:format(name) or L.FLIGHT_NEAR })
end)

for _, ev in ipairs({ "YANP_NEEDS_CHANGED", "YANP_SOURCES_CHANGED", "UPDATE_FACTION" }) do
	ns.On(ev, function() sellers = nil end)
end

ns.On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
	ready = false
	around = {}
	EndVisit()
	if isReload then silent = true end
	if isLogin then state = {} end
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
	if show and #ns.Profiles.Missing() > 0 then
		ns.Popup.Show(show.reason, show.info)
	end
end)

ns.OnReady(function()
	hooksecurefunc(ns.Popup, "Show", function(reason, info)
		last = { reason = reason, info = info }
	end)
end)
