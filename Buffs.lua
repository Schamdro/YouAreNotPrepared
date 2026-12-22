local ADDON, ns = ...
local B = {}; ns.Buffs = B

local L = {
	SPELL = "Spell %d",
	ITEM = "Item %d",
	MORE = "%s and %d more",
	GIVE = "%s can give you %s.",
	GIVE_MORE = "%s can give you %s and %d more.",
}

local MARGIN = 5
local D = ns.BuffData
local IsSecret = ns.IsSecret

local owner, member, related = {}, {}, {}
for key, b in pairs(D.buffs) do
	for _, id in ipairs(b.spells) do owner[id] = key end
end
for g, keys in pairs(D.groups) do
	for _, key in ipairs(keys) do
		member[key] = member[key] or {}
		table.insert(member[key], g)
	end
end

local auras, watched, current = {}, {}, {}
local roster, prev, rosterDirty = {}, {}, true
local ready, pending, silent, ticker, timer, sig, held
local Update, Tick

local function Num(v)
	if not IsSecret(v) and type(v) == "number" then return v end
end

local function Str(v)
	if not IsSecret(v) and type(v) == "string" and v ~= "" then return v end
end

local function ByName(x, y)
	local a, b = x.name:lower(), y.name:lower()
	if a ~= b then return a < b end
	return x.key < y.key
end

-- Aura IDs that count for key: its ranks and those of the buffs it does not stack with.
local function Related(key)
	key = owner[key] or key
	local list = related[key]
	if list then return list end
	list = {}
	local function Add(k)
		local b = D.buffs[k]
		for _, id in ipairs(b and b.spells or { k }) do list[#list + 1] = id end
	end
	Add(key)
	for _, g in ipairs(member[key] or {}) do
		for _, k in ipairs(D.groups[g]) do
			if k ~= key then Add(k) end
		end
	end
	related[key] = list
	return list
end

local function Readable()
	return not C_Secrets.ShouldAurasBeSecret()
end

local function Expiry(id)
	local a = C_UnitAuras.GetPlayerAuraBySpellID(id)
	if a == nil then return false end
	if not IsSecret(a) then return a.expirationTime end
end

-- false when absent, the expiration time when present (0: no end), nil when it cannot be read.
local function Read(id)
	local ok, exp = pcall(Expiry, id)
	if ok and not IsSecret(exp) and (exp == false or type(exp) == "number") then return exp end
end

local function Refresh()
	if not Readable() then return end
	for id in pairs(watched) do
		local exp = Read(id)
		if exp ~= nil then auras[id] = exp end
	end
end

local function Watch()
	for key in pairs(ns.Profiles.RequiredBuffs()) do
		for _, id in ipairs(Related(key)) do watched[id] = true end
	end
end

-- Seconds left on the best aura that counts for key (math.huge: no end), nil when there is none.
local function Left(key)
	local best, now = nil, GetTime()
	for _, id in ipairs(Related(key)) do
		local exp = auras[id]
		if exp == nil then
			watched[id] = true
			exp = Readable() and Read(id) or false
			auras[id] = exp
		end
		if exp then
			local left = exp == 0 and math.huge or exp - now
			if left > 0 and (not best or left > best) then best = left end
		end
	end
	return best
end

function B.Has(key, minutes)
	local left = Left(key)
	return left ~= nil and left >= (minutes or 0) * 60
end

local function MyClass()
	return ns.char and ns.char.class
end

-- What "Add buff" and the buff search offer: world buffs, class buffs and the self buffs of your class.
function B.Offered(b)
	return b.world or not b.self or b.class == MyClass()
end

-- A rank of a listed buff gives that buff's key.
function B.Key(id)
	return owner[id] or id
end

-- The consumable or worn item that gives a buff which is not a listed one; when several do, the first and how many more.
local itemOf
function B.Item(id)
	if not itemOf then
		local names = {}
		for name, item in ns.ItemNames:gmatch("\n([^\t]*)\t(%d+)") do names[tonumber(item)] = name end
		itemOf = {}
		local function Add(aura, name, n)
			if not D.buffs[owner[aura] or aura] and not itemOf[aura] then
				itemOf[aura] = n > 1 and L.MORE:format(name, n - 1) or name
			end
		end
		for aura, items in pairs(ns.ItemAuras) do Add(aura, names[items[1]], #items) end
		for aura, list in pairs(ns.WornAuras) do Add(aura, list[1], #list) end
	end
	return itemOf[id]
end

local function InCapital()
	return ns.Loc.Capital() ~= nil
end

local function InRaidInstance()
	local _, kind = IsInInstance()
	return not IsSecret(kind) and kind == "raid"
end

local function InGroup()
	local g = IsInGroup()
	return not IsSecret(g) and g == true
end

local function ReadRoster()
	local old = {}
	for _, m in ipairs(roster) do old[m.full] = m.near end
	roster, rosterDirty = {}, false
	local raid = IsInRaid()
	if IsSecret(raid) then return end
	local n = Num(raid and GetNumGroupMembers() or GetNumSubgroupMembers()) or 0
	local me = raid and Num(UnitInRaid("player"))
	local mine = me and Num((select(3, GetRaidRosterInfo(me))))
	for i = 1, n do
		if i ~= me then
			local unit = (raid and "raid" or "party") .. i
			local name, full, class = Str(UnitName(unit)), ns.FullName(unit), Str(UnitClassBase(unit))
			local sub = raid and Num((select(3, GetRaidRosterInfo(i))))
			if name and class and name ~= UNKNOWNOBJECT then
				roster[#roster + 1] = { unit = unit, name = name, full = full, class = class, near = old[full],
					party = not raid or (sub ~= nil and sub == mine) }
			else
				rosterDirty = true
			end
		end
	end
end

local function Near(unit, range)
	if not UnitIsConnected(unit) or not UnitIsVisible(unit) or UnitIsDeadOrGhost(unit) then return false end
	local phase = UnitPhaseReason(unit)
	if IsSecret(phase) then return nil end
	if phase then return false end
	local d, checked = UnitDistanceSquared(unit)
	if checked and Num(d) then return d <= range * range end
	local px, py, _, pm = UnitPosition("player")
	local ux, uy, _, um = UnitPosition(unit)
	if Num(px) and Num(py) and Num(ux) and Num(uy) and Num(pm) and pm == Num(um) then
		return (px - ux) ^ 2 + (py - uy) ^ 2 <= range * range
	end
	return CheckInteractDistance(unit, 4) == true
end

function B.ClassNear(class, partyOnly)
	for _, m in ipairs(roster) do
		if m.near and m.class == class and (m.party or not partyOnly) then return m.name end
	end
end

local function ClassSource(class, party)
	local o = ns.db.options
	local name = B.ClassNear(class, party)
	if name then return { kind = "class", class = class, name = name } end
	if o.classBuffCapital and InCapital() then return { kind = "capital" } end
	if o.classBuffAlways then return { kind = "class", class = class } end
end

-- Listed buffs you do not have with enough time left.
local function Lacking()
	local out = {}
	for key, min in pairs(ns.Profiles.RequiredBuffs()) do
		local left = Left(key)
		if not left or left < min * 60 then
			out[#out + 1] = { key = key, min = min, left = left, b = D.buffs[owner[key] or key] }
		end
	end
	return out
end

function B.Missing()
	local list, mine, raid = {}, MyClass(), InRaidInstance()
	for _, l in ipairs(Lacking()) do
		local b, src, show = l.b, nil, true
		if b and b.world then
			show, src = not raid, { kind = "world", text = b.where }
		elseif b and b.class == mine then
			src = { kind = "self" }
		elseif b and b.class then
			src = not b.self and ClassSource(b.class, b.party) or nil
			show = src ~= nil
		elseif not b then
			local item = B.Item(l.key)
			src = item and { kind = "item", text = item }
		end
		if show then
			list[#list + 1] = { key = l.key, name = b and b.name or Str(C_Spell.GetSpellName(l.key)) or L.SPELL:format(l.key),
				icon = C_Spell.GetSpellTexture(l.key), min = l.min, left = l.left, class = b and b.class,
				world = b and b.world, src = src }
		end
	end
	table.sort(list, ByName)
	return list
end

function B.ItemSource(itemID)
	local class = D.items[itemID]
	if not class then return end
	if class == MyClass() then return { kind = "class", class = class } end
	local src = ClassSource(class)
	if src then return { kind = "class", class = class, name = src.name } end
end

local function AuraAt(i)
	local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
	if a then return true, a.spellId, a.name end
end

function B.Current()
	if not Readable() then return current end
	local list, seen = {}, {}
	for i = 1, 255 do
		local ok, found, id, name = pcall(AuraAt, i)
		if not ok or not found then break end
		id = Num(id)
		local key = id and (owner[id] or id)
		if key and not seen[key] then
			seen[key] = true
			local b = D.buffs[key]
			list[#list + 1] = { key = key, name = b and b.name or Str(name) or L.SPELL:format(key), icon = C_Spell.GetSpellTexture(key) }
		end
	end
	table.sort(list, ByName)
	current = list
	return list
end

-- What group members of another class can give you: listed class buffs you lack and class items you miss.
local function Wants()
	local out, mine = {}, MyClass()
	for _, l in ipairs(Lacking()) do
		local b = l.b
		if b and b.class and b.class ~= mine and not b.self then
			out[#out + 1] = { id = l.key, class = b.class, party = b.party, label = b.name }
		end
	end
	for _, e in ipairs(ns.Profiles.Missing()) do
		local class = D.items[e.id]
		if class and class ~= mine then
			out[#out + 1] = { id = "item" .. e.id, class = class, label = C_Item.GetItemNameByID(e.id) or L.ITEM:format(e.id) }
		end
	end
	for _, g in ipairs(ns.Profiles.MissingGroups()) do
		local seen = {}
		for _, id in ipairs(g.items) do
			local class = D.items[id]
			if class and class ~= mine and not seen[class] then
				seen[class] = true
				out[#out + 1] = { id = "group:" .. class .. ":" .. g.key, class = class, label = g.name }
			end
		end
	end
	return out
end

-- Called just before the None gate changes: at the next tick only what was wanted before can warn.
function B.Hold()
	if held then return end
	held = {}
	for _, w in ipairs(Wants()) do held[w.id] = true end
end

local function Signature()
	local t = {}
	for _, e in ipairs(B.Missing()) do
		local s = e.src
		t[#t + 1] = e.key .. (e.left and "+" or "") .. (s and s.kind .. (s.name or "") or "")
	end
	for _, m in ipairs(roster) do
		if m.near then t[#t + 1] = m.name end
	end
	return table.concat(t, ",")
end

local function Stop()
	if ticker then ticker:Cancel() end
	ticker, roster, prev, rosterDirty, held = nil, {}, {}, true, nil
end

-- Wakes up when a listed buff drops below its minimum time left.
local function Arm()
	if timer then timer:Cancel() end
	timer = nil
	local soon
	for key, min in pairs(ns.Profiles.RequiredBuffs()) do
		local left = Left(key)
		if left and left < math.huge and left >= min * 60 then
			soon = math.min(soon or math.huge, left - min * 60)
		end
	end
	if soon then timer = C_Timer.NewTimer(soon + 0.1, Update) end
end

function Update()
	if InGroup() and #Wants() > 0 then
		if not ticker then ticker = C_Timer.NewTicker(1, Tick) end
	else
		Stop()
		silent = false
	end
	local s = Signature()
	if s ~= sig then
		sig = s
		ns.Fire("YANP_BUFFS_CHANGED")
	end
	Arm()
end

function Tick()
	if ns.InCombat() or not ns.Triggers.Ready() then return end
	ns.Triggers.UpdateGate()
	local wants = Wants()
	if #wants == 0 or not InGroup() then return Update() end
	if rosterDirty then ReadRoster() end
	local classes, range, changed = {}, ns.db.options.range, false
	for _, w in ipairs(wants) do classes[w.class] = true end
	for _, m in ipairs(roster) do
		local near = false
		if classes[m.class] then near = Near(m.unit, m.near and range + MARGIN or range) end
		if near ~= nil and near ~= m.near then m.near, changed = near, true end
	end
	local now, who, what, more = {}, nil, nil, 0
	for _, w in ipairs(wants) do
		for _, m in ipairs(roster) do
			if m.near and m.class == w.class and (m.party or not w.party) then
				now[w.id] = true
				if not prev[w.id] and (not held or held[w.id]) then
					if not who then
						who, what = m.name, w.label
					elseif m.name == who then
						more = more + 1
					end
				end
				break
			end
		end
	end
	prev = now
	if changed then Update() end
	if who and not silent and ns.db.options.triggers.classBuff then
		ns.Triggers.Fire("classBuff", { context = more > 0 and L.GIVE_MORE:format(who, what, more) or L.GIVE:format(who, what) })
	end
	silent, held = false, nil
end

local function Dirty()
	if pending or not ready then return end
	pending = true
	C_Timer.After(0.2, function()
		pending = false
		Refresh()
		Update()
	end)
end

local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_AURA", "player")
frame:SetScript("OnEvent", Dirty)

for _, ev in ipairs({ "PLAYER_REGEN_ENABLED", "ADDON_RESTRICTION_STATE_CHANGED", "ZONE_CHANGED_NEW_AREA", "YANP_OPTIONS_CHANGED" }) do
	ns.On(ev, Dirty)
end

ns.On("GROUP_ROSTER_UPDATE", function()
	rosterDirty = true
	Dirty()
end)

ns.On("YANP_NEEDS_CHANGED", function()
	if not ready then return end
	Watch()
	Dirty()
end)

ns.On("PLAYER_ENTERING_WORLD", function(_, _, isReload)
	if isReload then silent = true end
	Dirty()
end)

ns.OnReady(function()
	ready = true
	Watch()
	Dirty()
end)
