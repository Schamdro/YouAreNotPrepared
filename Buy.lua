local ADDON, ns = ...
local B = {}; ns.Buy = B

local L = {
	VENDOR = "Buy from %s",
	VENDORS = "Buy from vendors nearby",
	THIS_VENDOR = "Buy from this vendor",
	AUCTION = "Buy at the auction house",
	BUY_MISSING = "Buy missing (%d)",
	TOP_UP_ALL = "Top up all (%d)",
	MISSING_TIP = "Buys the items you are missing, up to their Rebuy value.",
	ALL_TIP = "Also buys the items you are not missing but have fewer of than their Rebuy value.",
	TOP_UP = "Top up",
	TOP_UP_PART = "Top up (%d unpriced)",
	STOP = "Stop",
	BUY = "Buy",
	TOTAL = "Total: %s",
	TOTAL_PART = "Total: %s (%d unpriced)",
	TALK = "Talk to the vendor to buy.",
	OPEN_AH = "Open the auction house to buy.",
	PER_CLICK = "Each click buys the next item. Marked items need their own Buy button.",
	SEARCHING = "Searching",
	BUYING = "Buying",
	NONE = "None listed",
	NO_ANSWER = "No answer",
	IN_MAIL = "In the mail",
	NO_PRICE = "No price",
	SOLD_OUT = "Sold out",
	CANNOT = "Cannot buy",
	HIGHER = "+%d%% %s",
	LAST = "Last price: %s each",
	NO_LAST = "No last price to compare.",
	NOW = "Now: %s each",
	OVER = "%d%% above your last price. The buy buttons skip it.",
	BIG = "Only in a stack of %d. The buy buttons skip it.",
	FEW = "Only %d listed.",
	LOT = "Sold in lots of %d.",
	AH_CHEAPER = "Auction house: %s each",
	VENDOR_CHEAPER = "Vendor: %s each",
	BANK = "In your bank: %d",
	ACCOUNT = "In the " .. (ACCOUNT_BANK_PANEL_TITLE or "Account bank") .. ": %d",
	MAIL = "In your mailbox: %d",
	BOUGHT = "Bought, in the mail: %d",
	ALT = "%s: %d",
	NO_MONEY = "Not enough money.",
	BAGS_FULL = "Your bags are full.",
	NO_RESULT = "The auction house did not confirm a purchase. Check your mailbox.",
	ITEM = "Item %d",
	GROUP = "%s: %s",
}

local W, ROW_H, MAX_ROWS = 440, 20, 8
local NAME_W, COUNT_W, COST_W, BTN_W = 200, 34, 100, 40
local TRIES, SEARCH_WAIT, QUOTE_WAIT, RESULT_WAIT, ERROR_WAIT, LATE = 2, 5, 8, 15, 2, 30
local QUOTE_MAX = 1.05
local POPUPS = { "BUYOUT_AUCTION", "BID_AUCTION", "PURCHASE_AUCTION_UNIQUE" }
local SORTS = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local WHITE, GREY, RED, ORANGE, GREEN = { 1, 1, 1 }, { 0.5, 0.5, 0.5 }, { 1, 0.3, 0.3 }, { 1, 0.6, 0 }, { 0.3, 1, 0.3 }
local GOLD = { 1, 0.82, 0 }
local BACKDROP = {
	bgFile = "Interface\\Buttons\\WHITE8X8",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local wins, dismissed, bought = {}, {}, {}
local ah = { st = {}, rows = {}, byKey = {}, slots = {}, recent = {} }
local merchantOpen, merchantShown, nearVendors, vendorKey, here, run, sellers, pending
local Later, CanBuy, BuyRow

local function Opt() return ns.db.options end

local function Where()
	local m, x, y = ns.Loc.Player()
	return m, x, y, ns.Sources.Here()
end

local function num(v)
	if not ns.IsSecret(v) and type(v) == "number" then return v end
end

local function Cash() return num(GetMoney()) or 0 end

-- Bought at the auction house this session and not yet counted in the mailbox.
local function Left(id)
	local b = bought[id]
	if not b then return 0 end
	local mail = ns.Stock.Mail(id)
	b.n, b.mail = b.n - math.max(0, mail - b.mail), mail
	if b.n > 0 then return b.n end
	bought[id] = nil
	return 0
end

function B.Bought(id)
	return Left(id)
end

-- One item or the sum over a group: bags, and elsewhere the mail, bank, account bank and what is bought on the way.
local function Want(w, ids, alarm, rebuy)
	local have, other, left = 0, 0, 0
	for _, id in ipairs(ids) do
		local l = Left(id)
		have = have + (C_Item.GetItemCount(id) or 0)
		other = other + ns.Stock.Mail(id) + ns.Stock.Bank(id) + ns.Stock.Account(id) + l
		left = left + l
	end
	if have >= rebuy then return nil end
	w.n, w.left = math.max(0, rebuy - have - other), left
	w.short, w.miss = have + other < alarm, have < alarm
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

-- Items and groups below their rebuy, the missing ones first: n tops them up to it, short means below the alarm
-- with the stock elsewhere, miss below it in the bags as the popup counts.
local function Needs()
	local P, out = ns.Profiles, {}
	local rebuy = P.RequiredRebuy()
	for id, alarm in pairs(P.Required()) do
		local name = C_Item.GetItemNameByID(id)
		out[#out + 1] = Want({ key = id, id = id, sort = name and name:lower() }, { id }, alarm, rebuy[id])
	end
	for _, g in ipairs(P.RequiredGroups()) do
		out[#out + 1] = Want({ key = g.key, name = g.name, items = g.items, sort = g.name:lower() }, g.items, g.alarm, g.rebuy)
	end
	table.sort(out, Before)
	return out
end

local function NeedOf(key)
	for _, w in ipairs(Needs()) do
		if w.key == key then return w end
	end
end

local function VendorPrice(id)
	local best
	for _, p in ipairs(ns.Sources.VendorsFor(id)) do
		if not best or p.price < best then best = p.price end
	end
	return best
end

local function Kind(w, m, x, y, area)
	if w.items then
		local s = ns.Sources.GroupBest(w.items, m, x, y, area)
		return s and s.kind
	end
	local id = w.id
	local pref = ns.Sources.Pref(id)
	if pref then return pref end
	local s = ns.Sources.Best(id, m, x, y, area)
	if s and (s.kind == "vendor" or s.kind == "ah") then return s.kind end
	local a, v = ns.Prices.Get(id), VendorPrice(id)
	if a and not (v and v <= a) then return "ah" end
	return v and "vendor" or nil
end

-- What w buys from a vendor: nothing when its source is the auction house; a group whose source is a vendor only
-- its cheapest items.
local function VendorIds(w, m, x, y, area)
	local kind = Kind(w, m, x, y, area)
	if kind == "ah" then return {} end
	if not w.items then return { w.id } end
	if kind ~= "vendor" then return w.items end
	local best, ids = ns.Sources.GroupBest(w.items, m, x, y, area), {}
	for _, id in ipairs(w.items) do
		local s = ns.Sources.GroupBest({ id }, m, x, y, area)
		if s and s.kind == "vendor" and s.price <= best.price then ids[#ids + 1] = id end
	end
	return ids
end

-- A group's members whose own source is not a vendor, else all of them.
local function AuctionIds(w, m, x, y, area)
	local ids = {}
	for _, id in ipairs(w.items) do
		local s = ns.Sources.GroupBest({ id }, m, x, y, area)
		if not (s and s.kind == "vendor") then ids[#ids + 1] = id end
	end
	return ids[1] and ids or w.items
end

-- [npc] = { [itemID] = vendor point } for what is still to buy from a vendor; short when it sells something below its alarm.
local function Sellers(m, x, y, area)
	if not sellers then
		sellers = {}
		for _, w in ipairs(Needs()) do
			if w.n > 0 then
				for _, id in ipairs(VendorIds(w, m, x, y, area)) do
					for _, p in ipairs(ns.Sources.VendorsFor(id)) do
						local t = sellers[p.npc] or {}
						sellers[p.npc] = t
						if not t[id] or p.price < t[id].price then t[id] = p end
						t.short = t.short or w.short
					end
				end
			end
		end
	end
	return sellers
end

local function Tip(e, text, c)
	e.tip[#e.tip + 1] = { text, c }
end

local function StockTip(e, id, left)
	local bank, account, mail = ns.Stock.Bank(id), ns.Stock.Account(id), ns.Stock.Mail(id)
	if bank > 0 then Tip(e, L.BANK:format(bank)) end
	if account > 0 then Tip(e, L.ACCOUNT:format(account)) end
	if mail > 0 then Tip(e, L.MAIL:format(mail)) end
	if left > 0 then Tip(e, L.BOUGHT:format(left)) end
	for i, a in ipairs(ns.Stock.Alts(id)) do
		if i > 3 then break end
		Tip(e, L.ALT:format(a.name, a.bags + a.bank + a.mail))
	end
end

local function RowEnter(row)
	local e = row.entry
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(e.id)
	if GameTooltip:NumLines() == 0 then GameTooltip:SetText(L.ITEM:format(e.id)) end
	if #e.tip > 0 then GameTooltip:AddLine(" ") end
	for _, t in ipairs(e.tip) do
		local c = t[2] or WHITE
		GameTooltip:AddLine(t[1], c[1], c[2], c[3], true)
	end
	GameTooltip:Show()
end

local function RowLeave(row)
	if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
end

local function RowClick(row)
	local _, link = C_Item.GetItemInfo(row.entry.id)
	if link then HandleModifiedItemClick(link) end
end

local function RowBuy(button)
	BuyRow(button:GetParent().entry.key)
end

local function InitRow(row, e)
	if not row.icon then
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.name:SetWidth(NAME_W)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.count:SetPoint("LEFT", row.name, "RIGHT", 2, 0)
		row.count:SetWidth(COUNT_W)
		row.count:SetJustifyH("RIGHT")
		row.cost = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.cost:SetWidth(COST_W)
		row.cost:SetJustifyH("RIGHT")
		row.cost:SetWordWrap(false)
		row.buy = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		row.buy:SetSize(BTN_W, ROW_H - 2)
		row.buy:SetPoint("RIGHT", row, "RIGHT", -2, 0)
		row.buy:SetText(L.BUY)
		row.buy:SetScript("OnClick", RowBuy)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		row:RegisterForClicks("LeftButtonUp")
		row:SetScript("OnEnter", RowEnter)
		row:SetScript("OnLeave", RowLeave)
		row:SetScript("OnClick", RowClick)
	end
	row.entry = e
	row:EnableMouse(not e.sub)
	row.icon:SetShown(not e.sub)
	row.name:SetPoint("LEFT", row, "LEFT", e.sub and 2 or 22, 0)
	row.cost:ClearAllPoints()
	row.cost:SetPoint("RIGHT", row, "RIGHT", e.button and -(BTN_W + 6) or -2, 0)
	row.buy:SetShown(e.button == true)
	row.buy:SetEnabled(e.button == true and CanBuy())
	if e.sub then
		row.name:SetText(e.open > 0 and L.TOP_UP_PART:format(e.open) or L.TOP_UP)
		row.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		row.count:SetText("")
		row.cost:SetText(ns.Money(e.cost))
		row.cost:SetTextColor(GREY[1], GREY[2], GREY[3])
		return
	end
	local name, _, quality = C_Item.GetItemInfo(e.id)
	if not name then C_Item.RequestLoadItemDataByID(e.id) end
	row.icon:SetTexture(C_Item.GetItemIconByID(e.id) or QUESTION)
	row.icon:SetDesaturated(e.grey and true or false)
	name = name or L.ITEM:format(e.id)
	row.name:SetText(e.group and L.GROUP:format(e.group, name) or name)
	row.count:SetText(e.count)
	row.cost:SetText(e.text or ns.Money(e.cost))
	local q = not e.grey and quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	local c = e.grey and GREY or WHITE
	if q then row.name:SetTextColor(q.r, q.g, q.b) else row.name:SetTextColor(c[1], c[2], c[3]) end
	row.count:SetTextColor(c[1], c[2], c[3])
	c = e.grey and GREY or e.color or WHITE
	row.cost:SetTextColor(c[1], c[2], c[3])
end

local function ButtonEnter(b)
	if b:GetText() == L.STOP then return end
	GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
	GameTooltip:SetText(b.what, 1, 1, 1, 1, true)
	if b.tip then GameTooltip:AddLine(b.tip, 1, 0.82, 0, true) end
	GameTooltip:Show()
end

local function ButtonLeave(b)
	if GameTooltip:IsOwned(b) then GameTooltip:Hide() end
end

-- "Buy missing" buys the missing rows, "Top up all" (all) every row.
local function NewButton(f, all, onClick)
	local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	b:SetSize(110, 22)
	b:SetMotionScriptsWhileDisabled(true)
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", ButtonEnter)
	b:SetScript("OnLeave", ButtonLeave)
	b.all, b.what = all, all and L.ALL_TIP or L.MISSING_TIP
	return b
end

-- n is how many rows the button would buy now.
local function SetButton(b, n, ok, tip)
	b.n, b.tip = n, tip
	b:SetText((b.all and L.TOP_UP_ALL or L.BUY_MISSING):format(n))
	b:SetEnabled(ok and n > 0)
end

local function NewWindow(name, kind, onClick)
	local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	f:Hide()
	f:SetWidth(W)
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetBackdrop(BACKDROP)
	f:SetBackdropColor(0.05, 0.05, 0.05, 0.9)
	f:SetBackdropBorderColor(1, 0.82, 0, 1)

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
	close:HookScript("OnClick", function() dismissed[kind] = true end)

	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	f.title:SetPoint("TOP", f, "TOP", 0, -14)
	f.title:SetWidth(W - 60)
	f.title:SetWordWrap(false)

	local box = CreateFrame("Frame", nil, f, "WowScrollBoxList")
	box:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -40)
	box:SetSize(W - 36, ROW_H)
	local bar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_H)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	f.box, f.bar = box, bar

	f.all = NewButton(f, true, onClick)
	f.all:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
	f.missing = NewButton(f, false, onClick)
	f.missing:SetPoint("RIGHT", f.all, "LEFT", -4, 0)

	f.total = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.total:SetPoint("LEFT", f, "BOTTOMLEFT", 14, 21)
	f.total:SetPoint("RIGHT", f.missing, "LEFT", -8, 0)
	f.total:SetJustifyH("LEFT")
	f.total:SetWordWrap(false)
	wins[kind] = f
	return f
end

-- The missing rows, then the others below a Top up line with what they add; the total is what Buy missing spends.
local function Fill(f, entries)
	local list, all, miss, open, up, sub = {}, {}, {}, 0, 0, nil
	f.entries, f.ids = entries, {}
	for _, e in ipairs(entries) do
		if not e.miss and not sub and list[1] and list[1].miss then
			sub = { sub = true }
			list[#list + 1] = sub
		end
		list[#list + 1] = e
		f.ids[e.id] = true
		-- One purchase covers an item that an item row and a group row both buy.
		if e.cost then
			all[e.id] = math.max(all[e.id] or 0, e.cost)
			if e.miss then miss[e.id] = math.max(miss[e.id] or 0, e.cost) end
		elseif e.unpriced and e.miss then
			open = open + 1
		elseif e.unpriced then
			up = up + 1
		end
	end
	local sum, whole = 0, 0
	for _, c in pairs(miss) do sum = sum + c end
	for _, c in pairs(all) do whole = whole + c end
	if sub then sub.cost, sub.open = whole - sum, up end
	local shown = math.min(#list, MAX_ROWS)
	f.box:SetHeight(shown * ROW_H)
	f.box:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
	f.bar:SetShown(#list > MAX_ROWS)
	f:SetHeight(40 + shown * ROW_H + 42)
	f.total:SetText(open > 0 and L.TOTAL_PART:format(ns.Money(sum), open) or L.TOTAL:format(ns.Money(sum)))
end

local function Place(f, panel, other)
	f:ClearAllPoints()
	if panel and panel:IsShown() then
		f:SetPoint("TOPLEFT", panel, "TOPRIGHT", 6, 0)
	elseif other and other:IsShown() then
		f:SetPoint("TOPLEFT", other, "BOTTOMLEFT", 0, -6)
	else
		f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
	end
end

local function NpcName()
	local n = UnitName("npc")
	if not ns.IsSecret(n) and type(n) == "string" and n ~= "" then return n end
end

-- Vendors

local function VendorTip(e, id, unit, lot)
	if lot > 1 then Tip(e, L.LOT:format(lot)) end
	local a = ns.Prices.Get(id)
	if a and a < unit then
		e.color = ORANGE
		Tip(e, L.AH_CHEAPER:format(ns.Money(a)), ORANGE)
	end
end

local function MerchantIndex()
	local index = {}
	for i = 1, num(GetMerchantNumItems()) or 0 do
		local id = num(GetMerchantItemID(i))
		if id and not index[id] then index[id] = i end
	end
	return index
end

-- Where w buys at this merchant: its item, or the group member that is cheapest here and can be bought.
local function Offer(w, index, m, x, y, area)
	local bi, binfo, bid, bunit
	for _, id in ipairs(VendorIds(w, m, x, y, area)) do
		local i = index[id]
		local info = i and C_MerchantFrame.GetItemInfo(i)
		if type(info) == "table" then
			local lot, avail = math.max(1, num(info.stackCount) or 1), num(info.numAvailable) or -1
			local ok = not info.hasExtendedCost and info.isPurchasable ~= false and (avail < 0 or avail >= lot)
			local unit = ok and (num(info.price) or 0) / lot or math.huge
			if not bi or unit < bunit then bi, binfo, bid, bunit = i, info, id, unit end
		end
	end
	return bi, binfo, bid
end

local function MerchantEntries(needs)
	local m, x, y, area = Where()
	local index, out = MerchantIndex(), {}
	for _, w in ipairs(needs) do
		local i, info, id
		if w.n > 0 then i, info, id = Offer(w, index, m, x, y, area) end
		if i then
			local lot, price, avail = math.max(1, num(info.stackCount) or 1), num(info.price) or 0, num(info.numAvailable) or -1
			local count = math.ceil(w.n / lot) * lot
			if avail >= 0 then count = math.min(count, math.floor(avail / lot) * lot) end
			local e = { key = w.key, id = id, group = w.name, short = w.short, miss = w.miss, count = count, tip = {} }
			if info.hasExtendedCost or info.isPurchasable == false then
				e.grey, e.count, e.text = true, w.n, L.CANNOT
			elseif count == 0 then
				e.grey, e.count, e.text = true, w.n, L.SOLD_OUT
			else
				e.cost = price / lot * count
				VendorTip(e, id, price / lot, lot)
			end
			StockTip(e, id, Left(id))
			out[#out + 1] = e
		end
	end
	return out
end

local function NearEntries(needs)
	local m, x, y, area = Where()
	local s, out = Sellers(m, x, y, area), {}
	for _, w in ipairs(needs) do
		local best, id
		for _, item in ipairs(w.n > 0 and VendorIds(w, m, x, y, area) or {}) do
			for npc in pairs(nearVendors) do
				local p = s[npc] and s[npc][item]
				if p and (not best or p.price < best.price) then best, id = p, item end
			end
		end
		if best then
			local e = { key = w.key, id = id, group = w.name, short = w.short, miss = w.miss, count = w.n, cost = best.price * w.n,
				tip = {} }
			VendorTip(e, id, best.price, 1)
			StockTip(e, id, Left(id))
			out[#out + 1] = e
		end
	end
	return out
end

local function NearName()
	local name
	for _, n in pairs(nearVendors) do
		if name ~= nil and n ~= name then return nil end
		name = n
	end
	return name or nil
end

local function StopVendor(msg)
	if not run then return end
	run = nil
	if msg then ns.Print(msg) end
	Later()
end

local function Room(id)
	local stack = select(8, C_Item.GetItemInfo(id)) or 1
	local family = C_Item.GetItemFamily(id) or 0
	local room = 0
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
		local free, kind = C_Container.GetContainerNumFreeSlots(bag)
		if free and (kind == 0 or bit.band(family, kind or 0) ~= 0) then
			room = room + free * stack
			for slot = 1, C_Container.GetContainerNumSlots(bag) do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if info and info.itemID == id then room = room + math.max(0, stack - (info.stackCount or stack)) end
			end
		end
	end
	return room
end

-- One purchase at a time; the next one starts when the last shows up in the bags.
local function Step()
	if not run or run.pending then return end
	if not merchantOpen or ns.InCombat() then return StopVendor() end
	local index = MerchantIndex()
	local m, x, y, area = Where()
	while run.keys[1] do
		local w = NeedOf(run.keys[1])
		local i, info, id
		if w and w.n > 0 then i, info, id = Offer(w, index, m, x, y, area) end
		if type(info) == "table" and not info.hasExtendedCost and info.isPurchasable ~= false then
			local lot, avail = math.max(1, num(info.stackCount) or 1), num(info.numAvailable) or -1
			local cap = math.floor((num(GetMerchantItemMaxStack(i)) or lot) / lot) * lot
			local amount = math.min(math.ceil(w.n / lot) * lot, math.max(lot, cap))
			if avail >= 0 then amount = math.min(amount, math.floor(avail / lot) * lot) end
			if amount > 0 then
				local room = math.floor(Room(id) / lot) * lot
				if room == 0 then return StopVendor(L.BAGS_FULL) end
				amount = math.min(amount, room)
				if (num(info.price) or 0) / lot * amount > Cash() then return StopVendor(L.NO_MONEY) end
				local p = { id = id, before = C_Item.GetItemCount(id), amount = amount }
				run.pending = p
				BuyMerchantItem(i, amount)
				C_Timer.After(5, function()
					if run and run.pending == p then StopVendor() end
				end)
				return
			end
		end
		table.remove(run.keys, 1)
	end
	StopVendor()
end

local function VendorClick(b)
	if run then return StopVendor() end
	local f = wins.vendor
	if not merchantOpen or ns.InCombat() or not f then return end
	local keys = {}
	for _, e in ipairs(f.entries) do
		if not e.grey and (b.all or e.miss) then keys[#keys + 1] = e.key end
	end
	if #keys == 0 then return end
	run = { keys = keys, all = b.all }
	Step()
	Later()
end

local function RefreshVendor()
	local f, entries, title = wins.vendor, nil, nil
	if Opt().buyVendor and not dismissed.vendor then
		if merchantOpen then
			entries, title = MerchantEntries(Needs()), NpcName()
		elseif nearVendors then
			entries, title = NearEntries(Needs()), NearName()
		end
	end
	local show = entries and #entries > 0 and merchantShown
	for _, e in ipairs(entries or {}) do show = show or e.short end
	if not show then
		merchantShown = false
		if f then f:Hide() end
		return
	end
	merchantShown = merchantOpen
	if not f then
		f = NewWindow("YouAreNotPreparedVendorList", "vendor", VendorClick)
		f:SetScript("OnHide", function() StopVendor() end)
	end
	f.title:SetText(title and L.VENDOR:format(title) or merchantOpen and L.THIS_VENDOR or L.VENDORS)
	Fill(f, entries)
	local miss, all = 0, 0
	for _, e in ipairs(entries) do
		if not e.grey then
			all = all + 1
			if e.miss then miss = miss + 1 end
		end
	end
	local ok, tip = not run and merchantOpen and not ns.InCombat(), not merchantOpen and L.TALK or nil
	SetButton(f.missing, miss, ok, tip)
	SetButton(f.all, all, ok, tip)
	if run then
		local b = run.all and f.all or f.missing
		b:SetText(L.STOP)
		b:SetEnabled(true)
		ButtonLeave(b)
	end
	Place(f, merchantOpen and MerchantFrame)
	f:Show()
end

-- Auction house

function CanBuy()
	local f = AuctionHouseFrame
	if not (ah.open and f and f:IsShown()) or ah.purchase or ns.InCombat() then return false end
	if f.BuyDialog and f.BuyDialog:IsShown() then return false end
	for _, which in ipairs(POPUPS) do
		if StaticPopup_Visible(which) then return false end
	end
	local ok, busy = pcall(function() return FojjiCoreNS.Auctions.Scanning() end)
	return not (ok and busy)
end

-- Percent above the last price, when that is more than the warning setting.
local function Over(s)
	local c = s.cur
	if not (s.last and c and c.qty > 0) then return nil end
	local pct = (c.total / (s.last * c.qty) - 1) * 100
	if pct > Opt().priceWarn then return math.floor(pct + 0.5) end
end

-- A slot is one item of a row with its own search state: { id, n, s }.
local function Buyable(sl)
	local c = sl.s.cur
	return sl.n > 0 and c ~= nil and c.qty > 0 and not c.big and not Over(sl.s)
end

local function Waiting(sl)
	local s = sl.s
	return ah.open and sl.n > 0 and not s.cur and ((s.tries or 0) < TRIES or ah.searching == sl.id)
end

local function Now(sl)
	local c = sl.s.cur
	return c and c.qty > 0 and c.total / c.qty or nil
end

-- What a row shows and buys. A group waits for all its searches, then takes the cheapest member that can be
-- bought, else the cheapest one listed, else the one with the lowest last price.
local function Pick(r)
	local buy, listed, low
	for _, sl in ipairs(r.slots) do
		if Waiting(sl) then return sl end
		local now, last = Now(sl), sl.s.last
		if Buyable(sl) and (not buy or now < Now(buy)) then buy = sl end
		if now and (not listed or now < Now(listed)) then listed = sl end
		if not low or last and (not low.s.last or last < low.s.last) then low = sl end
	end
	return buy or listed or low
end

local function AuctionEntry(r)
	local p = ah.purchase
	local buying = r.n > 0 and p and p.key == r.key
	local id, s = buying and p.id or r.pick.id, buying and p.s or r.pick.s
	local c = s.cur
	local e = { key = r.key, id = id, group = r.name, count = r.n, miss = r.miss, tip = {} }
	Tip(e, s.last and L.LAST:format(ns.Money(s.last)) or L.NO_LAST)
	if r.n == 0 then
		e.count, e.text, e.color = r.st.got or r.left, L.IN_MAIL, GREEN
	elseif buying then
		e.count, e.text, e.cost = p.qty, L.BUYING, p.total
	elseif c and c.qty > 0 then
		e.count, e.cost = c.qty, c.total
		local unit, v, over = c.total / c.qty, VendorPrice(id), Over(s)
		Tip(e, L.NOW:format(ns.Money(unit)))
		if v and v < unit then
			e.color = ORANGE
			Tip(e, L.VENDOR_CHEAPER:format(ns.Money(v)), ORANGE)
		end
		if over then
			e.text, e.color, e.button = L.HIGHER:format(over, ns.Money(c.total)), RED, true
			Tip(e, L.OVER:format(over), RED)
		elseif c.big then
			e.color, e.button = ORANGE, true
			Tip(e, L.BIG:format(c.qty), ORANGE)
		elseif c.qty < r.n then
			Tip(e, L.FEW:format(c.qty))
		end
	elseif c then
		e.text, e.grey = L.NONE, true
	else
		e.cost = s.last and s.last * r.n or nil
		e.unpriced = not s.last
		if ah.open then
			e.text = (s.tries or 0) >= TRIES and ah.searching ~= id and L.NO_ANSWER or L.SEARCHING
		elseif not s.last then
			e.text = L.NO_PRICE
		end
	end
	StockTip(e, id, Left(id))
	return e
end

-- Group members get their own states, so an item that is also a single item is searched for both counts.
local function Slot(t, id, n)
	local s = t[id]
	if not s then
		s = { last = ns.Prices.Get(id) or false }
		t[id] = s
	end
	if s.cur and s.cur.need ~= n then s.cur, s.tries = nil, nil end
	return { id = id, n = n, s = s }
end

local function AuctionEntries(needs)
	local m, x, y = ns.Loc.Player()
	local area = ns.Sources.Here()
	local rows, byKey, slots, out = {}, {}, {}, {}
	for _, w in ipairs(needs) do
		local st = ah.st[w.key]
		if w.left > 0 or (st and st.got) or (w.n > 0 and Kind(w, m, x, y, area) == "ah") then
			local r = { key = w.key, name = w.name, n = w.n, left = w.left, short = w.short, miss = w.miss, slots = {} }
			if w.items then
				st = st or { m = {} }
				ah.st[w.key] = st
				for i, id in ipairs(AuctionIds(w, m, x, y, area)) do r.slots[i] = Slot(st.m, id, w.n) end
			else
				r.slots[1] = Slot(ah.st, w.id, w.n)
				st = r.slots[1].s
			end
			r.st = st
			for _, sl in ipairs(r.slots) do
				local list = slots[sl.id] or {}
				slots[sl.id] = list
				list[#list + 1] = sl
			end
			rows[#rows + 1] = r
			byKey[w.key] = r
		end
	end
	ah.rows, ah.byKey, ah.slots = rows, byKey, slots
	for i, r in ipairs(rows) do
		r.pick = Pick(r)
		out[i] = AuctionEntry(r)
	end
	return out
end

local function Search()
	if ah.searching or not CanBuy() or not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
	for _, r in ipairs(ah.rows) do
		for _, sl in ipairs(r.slots) do
			local s, id = sl.s, sl.id
			if sl.n > 0 and not s.cur and (s.tries or 0) < TRIES then
				s.tries = (s.tries or 0) + 1
				ah.searching = id
				C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(id), SORTS, false)
				C_Timer.After(SEARCH_WAIT, function()
					if ah.searching == id then
						ah.searching = nil
						Later()
					end
				end)
				Later()
				return
			end
		end
	end
end

local function Found(id)
	if ah.searching == id then ah.searching = nil end
	Later()
end

local function Book(p)
	local st, b = ah.st[p.key], bought[p.id]
	if st then st.got = (st.got or 0) + p.qty end
	if b then
		b.n = b.n + p.qty
	else
		bought[p.id] = { n = p.qty, mail = p.mail }
	end
	sellers = nil
end

local function Finish(p, got)
	if ah.purchase ~= p then return end
	ah.purchase = nil
	p.s.cur, p.s.tries = nil, nil
	if got then Book(p) end
	Later()
end

local function Cancel()
	ah.sending = true
	C_AuctionHouse.CancelCommoditiesPurchase()
	ah.sending = false
end

local function Drop(p, quoted)
	Cancel()
	Finish(p)
	if quoted then p.s.cur = { commodity = true, qty = p.qty, total = quoted, need = p.need } end
end

local function Sent(p)
	p.sent = true
	C_Timer.After(RESULT_WAIT, function()
		if ah.purchase == p then
			ns.Print(L.NO_RESULT)
			Finish(p, true)
		end
	end)
end

local function Confirm(p)
	Sent(p)
	ah.sending = true
	C_AuctionHouse.ConfirmCommoditiesPurchase(p.id, p.qty)
	ah.sending = false
end

-- Called from a click only: the auction house needs one per purchase.
local function Buy(r, forced)
	local sl = r.pick
	local c = sl.s.cur
	if not (sl.n > 0 and c and c.qty > 0) or not CanBuy() then return end
	if c.total > Cash() then return ns.Print(L.NO_MONEY) end
	local p = { key = r.key, id = sl.id, s = sl.s, qty = c.qty, total = c.total, need = sl.n, commodity = c.commodity,
		auction = c.auction, forced = forced, mail = ns.Stock.Mail(sl.id) }
	ah.purchase = p
	if p.commodity then
		ah.sending = true
		C_AuctionHouse.StartCommoditiesPurchase(p.id, p.qty)
		ah.sending = false
		C_Timer.After(QUOTE_WAIT, function()
			if ah.purchase == p and not p.sent then Drop(p) end
		end)
	else
		p.ok = true
		Sent(p)
		C_AuctionHouse.PlaceBid(p.auction, p.total)
	end
	Later()
end

function BuyRow(key)
	local r = ah.byKey[key]
	if r then Buy(r, true) end
end

local function AuctionClick(b)
	for _, r in ipairs(ah.rows) do
		if (b.all or r.miss) and Buyable(r.pick) then return Buy(r) end
	end
end

local function AuctionButtons()
	local f = wins.ah
	if not (f and f:IsShown()) then return end
	local ok = CanBuy()
	f.missing:SetEnabled(ok and f.missing.n > 0)
	f.all:SetEnabled(ok and f.all.n > 0)
	f.box:ForEachFrame(function(row)
		if row.buy then row.buy:SetEnabled(ok) end
	end)
end

local function RefreshAuction()
	local f = wins.ah
	local entries, miss, all, any = {}, 0, 0, false
	if Opt().buyAuction and (ah.open or ah.near) and not dismissed.ah then
		entries = AuctionEntries(Needs())
		for _, r in ipairs(ah.rows) do
			any = any or r.short
			if Buyable(r.pick) then
				all = all + 1
				if r.miss then miss = miss + 1 end
			end
		end
	end
	if not (any or (ah.open and #entries > 0 and f and f:IsShown())) then
		ah.rows, ah.byKey, ah.slots = {}, {}, {}
		if f then f:Hide() end
		return
	end
	f = f or NewWindow("YouAreNotPreparedAuctionList", "ah", AuctionClick)
	f.title:SetText(L.AUCTION)
	Fill(f, entries)
	local ok, tip = CanBuy(), ah.open and L.PER_CLICK or L.OPEN_AH
	SetButton(f.missing, miss, ok, tip)
	SetButton(f.all, all, ok, tip)
	Place(f, ah.open and AuctionHouseFrame, wins.vendor)
	f:Show()
	if ah.open then Search() end
end

local function Refresh()
	RefreshVendor()
	RefreshAuction()
end

function Later()
	if pending then return end
	pending = true
	C_Timer.After(0, function()
		pending = false
		Refresh()
	end)
end

local function Tick()
	if ns.InCombat() then return end
	local o = Opt()
	local m, x, y, area = Where()
	if area ~= here then sellers = nil end
	local found, keys, new = nil, {}, false
	if m and o.buyVendor then
		local s = Sellers(m, x, y, area)
		for _, p in ipairs(ns.Sources.Near("vendor", m, x, y, o.range)) do
			if s[p.npc] and s[p.npc].short and not (found and found[p.npc] ~= nil) then
				found = found or {}
				found[p.npc] = p.name or false
				keys[#keys + 1] = p.npc
				new = new or not (nearVendors and nearVendors[p.npc] ~= nil)
			end
		end
	end
	table.sort(keys)
	local key = table.concat(keys, ",")
	local near = m ~= nil and o.buyAuction and ns.Sources.Near("ah", m, x, y, o.range)[1] ~= nil
	if key ~= vendorKey or near ~= ah.near or area ~= here then
		vendorKey, nearVendors, ah.near, here = key, found, near, area
		if new or not (found or merchantOpen) then dismissed.vendor = nil end
		if not (near or ah.open) then dismissed.ah, ah.st = nil, {} end
		Refresh()
	end
	if ah.open then
		local p = ah.purchase
		if p and p.ok and not p.sent and C_AuctionHouse.IsThrottledMessageSystemReady() then Confirm(p) end
		Search()
		AuctionButtons()
	end
end

local function Loaded(_, id)
	for _, f in pairs(wins) do
		if f:IsShown() and f.ids[id] then return Later() end
	end
end

local ticker
local function UpdateTicker()
	local on = Opt().buyVendor or Opt().buyAuction
	if on and not ticker then
		ticker = C_Timer.NewTicker(1, Tick)
	elseif not on and ticker then
		ticker:Cancel()
		ticker = nil
	end
end

ns.OnReady(function()
	for _, ev in ipairs({ "YANP_NEEDS_CHANGED", "YANP_STOCK_CHANGED", "YANP_SOURCES_CHANGED", "YANP_PRICES_CHANGED" }) do
		ns.On(ev, function()
			for id in pairs(bought) do Left(id) end
			sellers = nil
			Later()
		end)
	end
	ns.On("MERCHANT_UPDATE", Later)
	ns.On("GET_ITEM_INFO_RECEIVED", Loaded)
	ns.On("ITEM_DATA_LOAD_RESULT", Loaded)
	ns.On("YANP_OPTIONS_CHANGED", function()
		UpdateTicker()
		Later()
	end)

	ns.On("MERCHANT_SHOW", function()
		merchantOpen, merchantShown = true, false
		dismissed.vendor = nil
		Later()
	end)
	ns.On("MERCHANT_CLOSED", function()
		merchantOpen, merchantShown = false, false
		StopVendor()
		Later()
	end)
	ns.On("BAG_UPDATE_DELAYED", function()
		local p = run and run.pending
		if p and C_Item.GetItemCount(p.id) >= p.before + p.amount then
			run.pending = nil
			C_Timer.After(0.2, Step)
		end
		sellers = nil
		for _, f in pairs(wins) do
			if f:IsShown() then return Later() end
		end
	end)
	ns.On("UI_ERROR_MESSAGE", function() StopVendor() end)
	ns.On("PLAYER_REGEN_DISABLED", function()
		StopVendor()
		local p = ah.purchase
		if p and p.commodity and not p.sent then Drop(p) end
	end)
	ns.On("PLAYER_REGEN_ENABLED", Later)

	ns.On("AUCTION_HOUSE_SHOW", function()
		ah.open = true
		dismissed.ah = nil
		for _, st in pairs(ah.st) do
			for _, s in pairs(st.m or { st }) do s.cur, s.tries = nil, nil end
		end
		Later()
	end)
	ns.On("AUCTION_HOUSE_CLOSED", function()
		ah.open, ah.searching = false, nil
		local p = ah.purchase
		if p and p.commodity and not p.sent then Drop(p) end
		Later()
	end)
	ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
		local p = ah.purchase
		if p and p.ok and not p.sent then Confirm(p) end
		Search()
	end)
	ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, id)
		local list = ah.slots[id]
		if not list then return end
		for _, sl in ipairs(list) do
			local qty, total = 0, 0
			for i = 1, num(C_AuctionHouse.GetNumCommoditySearchResults(id)) or 0 do
				local x = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
				local q, price = x and num(x.quantity), x and num(x.unitPrice)
				if q and price then
					local take = math.min(sl.n - qty, q - (num(x.numOwnerItems) or 0))
					if take > 0 then qty, total = qty + take, total + take * price end
					if qty >= sl.n then break end
				end
			end
			sl.s.cur = { commodity = true, qty = qty, total = total, need = sl.n }
		end
		Found(id)
	end)
	ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, key)
		local id = type(key) == "table" and num(key.itemID)
		local list = id and ah.slots[id]
		if not list then return end
		for _, sl in ipairs(list) do
			local best
			for i = 1, num(C_AuctionHouse.GetNumItemSearchResults(key)) or 0 do
				local x = C_AuctionHouse.GetItemSearchResultInfo(key, i)
				local q, price, auction = x and num(x.quantity), x and num(x.buyoutAmount), x and num(x.auctionID)
				if q and q > 0 and price and auction and not x.containsOwnerItem then
					local c = { auction = auction, qty = q, total = price, big = q > sl.n, need = sl.n }
					if not best or (best.big and not c.big)
						or (best.big == c.big and (c.big and c.qty < best.qty or not c.big and price / q < best.total / best.qty)) then
						best = c
					end
				end
			end
			sl.s.cur = best or { qty = 0, total = 0, need = sl.n }
		end
		Found(id)
	end)
	ns.On("COMMODITY_PRICE_UPDATED", function(_, _, total)
		local p = ah.purchase
		if not (p and p.commodity) or p.ok then return end
		total = num(total)
		local last = p.s.last
		local limit = last and not p.forced and last * p.qty * (1 + Opt().priceWarn / 100)
		if not total or total > p.total * QUOTE_MAX or (limit and total > limit) or total > Cash() or ns.InCombat() then
			return Drop(p, total)
		end
		p.ok, p.total = true, total
		if C_AuctionHouse.IsThrottledMessageSystemReady() then Confirm(p) end
	end)
	ns.On("COMMODITY_PRICE_UNAVAILABLE", function()
		local p = ah.purchase
		if p and p.commodity and not p.sent then Drop(p) end
	end)
	ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
		local p = ah.purchase
		if p and p.commodity and p.sent then Finish(p, true) end
	end)
	ns.On("COMMODITY_PURCHASE_FAILED", function()
		local p = ah.purchase
		if p and p.commodity then Finish(p) end
	end)
	ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(_, auction)
		local p = ah.purchase
		if p and p.auction and p.auction == auction then return Finish(p, true) end
		local q = ah.recent[auction]
		if q then
			ah.recent[auction] = nil
			Book(q)
			Later()
		end
	end)
	ns.On("AUCTION_HOUSE_SHOW_ERROR", function()
		local p = ah.purchase
		if not (p and p.auction) or p.failing then return end
		p.failing = true
		C_Timer.After(ERROR_WAIT, function()
			if ah.purchase ~= p then return end
			ah.recent[p.auction] = p
			C_Timer.After(LATE, function() ah.recent[p.auction] = nil end)
			Finish(p)
		end)
	end)

	for _, name in ipairs({ "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CancelCommoditiesPurchase" }) do
		hooksecurefunc(C_AuctionHouse, name, function()
			local p = ah.purchase
			if p and p.commodity and not p.sent and not ah.sending then
				ah.purchase = nil
				Later()
			end
		end)
	end
	UpdateTicker()
end)
