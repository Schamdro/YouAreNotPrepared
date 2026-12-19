local ADDON, ns = ...
local Editor = {}
ns.Editor = Editor

local T = {
	TITLE = "You Are Not Prepared",
	PROFILES = "Profiles",
	NEW = "New",
	NEW_PROFILE = "New profile",
	CREATE = "Create",
	RENAME = "Rename",
	COPY = "Copy",
	DELETE = "Delete",
	CONFIRM = "Confirm",
	NAME_HINT = "Name, then Enter",
	EMPTY = "Create a profile to start.",
	USE_ON = "Use on",
	TALENTS = "Active with talents:",
	ALSO = "Also used by: %s",
	LIST = "List",
	BASE = "Base list",
	NEW_MODE = "New mode",
	DELETE_MODE = "Delete mode",
	ITEMS = "Items",
	ADD = "Add",
	ADD_HINT = "Item id or shift-click",
	ADD_HELP = "Type an item id or shift-click an item.",
	DROP_HINT = "Drop items here from your bags, or add them by item id or shift-click.",
	UNKNOWN = "Unknown item.",
	ITEM = "Item %d",
	REMOVE = "Remove",
	BUFFS = "Buffs",
	ADD_BUFF = "Add buff",
	NO_BUFFS = "No buffs in this list.",
	MIN = "min",
	MIN_TT = "Least time left in minutes that still counts. 0 means any.",
	SPELL = "Spell %d",
	WORLD = "World buffs",
	YOURS = "Your buffs",
	SCHEDULE = "Schedule",
	TIMEFRAME = "Timeframe",
	TIMEFRAME_TT = "The list counts only within this time, by your computer's clock. A mode still has to be turned on.",
	WEEKLY = "Every week",
	ONCE = "Once",
	FROM = "From",
	TO = "To",
	RAIDS = "Raids",
	RAID_TT = "Raids this list prepares you for. At login you are warned about raids with no list this week.",
	DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" },
	MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
		"November", "December" },
}

local FRAME_NAME = "YouAreNotPreparedEditor"
local NEW_NAME = "YouAreNotPreparedNewProfile"
local W, H = 700, 560
local COLUMN = 229
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local WEEK = { 2, 3, 4, 5, 6, 7, 1 }
local POINTS = {
	TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
	RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

local f
local sel = {}
local pending = false
local tabs, cur = {}, "items"
local sched

local function Call(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then geterrorhandler()(err) end
end

local function Font(parent, template, text)
	local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
	fs:SetJustifyH("LEFT")
	if text then fs:SetText(text) end
	return fs
end

local function Button(parent, text, w)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetText(text)
	b.label = text
	return b
end

local function EditBox(parent, w)
	local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	e:SetSize(w, 20)
	e:SetAutoFocus(false)
	return e
end

local function Placeholder(box, text)
	local fs = Font(box, "GameFontDisable", text)
	fs:SetPoint("LEFT", 2, 0)
	box:HookScript("OnTextChanged", function(self) fs:SetShown(self:GetText() == "") end)
end

local function Tip(frame, text)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(text, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function Check(parent, text, onClick, template)
	local cb = CreateFrame("CheckButton", nil, parent, template or "UICheckButtonTemplate")
	if not template then cb:SetSize(24, 24) end
	local own = cb.Text or cb.text
	if own then own:SetText("") end
	cb.label = Font(cb, "GameFontHighlight", text)
	cb.label:SetPoint("LEFT", cb, "RIGHT", template and 4 or 2, 0)
	cb:SetScript("OnClick", onClick)
	return cb
end

local function Shade(w, on)
	w:SetEnabled(on)
	if w.label then w.label:SetFontObject(on and "GameFontHighlight" or "GameFontDisable") end
end

local function Dropdown(parent, w, gen)
	local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dd:SetWidth(w)
	dd:SetupMenu(gen)
	return dd
end

local function List(pane, extent, init)
	local box = CreateFrame("Frame", nil, pane, "WowScrollBoxList")
	box:SetPoint("TOPLEFT", 4, -4)
	box:SetPoint("BOTTOMRIGHT", -20, 4)
	local bar = CreateFrame("EventFrame", nil, pane, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
	bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(extent)
	view:SetElementInitializer("Button", init)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	return box
end

local function ListArea(panel, init, hint)
	local area = CreateFrame("Frame", nil, panel)
	area:SetPoint("TOPLEFT")
	area:SetPoint("BOTTOMRIGHT", 0, 28)
	local empty = Font(area, "GameFontDisable", hint)
	empty:SetPoint("CENTER")
	empty:SetWidth(320)
	empty:SetJustifyH("CENTER")
	return List(area, 24, init), empty
end

local function Fill(box, empty, rows)
	box:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	empty:SetShown(#rows == 0)
end

local function NameBox(parent, w)
	local e = EditBox(parent, w)
	e:Hide()
	Placeholder(e, T.NAME_HINT)
	e:SetScript("OnEnterPressed", function(self)
		local name, done = strtrim(self:GetText()), self.done
		self.done = nil
		self:Hide()
		if done and name ~= "" then done(name) end
	end)
	e:SetScript("OnEscapePressed", function(self)
		self.done = nil
		self:Hide()
	end)
	e:HookScript("OnEditFocusLost", function(self)
		self.done = nil
		self:Hide()
	end)
	return e
end

local function Ask(box, text, done)
	box.done = done
	box:Show()
	box:SetText(text)
	box:SetFocus()
	box:HighlightText()
end

local function Disarm(b)
	b.armed, b.token = nil, nil
	b:SetText(b.label)
end

local function Confirm(b, key, fn)
	if b.armed == key then
		Disarm(b)
		fn()
		return
	end
	local token = {}
	b.armed, b.token = key, token
	b:SetText(T.CONFIRM)
	C_Timer.After(4, function()
		if b.token == token then Disarm(b) end
	end)
end

local function CurList()
	return ns.Profiles.GetList(sel.pid, sel.mid)
end

local function Same(a, b)
	return a ~= nil and a.id == b.id and a.pid == b.pid and a.mid == b.mid
end

local function Save(box)
	local d, row = box.editing, box:GetParent()
	box.editing = nil
	if not d then return end
	local n = tonumber(box:GetText())
	if n and row.max then n = math.min(n, row.max) end
	if n and n ~= d.value then
		C_Timer.After(0, function() row.set(d, n) end)
	else
		box:SetText(tostring(d.value))
	end
end

local function RemoveEnter(b)
	GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
	GameTooltip:SetText(T.REMOVE)
	GameTooltip:Show()
end

local function RowBase(row, set, remove, letters, max)
	row.set, row.max = set, max
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(18, 18)
	row.icon:SetPoint("LEFT", 4, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	row.del = CreateFrame("Button", nil, row, "UIPanelCloseButton")
	row.del:SetSize(22, 22)
	row.del:SetPoint("RIGHT", -2, 0)
	row.del:SetScript("OnClick", remove)
	row.del:SetScript("OnEnter", RemoveEnter)
	row.del:SetScript("OnLeave", GameTooltip_Hide)

	row.num = EditBox(row, 36)
	row.num:SetNumeric(true)
	row.num:SetMaxLetters(letters)
	row.num:SetJustifyH("CENTER")
	row.num:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	row.num:SetScript("OnEscapePressed", function(self)
		self:SetText(tostring(self:GetParent().data.value))
		self:ClearFocus()
	end)
	row.num:HookScript("OnEditFocusGained", function(self) self.editing = self:GetParent().data end)
	row.num:HookScript("OnEditFocusLost", Save)

	row.name = Font(row, "GameFontHighlight")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.name:SetPoint("RIGHT", row.num, "LEFT", -10, 0)
	row.name:SetWordWrap(false)

	row:SetHighlightTexture(HIGHLIGHT, "ADD")
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function Bind(row, e)
	local box = row.num
	local editing = box:HasFocus() and Same(box.editing, e)
	if box:HasFocus() and not editing then
		box.editing = nil
		box:ClearFocus()
	end
	row.data = e
	if not editing then box:SetText(tostring(e.value)) end
end

local function AddItem(id)
	if not sel.pid then return end
	if not C_Item.GetItemInfoInstant(id) then
		ns.Print(T.UNKNOWN)
		return
	end
	local items = ns.Profiles.Items(sel.pid, sel.mid)
	if items and not items[id] then ns.Profiles.SetItem(sel.pid, sel.mid, id, 1) end
end

local function Drop()
	local kind, id = GetCursorInfo()
	if kind ~= "item" or type(id) ~= "number" then return end
	ClearCursor()
	AddItem(id)
end

local function AddFromBox()
	local box = f.addBox
	local text = box:GetText()
	local id = tonumber(text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$"))
	if not id then
		ns.Print(T.ADD_HELP)
		return
	end
	box:SetText("")
	box:ClearFocus()
	AddItem(id)
end

local function OnInsertLink(text)
	if f and f.addBox:HasFocus() and type(text) == "string" and text:find("item:", 1, true) then
		f.addBox:SetText(text)
	end
end

local function ByName(a, b)
	if (a.name ~= nil) ~= (b.name ~= nil) then return a.name ~= nil end
	if a.name and a.name ~= b.name then return a.name < b.name end
	return a.id < b.id
end

local function ItemData()
	local out = {}
	for id, count in pairs(ns.Profiles.Items(sel.pid, sel.mid) or {}) do
		local name, _, quality = C_Item.GetItemInfo(id)
		if not name then C_Item.RequestLoadItemDataByID(id) end
		out[#out + 1] = { id = id, value = count, pid = sel.pid, mid = sel.mid, name = name, quality = quality }
	end
	table.sort(out, ByName)
	return out
end

local function SetItemCount(d, n)
	ns.Profiles.SetItem(d.pid, d.mid, d.id, n)
end

local function RemoveItem(b)
	local d = b:GetParent().data
	ns.Profiles.SetItem(d.pid, d.mid, d.id, 0)
end

local function ItemEnter(row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(row.data.id)
	GameTooltip:Show()
end

local function ItemClick(row)
	if GetCursorInfo() == "item" then
		Drop()
	elseif IsModifiedClick() then
		local _, link = C_Item.GetItemInfo(row.data.id)
		if link then HandleModifiedItemClick(link) end
	end
end

local function ItemRow(row, e)
	if not row.icon then
		RowBase(row, SetItemCount, RemoveItem, 4)
		row.num:SetPoint("RIGHT", row.del, "LEFT", -6, 0)
		row:SetScript("OnEnter", ItemEnter)
		row:SetScript("OnClick", ItemClick)
		row:SetScript("OnReceiveDrag", Drop)
	end
	Bind(row, e)
	row.icon:SetTexture(C_Item.GetItemIconByID(e.id) or QUESTION)
	row.name:SetText(e.name or T.ITEM:format(e.id))
	local c = e.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[e.quality]
	if c then
		row.name:SetTextColor(c.r, c.g, c.b)
	else
		row.name:SetTextColor(1, 1, 1)
	end
end

local function BuildItems(p)
	f.items, f.itemsEmpty = ListArea(p, ItemRow, T.DROP_HINT)
	f.items:SetScript("OnReceiveDrag", Drop)
	p:EnableMouse(true)
	p:SetScript("OnReceiveDrag", Drop)
	p:SetScript("OnMouseUp", Drop)

	f.addBox = EditBox(p, 220)
	f.addBox:SetPoint("BOTTOMLEFT", 8, 2)
	Placeholder(f.addBox, T.ADD_HINT)
	f.addBox:SetScript("OnEnterPressed", AddFromBox)
	f.addBox:SetScript("OnReceiveDrag", Drop)

	local add = Button(p, T.ADD, 70)
	add:SetPoint("LEFT", f.addBox, "RIGHT", 6, 0)
	add:SetScript("OnClick", AddFromBox)
end

local function RefreshItems()
	Fill(f.items, f.itemsEmpty, ItemData())
end

local function BuffName(key)
	local b = ns.BuffData.buffs[key]
	return b and b.name or C_Spell.GetSpellName(key) or T.SPELL:format(key)
end

local function BuffRows()
	local out = {}
	for key, minutes in pairs(CurList().buffs) do
		out[#out + 1] = { id = key, value = minutes, pid = sel.pid, mid = sel.mid, name = BuffName(key) }
	end
	table.sort(out, ByName)
	return out
end

local function SetBuffMinutes(d, n)
	ns.Profiles.SetBuff(d.pid, d.mid, d.id, n)
end

local function RemoveBuff(b)
	local d = b:GetParent().data
	ns.Profiles.SetBuff(d.pid, d.mid, d.id, nil)
end

local function BuffEnter(row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetSpellByID(row.data.id)
	GameTooltip:Show()
end

local function BuffRow(row, e)
	if not row.icon then
		RowBase(row, SetBuffMinutes, RemoveBuff, 3, 240)
		row.unit = Font(row, "GameFontHighlightSmall", T.MIN)
		row.unit:SetPoint("RIGHT", row.del, "LEFT", -4, 0)
		row.num:SetPoint("RIGHT", row.unit, "LEFT", -6, 0)
		Tip(row.num, T.MIN_TT)
		row:SetScript("OnEnter", BuffEnter)
	end
	Bind(row, e)
	row.icon:SetTexture(C_Spell.GetSpellTexture(e.id) or QUESTION)
	row.name:SetText(e.name)
end

local function HasBuff(key)
	local l = CurList()
	return l ~= nil and l.buffs[key] ~= nil
end

local function ToggleBuff(key)
	ns.Profiles.SetBuff(sel.pid, sel.mid, key, not HasBuff(key) and 0 or nil)
end

local function AddBuffs(desc, list)
	table.sort(list, ByName)
	for _, e in ipairs(list) do
		desc:CreateCheckbox(("|T%s:16|t %s"):format(e.icon or QUESTION, e.name), HasBuff, ToggleBuff, e.id)
	end
end

local function BuffMenu(owner)
	local lists, classes, own = { world = {} }, {}, ns.char.class
	for key, b in pairs(ns.BuffData.buffs) do
		local group = b.world and "world" or (not b.self or b.class == own) and b.class
		if group then
			if not lists[group] then
				lists[group] = {}
				classes[#classes + 1] = { id = group, name = LOCALIZED_CLASS_NAMES_MALE[group] or group }
			end
			table.insert(lists[group], { id = key, name = b.name, icon = C_Spell.GetSpellTexture(key) })
		end
	end
	table.sort(classes, ByName)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		AddBuffs(root:CreateButton(T.WORLD), lists.world)
		root:CreateDivider()
		for _, c in ipairs(classes) do
			local color = RAID_CLASS_COLORS[c.id]
			AddBuffs(root:CreateButton(color and color:WrapTextInColorCode(c.name) or c.name), lists[c.id])
		end
		root:CreateDivider()
		local mine, list = root:CreateButton(T.YOURS), {}
		for _, b in ipairs(ns.Buffs.Current()) do list[#list + 1] = { id = b.key, name = b.name, icon = b.icon } end
		mine:SetScrollMode(400)
		AddBuffs(mine, list)
		if #list == 0 then mine:SetEnabled(false) end
	end)
end

local function BuildBuffs(p)
	f.buffs, f.buffsEmpty = ListArea(p, BuffRow, T.NO_BUFFS)
	f.addBuff = Button(p, T.ADD_BUFF, 110)
	f.addBuff:SetPoint("BOTTOMLEFT", 4, 2)
	f.addBuff:SetScript("OnClick", BuffMenu)
end

local function RefreshBuffs()
	Fill(f.buffs, f.buffsEmpty, BuffRows())
end

local function LoadTime(t)
	t = t and CopyTable(t) or {}
	local now = date("*t")
	t.on = t.on == true
	t.kind = t.kind == "once" and "once" or "weekly"
	t.days = t.days or {}
	t.date = t.date or { y = now.year, m = now.month, d = now.day }
	t.from, t.to = t.from or 0, t.to or 0
	return t
end

local function SaveTime()
	ns.Profiles.SetTime(sel.pid, sel.mid, sched)
end

local function DaysIn(y, m)
	if m == 2 then return (y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) and 29 or 28 end
	return (m == 4 or m == 6 or m == 9 or m == 11) and 30 or 31
end

local function TimeframeClick(self)
	sched.on = self:GetChecked()
	SaveTime()
end

local function KindClick(self)
	sched.kind = self.kind
	SaveTime()
end

local function DayClick(self)
	sched.days[self.wday] = self:GetChecked() or nil
	SaveTime()
end

local function DateIs(v)
	return sched.date[v.part] == v.n
end

local function DateSet(v)
	local d = sched.date
	d[v.part] = v.n
	d.d = math.min(d.d, DaysIn(d.y, d.m))
	SaveTime()
end

local function DayMenu(_, root)
	root:SetScrollMode(300)
	for n = 1, DaysIn(sched.date.y, sched.date.m) do root:CreateRadio(tostring(n), DateIs, DateSet, { part = "d", n = n }) end
end

local function MonthMenu(_, root)
	for n = 1, 12 do root:CreateRadio(T.MONTHS[n], DateIs, DateSet, { part = "m", n = n }) end
end

local function YearMenu(_, root)
	local y, now = sched.date.y, date("*t").year
	for n = math.min(y, now), math.max(y, now + 1) do root:CreateRadio(tostring(n), DateIs, DateSet, { part = "y", n = n }) end
end

local function TimeIs(v)
	local m = sched[v.field]
	return (v.hour and math.floor(m / 60) or m % 60) == v.n
end

local function TimeSet(v)
	local m = sched[v.field]
	sched[v.field] = v.hour and v.n * 60 + m % 60 or m - m % 60 + v.n
	SaveTime()
end

local function TimeDropdown(parent, field, hour)
	return Dropdown(parent, 52, function(_, root)
		if hour then root:SetScrollMode(300) end
		for n = 0, hour and 23 or 55, hour and 1 or 5 do
			root:CreateRadio(("%02d"):format(n), TimeIs, TimeSet, { field = field, hour = hour, n = n })
		end
	end)
end

local function RaidClick(self)
	ns.Profiles.SetRaid(sel.pid, sel.mid, self.id, self:GetChecked())
end

local function BuildSchedule(p)
	sched = LoadTime()
	f.schedule = p
	p.on = Check(p, T.TIMEFRAME, TimeframeClick)
	p.on:SetPoint("TOPLEFT", 4, -4)
	Tip(p.on, T.TIMEFRAME_TT)

	p.weekly = Check(p, T.WEEKLY, KindClick, "UIRadioButtonTemplate")
	p.weekly:SetPoint("TOPLEFT", 10, -38)
	p.weekly.kind = "weekly"
	p.days = {}
	for i, wday in ipairs(WEEK) do
		local cb = Check(p, T.DAYS[wday], DayClick)
		cb.wday = wday
		if i == 1 then
			cb:SetPoint("TOPLEFT", 24, -56)
		else
			cb:SetPoint("LEFT", p.days[i - 1].label, "RIGHT", 6, 0)
		end
		p.days[i] = cb
	end

	p.once = Check(p, T.ONCE, KindClick, "UIRadioButtonTemplate")
	p.once:SetPoint("TOPLEFT", 10, -96)
	p.once.kind = "once"
	p.date = { Dropdown(p, 52, DayMenu), Dropdown(p, 110, MonthMenu), Dropdown(p, 70, YearMenu) }
	p.date[1]:SetPoint("LEFT", p.once.label, "RIGHT", 12, 0)
	p.date[2]:SetPoint("LEFT", p.date[1], "RIGHT", 4, 0)
	p.date[3]:SetPoint("LEFT", p.date[2], "RIGHT", 4, 0)

	local from, to = Font(p, "GameFontHighlight", T.FROM), Font(p, "GameFontHighlight", T.TO)
	from:SetPoint("TOPLEFT", 14, -136)
	p.times = { TimeDropdown(p, "from", true), TimeDropdown(p, "from"), TimeDropdown(p, "to", true), TimeDropdown(p, "to") }
	p.times[1]:SetPoint("LEFT", from, "RIGHT", 8, 0)
	p.times[2]:SetPoint("LEFT", p.times[1], "RIGHT", 5, 0)
	to:SetPoint("LEFT", p.times[2], "RIGHT", 16, 0)
	p.times[3]:SetPoint("LEFT", to, "RIGHT", 8, 0)
	p.times[4]:SetPoint("LEFT", p.times[3], "RIGHT", 5, 0)
	p.times[1].label, p.times[3].label = from, to

	Font(p, "GameFontNormal", T.RAIDS):SetPoint("TOPLEFT", 4, -172)
	p.raids = {}
end

local function RefreshRaids(p, l)
	local list = ns.Raids.List()
	for i, r in ipairs(list) do
		local cb = p.raids[i]
		if not cb then
			cb = Check(p, nil, RaidClick)
			cb:SetPoint("TOPLEFT", 4 + (i - 1) % 2 * COLUMN, -190 - math.floor((i - 1) / 2) * 24)
			Tip(cb, T.RAID_TT)
			p.raids[i] = cb
		end
		cb.id = r.id
		cb.label:SetText(r.name)
		cb:SetChecked(l.raids[r.id] == true)
		cb:Show()
	end
	for i = #list + 1, #p.raids do p.raids[i]:Hide() end
end

local function RefreshSchedule(p)
	local l = CurList()
	sched = LoadTime(l.time)
	local on, weekly = sched.on, sched.kind == "weekly"
	p.on:SetChecked(on)
	p.weekly:SetChecked(weekly)
	p.once:SetChecked(not weekly)
	Shade(p.weekly, on)
	Shade(p.once, on)
	for _, cb in ipairs(p.days) do
		cb:SetChecked(sched.days[cb.wday] == true)
		Shade(cb, on and weekly)
	end
	for _, dd in ipairs(p.date) do
		dd:GenerateMenu()
		Shade(dd, on and not weekly)
	end
	for _, dd in ipairs(p.times) do
		dd:GenerateMenu()
		Shade(dd, on)
	end
	RefreshRaids(p, l)
end

function Editor.Select(pid)
	sel.pid, sel.mid = pid, nil
	Disarm(f.delete)
	Disarm(f.delMode)
	Editor.Refresh()
end

local function ProfileRow(row, e)
	if not row.text then
		row.sel = row:CreateTexture(nil, "BACKGROUND")
		row.sel:SetAllPoints()
		row.sel:SetTexture(HIGHLIGHT)
		row.sel:SetBlendMode("ADD")
		row.text = Font(row, "GameFontHighlight")
		row.text:SetPoint("LEFT", 6, 0)
		row.text:SetPoint("RIGHT", -4, 0)
		row.text:SetWordWrap(false)
		row:SetHighlightTexture(HIGHLIGHT, "ADD")
		row:SetScript("OnClick", function(self) Editor.Select(self.data.id) end)
	end
	row.data = e
	row.text:SetText(e.name)
	row.sel:SetShown(e.id == sel.pid)
end

local function Chars()
	local out = {}
	for key, c in pairs(ns.db.chars) do out[#out + 1] = { key = key, name = c.name or key } end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

local function CharSelected(key) return key == sel.char end
local function CharSet(key)
	sel.char = key
	Editor.Refresh()
end

local function ListSelected(v) return v == (sel.mid or 0) end
local function ListSet(v)
	sel.mid = v ~= 0 and v or nil
	Disarm(f.delMode)
	Editor.Refresh()
end

local function TalentClick(self)
	if not ns.Profiles.Assign(sel.char, sel.pid, self.group, self:GetChecked()) then Editor.Refresh() end
end

local function RefreshUse()
	local P = ns.Profiles
	local a = P.Assigned(sel.char)[sel.pid] or {}
	for g, cb in ipairs(f.checks) do cb:SetChecked(a[g] == true) end
	local names = {}
	for key, c in pairs(ns.db.chars) do
		local o = key ~= sel.char and P.Assigned(key)[sel.pid]
		if o and (o[1] or o[2]) then names[#names + 1] = c.name or key end
	end
	table.sort(names)
	f.also:SetText(#names > 0 and T.ALSO:format(table.concat(names, ", ")) or "")
end

local function SyncTabs()
	for _, t in ipairs(tabs) do
		if t.key == cur then
			PanelTemplates_SelectTab(t.button)
		else
			PanelTemplates_DeselectTab(t.button)
		end
		t.panel:SetShown(t.key == cur)
	end
end

local function TabClick(self)
	PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
	cur = self.key
	SyncTabs()
	Editor.Refresh()
end

local function MakeTab(t)
	local b = CreateFrame("Button", nil, f.right, "PanelTopTabButtonTemplate")
	b:SetText(t.label)
	PanelTemplates_TabResize(b, 15, nil, 70)
	b.key = t.key
	b:SetScript("OnClick", TabClick)
	if f.lastTab then
		b:SetPoint("LEFT", f.lastTab, "RIGHT", 2, 0)
	else
		b:SetPoint("BOTTOMLEFT", f.body, "TOPLEFT", 8, 0)
	end
	f.lastTab = b
	t.button = b
	t.panel = CreateFrame("Frame", nil, f.body)
	t.panel:SetPoint("TOPLEFT", 4, -4)
	t.panel:SetPoint("BOTTOMRIGHT", -4, 4)
	t.panel:Hide()
	Call(t.build, t.panel)
end

function Editor.AddTab(key, label, build, refresh)
	local t = { key = key, label = label, build = build, refresh = refresh }
	tabs[#tabs + 1] = t
	if f then
		MakeTab(t)
		SyncTabs()
	end
end

function Editor.Refresh()
	if not f or not f:IsShown() then return end
	local P = ns.Profiles
	local list = P.List()
	if sel.pid and not P.Get(sel.pid) then sel.pid = nil end
	if not sel.pid and list[1] then sel.pid, sel.mid = list[1].id, nil end
	if not ns.db.chars[sel.char] then sel.char = ns.charKey end
	f.profiles:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)

	local has = sel.pid ~= nil
	f.rename:SetEnabled(has)
	f.copy:SetEnabled(has)
	f.delete:SetEnabled(has)
	f.right:SetShown(has)
	f.empty:SetShown(not has)
	if not has then return end

	if sel.mid and not P.GetList(sel.pid, sel.mid) then sel.mid = nil end
	f.charDD:GenerateMenu()
	f.listDD:GenerateMenu()
	RefreshUse()
	f.renameMode:SetEnabled(sel.mid ~= nil)
	f.delMode:SetEnabled(sel.mid ~= nil)
	for _, t in ipairs(tabs) do
		if t.key == cur and t.refresh then Call(t.refresh, t.panel, sel) end
	end
end

local function Place()
	local s = ns.db.options.editor
	f:ClearAllPoints()
	if POINTS[s.p] and POINTS[s.rp] and type(s.x) == "number" and type(s.y) == "number" then
		f:SetPoint(s.p, UIParent, s.rp, s.x, s.y)
	else
		f:SetPoint("CENTER")
	end
end

local function SavePlace(self)
	self:StopMovingOrSizing()
	self:SetUserPlaced(false)
	local p, _, rp, x, y = self:GetPoint(1)
	if not (POINTS[p] and POINTS[rp]) then return end
	local s = ns.db.options.editor
	s.p, s.rp, s.x, s.y = p, rp, math.floor(x + 0.5), math.floor(y + 0.5)
end

local function ModeName(pid, mid)
	for _, m in ipairs(ns.Profiles.Modes(pid)) do
		if m.id == mid then return m.name end
	end
	return ""
end

local function NewDialog()
	local d = CreateFrame("Frame", NEW_NAME, f)
	d:SetFrameStrata("FULLSCREEN_DIALOG")
	d:SetSize(320, 120)
	d:SetPoint("CENTER")
	d:EnableMouse(true)
	d:Hide()
	CreateFrame("Frame", nil, d, "DialogBorderDarkTemplate")
	Font(d, "GameFontHighlight", T.NEW_PROFILE):SetPoint("TOP", 0, -20)

	local box = EditBox(d, 260)
	box:SetPoint("TOP", 0, -44)
	local create = Button(d, T.CREATE, 130)
	create:SetPoint("BOTTOMLEFT", 25, 20)
	create:SetEnabled(false)
	local cancel = Button(d, CANCEL, 130)
	cancel:SetPoint("BOTTOMRIGHT", -25, 20)

	local function Close() d:Hide() end
	local function Accept()
		local name = strtrim(box:GetText())
		if name == "" then return end
		d:Hide()
		Editor.Select(ns.Profiles.Create(name))
	end
	create:SetScript("OnClick", Accept)
	cancel:SetScript("OnClick", Close)
	box:SetScript("OnEnterPressed", Accept)
	box:SetScript("OnEscapePressed", Close)
	box:SetScript("OnTextChanged", function(self) create:SetEnabled(strtrim(self:GetText()) ~= "") end)
	d:SetScript("OnShow", function()
		box:SetText("")
		box:SetFocus()
	end)
	f:HookScript("OnHide", Close)
	tinsert(UISpecialFrames, NEW_NAME)
	return d
end

local function BuildLeft()
	local title = Font(f, "GameFontNormal", T.PROFILES)
	title:SetPoint("TOPLEFT", 16, -34)

	local pane = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
	pane:SetPoint("TOPLEFT", 10, -52)
	pane:SetSize(200, H - 52 - 86)
	f.profiles = List(pane, 20, ProfileRow)

	f.profileName = NameBox(f, 186)
	f.profileName:SetPoint("BOTTOMLEFT", 18, 60)

	local dialog = NewDialog()
	local new = Button(f, T.NEW, 98)
	new:SetPoint("BOTTOMLEFT", 10, 32)
	new:SetScript("OnClick", function() dialog:Show() end)

	f.rename = Button(f, T.RENAME, 98)
	f.rename:SetPoint("LEFT", new, "RIGHT", 4, 0)
	f.rename:SetScript("OnClick", function()
		local pid = sel.pid
		Ask(f.profileName, ns.Profiles.Get(pid).name, function(name) ns.Profiles.Rename(pid, name) end)
	end)

	f.copy = Button(f, T.COPY, 98)
	f.copy:SetPoint("BOTTOMLEFT", 10, 8)
	f.copy:SetScript("OnClick", function()
		local pid = ns.Profiles.Copy(sel.pid)
		if pid then Editor.Select(pid) end
	end)

	f.delete = Button(f, T.DELETE, 98)
	f.delete:SetPoint("LEFT", f.copy, "RIGHT", 4, 0)
	f.delete:SetScript("OnClick", function(self)
		local pid = sel.pid
		Confirm(self, pid, function() ns.Profiles.Delete(pid) end)
	end)

	f.empty = Font(f, "GameFontDisable", T.EMPTY)
	f.empty:SetPoint("CENTER", f, "CENTER", 110, 0)
end

local function BuildRight()
	local r = CreateFrame("Frame", nil, f)
	r:SetPoint("TOPLEFT", 224, -28)
	r:SetPoint("BOTTOMRIGHT", -10, 8)
	r.tabPadding, r.minTabWidth = 15, 70
	f.right = r

	Font(r, "GameFontNormal", T.USE_ON):SetPoint("TOPLEFT", 4, -10)
	f.charDD = Dropdown(r, 200, function(_, root)
		root:SetScrollMode(400)
		for _, c in ipairs(Chars()) do root:CreateRadio(c.name, CharSelected, CharSet, c.key) end
	end)
	f.charDD:SetPoint("TOPLEFT", 70, -4)

	local talents = Font(r, "GameFontNormal", T.TALENTS)
	talents:SetPoint("TOPLEFT", 4, -40)
	f.checks = {}
	for g = 1, 2 do
		local cb = Check(r, ns.SpecName(g), TalentClick)
		cb.group = g
		if g == 1 then
			cb:SetPoint("LEFT", talents, "RIGHT", 6, 0)
		else
			cb:SetPoint("LEFT", f.checks[1].label, "RIGHT", 16, 0)
		end
		f.checks[g] = cb
	end

	f.also = Font(r, "GameFontHighlightSmall")
	f.also:SetPoint("TOPLEFT", 4, -64)
	f.also:SetWidth(W - 242)
	f.also:SetWordWrap(false)

	Font(r, "GameFontNormal", T.LIST):SetPoint("TOPLEFT", 4, -92)
	f.listDD = Dropdown(r, 200, function(_, root)
		root:SetScrollMode(400)
		root:CreateRadio(T.BASE, ListSelected, ListSet, 0)
		for _, m in ipairs(ns.Profiles.Modes(sel.pid)) do root:CreateRadio(m.name, ListSelected, ListSet, m.id) end
	end)
	f.listDD:SetPoint("TOPLEFT", 70, -86)

	f.modeName = NameBox(r, 112)
	f.modeName:SetPoint("TOPLEFT", 288, -117)

	local newMode = Button(r, T.NEW_MODE, 90)
	newMode:SetPoint("TOPLEFT", 0, -116)
	newMode:SetScript("OnClick", function()
		local pid = sel.pid
		Ask(f.modeName, "", function(name)
			local mid = ns.Profiles.CreateMode(pid, name)
			if mid and sel.pid == pid then ListSet(mid) end
		end)
	end)

	f.renameMode = Button(r, T.RENAME, 84)
	f.renameMode:SetPoint("LEFT", newMode, "RIGHT", 4, 0)
	f.renameMode:SetScript("OnClick", function()
		local pid, mid = sel.pid, sel.mid
		Ask(f.modeName, ModeName(pid, mid), function(name) ns.Profiles.RenameMode(pid, mid, name) end)
	end)

	f.delMode = Button(r, T.DELETE_MODE, 96)
	f.delMode:SetPoint("LEFT", f.renameMode, "RIGHT", 4, 0)
	f.delMode:SetScript("OnClick", function(self)
		local pid, mid = sel.pid, sel.mid
		Confirm(self, pid .. ":" .. mid, function() ns.Profiles.DeleteMode(pid, mid) end)
	end)

	f.body = CreateFrame("Frame", nil, r, "InsetFrameTemplate")
	f.body:SetPoint("TOPLEFT", 0, -176)
	f.body:SetPoint("BOTTOMRIGHT", 0, 0)
end

local function Build()
	f = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
	if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(f) end
	if f.SetTitle then
		f:SetTitle(T.TITLE)
	elseif f.TitleContainer then
		f.TitleContainer.TitleText:SetText(T.TITLE)
	end
	if f.Inset then f.Inset:Hide() end
	f:SetSize(W, H)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", SavePlace)
	f:Hide()
	tinsert(UISpecialFrames, FRAME_NAME)
	Place()

	BuildLeft()
	BuildRight()
	for _, t in ipairs(tabs) do MakeTab(t) end
	SyncTabs()

	if ChatFrameUtil and ChatFrameUtil.InsertLink then
		hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink)
	elseif ChatEdit_InsertLink then
		hooksecurefunc("ChatEdit_InsertLink", OnInsertLink)
	end
	ns.On("YANP_NEEDS_CHANGED", Editor.Refresh)
	ns.On("ITEM_DATA_LOAD_RESULT", function()
		if pending or not f:IsShown() then return end
		pending = true
		C_Timer.After(0.2, function()
			pending = false
			Editor.Refresh()
		end)
	end)
end

function Editor.Open()
	if not f then Build() end
	sel.char = ns.charKey
	f:Show()
	f:Raise()
	Editor.Refresh()
end

function Editor.Toggle()
	if f and f:IsShown() then
		f:Hide()
	else
		Editor.Open()
	end
end

Editor.AddTab("items", T.ITEMS, BuildItems, RefreshItems)
Editor.AddTab("buffs", T.BUFFS, BuildBuffs, RefreshBuffs)
Editor.AddTab("schedule", T.SCHEDULE, BuildSchedule, RefreshSchedule)
