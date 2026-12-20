local ADDON, ns = ...
local Popup = {}; ns.Popup = Popup

local ACCOUNT = ACCOUNT_BANK_PANEL_TITLE or "Account bank"
local L = {
	TITLE = "You are not prepared!",
	NOTHING = "Nothing is missing.",
	ALT_CITY = "Log onto %s in %s to buy what is missing and mail it to you.",
	ALT_MAIL = "Log onto %s to buy what is missing and mail it to you.",
	LOG_ON = "Log onto %s to get %s.",
	AND = " and ",
	MISSING = "Missing items (%d)",
	BUFFS = "Missing buffs (%d)",
	NO_SOURCE = "No known source",
	NOT_NEAR = "No nearby source (%d)",
	KIND = { vendor = "Vendor", ah = "Auction", mail = "Mailbox", bank = "Bank", account = ACCOUNT, self = "Yourself",
		capital = "Any capital city" },
	TIP = { vendor = "Vendor: %s", ah = "Auction house: %s", mail = "Mailbox: %s", npc = "From %s", drop = "Drops from %s",
		class = "Made by %s" },
	CHEAPER = { vendor = "Cheaper at a vendor: %s", ah = "Cheaper at the auction house: %s" },
	ALWAYS = { vendor = "Always buy from vendor", ah = "Always buy auction" },
	STOCK = { "In your mailbox: %d", "In your bank: %d", "In the " .. ACCOUNT .. ": %d", "On other characters: %d" },
	PLACES = { "bags %d", "bank %d", "mail %d" },
	REBUY = "Rebuy: %d",
	QUEST = "Quest: %s",
	SOURCE = "Source: %s",
	LEFT = "Time left: %d min",
	NEED = "Needed: %d min",
	MINUTES = "%d/%d min",
	CLICK = "Click to show it in the profile editor.",
	RIGHT_CLICK = "Right-click to choose where to buy it.",
	TOTAL = "Total cost: %s",
	YARDS = "%d yd",
	SET = "Set waypoints",
	CLEAR = "Clear waypoints",
	LOCK = "Lock",
	DRAG = "Drag to move",
	ITEM = "Item %d",
	SAMPLE = "Sample item %d",
	SAMPLE_BUFF = "Sample buff %d",
}

local W, ROW_H, MAX_ROWS = 468, 20, 10
local NAME_W, COUNT_W, STOCK_W, SRC_W = 136, 50, 90, 126
local VOICE = { 552503, 1412178 }
local VOICE_SECONDS = 7
local POINTS = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true, TOPLEFT = true,
	TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local PLUS, MINUS = "Interface\\Buttons\\UI-PlusButton-Up", "Interface\\Buttons\\UI-MinusButton-Up"
local MARKS = {
	"|TInterface\\Minimap\\Tracking\\Mailbox:12:12|t%d",
	"|TInterface\\Minimap\\Tracking\\Banker:12:12|t%d",
	"|TInterface\\Icons\\UI_Warbands:12:12:0:0:64:64:5:59:5:59|t%d",
	"|A:socialqueuing-icon-group:12:12|a%d",
}
local PLACES = { "mail", "bank", "account" }
local WHITE, GREY, ORANGE = { r = 1, g = 1, b = 1 }, { r = 0.5, g = 0.5, b = 0.5 }, { r = 1, g = 0.5, b = 0.25 }
local GOLD = { r = 1, g = 0.82, b = 0 }

local frame, test, reason, info, lastVoice, pending
local open, openRows, openGroups = {}, {}, {}

local function Opt() return ns.db.options end

local function Voice()
	if not Opt().sound then return end
	local now = GetTime()
	if lastVoice and now - lastVoice < VOICE_SECONDS then return end
	for _, file in ipairs(VOICE) do
		local ok, played = pcall(PlaySoundFile, file, "Master")
		if ok and played then
			lastVoice = now
			return
		end
	end
end

local function ItemData(id)
	local name, link, quality = C_Item.GetItemInfo(id)
	if not name then C_Item.RequestLoadItemDataByID(id) end
	return name, link, quality
end

local function Place()
	local o = Opt().popup
	local p = POINTS[o.p] and o.p or "TOP"
	local rp = POINTS[o.rp] and o.rp or p
	local scale = tonumber(o.scale) or 1
	frame:SetScale(math.min(2, math.max(0.5, scale)))
	frame:ClearAllPoints()
	frame:SetPoint(p, UIParent, rp, tonumber(o.x) or 0, tonumber(o.y) or -160)
end

local function Movable()
	return test or not Opt().locked
end

local function OnDragStart(self)
	if Movable() then self:StartMoving() end
end

local function OnDragStop(self)
	self:StopMovingOrSizing()
	self:SetUserPlaced(false)
	local p, _, rp, x, y = self:GetPoint(1)
	local o = Opt().popup
	if POINTS[p] and POINTS[rp] and type(x) == "number" and type(y) == "number" then
		o.p, o.rp, o.x, o.y = p, rp, math.floor(x + 0.5), math.floor(y + 0.5)
	end
	Place()
end

local function Area()
	return info and info.area or ns.Sources.Here()
end

local function Color(fs, c)
	fs:SetTextColor(c.r, c.g, c.b)
end

local function ClassName(class)
	return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class
end

-- The non-zero counts, each in its own format.
local function Counts(formats, sep, ...)
	local out = {}
	for i = 1, select("#", ...) do
		local n = select(i, ...)
		if n > 0 then out[#out + 1] = formats[i]:format(n) end
	end
	return table.concat(out, sep)
end

local function Percent(c)
	return (c >= 10 and "%.0f%%" or c >= 1 and "%.1f%%" or "%.2f%%"):format(c)
end

local function SourceText(e)
	local s = e.src
	if not s then return L.NO_SOURCE, GREY end
	local k = s.kind
	if k == "class" then return s.name or ClassName(s.class), RAID_CLASS_COLORS[s.class] or WHITE end
	if k == "vendor" or k == "ah" then
		local word = L.KIND[k]
		return e.buy > 0 and word .. " " .. ns.Money(s.price * e.buy) or word, s.orange and ORANGE or WHITE
	end
	return L.KIND[k] or s.text or s.name or L.NO_SOURCE, WHITE
end

local function Where(s)
	local parts = { s.name }
	local zone = s.zone or s.map and s.x and ns.Waypoints.PlaceName(s.map, s.x, s.y)
	if zone and zone ~= s.name then parts[#parts + 1] = zone end
	if s.dist then parts[#parts + 1] = L.YARDS:format(s.dist + 0.5) end
	return table.concat(parts, ", ")
end

local function SourceTip(s)
	if s.kind == "class" then
		local class = ClassName(s.class)
		return L.TIP.class:format(s.name and ("%s (%s)"):format(s.name, class) or class)
	end
	local tip = L.TIP[s.kind]
	if not tip then return nil end
	local text = tip:format(Where(s))
	return s.chance and ("%s (%s)"):format(text, Percent(s.chance * 100)) or text
end

local function SetItem(id)
	GameTooltip:SetItemByID(id)
	if GameTooltip:NumLines() == 0 then GameTooltip:SetText(L.ITEM:format(id)) end
end

local function GroupTip(e)
	GameTooltip:SetText(e.name)
	for _, id in ipairs(e.items) do
		GameTooltip:AddDoubleLine(ItemData(id) or L.ITEM:format(id), tostring(C_Item.GetItemCount(id) or 0), 1, 1, 1, 1, 1, 1)
	end
end

local function Details(e)
	GameTooltip:AddLine(" ")
	if e.rebuy > e.need then GameTooltip:AddLine(L.REBUY:format(e.rebuy), 1, 1, 1) end
	local s = e.src
	if not s then
		GameTooltip:AddLine(L.NO_SOURCE, 0.5, 0.5, 0.5)
	else
		local text = SourceTip(s)
		if text then GameTooltip:AddLine(text, 1, 0.82, 0) end
		if s.quest then GameTooltip:AddLine(L.QUEST:format(s.quest), 1, 1, 1) end
		local o = s.other
		if o then
			GameTooltip:AddLine(L.CHEAPER[o.kind]:format(ns.Money(o.price * math.max(1, e.buy))), ORANGE.r, ORANGE.g, ORANGE.b)
			GameTooltip:AddLine(Where(o), 1, 1, 1)
		end
	end
	for i, n in ipairs({ e.mail, e.bank, e.account }) do
		if n > 0 then GameTooltip:AddLine(L.STOCK[i]:format(n), 1, 1, 1) end
	end
	for _, a in ipairs(e.alts) do
		GameTooltip:AddDoubleLine(a.name, Counts(L.PLACES, ", ", a.bags, a.bank, a.mail), 1, 1, 1, 1, 1, 1)
	end
	if s and s.pref then GameTooltip:AddLine(L.ALWAYS[s.pref], 0.1, 1, 0.1) end
end

-- Group rows open and close, sample rows do nothing.
local function ClickTip(e)
	if e.group or e.sample then return end
	if e.member then GameTooltip:AddLine(" ") end
	GameTooltip:AddLine(L.CLICK, 0.5, 0.5, 0.5)
	local s = e.src
	if s and (s.orange or s.pref) then GameTooltip:AddLine(L.RIGHT_CLICK, 0.5, 0.5, 0.5) end
end

local function BuffTip(e)
	if e.key then GameTooltip:SetSpellByID(e.key) end
	if GameTooltip:NumLines() == 0 then GameTooltip:SetText(e.name) end
	if e.sample then return end
	GameTooltip:AddLine(" ")
	if e.left then GameTooltip:AddLine(L.LEFT:format(math.floor(e.left / 60)), 1, 1, 1) end
	if e.min > 0 then GameTooltip:AddLine(L.NEED:format(e.min), 1, 1, 1) end
	GameTooltip:AddLine(L.SOURCE:format((SourceText(e))), 1, 0.82, 0)
end

local function RowEnter(row)
	local e = row.entry
	if not e or e.sub or e.opt then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if e.buff then
		BuffTip(e)
	elseif e.sample then
		GameTooltip:SetText(e.name)
	elseif e.group then
		GroupTip(e)
		Details(e)
	else
		SetItem(e.id)
		if not e.member then Details(e) end
	end
	ClickTip(e)
	GameTooltip:Show()
end

local function RowLeave(row)
	if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
end

local function OptClick(e)
	ns.Sources.SetPref(e.id, not e.checked and e.opt or nil)
	Popup.Refresh()
end

-- The profile editor at the list the row comes from; e.member is the name of the row's group.
local function ShowInEditor(e)
	local P = ns.Profiles
	if e.buff then
		local pid, mid = P.BuffListOf(e.key)
		if pid then ns.Editor.Show(pid, mid, "buffs", e.key) end
	else
		local pid, mid = P.ListOf(e.id, e.member)
		if pid then ns.Editor.Show(pid, mid, "items", e.id) end
	end
end

local function RowClick(row, button)
	local e = row.entry
	if not e or e.sub or e.sample then return end
	if button == "RightButton" then
		local s = e.src
		if s and (s.orange or s.pref) then
			openRows[e.id] = not openRows[e.id]
			Popup.Refresh()
		end
		return
	end
	if e.opt then return OptClick(e) end
	if e.group then
		openGroups[e.name] = not openGroups[e.name]
		return Popup.Refresh()
	end
	if not e.buff then
		local _, link = ItemData(e.id)
		if link and HandleModifiedItemClick(link) then return end
	end
	if IsModifiedClick() then return end
	ShowInEditor(e)
end

local function Text(row, width, justify)
	local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetWidth(width)
	fs:SetJustifyH(justify)
	fs:SetWordWrap(false)
	return fs
end

-- Items, groups and the member lines of an open group.
local function InitItem(row, e)
	local name, _, quality = e.name
	if not (e.sample or e.group) then name, _, quality = ItemData(e.id) end
	local icon = not e.sample and C_Item.GetItemIconByID(e.icon or e.id)
	row.icon:SetTexture(icon or QUESTION)
	row.icon:SetDesaturated(e.grey and true or false)
	row.name:SetText(name or L.ITEM:format(e.id))
	local c = e.group and GOLD or quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	Color(row.name, e.grey and GREY or c or WHITE)
	Color(row.count, e.grey and GREY or WHITE)
	if e.member then
		row.count:SetText(tostring(C_Item.GetItemCount(e.id) or 0))
		row.stock:SetText("")
		row.src:SetText("")
		return
	end
	if e.group then row.expand:SetTexture(openGroups[e.name] and MINUS or PLUS) end
	row.count:SetText(("%d/%d"):format(e.have or 0, e.need or 0))
	row.stock:SetText(e.sample and "" or Counts(MARKS, " ", e.mail, e.bank, e.account, e.alt))
	local text, color = SourceText(e)
	row.src:SetText(text)
	Color(row.src, e.grey and GREY or color)
end

local function InitBuff(row, e)
	row.icon:SetTexture(e.icon or QUESTION)
	row.icon:SetDesaturated(false)
	row.name:SetText(e.name)
	row.count:SetText((e.min or 0) > 0 and L.MINUTES:format(e.left and math.floor(e.left / 60) or 0, e.min) or "")
	row.stock:SetText("")
	local text, color = SourceText(e)
	row.src:SetText(text)
	Color(row.name, WHITE)
	Color(row.count, WHITE)
	Color(row.src, color)
end

local function InitRow(row, e)
	if not row.icon then
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		row.name = Text(row, NAME_W, "LEFT")
		row.count = Text(row, COUNT_W, "RIGHT")
		row.count:SetPoint("LEFT", row.name, "RIGHT", 2, 0)
		row.stock = Text(row, STOCK_W, "LEFT")
		row.stock:SetPoint("LEFT", row.count, "RIGHT", 4, 0)
		row.src = Text(row, SRC_W, "RIGHT")
		row.src:SetPoint("RIGHT", row, "RIGHT", -2, 0)
		row.expand = row:CreateTexture(nil, "ARTWORK")
		row.expand:SetSize(14, 14)
		row.expand:SetPoint("LEFT", row, "LEFT", 21, 0)
		row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
		row.check:SetSize(20, 20)
		row.check:SetPoint("LEFT", row, "LEFT", 20, 0)
		row.check:SetScript("OnClick", function(self) OptClick(self:GetParent().entry) end)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnEnter", RowEnter)
		row:SetScript("OnLeave", RowLeave)
		row:SetScript("OnClick", RowClick)
	end
	row.entry = e
	local full = not (e.sub or e.opt)
	local left = e.sub and 2 or e.opt and 44 or e.group and 38 or e.member and 42 or 22
	row:EnableMouse(not e.sub)
	row.icon:SetShown(full)
	row.icon:SetPoint("LEFT", row, "LEFT", e.member and 22 or 2, 0)
	row.count:SetShown(full)
	row.stock:SetShown(full)
	row.src:SetShown(not e.sub)
	row.check:SetShown(e.opt ~= nil)
	row.expand:SetShown(e.group == true)
	row.name:SetPoint("LEFT", row, "LEFT", left, 0)
	row.name:SetWidth(full and NAME_W + 22 - left or e.opt and NAME_W + COUNT_W or W - 80)
	if e.sub then
		row.name:SetText(e.text)
		Color(row.name, GOLD)
	elseif e.opt then
		row.check:SetChecked(e.checked)
		row.name:SetText(L.ALWAYS[e.opt])
		row.src:SetText(e.cost and ns.Money(e.cost) or "")
		Color(row.name, WHITE)
		Color(row.src, WHITE)
	elseif e.buff then
		InitBuff(row, e)
	else
		InitItem(row, e)
	end
end

local function HeaderEnter(h)
	if not h.sum then return end
	GameTooltip:SetOwner(h, "ANCHOR_RIGHT")
	GameTooltip:SetText(h.text:GetText())
	for i, n in ipairs(h.sum) do
		if n > 0 then GameTooltip:AddLine(L.STOCK[i]:format(n), 1, 1, 1) end
	end
	GameTooltip:Show()
end

local function OnWaypointsClick()
	if ns.Waypoints.Active() then
		ns.Waypoints.Stop()
	else
		ns.Waypoints.Start(ns.Profiles.Missing(), Area())
	end
end

local function EndTest()
	if not test then return end
	test = false
	if frame and frame:IsShown() then Popup.Refresh() end
end

local function OnLockClick()
	Opt().locked = true
	ns.Fire("YANP_OPTIONS_CHANGED", "locked")
	EndTest()
end

local function NewSection(f)
	local sec = {}
	local h = CreateFrame("Button", nil, f)
	h:SetSize(W - 20, 20)
	h.icon = h:CreateTexture(nil, "ARTWORK")
	h.icon:SetSize(14, 14)
	h.icon:SetPoint("LEFT", h, "LEFT", 2, 0)
	h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	h.text:SetPoint("LEFT", h.icon, "RIGHT", 6, 0)
	h.stock = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	h.stock:SetPoint("RIGHT", h, "RIGHT", -6, 0)
	h:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
	h:GetHighlightTexture():SetAllPoints(h.icon)
	h:SetScript("OnClick", function()
		open[sec] = not open[sec]
		Popup.Refresh()
	end)
	h:SetScript("OnEnter", HeaderEnter)
	h:SetScript("OnLeave", RowLeave)

	local box = CreateFrame("Frame", nil, f, "WowScrollBoxList")
	box:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -2)
	box:SetSize(W - 36, ROW_H)
	local bar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_H)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	sec.header, sec.box, sec.bar = h, box, bar
	return sec
end

local function Build()
	local f = CreateFrame("Frame", "YouAreNotPreparedPopup", UIParent, "BackdropTemplate")
	f:Hide()
	f:SetWidth(W)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", OnDragStart)
	f:SetScript("OnDragStop", OnDragStop)
	f:SetScript("OnHide", EndTest)
	f:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	f:SetBackdropColor(0.05, 0.05, 0.05, 0.9)
	tinsert(UISpecialFrames, "YouAreNotPreparedPopup")

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)

	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	f.title:SetPoint("TOP", f, "TOP", 0, -14)
	f.title:SetText(L.TITLE)

	f.context = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.context:SetPoint("TOP", f.title, "BOTTOM", 0, -6)
	f.context:SetWidth(W - 40)

	f.items, f.buffs = NewSection(f), NewSection(f)
	f.header, f.box = f.items.header, f.items.box

	f.hints = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.hints:SetWidth(W - 28)
	f.hints:SetJustifyH("LEFT")

	f.sep = f:CreateTexture(nil, "ARTWORK")
	f.sep:SetTexture("Interface\\Common\\UI-TooltipDivider-Transparent")
	f.sep:SetHeight(8)

	f.total = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")

	local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	b:SetSize(130, 22)
	b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
	b:SetScript("OnClick", OnWaypointsClick)
	f.waypoints = b

	local lock = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	lock:SetSize(80, 22)
	lock:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 10)
	lock:SetText(L.LOCK)
	lock:SetScript("OnClick", OnLockClick)
	f.lock = lock

	f.drag = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.drag:SetPoint("LEFT", lock, "RIGHT", 8, 0)
	f.drag:SetText(L.DRAG)

	frame = f
	Place()
end

-- The missing items and groups; in test mode with nothing missing all required ones, else samples.
local function Lists()
	local P = ns.Profiles
	local items, groups = P.Missing(), P.MissingGroups()
	if not test or #items > 0 or #groups > 0 then return items, groups end
	items, groups = {}, P.RequiredGroups()
	local rebuy = P.RequiredRebuy()
	for id, need in pairs(P.Required()) do
		local have = C_Item.GetItemCount(id) or 0
		items[#items + 1] = { id = id, need = need, rebuy = rebuy[id], have = have, missing = math.max(0, need - have) }
	end
	table.sort(items, function(a, b) return a.id < b.id end)
	for _, g in ipairs(groups) do
		g.have = 0
		for _, id in ipairs(g.items) do g.have = g.have + (C_Item.GetItemCount(id) or 0) end
	end
	if #items > 0 or #groups > 0 then return items, groups end
	for i = 1, 3 do
		items[i] = { sample = true, name = L.SAMPLE:format(i), need = 1, have = 0, missing = 1 }
	end
	return items, groups
end

-- Groups go in by name between the items, which keep their order.
local function Merge(items, groups)
	local out, j = {}, 1
	for _, item in ipairs(items) do
		local name = item.id and C_Item.GetItemNameByID(item.id)
		name = name and name:lower()
		while groups[j] and (not name or groups[j].name:lower() < name) do
			out[#out + 1] = groups[j]
			j = j + 1
		end
		out[#out + 1] = item
	end
	for k = j, #groups do out[#out + 1] = groups[k] end
	return out
end

-- Stock of the item, or of all members of a group added up.
local function AddStock(e)
	local St, alts = ns.Stock, {}
	e.mail, e.bank, e.account, e.alt, e.alts = 0, 0, 0, 0, {}
	for _, id in ipairs(e.items) do
		e.mail, e.bank, e.account = e.mail + St.Mail(id), e.bank + St.Bank(id), e.account + St.Account(id)
		for _, a in ipairs(St.Alts(id)) do
			local t = alts[a.name]
			if not t then
				t = { name = a.name, bags = 0, bank = 0, mail = 0 }
				alts[a.name], e.alts[#e.alts + 1] = t, t
			end
			t.bags, t.bank, t.mail = t.bags + a.bags, t.bank + a.bank, t.mail + a.mail
			e.alt = e.alt + a.bags + a.bank + a.mail
		end
	end
end

-- The first place that holds all that is still to get, else every place that holds some.
local function Places(e)
	local out = {}
	for _, k in ipairs(PLACES) do
		if e[k] > 0 then
			if e[k] >= e.rebuy - e.have then return L.KIND[k] end
			out[#out + 1] = L.KIND[k]
		end
	end
	return table.concat(out, ", ")
end

local function Entry(item, m, x, y, area)
	local e = { id = item.id, group = item.key ~= nil, name = item.name, items = item.items or { item.id },
		need = item.need or item.alarm, rebuy = item.rebuy, have = item.have, missing = item.missing, sample = item.sample }
	if e.sample then return e end
	AddStock(e)
	e.buy = math.max(0, e.rebuy - e.have - e.mail - e.bank - e.account)
	if e.group then
		e.src = ns.Sources.GroupBest(e.items, m, x, y, area)
		e.icon = e.src and e.src.id or e.items[1]
	else
		e.src = ns.Sources.Best(e.id, m, x, y, area)
	end
	-- With the buy source's price, so that Total cost shows with nothing to buy.
	local s = e.src
	if e.buy == 0 and e.mail + e.bank + e.account > 0 then
		e.src = { kind = "stock", text = Places(e), id = s and s.id, price = s and s.price }
	end
	return e
end

local function Join(names)
	if #names < 2 then return names[1] end
	return table.concat(names, ", ", 1, #names - 1) .. L.AND .. names[#names]
end

-- One line per other character that holds some of what is still to get.
local function Hints(entries)
	local items, names = {}, {}
	for _, e in ipairs(entries) do
		if not e.sample and e.buy > 0 then
			for _, a in ipairs(e.alts) do
				local t = items[a.name]
				if not t then
					t = {}
					items[a.name], names[#names + 1] = t, a.name
				end
				t[#t + 1] = e.group and e.name or ItemData(e.id) or L.ITEM:format(e.id)
			end
		end
	end
	if #names == 0 then return nil end
	table.sort(names)
	for i, name in ipairs(names) do names[i] = L.LOG_ON:format(name, Join(items[name])) end
	return table.concat(names, "\n")
end

local function InSet(e, set)
	for _, id in ipairs(e.items) do
		if set[id] then return true end
	end
	return false
end

local function Nearby(e, m, x, y)
	local S, range = ns.Sources, Opt().range
	if e.bank + e.account > 0 and S.Near("bank", m, x, y, range)[1] then return true end
	if e.mail > 0 and S.Near("mail", m, x, y, range)[1] then return true end
	for _, id in ipairs(e.items) do
		if S.HasNearby(id, m, x, y, range) then return true end
	end
	return false
end

local function Option(e, kind, m, x, y, area)
	local price = ns.Sources.PriceAt(e.id, kind, m, x, y, area)
	return { opt = kind, id = e.id, checked = e.src.pref == kind, cost = price and price * math.max(1, e.buy) }
end

local function Rows(entries, m, x, y, area)
	local first, near, far, out = {}, {}, {}, {}
	local set = info and info.near
	local split = (set or reason == "nearSource") and m
	for _, e in ipairs(entries) do
		if set and InSet(e, set) then
			first[#first + 1] = e
		elseif split and not e.sample and not Nearby(e, m, x, y) then
			e.grey = true
			far[#far + 1] = e
		else
			near[#near + 1] = e
		end
	end
	local function Add(e)
		out[#out + 1] = e
		if e.group and openGroups[e.name] then
			for _, id in ipairs(e.items) do out[#out + 1] = { member = e.name, id = id, grey = e.grey } end
		end
		local s = e.src
		if openRows[e.id] and s and (s.orange or s.pref) then
			out[#out + 1] = Option(e, "vendor", m, x, y, area)
			out[#out + 1] = Option(e, "ah", m, x, y, area)
		end
	end
	for _, e in ipairs(first) do Add(e) end
	for _, e in ipairs(near) do Add(e) end
	if #far > 0 then
		out[#out + 1] = { sub = true, text = L.NOT_NEAR:format(#far) }
		for _, e in ipairs(far) do Add(e) end
	end
	return out
end

local function BuffRows(buffs)
	local out = {}
	for i, b in ipairs(buffs) do
		out[i] = { buff = true, sample = b.sample, key = b.key, name = b.name, icon = b.icon, min = b.min, left = b.left, src = b.src }
	end
	return out
end

local function Section(sec, shown, y, title, rows)
	local h = sec.header
	h:SetShown(shown)
	if shown then
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -y)
		h.text:SetText(title)
		h.icon:SetTexture(open[sec] and MINUS or PLUS)
		y = y + 22
	end
	if not (shown and open[sec]) then
		sec.box:Hide()
		sec.bar:Hide()
		return y
	end
	local list = rows()
	local n = math.min(#list, MAX_ROWS)
	sec.box:SetHeight(n * ROW_H)
	sec.box:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
	sec.box:Show()
	sec.bar:SetShown(#list > MAX_ROWS)
	return y + n * ROW_H + 6
end

local function Context()
	local alt = info and info.alt
	if alt and Opt().otherChars then return info.city and L.ALT_CITY:format(alt, info.city) or L.ALT_MAIL:format(alt) end
	return info and info.context
end

function Popup.Refresh()
	if not frame then return end
	local items, groups = Lists()
	local buffs = ns.Buffs.Missing()
	if test and #buffs == 0 then
		buffs = {}
		for i = 1, 2 do buffs[i] = { sample = true, name = L.SAMPLE_BUFF:format(i) } end
	end
	if #items == 0 and #groups == 0 and #buffs == 0 then
		if frame:IsShown() then frame:Hide() end
		return
	end
	local f = frame
	local text = Context()
	f.context:SetText(text or "")
	f.context:SetShown(text ~= nil)
	local y = text and 42 + f.context:GetStringHeight() or 38

	local m, px, py = ns.Loc.Player()
	local area = Area()
	local entries, sum, costs, total = {}, { 0, 0, 0, 0 }, {}, 0
	for i, item in ipairs(Merge(items, groups)) do
		local e = Entry(item, m, px, py, area)
		entries[i] = e
		if not e.sample then
			sum[1], sum[2], sum[3], sum[4] = sum[1] + e.mail, sum[2] + e.bank, sum[3] + e.account, sum[4] + e.alt
			-- One purchase covers an item that an item row and a group row both buy.
			local s = e.src
			if s and s.price then
				local id = s.id or e.id
				costs[id] = math.max(costs[id] or 0, s.price * e.buy)
			end
		end
	end
	for _, c in pairs(costs) do total = total + c end
	local priced = next(costs) ~= nil
	f.header.stock:SetText(Counts(MARKS, " ", unpack(sum)))
	f.header.sum = sum[1] + sum[2] + sum[3] + sum[4] > 0 and sum or nil
	y = Section(f.items, #entries > 0, y, L.MISSING:format(#entries), function() return Rows(entries, m, px, py, area) end)
	local hints = Hints(entries)
	f.hints:SetShown(hints ~= nil)
	if hints then
		f.hints:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
		f.hints:SetText(hints)
		y = y + f.hints:GetStringHeight() + 6
	end
	local both = #entries > 0 and #buffs > 0
	f.sep:SetShown(both)
	if both then
		f.sep:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -y)
		f.sep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -y)
		y = y + 8
	end
	y = Section(f.buffs, #buffs > 0, y, L.BUFFS:format(#buffs), function() return BuffRows(buffs) end)
	f.total:SetShown(priced)
	if priced then
		f.total:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(y + 2))
		f.total:SetText(L.TOTAL:format(ns.Money(total)))
		y = y + 20
	end
	f:SetHeight(y + 42)

	local active = ns.Waypoints.Active()
	f.waypoints:SetText(active and L.CLEAR or L.SET)
	f.waypoints:SetEnabled(active or #ns.Profiles.Missing() > 0 or #ns.Profiles.MissingGroups() > 0)
	f.lock:SetShown(test)
	f.drag:SetShown(test)
	if Movable() then
		f:SetBackdropBorderColor(0.4, 0.8, 1, 1)
	else
		f:SetBackdropBorderColor(1, 0.82, 0, 1)
	end
end

local function Later()
	if pending or not (frame and frame:IsShown()) then return end
	pending = true
	C_Timer.After(0, function()
		pending = false
		if frame:IsShown() then Popup.Refresh() end
	end)
end

function Popup.Show(r, i)
	local P = ns.Profiles
	if not test and #P.Missing() == 0 and #P.MissingGroups() == 0 and #ns.Buffs.Missing() == 0 then
		if r == "manual" then ns.Print(L.NOTHING) end
		return
	end
	if not frame then Build() end
	reason, info = r, i
	local was = frame:IsShown()
	if not was then open, openRows, openGroups = { [frame.items] = true, [frame.buffs] = true }, {}, {} end
	Popup.Refresh()
	if not was then
		frame:Show()
		Voice()
	end
end

function Popup.Hide()
	if frame then frame:Hide() end
end

function Popup.IsShown()
	return frame ~= nil and frame:IsShown()
end

function Popup.Test()
	if test then
		EndTest()
		return
	end
	if not frame then Build() end
	test = true
	open = { [frame.items] = true, [frame.buffs] = true }
	if frame:IsShown() then
		Popup.Refresh()
		Voice()
	else
		reason, info, openRows, openGroups = nil, nil, {}, {}
		Popup.Refresh()
		frame:Show()
		Voice()
	end
end

ns.OnReady(function()
	for _, ev in ipairs({ "YANP_NEEDS_CHANGED", "YANP_PRICES_CHANGED", "YANP_SOURCES_CHANGED", "YANP_ROUTE_CHANGED",
		"YANP_BUFFS_CHANGED", "YANP_STOCK_CHANGED", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }) do
		ns.On(ev, Later)
	end
	ns.On("YANP_OPTIONS_CHANGED", function()
		if not frame then return end
		Place()
		if frame:IsShown() then Popup.Refresh() end
	end)
end)
