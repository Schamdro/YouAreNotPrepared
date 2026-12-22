local ADDON, ns = ...
local S = {}; ns.Sources = S

local CELL, MERGE, KNOWN, MAX_READS, HONORED = 250, 30, 10, 5, 5
local CITIES = { 1453, 1454, 1455, 1456, 1457, 1458 }
local PREFS = { vendor = true, ah = true }
local FLAGS = { vendor = "v", ah = "a", bank = "b" }
local floor, sqrt, pairs, ipairs, type, tonumber, pcall = math.floor, math.sqrt, pairs, ipairs, type, tonumber, pcall

local grid = {}      -- [map][cx][cy] = { point, ... }
local byNpc = {}     -- [npc] = { vendor = { point, ... }, ah = { point, ... } }
local learnedSells = {} -- [itemID] = { [npc] = { price, count, stock } }
local parsed = {}    -- [itemID] = { repF, repR, price, sells = { { npc, stock, repF, repR }, ... } } or false
local repCache = {}
local all = {}       -- [kind] = { point, ... }, usable points only
local conts = {}     -- [uiMapID] = continent or false
local bound, loading = {}, {}
local repOf          -- [npc] = factionID of the vendor's reputation

local function plain(v, t)
	if issecretvalue and issecretvalue(v) then return nil end
	if type(v) == t then return v end
end

local function Dist(x1, y1, x2, y2)
	local dx, dy = x1 - x2, y1 - y2
	return sqrt(dx * dx + dy * dy)
end

local function MySide()
	return ns.faction == "Alliance" and "A" or ns.faction == "Horde" and "H" or nil
end

local function SideOK(side)
	return side == "B" or (side ~= nil and side == MySide())
end

local function RepOK(f, r)
	if not f then return true end
	local re = repCache[f]
	if re == nil then
		re = false
		if C_Reputation and C_Reputation.GetFactionDataByID then
			local ok, d = pcall(C_Reputation.GetFactionDataByID, f)
			if ok and plain(d, "table") then re = plain(d.reaction, "number") or false end
		end
		repCache[f] = re
	end
	return re and re >= r + 1 or false
end

local function AddPoint(kind, npc, name, side, m, x, y)
	m, x, y = tonumber(m), tonumber(x), tonumber(y)
	if not (m and x and y) then return end
	local p = { kind = kind, npc = npc, name = name, side = side, map = m, x = x, y = y }
	local cx, cy = floor(x / CELL), floor(y / CELL)
	local gm = grid[m] or {}; grid[m] = gm
	local col = gm[cx] or {}; gm[cx] = col
	local cell = col[cy] or {}; col[cy] = cell
	cell[#cell + 1] = p
	if npc then
		local e = byNpc[npc] or {}; byNpc[npc] = e
		local list = e[kind] or {}; e[kind] = list
		list[#list + 1] = p
	end
end

local function AddLearnedPoints(kind, npc, e)
	if type(e) ~= "table" or type(e.pts) ~= "table" then return end
	for _, pt in ipairs(e.pts) do
		if type(pt) == "table" then AddPoint(kind, npc, e.name, e.side, pt[1], pt[2], pt[3]) end
	end
end

function S.Build()
	grid, byNpc, learnedSells, all = {}, {}, {}, {}
	local L = ns.db.learned
	for npc, s in pairs(ns.Npcs or {}) do
		local side, flags, name, spots = s:match("^(%a)|(%a*)|([^|]*)|(.*)$")
		if side then
			for _, kind in ipairs({ "vendor", "ah", "bank" }) do
				local learned = kind == "vendor" and L.vendors[npc] or kind == "ah" and L.ah[npc]
				if flags:find(FLAGS[kind], 1, true) and not learned then
					for m, x, y in spots:gmatch("(-?%d+),(-?[%d%.]+),(-?[%d%.]+)") do
						AddPoint(kind, npc, name, side, m, x, y)
					end
				end
			end
		end
	end
	for npc, e in pairs(L.vendors) do
		AddLearnedPoints("vendor", npc, e)
		if type(e) == "table" and type(e.items) == "table" then
			for id, it in pairs(e.items) do
				if type(it) == "table" then
					local t = learnedSells[id] or {}; learnedSells[id] = t
					t[npc] = it
				end
			end
		end
	end
	for npc, e in pairs(L.ah) do AddLearnedPoints("ah", npc, e) end
	for m, x, y in (ns.Mail or ""):gmatch("(-?%d+),(-?[%d%.]+),(-?[%d%.]+)") do AddPoint("mail", nil, nil, "B", m, x, y) end
	for _, pt in ipairs(L.mail) do
		if type(pt) == "table" then AddPoint("mail", nil, nil, "B", pt[1], pt[2], pt[3]) end
	end
	for _, pt in ipairs(L.bank) do
		if type(pt) == "table" then AddPoint("bank", nil, pt[5], pt[4], pt[1], pt[2], pt[3]) end
	end
end

local function Usable(p)
	return p.kind == "mail" or SideOK(p.side)
end

-- Points of kind within range, nearest first.
function S.Near(kind, map, x, y, range)
	local out = {}
	local gm = map and grid[map]
	if not (gm and x and y and range) then return out end
	local dists = {}
	for cx = floor((x - range) / CELL), floor((x + range) / CELL) do
		local col = gm[cx]
		if col then
			for cy = floor((y - range) / CELL), floor((y + range) / CELL) do
				for _, p in ipairs(col[cy] or {}) do
					if p.kind == kind and Usable(p) then
						local d = Dist(x, y, p.x, p.y)
						if d <= range then out[#out + 1] = p; dists[p] = d end
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return dists[a] < dists[b] end)
	return out
end

local function AllPoints(kind)
	local out = all[kind]
	if out then return out end
	out = {}
	for _, gm in pairs(grid) do
		for _, col in pairs(gm) do
			for _, cell in pairs(col) do
				for _, p in ipairs(cell) do
					if p.kind == kind and Usable(p) then out[#out + 1] = p end
				end
			end
		end
	end
	all[kind] = out
	return out
end

function S.MailPoints() return AllPoints("mail") end
function S.BankPoints() return AllPoints("bank") end

local function ParseItem(id)
	local v = parsed[id]
	if v ~= nil then return v end
	local s = ns.Items and ns.Items[id]
	v = false
	if type(s) == "string" then
		local head, list = s:match("^([^|]*)|(.*)$")
		if head then
			local price, count, f, r = head:match("^(%d+),(%d+),?(%d*):?(%d*)")
			price, count = tonumber(price), tonumber(count)
			if price and count and count > 0 then
				v = { price = price / count, lot = price, count = count, repF = tonumber(f), repR = tonumber(r), sells = {} }
				for entry in list:gmatch("[^;]+") do
					local npc = tonumber(entry:match("^(%d+)"))
					if npc then
						local pf, pr = entry:match("%?(%d+):(%d+)")
						v.sells[#v.sells + 1] = { npc = npc, stock = tonumber(entry:match("%*(%d+)")),
							repF = tonumber(pf), repR = tonumber(pr) }
					end
				end
			end
		end
	end
	parsed[id] = v
	return v
end

local function AddVendor(out, npc, price, stock)
	local e = byNpc[npc]
	for _, p in ipairs(e and e.vendor or {}) do
		if SideOK(p.side) then
			out[#out + 1] = { npc = npc, name = p.name, map = p.map, x = p.x, y = p.y, price = price, stock = stock, pt = p }
		end
	end
end

-- Honored or better with the vendor's faction takes a tenth off the lot, rounded down.
local function Shipped(npc, v)
	if not repOf then
		repOf = {}
		for f, list in pairs(ns.VendorRep) do
			for id in list:gmatch("%d+") do repOf[tonumber(id)] = f end
		end
	end
	local f = repOf[npc]
	if f and RepOK(f, HONORED) then return (v.lot - floor(v.lot / 10)) / v.count end
	return v.price
end

-- One entry per usable vendor spawn point.
function S.VendorsFor(itemID)
	local out = {}
	local v = ParseItem(itemID)
	local learnedV = ns.db.learned.vendors
	if v and RepOK(v.repF, v.repR) then
		for _, s in ipairs(v.sells) do
			if not learnedV[s.npc] and RepOK(s.repF, s.repR) then AddVendor(out, s.npc, Shipped(s.npc, v), s.stock) end
		end
	end
	for npc, it in pairs(learnedSells[itemID] or {}) do
		local price, count = tonumber(it[1]), tonumber(it[2]) or 1
		if price and count > 0 and (not v or RepOK(v.repF, v.repR)) then
			AddVendor(out, npc, price / count, tonumber(it[3]))
		end
	end
	return out
end

local function Nearest(list, map, x, y)
	local best, bd
	for _, p in ipairs(list) do
		if map and p.map == map and x and y then
			local d = Dist(x, y, p.x, p.y)
			if not bd or d < bd then best, bd = p, d end
		end
	end
	if best then return best, bd, false end
	return list[1], nil, true
end

-- Binds when picked up or is a quest item; an item not loaded yet counts as not bound.
function S.Bound(id)
	local b = bound[id]
	if b == nil then
		if not C_Item.GetItemInfo(id) then
			loading[id] = true
			ns.LoadItem(id)
			return false
		end
		local bind = select(14, C_Item.GetItemInfo(id))
		b = bind == Enum.ItemBind.OnAcquire or bind == Enum.ItemBind.Quest
		bound[id] = b
	end
	return b
end

local function AuctionPrice(itemID)
	local p = not S.Bound(itemID) and ns.Prices and ns.Prices.Get(itemID)
	return type(p) == "number" and p > 0 and p or nil
end

local function Cont(uiMapID)
	local c = conts[uiMapID]
	if c == nil then
		local ok, m = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(0.5, 0.5))
		c = ok and plain(m, "number") or false
		conts[uiMapID] = c
	end
	return c
end

local function Inside(p, uiMapID)
	if Cont(uiMapID) ~= p.map then return false end
	local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, p.map, CreateVector2D(p.x, p.y), uiMapID)
	if not ok or type(pos) ~= "table" then return false end
	local x, y = pos.x, pos.y
	return type(x) == "number" and type(y) == "number" and x > 0 and x < 1 and y > 0 and y < 1
end

-- Inside the map of the area and not in a capital city that is not the area.
local function InArea(p, area)
	local seen = p.areas or {}
	p.areas = seen
	local v = seen[area]
	if v == nil then
		v = Inside(p, area)
		for _, city in ipairs(CITIES) do
			if v and city ~= area and Inside(p, city) then v = false end
		end
		seen[area] = v
	end
	return v
end

function S.HasNearby(itemID, map, x, y, range)
	if not (map and x and y) then return false end
	for _, p in ipairs(S.VendorsFor(itemID)) do
		if p.map == map and Dist(x, y, p.x, p.y) <= range then return true end
	end
	return AuctionPrice(itemID) ~= nil and S.Near("ah", map, x, y, range)[1] ~= nil
end

-- Cheapest point, nearest among equal prices; with an area only points inside it.
local function Cheapest(list, map, x, y, area)
	local best, bp, bd
	for _, p in ipairs(list) do
		if not area or InArea(p.pt or p, area) then
			local price = p.price or 0
			local d = map and p.map == map and Dist(x, y, p.x, p.y) or math.huge
			if not best or price < bp or price == bp and d < bd then best, bp, bd = p, price, d end
		end
	end
	return best
end

local function Src(kind, p, price, map, x, y)
	local d = map and p.map == map and p.x and Dist(x, y, p.x, p.y) or nil
	return { kind = kind, price = price, npc = p.npc, name = p.name, map = p.map, x = p.x, y = p.y, dist = d, far = d == nil }
end

local function BuySource(itemID, map, x, y, area, pref)
	local vendors, ahPrice = S.VendorsFor(itemID), AuctionPrice(itemID)
	local ahs = ahPrice and AllPoints("ah") or {}
	local v = area and Cheapest(vendors, map, x, y, area)
	local a = area and Cheapest(ahs, map, x, y, area)
	local useAH
	if pref == "vendor" and vendors[1] then
		useAH = false
	elseif pref == "ah" and ahs[1] then
		useAH = true
	elseif v or a then
		useAH = a and (not v or ahPrice < v.price)
	else
		local n = Nearest(vendors, map, x, y)
		useAH = ahs[1] and (not n or ahPrice < n.price)
	end
	if useAH then
		local src = Src("ah", a or Nearest(ahs, map, x, y), ahPrice, map, x, y)
		src.inArea = a ~= nil
		local c = Cheapest(vendors, map, x, y)
		if c and c.price < ahPrice then src.orange, src.other = true, Src("vendor", c, c.price, map, x, y) end
		return src
	end
	local p = v or Nearest(vendors, map, x, y)
	if not p then return nil end
	local src = Src("vendor", p, p.price, map, x, y)
	src.inArea = v ~= nil
	if ahs[1] and ahPrice < p.price then
		src.orange, src.other = true, Src("ah", a or Nearest(ahs, map, x, y), ahPrice, map, x, y)
	end
	return src
end

local function StockSource(itemID, map, x, y)
	local St = ns.Stock
	local n = St.Mail(itemID)
	if n > 0 then
		local p = Nearest(AllPoints("mail"), map, x, y)
		local src = p and Src("mail", p, nil, map, x, y) or { kind = "mail" }
		src.count = n
		return src
	end
	n = St.Bank(itemID)
	if n > 0 then return { kind = "bank", count = n } end
	n = St.Account(itemID)
	if n > 0 then return { kind = "account", count = n } end
	local alt = St.Alts(itemID)[1]
	if alt then return { kind = "alt", name = alt.name, count = alt.bags + alt.bank + alt.mail } end
end

local function OtherSource(itemID, map, x, y)
	local c = ns.Buffs.ItemSource(itemID)
	if c then return { kind = "class", class = c.class, name = c.name } end
	local d = ns.Drops.Best(itemID, map, x, y)
	if not d then return nil end
	local src = Src(d.kind, d, nil, map, x, y)
	src.zone, src.chance, src.quest = d.zone, d.chance, d.quest
	return src
end

-- A vendor or the auction house; without one your mailbox, bank, account bank or alts; then a class, an NPC or a drop.
function S.Best(itemID, map, x, y, area)
	local pref = S.Pref(itemID)
	local src = BuySource(itemID, map, x, y, area, pref) or StockSource(itemID, map, x, y) or OtherSource(itemID, map, x, y)
	if src then src.pref = pref end
	return src
end

-- The price per item S.Best gives with the preference kind, or nil when kind has none.
function S.PriceAt(itemID, kind, map, x, y, area)
	local src = BuySource(itemID, map, x, y, area, kind)
	return src and src.kind == kind and src.price or nil
end

local function Cheaper(a, b)
	if a.price ~= b.price then return a.price < b.price end
	return (a.dist or math.huge) < (b.dist or math.huge)
end

-- The cheapest vendor or auction source of the members in the area, orange when one elsewhere is cheaper; without
-- one in the area the cheapest of all. Preferences aside. Without any, the first member with another source.
function S.GroupBest(ids, map, x, y, area)
	local list, best, near, far = {}, nil, nil, nil
	for i, id in ipairs(ids) do list[i] = id end
	table.sort(list)
	for _, id in ipairs(list) do
		local src = BuySource(id, map, x, y, area)
		if src then
			src.id = id
			if not best or Cheaper(src, best) then best = src end
			if src.inArea and (not near or Cheaper(src, near)) then near = src end
			if not src.inArea and (not far or Cheaper(src, far)) then far = src end
			local o = src.other
			if o then
				o.id = id
				if not far or Cheaper(o, far) then far = o end
			end
		end
	end
	if near then
		near.orange, near.other = nil, nil
		if far and far.price < near.price then near.orange, near.other = true, far end
		return near
	end
	if not best then
		for _, id in ipairs(list) do
			best = StockSource(id, map, x, y) or OtherSource(id, map, x, y)
			if best then
				best.id = id
				break
			end
		end
	end
	if best then best.orange, best.other = nil, nil end
	return best
end

function S.Pref(itemID)
	local v = ns.db.prefs[itemID]
	if v == "ah" and S.Bound(itemID) then return nil end
	return PREFS[v] and v or nil
end

function S.SetPref(itemID, kind)
	ns.db.prefs[itemID] = PREFS[kind] and kind or nil
	ns.Fire("YANP_SOURCES_CHANGED")
end

-- The capital city you are in, else your zone.
function S.Here()
	local city = ns.Loc.Capital()
	if city then return city end
	local id = plain(C_Map.GetBestMapForUnit("player"), "number")
	local zone = Enum.UIMapType.Zone
	for _ = 1, 6 do
		local info = id and C_Map.GetMapInfo(id)
		local kind = type(info) == "table" and plain(info.mapType, "number")
		if not kind or kind < zone then return nil end
		if kind == zone then return id end
		id = plain(info.parentMapID, "number")
	end
end

local function NpcID()
	local g = plain(UnitGUID("npc"), "string")
	local kind, id = (g or ""):match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
	if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end
S.NpcID = NpcID

local function NpcName()
	return plain(UnitName("npc"), "string")
end

local function ShippedSide(npc)
	local s = ns.Npcs and ns.Npcs[npc]
	return type(s) == "string" and s:match("^(%a)|") or nil
end

local function AddSpot(pts, m, x, y)
	for _, pt in ipairs(pts) do
		if pt[1] == m and Dist(x, y, pt[2], pt[3]) <= MERGE then
			pt[2], pt[3] = x, y
			return
		end
	end
	pts[#pts + 1] = { m, x, y }
end

local function LearnNpc(store, npc, m, x, y)
	local e = store[npc]
	if type(e) ~= "table" or type(e.pts) ~= "table" then e = { pts = {} }; store[npc] = e end
	e.name = NpcName() or e.name
	e.side = e.side or ShippedSide(npc) or MySide()
	AddSpot(e.pts, m, floor(x + 0.5), floor(y + 0.5))
	return e
end

local function Changed()
	S.Build()
	ns.Fire("YANP_SOURCES_CHANGED")
end

local visit

local function ReadItems()
	local items, n = {}, plain(GetMerchantNumItems(), "number") or 0
	local whole = n > 0
	for i = 1, n do
		local id = plain(GetMerchantItemID(i), "number")
		local info = C_MerchantFrame.GetItemInfo(i)
		if not (id and type(info) == "table") then
			whole = false
		elseif not info.hasExtendedCost then
			local price, stack, avail = plain(info.price, "number"), plain(info.stackCount, "number"), plain(info.numAvailable, "number")
			if price and price > 0 then
				items[id] = { price, stack and stack > 0 and stack or 1, avail and avail >= 0 and avail or nil }
			end
		end
	end
	return items, whole
end

local function ReadMerchant()
	if not visit or visit.done or visit.busy then return end
	local npc = NpcID()
	local m, x, y = ns.Loc.Player()
	if not (npc and m) then visit.done = true; return end
	visit.reads, visit.busy = visit.reads + 1, true
	local shown, all = GetMerchantFilter and plain(GetMerchantFilter(), "number"), LE_LOOT_FILTER_ALL
	local swap = shown and all and shown ~= all
	if swap then SetMerchantFilter(all) end
	local ok, items, whole = pcall(ReadItems)
	if swap then SetMerchantFilter(shown) end
	visit.busy = false
	if not ok or not whole and visit.reads < MAX_READS then return end
	visit.done = true
	if not whole and not next(items) then return end
	local e = LearnNpc(ns.db.learned.vendors, npc, m, x, y)
	e.items = items
	Changed()
end

ns.On("MERCHANT_SHOW", function()
	visit = { reads = 0 }
	ReadMerchant()
end)
ns.On("MERCHANT_UPDATE", function() ReadMerchant() end)
ns.On("MERCHANT_CLOSED", function() visit = nil end)

ns.On("MAIL_SHOW", function()
	local m, x, y = ns.Loc.Player()
	if not m or S.Near("mail", m, x, y, KNOWN)[1] then return end
	local mail = ns.db.learned.mail
	mail[#mail + 1] = { m, floor(x + 0.5), floor(y + 0.5) }
	Changed()
end)

ns.On("BANKFRAME_OPENED", function()
	local m, x, y = ns.Loc.Player()
	if not (m and NpcID()) or S.Near("bank", m, x, y, KNOWN)[1] then return end
	local bank = ns.db.learned.bank
	bank[#bank + 1] = { m, floor(x + 0.5), floor(y + 0.5), MySide(), NpcName() }
	Changed()
end)

ns.On("AUCTION_HOUSE_SHOW", function()
	local npc = NpcID()
	local m, x, y = ns.Loc.Player()
	if not (npc and m) then return end
	LearnNpc(ns.db.learned.ah, npc, m, x, y)
	Changed()
end)

ns.On("UPDATE_FACTION", function() repCache = {} end)

ns.On("ITEM_DATA_LOAD_RESULT", function(_, id, ok)
	if not loading[id] then return end
	loading[id] = nil
	if ok and S.Bound(id) then ns.Fire("YANP_SOURCES_CHANGED") end
end)

ns.OnReady(function()
	local L = ns.db.learned
	for _, k in ipairs({ "vendors", "ah", "mail", "bank" }) do
		if type(L[k]) ~= "table" then L[k] = {} end
	end
	for _, k in ipairs({ "vendors", "ah" }) do
		for _, e in pairs(L[k]) do
			if type(e) == "table" then e.t = nil end
		end
	end
	S.Build()
end)
