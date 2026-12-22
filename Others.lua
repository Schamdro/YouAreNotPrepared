local ADDON, ns = ...
local O = {}; ns.Others = O

local PLACES, OWN, ACCOUNT = { "bags", "mail", "bank" }, { "bags", "mail", "bank", "account" }, { "account" }

local function Count(t, id)
	return type(t) == "table" and t[id] or 0
end

local function Sort(key, items)
	if items then return key:lower() end
	local name = C_Item.GetItemNameByID(key)
	if name then return name:lower() end
	ns.LoadItem(key)
end

local function Before(a, b)
	if a.sort ~= b.sort then
		if a.sort and b.sort then return a.sort < b.sort end
		return a.sort ~= nil
	end
	return tostring(a.key) < tostring(b.key)
end

-- What this character's lists require right now, for the characters that help it.
local function Save()
	local P, t = ns.Profiles, {}
	local rebuy = P.RequiredRebuy()
	for id, need in pairs(P.Required()) do t[id] = { need = need, rebuy = rebuy[id] } end
	for _, g in ipairs(P.RequiredGroups()) do t[g.key] = { need = g.alarm, rebuy = g.rebuy, items = g.items } end
	ns.char.needs = t
end

-- What c lacks: fewer than its alarm in its bags and short of its rebuy with its mailbox and bank (any is false when
-- it lacks nothing). The list holds what is still short after what take leaves of the Account Bank. Soulbound items
-- count for a group but cannot be sent.
local function Lacks(c, take)
	local out, any, s = {}, false, c.stock or {}
	for key, n in pairs(c.needs or {}) do
		local ids, have, held, send = n.items or { key }, 0, 0, {}
		for _, id in ipairs(ids) do
			have = have + Count(s.bags, id)
			held = held + Count(s.mail, id) + Count(s.bank, id)
			if not ns.Sources.Bound(id) then send[#send + 1] = id end
		end
		local short = n.rebuy - have - held
		if have < n.need and short > 0 then
			any, short = true, take(ids, short, nil, ACCOUNT)
			if short > 0 and send[1] then
				out[#out + 1] = { key = key, id = not n.items and key or nil, name = n.items and key or nil,
					items = n.items and send or nil, need = n.need, rebuy = n.rebuy, have = have, short = short,
					sort = Sort(key, n.items) }
			end
		end
	end
	table.sort(out, Before)
	return out, any
end

-- This character's items in its bags, mailbox with auctions on the way, bank and the Account Bank, less what its own
-- lists need up to their rebuy. Take(ids, n, o, places) hands out up to n of them, bags first, adds them to o and
-- returns what is left of n.
local function Spare()
	local pool, P = {}, ns.Profiles
	local function Take(ids, n, o, places)
		for _, k in ipairs(places or PLACES) do
			for _, id in ipairs(ids) do
				local p = pool[id]
				if not p then
					p = { bags = C_Item.GetItemCount(id) or 0, mail = ns.Stock.Mail(id) + ns.Shop.Bought(id), bank = ns.Stock.Bank(id),
						account = ns.Stock.Account(id) }
					pool[id] = p
				end
				local t = math.min(p[k], n)
				p[k], n = p[k] - t, n - t
				if o then o[k] = o[k] + t end
			end
		end
		return n
	end
	for id, n in pairs(P.RequiredRebuy()) do Take({ id }, n, nil, OWN) end
	for _, g in ipairs(P.RequiredGroups()) do Take(g.items, g.rebuy, nil, OWN) end
	return Take
end

-- By character, then like the popup's rows. Characters that lack nothing are dropped.
function O.Needs()
	local out = {}
	if not ns.db.options.otherChars then return out end
	local errands, keys, take = ns.char.errands, {}, nil
	for key in pairs(errands) do keys[#keys + 1] = key end
	table.sort(keys)
	for _, key in ipairs(keys) do
		local on = errands[key].on
		take = take or Spare()
		local list, any = Lacks(ns.db.chars[key] or {}, take)
		if not any then
			errands[key] = nil
		elseif on then
			for _, o in ipairs(list) do
				o.char, o.bags, o.mail, o.bank = key, 0, 0, 0
				o.buy = take(o.items or { o.id }, o.short, o)
				out[#out + 1] = o
			end
		end
	end
	return out
end

-- The named character shows at its next login what to get for this one.
function O.Tell(name)
	local c = ns.db.chars[name]
	if not c or name == ns.charKey then return end
	if type(c.errands) ~= "table" then c.errands = {} end
	local e = c.errands[ns.charKey] or {}
	e.new = true
	c.errands[ns.charKey] = e
end

function O.Arrived()
	for _, e in pairs(ns.char.errands) do
		if e.on == "login" then return O.Needs()[1] ~= nil end
	end
	return false
end

function O.Again()
	local any = false
	for _, e in pairs(ns.char.errands) do
		if not e.on then e.on, any = "again", true end
	end
	if any then ns.Fire("YANP_STOCK_CHANGED") end
end

ns.On("PLAYER_ENTERING_WORLD", function(_, isLogin)
	if not isLogin then return end
	for _, e in pairs(ns.char.errands) do
		e.on, e.new = e.new and "login" or nil, nil
	end
end)

ns.On("YANP_NEEDS_CHANGED", function()
	if ns.char then Save() end
end)

ns.OnReady(function()
	if type(ns.char.errands) ~= "table" then ns.char.errands = {} end
	Save()
end)
