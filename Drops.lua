local ADDON, ns = ...
local D = {}
ns.Drops = D

-- A source counts as good down to this share of the best chance.
local GOOD = 0.25
-- Raids that are not open on Forever: Molten Core, Blackwing Lair, Zul'Gurub, Ruins of Ahn'Qiraj, Ahn'Qiraj Temple,
-- Naxxramas.
local CLOSED = { [409] = true, [469] = true, [309] = true, [509] = true, [531] = true, [533] = true }

local cache, npcs, entrances = {}, {}, {}

local function Text(v)
	if not ns.IsSecret(v) and type(v) == "string" and v ~= "" then return v end
end

local function Entrance(m)
	local e = entrances[m]
	if e == nil then
		local em, x, y = (ns.Entrances[m] or ""):match("^(%d+),(%-?%d+),(%-?%d+)$")
		e = em and { map = tonumber(em), x = tonumber(x), y = tonumber(y), zone = Text(GetRealZoneText(m)) or false } or false
		entrances[m] = e
	end
	return e or nil
end

local function Points(s)
	local out, seen = {}, {}
	for m, x, y in s:gmatch("(%d+),(%-?%d+),(%-?%d+)") do
		m = tonumber(m)
		local p
		if m > 1 then p = not CLOSED[m] and Entrance(m) else p = { map = m, x = tonumber(x), y = tonumber(y) } end
		if p and not seen[p] then
			seen[p] = true
			out[#out + 1] = p
		end
	end
	return out
end

local function Zone(p)
	if p.zone == nil then
		local _, zone = ns.Area.At(p.map, p.x, p.y)
		p.zone = zone or false
	end
	return p.zone or nil
end

local function Entry(kind, name, pts, chance, quest)
	local p = pts[1]
	return { kind = kind, name = name, zone = Zone(p), map = p.map, x = p.x, y = p.y, chance = chance, quest = quest, pts = pts }
end

local function NpcSources(id, out)
	local mine = ns.faction == "Alliance" and "A" or ns.faction == "Horde" and "H"
	for _, s in ipairs(ns.NpcData[id] or {}) do
		local side, name, quests, quest, pts = s:match("^(%a)|([^|]*)|([^|]*)|([^|]*)|(.*)$")
		pts = Points(pts)
		if (side == "B" or side == mine) and pts[1] then
			local e = Entry("npc", name, pts, nil, quest ~= "" and quest or nil)
			e.quests = quests ~= "" and quests or nil
			out[#out + 1] = e
		end
	end
end

local function Has(s, key)
	return s:find("|" .. key, 1, true) or s:find(";" .. key, 1, true)
end

-- GrindValue's mobs whose loot may hold the item: its own data (direct rows and loot tables) and the
-- kills and Wowhead imports it has stored.
local function Droppers(gv, id)
	local key, refs, out = id .. ",", {}, {}
	for ref, s in pairs(gv.Data.ref or {}) do
		if s:sub(1, #key) == key or s:find(";" .. key, 1, true) then refs[#refs + 1] = ref .. "," end
	end
	for npc, s in pairs(gv.Data.npc) do
		local hit = Has(s, key)
		for i = 1, #refs do hit = hit or Has(s, refs[i]) end
		if hit then out[npc] = true end
	end
	local db = gv.GetDB()
	for npc, r in pairs(db.learned or {}) do
		if type(r) == "table" and type(r.i) == "table" and r.i[id] then out[npc] = true end
	end
	for npc, r in pairs(db.imported or {}) do
		if type(r) == "table" and type(r.loot) == "table" and type(r.loot.i) == "table" and r.loot.i[id] then out[npc] = true end
	end
	return out
end

local function DropSources(gv, id, out)
	local only = { [id] = true }
	for npc in pairs(Droppers(gv, id)) do
		local cells = type(npc) == "number" and npc < 100000000 and gv.DataSpawns[npc]
		local pts = cells and Points(cells)
		local name = pts and pts[1] and gv.MobName(npc)
		if name then
			local chance
			for _, e in ipairs(gv.MobDropList(npc, only).loot) do
				if e.item == id then chance = e.P end
			end
			if chance and chance > 0 then
				local rank = gv.DataRank and gv.DataRank[npc]
				local e = Entry("drop", name, pts, chance)
				e.rare = rank == 2 or rank == 3 or rank == 4
				out[#out + 1] = e
			end
		end
	end
end

local function Group(e)
	return e.kind == "npc" and 0 or e.rare and 2 or 1
end

local function Before(a, b)
	local ga, gb, ca, cb = Group(a), Group(b), a.chance or 1, b.chance or 1
	if ga ~= gb then return ga < gb end
	if ca ~= cb then return ca > cb end
	return a.name < b.name
end

local function Build(id)
	local list = {}
	NpcSources(id, list)
	local gv = GrindValue
	if type(gv) == "table" and type(gv.Data) == "table" and type(gv.DataSpawns) == "table" and type(gv.MobDropList) == "function" then
		pcall(DropSources, gv, id, list)
	end
	table.sort(list, Before)
	return list
end

local function Open(e)
	if not e.quests then return true end
	for q in e.quests:gmatch("%d+") do
		local done = C_QuestLog.IsQuestFlaggedCompleted(tonumber(q))
		if ns.IsSecret(done) or not done then return true end
	end
	return false
end

local function Opened(list)
	local out = {}
	for _, e in ipairs(list) do
		if Open(e) then out[#out + 1] = e end
	end
	return out
end

function D.For(itemID)
	local list = cache[itemID]
	if not list then
		list = Build(itemID)
		cache[itemID] = list
	end
	return Opened(list)
end

-- Only the NPCs that hand out the item, without GrindValue's mobs.
function D.Npcs(itemID)
	local list = npcs[itemID]
	if not list then
		list = {}
		NpcSources(itemID, list)
		npcs[itemID] = list
	end
	return Opened(list)
end

-- Of the sources with a good chance, the spawn on this map with the shortest way per drop; rare mobs
-- and bosses only when nothing else drops it. Without one: the first source of For.
function D.Best(itemID, map, x, y)
	local list = D.For(itemID)
	local top = 0
	for _, e in ipairs(list) do
		if not e.rare then top = math.max(top, e.chance or 1) end
	end
	local best, bp, bs
	for _, e in ipairs(list) do
		local c = e.chance or 1
		if x and y and (e.rare and top == 0 or not e.rare and c >= top * GOOD) then
			for _, p in ipairs(e.pts) do
				local s = p.map == map and math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2) / c
				if s and (not bs or s < bs) then best, bp, bs = e, p, s end
			end
		end
	end
	if not best then return list[1] end
	if bp == best.pts[1] then return best end
	return { kind = best.kind, name = best.name, zone = Zone(bp), map = bp.map, x = bp.x, y = bp.y,
		chance = best.chance, quest = best.quest }
end
