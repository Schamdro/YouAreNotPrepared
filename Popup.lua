local ADDON, ns = ...
local Popup = {}; ns.Popup = Popup

local L = {
	TITLE = "You are not prepared!",
	NOTHING = "Nothing is missing.",
	ALT_CITY = "%s is in %s.",
	ALT_SOURCE = "%s is near a source and a mailbox.",
	MISSING = "Missing items (%d)",
	VENDOR = "Vendor %s",
	AUCTION = "Auction %s",
	NO_SOURCE = "No known source",
	NOT_NEAR = "No nearby source",
	TIP_VENDOR = "Vendor: %s",
	TIP_AH = "Auction house: %s",
	YARDS = "%d yd",
	SET = "Set waypoints",
	CLEAR = "Clear waypoints",
	LOCK = "Lock",
	DRAG = "Drag to move",
	ITEM = "Item %d",
	SAMPLE = "Sample item %d",
}

local W, ROW_H, MAX_ROWS = 380, 20, 10
local NAME_W, COUNT_W, SRC_W = 146, 44, 126
local VOICE = { 552503, 1412178 }
local VOICE_SECONDS = 7
local POINTS = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true, TOPLEFT = true,
	TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local frame, expanded, test, reason, info, lastVoice, pending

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

local function SourceText(e)
	local s = e.src
	if not s then return L.NO_SOURCE end
	local total = ns.Money(s.price * math.max(1, e.missing or 0))
	return (s.kind == "ah" and L.AUCTION or L.VENDOR):format(total)
end

local function RowEnter(row)
	local e = row.entry
	if not e or e.sub then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if e.sample then
		GameTooltip:SetText(e.name)
	else
		GameTooltip:SetItemByID(e.id)
		if GameTooltip:NumLines() == 0 then GameTooltip:SetText(L.ITEM:format(e.id)) end
	end
	local s = e.src
	if s then
		local place = s.name or ""
		local zone = ns.Waypoints.PlaceName(s.map, s.x, s.y)
		if zone and zone ~= place then place = place ~= "" and place .. ", " .. zone or zone end
		if s.dist and not s.far then place = place .. ", " .. L.YARDS:format(s.dist + 0.5) end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine((s.kind == "ah" and L.TIP_AH or L.TIP_VENDOR):format(place), 1, 0.82, 0)
	elseif not e.sample then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L.NO_SOURCE, 0.5, 0.5, 0.5)
	end
	GameTooltip:Show()
end

local function RowLeave(row)
	if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
end

local function RowClick(row)
	local e = row.entry
	if not e or e.sub or e.sample then return end
	local _, link = ItemData(e.id)
	if link then HandleModifiedItemClick(link) end
end

local function InitRow(row, e)
	if not row.icon then
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
		row.name:SetWidth(NAME_W)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.count:SetPoint("LEFT", row.name, "RIGHT", 2, 0)
		row.count:SetWidth(COUNT_W)
		row.count:SetJustifyH("RIGHT")
		row.count:SetWordWrap(false)
		row.src = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.src:SetPoint("RIGHT", row, "RIGHT", -2, 0)
		row.src:SetWidth(SRC_W)
		row.src:SetJustifyH("RIGHT")
		row.src:SetWordWrap(false)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		row:RegisterForClicks("LeftButtonUp")
		row:SetScript("OnEnter", RowEnter)
		row:SetScript("OnLeave", RowLeave)
		row:SetScript("OnClick", RowClick)
	end
	row.entry = e
	row:EnableMouse(not e.sub)
	row.icon:SetShown(not e.sub)
	row.count:SetShown(not e.sub)
	row.src:SetShown(not e.sub)
	if e.sub then
		row.name:SetText(e.text)
		row.name:SetTextColor(0.5, 0.5, 0.5)
		return
	end
	local name, quality, icon, _
	if e.sample then
		name = e.name
	else
		name, _, quality = ItemData(e.id)
		icon = C_Item.GetItemIconByID(e.id)
	end
	row.icon:SetTexture(icon or QUESTION)
	row.icon:SetDesaturated(e.grey and true or false)
	row.name:SetText(name or L.ITEM:format(e.id))
	row.count:SetText(("%d/%d"):format(e.have or 0, e.need or 0))
	row.src:SetText(SourceText(e))
	if e.grey then
		row.name:SetTextColor(0.5, 0.5, 0.5)
		row.count:SetTextColor(0.5, 0.5, 0.5)
		row.src:SetTextColor(0.5, 0.5, 0.5)
		return
	end
	local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	if c then row.name:SetTextColor(c.r, c.g, c.b) else row.name:SetTextColor(1, 1, 1) end
	row.count:SetTextColor(1, 1, 1)
	if e.src then row.src:SetTextColor(1, 1, 1) else row.src:SetTextColor(0.5, 0.5, 0.5) end
end

local function OnHeaderClick()
	expanded = not expanded
	Popup.Refresh()
end

local function OnWaypointsClick()
	if ns.Waypoints.Active() then
		ns.Waypoints.Stop()
	else
		ns.Waypoints.Start(ns.Profiles.Missing())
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
	f.context:SetWordWrap(false)

	local h = CreateFrame("Button", nil, f)
	h:SetSize(W - 20, 20)
	h.icon = h:CreateTexture(nil, "ARTWORK")
	h.icon:SetSize(14, 14)
	h.icon:SetPoint("LEFT", h, "LEFT", 2, 0)
	h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	h.text:SetPoint("LEFT", h.icon, "RIGHT", 6, 0)
	h:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
	h:GetHighlightTexture():SetAllPoints(h.icon)
	h:SetScript("OnClick", OnHeaderClick)
	f.header = h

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
	f.box, f.bar = box, bar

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

local function TestList()
	local list = ns.Profiles.Missing()
	if #list > 0 then return list end
	list = {}
	for id, need in pairs(ns.Profiles.Required()) do
		local have = C_Item.GetItemCount(id) or 0
		list[#list + 1] = { id = id, need = need, have = have, missing = math.max(0, need - have) }
	end
	table.sort(list, function(a, b) return a.id < b.id end)
	if #list > 0 then return list end
	for i = 1, 3 do
		list[i] = { sample = true, name = L.SAMPLE:format(i), need = 1, have = 0, missing = 1 }
	end
	return list
end

local function Rows(list)
	local m, x, y = ns.Loc.Player()
	local first, near, far = {}, {}, {}
	local set = info and info.near
	local split = (set or reason == "nearSource") and m
	for _, item in ipairs(list) do
		local e = { id = item.id, need = item.need, have = item.have, missing = item.missing,
			sample = item.sample, name = item.name }
		if not e.sample then e.src = ns.Sources.Best(e.id, m, x, y) end
		if set and set[e.id] then
			first[#first + 1] = e
		elseif split and not e.sample and not ns.Sources.HasNearby(e.id, m, x, y, Opt().range) then
			e.grey = true
			far[#far + 1] = e
		else
			near[#near + 1] = e
		end
	end
	for _, e in ipairs(near) do first[#first + 1] = e end
	near = first
	if #far > 0 then
		near[#near + 1] = { sub = true, text = L.NOT_NEAR }
		for _, e in ipairs(far) do near[#near + 1] = e end
	end
	return near
end

function Popup.Refresh()
	if not frame then return end
	local list = test and TestList() or ns.Profiles.Missing()
	if #list == 0 then
		if frame:IsShown() then frame:Hide() end
		return
	end
	local f = frame
	local text
	if reason == "mailAltCity" and info and info.alt and info.city then
		text = L.ALT_CITY:format(info.alt, info.city)
	elseif reason == "mailAltSource" and info and info.alt then
		text = L.ALT_SOURCE:format(info.alt)
	elseif info and info.context then
		text = info.context
	end
	f.context:SetText(text or "")
	f.context:SetShown(text ~= nil)
	local top = text and 54 or 38
	f.header:ClearAllPoints()
	f.header:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -top)
	f.header.text:SetText(L.MISSING:format(#list))
	f.header.icon:SetTexture(expanded and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")

	local listH = 0
	if expanded then
		local rows = Rows(list)
		local shown = math.min(#rows, MAX_ROWS)
		listH = shown * ROW_H
		f.box:SetHeight(listH)
		f.box:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
		f.box:Show()
		f.bar:SetShown(#rows > MAX_ROWS)
	else
		f.box:Hide()
		f.bar:Hide()
	end
	f:SetHeight(top + 22 + (expanded and listH + 6 or 0) + 42)

	local active = ns.Waypoints.Active()
	f.waypoints:SetText(active and L.CLEAR or L.SET)
	f.waypoints:SetEnabled(active or #ns.Profiles.Missing() > 0)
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
	if #ns.Profiles.Missing() == 0 and not test then
		if r == "manual" then ns.Print(L.NOTHING) end
		return
	end
	if not frame then Build() end
	reason, info = r, i
	local was = frame:IsShown()
	if not was then expanded = false end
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
	if frame:IsShown() then
		Popup.Refresh()
		Voice()
	else
		reason, info, expanded = nil, nil, false
		Popup.Refresh()
		frame:Show()
		Voice()
	end
end

ns.OnReady(function()
	for _, ev in ipairs({ "YANP_NEEDS_CHANGED", "YANP_PRICES_CHANGED", "YANP_SOURCES_CHANGED",
		"YANP_ROUTE_CHANGED", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }) do
		ns.On(ev, Later)
	end
	ns.On("YANP_OPTIONS_CHANGED", function()
		if not frame then return end
		Place()
		if frame:IsShown() then Popup.Refresh() end
	end)
end)
