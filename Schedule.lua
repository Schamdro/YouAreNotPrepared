local ADDON, ns = ...
local S = {}
ns.Schedule = S

local T = {
	DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" },
	EVERY_DAY = "Every day",
	NEVER = "Never",
}

local WEEK = { 2, 3, 4, 5, 6, 7, 1 }

local function Day(d, offset)
	return date("*t", time({ year = d.year, month = d.month, day = d.day + offset, hour = 12 }))
end

local function At(d, minute, offset)
	return time({ year = d.year, month = d.month, day = d.day + offset, hour = math.floor(minute / 60), min = minute % 60, sec = 0 })
end

local function OnDay(s, d)
	if s.kind == "once" then
		local x = s.date
		return x ~= nil and x.y == d.year and x.m == d.month and x.d == d.day
	end
	return s.days[d.wday] == true
end

local function SpanOpen(s, d)
	local m, over = d.hour * 60 + d.min, s.to <= s.from
	if OnDay(s, d) and m >= s.from and (over or m < s.to) then return true end
	return over and m < s.to and OnDay(s, Day(d, -1))
end

function S.IsOpen(t, now)
	if not t or not t.on then return true end
	local d = date("*t", now or time())
	for _, s in ipairs(t.spans) do
		if SpanOpen(s, d) then return true end
	end
	return false
end

local function NextChange(t, now)
	local d, soon = date("*t", now), nil
	for i = -1, 7 do
		local day = Day(d, i)
		for _, s in ipairs(t.spans) do
			if OnDay(s, day) then
				local over = s.to <= s.from and 1 or 0
				for _, at in ipairs({ At(day, s.from, 0), At(day, s.to, over) }) do
					if at > now and (not soon or at < soon) then soon = at end
				end
			end
		end
	end
	return soon
end

function S.WeekBounds()
	local stop = time() + C_DateAndTime.GetSecondsUntilWeeklyReset()
	return stop - 604800, stop
end

local function Used(s)
	if s.kind ~= "once" then return next(s.days) ~= nil end
	local x = s.date
	if not x then return false end
	local start, stop = S.WeekBounds()
	local at = At({ year = x.y, month = x.m, day = x.d }, s.from, 0)
	return at >= start and at < stop
end

function S.UsedThisWeek(t)
	if not t or not t.on then return true end
	for _, s in ipairs(t.spans) do
		if Used(s) then return true end
	end
	return false
end

local function Clock(m)
	return ("%02d:%02d"):format(math.floor(m / 60), m % 60)
end

local function SpanText(s)
	local when
	if s.kind == "once" then
		local x = s.date
		if not x then return T.NEVER end
		when = ("%d-%02d-%02d"):format(x.y, x.m, x.d)
	else
		local names = {}
		for _, w in ipairs(WEEK) do
			if s.days[w] then names[#names + 1] = T.DAYS[w] end
		end
		if #names == 0 then return T.NEVER end
		when = #names == 7 and T.EVERY_DAY or table.concat(names, ", ")
	end
	return when .. " " .. Clock(s.from) .. "-" .. Clock(s.to)
end

function S.Text(t)
	if not t or not t.on then return "" end
	local out = {}
	for i, s in ipairs(t.spans) do out[i] = SpanText(s) end
	return table.concat(out, "; ")
end

local seen, timer = {}, nil

local function Lists()
	local P, out = ns.Profiles, {}
	for _, pid in ipairs(P.Active()) do
		for mid, m in pairs(P.Get(pid).modes) do
			if m.time and m.time.on and P.IsModeActive(pid, mid) then out[#out + 1] = { pid = pid, mid = mid, t = m.time } end
		end
	end
	return out
end

local Check

local function Update()
	if timer then timer:Cancel() end
	timer = nil
	local now, state, started, flipped, soon = time(), {}, {}, false, nil
	for _, e in ipairs(Lists()) do
		local key = e.pid .. ":" .. e.mid
		local open, old = S.IsOpen(e.t, now), seen[key]
		state[key] = { t = e.t, open = open }
		if old and old.t == e.t and old.open ~= open then
			flipped = true
			if open then started[#started + 1] = e end
		end
		local at = NextChange(e.t, now)
		if at and (not soon or at < soon) then soon = at end
	end
	seen = state
	if soon then timer = C_Timer.NewTimer(soon - now + 1, Check) end
	return flipped, started
end

local function Started(list)
	for _, e in ipairs(list) do ns.Fire("YANP_LIST_STARTED", e.pid, e.mid) end
end

function Check()
	local flipped, started = Update()
	if flipped then ns.Fire("YANP_NEEDS_CHANGED") end
	Started(started)
end

ns.OnReady(function()
	Update()
	ns.On("YANP_NEEDS_CHANGED", function()
		local _, started = Update()
		Started(started)
	end)
end)
