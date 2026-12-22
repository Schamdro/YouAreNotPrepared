local ADDON, ns = ...
local S = {}
ns.Stock = S

local IsSecret = ns.IsSecret
local ACCOUNT = Enum.BankType.Account
local stock, queued, bankOpen, mailOpen
local commodity, auctions, sending = nil, {}, nil

local function Listed()
	local ids = {}
	for _, p in pairs(ns.db.profiles) do
		for id in pairs(p.items) do ids[id] = true end
		for _, m in pairs(p.modes) do
			for id in pairs(m.items) do ids[id] = true end
		end
	end
	return ids
end

local function Add(t, id, n)
	t[id] = (t[id] or 0) + n
end

local function ReadBags(ids)
	local t = {}
	for id in pairs(ids) do
		local n = C_Item.GetItemCount(id)
		if n > 0 then t[id] = n end
	end
	return t
end

-- Counts the listed items of a bank tab into t and every item in it into held.
local function ReadTab(t, ids, bag, held)
	for slot = 1, C_Container.GetContainerNumSlots(bag) do
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if info then
			held[info.itemID] = true
			if ids[info.itemID] then Add(t, info.itemID, info.stackCount) end
		end
	end
end

local function ReadBank(ids)
	local t, held = {}, {}
	for bag = Enum.BagIndex.CharacterBankTab_1, Enum.BagIndex.CharacterBankTab_9 do ReadTab(t, ids, bag, held) end
	ns.char.held.bank = held
	return t
end

-- Not while the game hides or locks it.
local function ReadAccount(ids)
	if not C_Bank.CanViewBank(ACCOUNT) or C_Bank.FetchBankLockedReason(ACCOUNT) ~= nil then return nil end
	local tabs = C_Bank.FetchPurchasedBankTabData(ACCOUNT)
	if not tabs then return nil end
	local t, held = {}, {}
	for _, tab in ipairs(tabs) do ReadTab(t, ids, tab.ID, held) end
	ns.db.accountItems = held
	return t
end

local function ReadMail(ids)
	local n = GetInboxNumItems()
	if IsSecret(n) then return stock.mail end
	local t = {}
	for i = 1, n do
		for a = 1, ATTACHMENTS_MAX_RECEIVE do
			local _, id, _, count, _, _, currency = GetInboxItem(i, a)
			if not (currency or IsSecret(id) or IsSecret(count)) and ids[id] then Add(t, id, count) end
		end
	end
	return t
end

local function Same(a, b)
	for k, v in pairs(a) do
		if b[k] ~= v then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end

local function Scan()
	queued = false
	local ids, changed = Listed(), false
	local new = { bags = ReadBags(ids), bank = bankOpen and ReadBank(ids), mail = mailOpen and ReadMail(ids) }
	for key, t in pairs(new) do
		if t and not Same(stock[key], t) then
			stock[key], changed = t, true
		end
	end
	local account = bankOpen and ReadAccount(ids)
	if account and not Same(ns.db.accountBank, account) then
		ns.db.accountBank, changed = account, true
	end
	ns.char.held.bags = S.Held()
	if changed then ns.Fire("YANP_STOCK_CHANGED") end
end

local function Flush()
	if queued then Scan() end
end

local function Queue()
	if queued or not stock then return end
	queued = true
	C_Timer.After(1, Flush)
end

ns.OnReady(function()
	local s = type(ns.char.stock) == "table" and ns.char.stock or {}
	for _, key in ipairs({ "bags", "bank", "mail" }) do
		if type(s[key]) ~= "table" then s[key] = {} end
	end
	s.time = nil
	ns.char.stock, stock = s, s
	if type(ns.char.held) ~= "table" then ns.char.held = {} end
	Queue()
end)

for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED",
	"YANP_NEEDS_CHANGED" }) do
	ns.On(ev, Queue)
end
ns.On("BAG_UPDATE", function()
	if bankOpen then Queue() end
end)
ns.On("BANKFRAME_OPENED", function()
	bankOpen = true
	Queue()
end)
ns.On("BANKFRAME_CLOSED", function()
	Flush()
	bankOpen = false
end)
ns.On("MAIL_SHOW", function() mailOpen = true end)
ns.On("MAIL_INBOX_UPDATE", function()
	if mailOpen then Queue() end
end)
ns.On("MAIL_CLOSED", function()
	Flush()
	mailOpen = false
end)

local function Bought(b)
	if not (b and stock and Listed()[b.id]) then return end
	Add(stock.mail, b.id, b.n)
	ns.Fire("YANP_STOCK_CHANGED")
end

local function Quantity(key, auctionID)
	for i = 1, C_AuctionHouse.GetNumItemSearchResults(key) do
		local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
		if r and r.auctionID == auctionID then return r.quantity end
	end
	return 1
end

hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, n)
	commodity = { id = id, n = n }
end)

hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, bid)
	local info = C_AuctionHouse.GetAuctionInfoByID(auctionID)
	if info and info.buyoutAmount and bid >= info.buyoutAmount then
		auctions[auctionID] = { id = info.itemKey.itemID, n = Quantity(info.itemKey, auctionID) }
	end
end)

ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
	Bought(commodity)
	commodity = nil
end)

ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(_, auctionID)
	local b = auctions[auctionID]
	if not b then return end
	auctions[auctionID] = nil
	Bought(b)
end)

-- The whole name without case, outer spaces and realm.
local function Plain(name)
	return strtrim(name:match("^[^-]*")):lower()
end

-- Mail to one of your characters waits in its mailbox once the game confirms it.
hooksecurefunc("SendMail", function(name)
	sending = nil
	local want = Plain(name)
	for key in pairs(ns.db.chars) do
		if key ~= ns.charKey and Plain(key) == want then sending = { to = key, items = {} } end
	end
	if not sending then return end
	for i = 1, ATTACHMENTS_MAX_SEND do
		local _, id, _, count = GetSendMailItem(i)
		if id and count then Add(sending.items, id, count) end
	end
end)

ns.On("MAIL_SEND_SUCCESS", function()
	local m = sending
	sending = nil
	local c = m and ns.db.chars[m.to]
	if not (c and c.stock) then return end
	local ids, any = Listed(), false
	for id, n in pairs(m.items) do
		if ids[id] then
			Add(c.stock.mail, id, n)
			any = true
		end
	end
	if any then ns.Fire("YANP_STOCK_CHANGED") end
end)

ns.On("MAIL_FAILED", function() sending = nil end)

S.Listed = Listed

-- Item ids in your bags and equipped.
function S.Held()
	local ids = {}
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info then ids[info.itemID] = true end
		end
	end
	for slot = INVSLOT_AMMO, INVSLOT_LAST_EQUIPPED do
		local id = GetInventoryItemID("player", slot)
		if id then ids[id] = true end
	end
	return ids
end

function S.Bank(itemID)
	return stock and stock.bank[itemID] or 0
end

-- Shared by all characters of the account.
function S.Account(itemID)
	return ns.db.accountBank[itemID] or 0
end

function S.Mail(itemID)
	return stock and stock.mail[itemID] or 0
end

local function Count(t, id)
	return type(t) == "table" and t[id] or 0
end

-- Your other characters of this faction, while "Other characters" is on.
function S.Others()
	local out = {}
	if not (stock and ns.db.options.otherChars) then return out end
	for key, c in pairs(ns.db.chars) do
		if key ~= ns.charKey and c.faction == ns.char.faction and type(c.stock) == "table" then out[key] = c end
	end
	return out
end

-- Soulbound items never count on them.
function S.Alts(itemID)
	local out = {}
	if ns.Sources.Bound(itemID) then return out end
	for key, c in pairs(S.Others()) do
		local s = c.stock
		local a = { name = key, bags = Count(s.bags, itemID), bank = Count(s.bank, itemID), mail = Count(s.mail, itemID) }
		a.total = a.bags + a.bank + a.mail
		if a.total > 0 then out[#out + 1] = a end
	end
	table.sort(out, function(a, b)
		if a.total ~= b.total then return a.total > b.total end
		return a.name < b.name
	end)
	return out
end
