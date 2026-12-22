local ADDON, ns = ...
local Shop = {}; ns.Shop = Shop

local bought, unnamed = {}, {}
local needs, sellers, sellersArea

local function Reset()
	needs, sellers = nil, nil
end

-- Bought at the auction house this session and not yet counted in the mailbox.
function Shop.Bought(id)
	local b = bought[id]
	if not b then return 0 end
	local mail = ns.Stock.Mail(id)
	b.n, b.mail = b.n - math.max(0, mail - b.mail), mail
	if b.n > 0 then return b.n end
	bought[id] = nil
	return 0
end

function Shop.Book(id, n, mail)
	local b = bought[id]
	if b then
		b.n = b.n + n
	else
		bought[id] = { n = n, mail = mail }
	end
	Reset()
end

-- One item or the sum over a group: bags, and elsewhere the mail, bank, account bank and what is bought on the way.
local function Want(w, ids, alarm, rebuy)
	local have, other, left = 0, 0, 0
	for _, id in ipairs(ids) do
		local l = Shop.Bought(id)
		have = have + (C_Item.GetItemCount(id) or 0)
		other = other + ns.Stock.Mail(id) + ns.Stock.Bank(id) + ns.Stock.Account(id) + l
		left = left + l
	end
	if have >= rebuy then return nil end
	w.n, w.left, w.miss = math.max(0, rebuy - have - other), left, have < alarm
	return w
end

local function Before(a, b)
	if a.miss ~= b.miss then return a.miss end
	if a.sort ~= b.sort then
		if a.sort and b.sort then return a.sort < b.sort end
		return a.sort ~= nil
	end
	if a.id and b.id then return a.id < b.id end
	if a.id or b.id then return a.id ~= nil end
	return a.key < b.key
end

local function Name(id)
	local name = C_Item.GetItemNameByID(id)
	if name then return name:lower() end
	unnamed[id] = true
end

-- Items and groups below their rebuy, the missing ones first: n tops them up to it, miss is below the alarm in the
-- bags. Then what other characters need from this one.
function Shop.Needs()
	if needs then return needs end
	local P, out = ns.Profiles, {}
	local rebuy = P.RequiredRebuy()
	for id, alarm in pairs(P.Required()) do
		out[#out + 1] = Want({ key = id, id = id, sort = Name(id) }, { id }, alarm, rebuy[id])
	end
	for _, g in ipairs(P.RequiredGroups()) do
		out[#out + 1] = Want({ key = g.key, name = g.name, items = g.items, sort = g.name:lower() }, g.items, g.alarm, g.rebuy)
	end
	table.sort(out, Before)
	for _, o in ipairs(ns.Others.Needs()) do
		if o.id and not o.sort then unnamed[o.id] = true end
		out[#out + 1] = { key = o.char .. ":" .. o.key, id = o.id, name = o.name, items = o.items, n = o.buy, left = 0,
			miss = true, sort = o.sort, char = o.char, other = o }
	end
	needs = out
	return out
end

function Shop.Missing()
	local out = {}
	for _, w in ipairs(Shop.Needs()) do
		if w.miss and w.n > 0 and not w.char then out[#out + 1] = w end
	end
	return out
end

function Shop.NeedOf(key)
	for _, w in ipairs(Shop.Needs()) do
		if w.key == key then return w end
	end
end

function Shop.VendorPrice(id)
	local best
	for _, p in ipairs(ns.Sources.VendorsFor(id)) do
		if not best or p.price < best then best = p.price end
	end
	return best
end

function Shop.Kind(w, m, x, y, area)
	local S = ns.Sources
	if w.items then
		local s = S.GroupBest(w.items, m, x, y, area)
		return s and s.kind
	end
	local id = w.id
	local pref = S.Pref(id)
	if pref then return pref end
	local s = S.Best(id, m, x, y, area)
	if s and (s.kind == "vendor" or s.kind == "ah") then return s.kind end
	local a, v = not S.Bound(id) and ns.Prices.Get(id), Shop.VendorPrice(id)
	if a and not (v and v <= a) then return "ah" end
	return v and "vendor" or nil
end

-- What w buys from a vendor: nothing when its source is the auction house; a group whose source is a vendor only
-- its cheapest items, in the area when that source is.
function Shop.VendorIds(w, m, x, y, area)
	local kind = Shop.Kind(w, m, x, y, area)
	if kind == "ah" then return {} end
	if not w.items then return { w.id } end
	if kind ~= "vendor" then return w.items end
	local best, ids = ns.Sources.GroupBest(w.items, m, x, y, area), {}
	for _, id in ipairs(w.items) do
		local s = ns.Sources.GroupBest({ id }, m, x, y, area)
		if s and s.kind == "vendor" and s.price <= best.price and (s.inArea or not best.inArea) then ids[#ids + 1] = id end
	end
	return ids
end

-- A group's members whose own source is not a vendor, else all of them; never a soulbound one.
function Shop.AuctionIds(w, m, x, y, area)
	local ids, all = {}, {}
	for _, id in ipairs(w.items) do
		if not ns.Sources.Bound(id) then
			all[#all + 1] = id
			local s = ns.Sources.GroupBest({ id }, m, x, y, area)
			if not (s and s.kind == "vendor") then ids[#ids + 1] = id end
		end
	end
	return ids[1] and ids or all
end

-- [npc] = { [itemID] = vendor point } for what is still to buy from a vendor; short when it sells something below its
-- alarm in the bags.
function Shop.Sellers(m, x, y, area)
	if not sellers or sellersArea ~= area then
		sellers, sellersArea = {}, area
		for _, w in ipairs(Shop.Needs()) do
			if w.n > 0 then
				for _, id in ipairs(Shop.VendorIds(w, m, x, y, area)) do
					for _, p in ipairs(ns.Sources.VendorsFor(id)) do
						local t = sellers[p.npc] or {}
						sellers[p.npc] = t
						if not t[id] or p.price < t[id].price then t[id] = p end
						t.short = t.short or w.miss
					end
				end
			end
		end
	end
	return sellers
end

local function Within(p, m, x, y, range)
	local dx, dy = p.x - x, p.y - y
	return p.map == m and dx * dx + dy * dy <= range * range
end

-- A place within range where w is to be got: a vendor of its vendor items, an auctioneer when the auction house is its
-- source, else an NPC that hands out one of its items.
function Shop.Near(w, m, x, y, range, area)
	if not m then return false end
	local S, kind = ns.Sources, Shop.Kind(w, m, x, y, area)
	if kind == "ah" then return S.Near("ah", m, x, y, range)[1] ~= nil end
	if kind == "vendor" then
		for _, id in ipairs(Shop.VendorIds(w, m, x, y, area)) do
			for _, p in ipairs(S.VendorsFor(id)) do
				if Within(p, m, x, y, range) then return true end
			end
		end
		return false
	end
	for _, id in ipairs(w.items or { w.id }) do
		for _, e in ipairs(ns.Drops.Npcs(id)) do
			for _, p in ipairs(e.pts) do
				if Within(p, m, x, y, range) then return true end
			end
		end
	end
	return false
end

-- The source of w in the city is a vendor or an auction house there.
function Shop.InCity(w, m, x, y, city)
	local s
	if w.items then s = ns.Sources.GroupBest(w.items, m, x, y, city) else s = ns.Sources.Best(w.id, m, x, y, city) end
	return s ~= nil and (s.kind == "vendor" or s.kind == "ah") and s.inArea == true
end

for _, ev in ipairs({ "YANP_NEEDS_CHANGED", "YANP_STOCK_CHANGED", "YANP_SOURCES_CHANGED", "YANP_PRICES_CHANGED",
	"YANP_OPTIONS_CHANGED", "BAG_UPDATE_DELAYED", "UPDATE_FACTION" }) do
	ns.On(ev, function()
		for id in pairs(bought) do Shop.Bought(id) end
		Reset()
	end)
end

for _, ev in ipairs({ "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
	ns.On(ev, function(_, id)
		if not unnamed[id] then return end
		unnamed[id] = nil
		needs = nil
	end)
end
