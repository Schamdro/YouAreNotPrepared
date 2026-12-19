local ADDON, ns = ...
local T = {}; ns.Triggers = T

local ORDER = { "cityEnter", "cityLeave", "mailAltCity", "mailAltSource", "nearSource" }
local PROXIMITY = { "mailAltCity", "mailAltSource", "nearSource" }

local state = {}
local ready, silent, token = false, false, 0
local ticker, queued, hidden, last

local function Opt() return ns.db.options end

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

function T.Evaluate()
	if not ready then return end
	local m, x, y = ns.Loc.Player()
	if not m then return end
	local trig, range = Opt().triggers, Opt().range
	local ids = MissingIDs()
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

ns.On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
	ready = false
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
