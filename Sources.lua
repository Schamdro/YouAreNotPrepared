local ADDON, ns = ...
local S = {}; ns.Sources = S

local CELL, MERGE, MAIL_NEAR, MAX_READS = 250, 30, 10, 5
local floor, sqrt, pairs, ipairs, type, tonumber, pcall = math.floor, math.sqrt, pairs, ipairs, type, tonumber, pcall

local grid = {}      -- [map][cx][cy] = { point, ... }
local byNpc = {}     -- [npc] = { vendor = { point, ... }, ah = { point, ... } }
local learnedSells = {} -- [itemID] = { [npc] = { price, count, stock } }
local parsed = {}    -- [itemID] = { repF, repR, price, sells = { { npc, stock, repF, repR }, ... } } or false
local repCache = {}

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
	grid, byNpc, learnedSells = {}, {}, {}
	local L = ns.db.learned
	for npc, s in pairs(ns.Npcs or {}) do
		local side, flags, name, spots = s:match("^(%a)|(%a*)|([^|]*)|(.*)$")
		if side then
			for _, kind in ipairs({ "vendor", "ah" }) do
				local learned = kind == "vendor" and L.vendors[npc] or kind == "ah" and L.ah[npc]
				if flags:find(kind == "vendor" and "v" or "a", 1, true) and not learned then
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
	local out = {}
	for _, gm in pairs(grid) do
		for _, col in pairs(gm) do
			for _, cell in pairs(col) do
				for _, p in ipairs(cell) do
					if p.kind == kind and Usable(p) then out[#out + 1] = p end
				end
			end
		end
	end
	return out
end

function S.AuctionPoints() return AllPoints("ah") end
function S.MailPoints() return AllPoints("mail") end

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
				v = { price = price / count, repF = tonumber(f), repR = tonumber(r), sells = {} }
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
			out[#out + 1] = { npc = npc, name = p.name, map = p.map, x = p.x, y = p.y, price = price, stock = stock }
		end
	end
end

-- One entry per usable vendor spawn point.
function S.VendorsFor(itemID)
	local out = {}
	local v = ParseItem(itemID)
	local learnedV = ns.db.learned.vendors
	if v and RepOK(v.repF, v.repR) then
		for _, s in ipairs(v.sells) do
			if not learnedV[s.npc] and RepOK(s.repF, s.repR) then AddVendor(out, s.npc, v.price, s.stock) end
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

local function AuctionPrice(itemID)
	local p = ns.Prices and ns.Prices.Get(itemID)
	return type(p) == "number" and p > 0 and p or nil
end

function S.Best(itemID, map, x, y)
	local vp, vd, vfar = Nearest(S.VendorsFor(itemID), map, x, y)
	local ahPrice = AuctionPrice(itemID)
	local ap, ad, afar
	if ahPrice and (not vp or ahPrice < vp.price) then ap, ad, afar = Nearest(AllPoints("ah"), map, x, y) end
	if ap then
		return { kind = "ah", price = ahPrice, npc = ap.npc, name = ap.name, map = ap.map, x = ap.x, y = ap.y, dist = ad, far = afar }
	elseif vp then
		return { kind = "vendor", price = vp.price, npc = vp.npc, name = vp.name, map = vp.map, x = vp.x, y = vp.y, dist = vd, far = vfar }
	end
end

function S.HasNearby(itemID, map, x, y, range)
	if not (map and x and y) then return false end
	for _, p in ipairs(S.VendorsFor(itemID)) do
		if p.map == map and Dist(x, y, p.x, p.y) <= range then return true end
	end
	return AuctionPrice(itemID) ~= nil and S.Near("ah", map, x, y, range)[1] ~= nil
end

local function InMap(p, map, uiMapID)
	if p.map ~= map then return false end
	local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, map, CreateVector2D(p.x, p.y), uiMapID)
	if not ok or type(pos) ~= "table" then return false end
	local x, y = pos.x, pos.y
	return type(x) == "number" and type(y) == "number" and x > 0 and x < 1 and y > 0 and y < 1
end

-- A vendor or, with an auction price, an auction house inside the zone map uiMapID.
function S.HasInMap(itemID, map, uiMapID)
	for _, p in ipairs(S.VendorsFor(itemID)) do
		if InMap(p, map, uiMapID) then return true end
	end
	if not AuctionPrice(itemID) then return false end
	for _, p in ipairs(AllPoints("ah")) do
		if InMap(p, map, uiMapID) then return true end
	end
	return false
end

local function NpcID()
	local g = plain(UnitGUID("npc"), "string")
	local kind, id = g and g:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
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
	e.t = GetServerTime()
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
	if not m or S.Near("mail", m, x, y, MAIL_NEAR)[1] then return end
	local mail = ns.db.learned.mail
	mail[#mail + 1] = { m, floor(x + 0.5), floor(y + 0.5) }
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

ns.OnReady(function()
	local L = ns.db.learned
	for _, k in ipairs({ "vendors", "ah", "mail" }) do
		if type(L[k]) ~= "table" then L[k] = {} end
	end
	S.Build()
end)
