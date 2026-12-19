local ADDON, ns = ...
local Loc = {}; ns.Loc = Loc

local CAPITALS = {
	Alliance = { [1453] = true, [1455] = true, [1457] = true },
	Horde = { [1454] = true, [1456] = true, [1458] = true },
}

local function plain(v, t)
	if issecretvalue and issecretvalue(v) then return nil end
	if type(v) == t then return v end
end

local function InInstance()
	local ok, inside = pcall(IsInInstance)
	if not ok or (issecretvalue and issecretvalue(inside)) then return true end
	return inside == true
end

function Loc.Player()
	if InInstance() then return nil end
	local ok, x, y, _, m = pcall(UnitPosition, "player")
	if not ok then return nil end
	x, y, m = plain(x, "number"), plain(y, "number"), plain(m, "number")
	if not (x and y and m) or math.abs(x) > 100000 or math.abs(y) > 100000 then return nil end
	return m, x, y
end

function Loc.Capital()
	local set = CAPITALS[ns.faction]
	if not set then return nil end
	local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
	id = ok and plain(id, "number") or nil
	for _ = 1, 6 do
		if not id then return nil end
		if set[id] then return id end
		local info = C_Map.GetMapInfo(id)
		id = type(info) == "table" and plain(info.parentMapID, "number") or nil
		if id == 0 then return nil end
	end
end

function Loc.CityName(id)
	local info = id and C_Map.GetMapInfo(id)
	return type(info) == "table" and plain(info.name, "string") or nil
end

function Loc.CapitalByName(name)
	for id in pairs(CAPITALS[ns.faction] or {}) do
		if Loc.CityName(id) == name then return id end
	end
end

local function NearMailAt(m, x, y, range)
	return m ~= nil and ns.Sources.Near("mail", m, x, y, range)[1] ~= nil
end

function Loc.NearMail(range)
	local m, x, y = Loc.Player()
	return NearMailAt(m, x, y, range)
end

local function Save()
	if not ns.char then return end
	local m, x, y = Loc.Player()
	ns.char.last = {
		m = m, x = x and math.floor(x + 0.5), y = y and math.floor(y + 0.5),
		city = m and Loc.Capital() or nil,
		mail = NearMailAt(m, x, y, ns.db.options.range),
		t = GetServerTime(),
	}
end

local function Others()
	local out = {}
	for key, c in pairs(ns.db.chars) do
		if key ~= ns.charKey and type(c) == "table" and c.faction == ns.faction and type(c.last) == "table" then
			out[#out + 1] = { key = key, name = c.name ~= "" and c.name or key, last = c.last }
		end
	end
	table.sort(out, function(a, b) return a.key < b.key end)
	return out
end

-- city is the uiMapID; cityName its name.
function Loc.AltsInCapital()
	local out = {}
	for _, o in ipairs(Others()) do
		local city = o.last.city
		if type(city) == "number" then
			out[#out + 1] = { key = o.key, name = o.name, city = city, cityName = Loc.CityName(city) }
		end
	end
	return out
end

function Loc.AltsNearSourceAndMail(itemIDs, range)
	local out = {}
	for _, o in ipairs(Others()) do
		local l = o.last
		local m, x, y = tonumber(l.m), tonumber(l.x), tonumber(l.y)
		if m and x and y and NearMailAt(m, x, y, range) then
			for _, id in ipairs(itemIDs or {}) do
				if ns.Sources.HasNearby(id, m, x, y, range) then
					out[#out + 1] = { key = o.key, name = o.name }
					break
				end
			end
		end
	end
	return out
end

for _, ev in ipairs({ "PLAYER_LOGOUT", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_ENTERING_WORLD" }) do
	ns.On(ev, Save)
end

ns.OnReady(function()
	C_Timer.NewTicker(30, Save)
end)
