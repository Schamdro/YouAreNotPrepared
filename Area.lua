local ADDON, ns = ...
local Area = {}; ns.Area = Area

local Data, Grid = ns.AreaData, ns.AreaGrid
local floor, byte = math.floor, string.byte

local instance = {}
for _, name in pairs(Data.instances) do instance[name] = true end

local function plain(v, t)
	if not ns.IsSecret(v) and type(v) == t then return v end
end

function Area.Zones()
	local out = {}
	for name in pairs(Data.areas) do out[#out + 1] = { name = name, instance = instance[name] or false } end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

function Area.Subs(zone)
	return { unpack(Data.areas[zone] or {}) }
end

function Area.At(map, x, y)
	local m = Grid[map]
	if not m or type(x) ~= "number" or type(y) ~= "number" then return nil end
	local row = m[floor(512 - 0.03 * x) - m.r + 1]
	local col = floor(512 - 0.03 * y) - m.c
	if not row or col < 0 then return nil end
	for i = 1, #row, 4 do
		local a1, a2, n1, n2 = byte(row, i, i + 3)
		col = col - (n1 - 35) * 57 - (n2 - 35)
		if col < 0 then
			local e = Grid.areas[(a1 - 35) * 57 + a2 - 35]
			if e then return e[1], e[2] end
			return nil
		end
	end
end

local function MapZone(unit)
	local id = plain(C_Map.GetBestMapForUnit(unit), "number")
	local info = id and MapUtil.GetMapParentInfo(id, Enum.UIMapType.Zone)
	return info and plain(info.name, "string")
end

function Area.Player()
	local zone
	if plain(IsInInstance(), "boolean") then
		zone = Data.instances[plain(select(8, GetInstanceInfo()), "number")]
	else
		zone = MapZone("player")
	end
	zone = zone or plain(GetRealZoneText(), "string")
	if not zone or zone == "" then return nil end
	local sub = plain(GetSubZoneText(), "string")
	return zone, sub ~= "" and sub or zone
end

local function PartyRow(unit)
	local full, main = ns.FullName(unit), plain(UnitName(unit), "string")
	if not full then return nil end
	local found
	for i = 1, plain(GetNumGroupMembers(), "number") or 0 do
		local name = plain(GetRaidRosterInfo(i), "string")
		name = name and name:match("^[^-]+")
		if name == full then return i end
		if name == main then found = found or i end
	end
	return found
end

local function RosterIndex(unit)
	local i = tonumber(unit:match("^raid(%d+)$"))
	if i or IsInRaid() then return i end
	return unit:match("^party%d+$") and PartyRow(unit)
end

local function RosterZone(unit)
	local i = RosterIndex(unit)
	if not i then return nil end
	local _, _, _, _, _, _, zone, online = GetRaidRosterInfo(i)
	if ns.IsSecret(online) or not online then return nil end
	zone = plain(zone, "string")
	return zone ~= "" and zone or nil
end

function Area.Unit(unit)
	if unit == "player" then return Area.Player() end
	local zone = RosterZone(unit) or MapZone(unit)
	local x, y, _, m = UnitPosition(unit)
	local sub, at = Area.At(plain(m, "number"), plain(x, "number"), plain(y, "number"))
	if not zone or zone == at then return zone or at, sub end
	return zone
end

function Area.Match(opt, zone, sub)
	if not (opt and zone) or opt.zone ~= zone then return false end
	if not opt.off or next(opt.off) == nil then return true end
	return sub ~= nil and not opt.off[sub]
end

-- The first of the areas that matches the place, or nil.
function Area.Find(areas, zone, sub)
	for _, opt in ipairs(areas) do
		if Area.Match(opt, zone, sub) then return opt end
	end
end
