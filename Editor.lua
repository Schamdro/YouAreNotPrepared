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
	MODE = "Mode",
	ACTIVE = "Active",
	BASE = "Base",
	BASE_TT = "Base is always active.",
	NEW_MODE = "New mode",
	DELETE_MODE = "Delete mode",
	ITEMS = "Items",
	ADD = "Add",
	ADD_HINT = "Name, item id or shift-click",
	ADD_HELP = "Type part of a name, an item id or shift-click an item.",
	NO_ITEM = "No item found.",
	DROP_HINT = "Drop items here from your bags, or add them by name, item id or shift-click.",
	UNKNOWN = "Unknown item.",
	ITEM = "Item %d",
	REMOVE = "Remove",
	ALARM = "Alarm",
	ALARM_TT = "Warn when you have fewer than this in your bags.",
	REBUY = "Rebuy",
	REBUY_TT = "Buy up to this many at a vendor or the auction house. Never below the alarm.",
	CREATE_GROUP = "Create Group",
	NEW_GROUP = "New group",
	RENAME_GROUP = "Rename group",
	DELETE_GROUP = "Delete group",
	DELETE_ASK = "Do you want to delete the item group %s?",
	BUFFS = "Buffs",
	ADD_BUFF = "Add buff",
	BUFF_HINT = "Buff name",
	NO_BUFFS = "No buffs here.",
	MIN = "min",
	MIN_TT = "Least time left in minutes that still counts. 0 means any.",
	SPELL = "Spell %d",
	WORLD = "World buffs",
	YOURS = "Your buffs",
	SCHEDULE = "Schedule",
	TIMEFRAME = "Timeframe",
	TIMEFRAME_TT = "This mode counts only while one of its time spans is open, by your computer's clock. It still has to be turned on.",
	WEEKLY = "Every week",
	WEEKLY_TAB = "Weekly",
	ONCE = "Once",
	ADD_SPAN = "Add a time span",
	DELETE_SPAN = "Delete span",
	FROM = "From",
	TO = "To",
	RAIDS = "Raids",
	RAID_TT = "Raids this mode prepares you for. At login you are warned about raids with no mode this week.",
	DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" },
	MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
		"November", "December" },
}

local FRAME_NAME = "YouAreNotPreparedEditor"
local DIALOG_NAME = "YouAreNotPreparedNameDialog"
local CONFIRM_NAME = "YouAreNotPreparedConfirmDialog"
local W, H = 700, 560
local COLUMN = 229
local SUB_MAX = 6
local ROW = 24
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local PEN = "Interface\\FriendsFrame\\UI-FriendsFrame-Note"
local WEEK = { 2, 3, 4, 5, 6, 7, 1 }
local POINTS = {
	TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
	RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

local f
local sel = {}
local pending = false
local drag, mark
local tabs, cur = {}, "items"
local sched, spans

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

local function Colour(fs, quality)
	local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	if c then
		fs:SetTextColor(c.r, c.g, c.b)
	else
		fs:SetTextColor(1, 1, 1)
	end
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

local function ListArea(panel, init, hint, top)
	local area = CreateFrame("Frame", nil, panel)
	area:SetPoint("TOPLEFT", 0, -(top or 0))
	area:SetPoint("BOTTOMRIGHT", 0, 28)
	local empty = Font(area, "GameFontDisable", hint)
	empty:SetPoint("CENTER")
	empty:SetWidth(320)
	empty:SetJustifyH("CENTER")
	return List(area, 24, init), empty
end

-- Blizzard's search box; its list of matches opens above it.
local function SearchBox(parent, hint, find, enter, pick)
	local box = CreateFrame("EditBox", nil, parent, "YouAreNotPreparedSearchBoxTemplate")
	box:ClearAllPoints()
	box:SetPoint("BOTTOMLEFT", 8, 2)
	box:SetWidth(250)
	box.Instructions:SetText(hint)
	box.matches = {}
	box:SetScript("OnTextChanged", function(self)
		SearchBoxListMixin.OnTextChanged(self)
		find(self)
	end)
	box:HookScript("OnEditFocusGained", function(self) find(self, true) end)
	for _, b in ipairs(box:GetButtons()) do
		b:HookScript("OnEnter", enter)
		b:SetScript("OnLeave", GameTooltip_Hide)
		b:HookScript("OnClick", pick)
	end
	return box
end

local function ShowMatches(box, list, fill)
	box.matches = list
	local n = #list
	if n == 0 then
		box:HideSearchPreview()
		return
	end
	for i, b in ipairs(box:GetButtons()) do
		b.data = list[i]
		if b.data then fill(b, b.data) end
		b:SetShown(b.data ~= nil)
	end
	local c, y = box.searchPreviewContainer, n * ROW + 10
	c:ClearAllPoints()
	c:SetPoint("TOPLEFT", box, "TOPLEFT", 0, y)
	c:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, y)
	box:UpdateSearchPreview(true, true, n)
end

-- Searches again for the same text and keeps the chosen match, else row 1.
local function Refind(box, find, learn)
	local was = box.matches[box.selectedIndex]
	find(box, learn)
	local i = 1
	for k, e in ipairs(box.matches) do
		if was and e.id == was.id then i = k end
	end
	box:SetSearchPreviewSelection(i)
end

-- The row Editor.Show marked.
local function Marked(e)
	return mark ~= nil and mark.tab == cur and e.id == mark.id
end

local function Fill(box, empty, rows)
	box:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	empty:SetShown(#rows == 0)
	if not (mark and mark.scroll) then return end
	mark.scroll = nil
	-- A frame later, when a newly shown editor has its size.
	C_Timer.After(0, function()
		box:ScrollToElementDataByPredicate(Marked, ScrollBoxConstants.AlignNearest, 0, ScrollBoxConstants.NoScrollInterpolation)
	end)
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

local function Dialog(name, ok, cancel)
	local d = CreateFrame("Frame", name, f)
	d:SetFrameStrata("FULLSCREEN_DIALOG")
	d:SetSize(320, 120)
	d:SetPoint("CENTER")
	d:EnableMouse(true)
	d:Hide()
	CreateFrame("Frame", nil, d, "DialogBorderDarkTemplate")
	d.ok = Button(d, ok, 130)
	d.ok:SetPoint("BOTTOMLEFT", 25, 20)
	d.cancel = Button(d, cancel, 130)
	d.cancel:SetPoint("BOTTOMRIGHT", -25, 20)
	d.cancel:SetScript("OnClick", function() d:Hide() end)
	f:HookScript("OnHide", function() d:Hide() end)
	tinsert(UISpecialFrames, name)
	return d
end

local function NameDialog()
	local d = Dialog(DIALOG_NAME, T.CREATE, CANCEL)
	d.title = Font(d, "GameFontHighlight")
	d.title:SetPoint("TOP", 0, -20)
	local box = EditBox(d, 260)
	box:SetPoint("TOP", 0, -44)

	local function Name()
		local name = strtrim(box:GetText())
		if name ~= "" and (not d.check or d.check(name)) then return name end
	end
	local function Update() d.ok:SetEnabled(Name() ~= nil) end
	local function Accept()
		local name = Name()
		if not name then return end
		d:Hide()
		d.done(name)
	end
	d.ok:SetScript("OnClick", Accept)
	box:SetScript("OnEnterPressed", Accept)
	box:SetScript("OnEscapePressed", function() d:Hide() end)
	box:SetScript("OnTextChanged", Update)
	d:SetScript("OnShow", function()
		box:SetText(d.initial or "")
		Update()
		box:SetFocus()
	end)
	return d
end

-- check(name) can refuse a name; text fills the box.
local function Prompt(title, done, check, text, button)
	local d = f.dialog
	d:Hide()
	d.title:SetText(title)
	d.done, d.check, d.initial = done, check, text
	d.ok:SetText(button or T.CREATE)
	f.confirm:Hide()
	d:Show()
end

local function ConfirmDialog()
	local d = Dialog(CONFIRM_NAME, YES, NO)
	d.text = Font(d, "GameFontHighlight")
	d.text:SetPoint("TOP", 0, -26)
	d.text:SetWidth(280)
	d.text:SetJustifyH("CENTER")
	d.ok:SetScript("OnClick", function()
		d:Hide()
		d.yes()
	end)
	-- Escape closes only this dialog; in combat the keys cannot be held back.
	d:SetScript("OnShow", function(self)
		local free = not InCombatLockdown()
		self:EnableKeyboard(free)
		if free then self:SetPropagateKeyboardInput(true) end
	end)
	d:SetScript("OnKeyDown", function(self, key)
		if key == "ESCAPE" and not InCombatLockdown() then
			self:SetPropagateKeyboardInput(false)
			self:Hide()
		end
	end)
	return d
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

local function SubClick(b)
	PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
	b.row.sel = b.index
	Disarm(b.row.del)
	Editor.Refresh()
end

-- A row of small tabs hanging on box, with "+" after the last tab and a delete button in the box.
function Editor.SubTabs(box, addTip, delText, add, remove)
	local parent = box:GetParent()
	parent.tabPadding, parent.minTabWidth = 6, 70
	local row = { box = box, tabs = {}, sel = 1, count = 0 }
	row.plus = Button(parent, "+", 24)
	Tip(row.plus, addTip)
	row.plus:SetScript("OnClick", function()
		Disarm(row.del)
		row.sel = row.count + 1
		add()
	end)
	row.del = Button(box, delText, 96)
	row.del:SetPoint("BOTTOMRIGHT", -6, 6)
	row.del:SetScript("OnClick", function(self)
		local i = row.sel
		Confirm(self, row.key .. ":" .. i, function() remove(i) end)
	end)
	return row
end

-- One tab per word, numbered when a word repeats.
function Editor.SyncSubTabs(row, words, locked)
	local key = sel.pid .. ":" .. (sel.mid or 0)
	if row.key ~= key then
		row.key, row.sel = key, 1
		Disarm(row.del)
	end
	row.count = #words
	row.sel = math.min(row.sel, row.count)
	local parent, seen = row.box:GetParent(), {}
	for i, word in ipairs(words) do
		local b = row.tabs[i]
		if not b then
			b = CreateFrame("Button", nil, parent, "PanelTopTabButtonTemplate")
			b:SetScale(0.85)
			b.row, b.index = row, i
			b:SetScript("OnClick", SubClick)
			if i == 1 then
				b:SetPoint("BOTTOMLEFT", row.box, "TOPLEFT", 8, 0)
			else
				b:SetPoint("LEFT", row.tabs[i - 1], "RIGHT", 2, 0)
			end
			row.tabs[i] = b
		end
		seen[word] = (seen[word] or 0) + 1
		b:SetText(seen[word] > 1 and word .. " " .. seen[word] or word)
		PanelTemplates_TabResize(b, parent.tabPadding, nil, parent.minTabWidth)
		if i == row.sel then PanelTemplates_SelectTab(b) else PanelTemplates_DeselectTab(b) end
		b:Show()
	end
	for i = row.count + 1, #row.tabs do row.tabs[i]:Hide() end
	row.plus:SetPoint("LEFT", row.tabs[row.count], "RIGHT", 4, 0)
	row.plus:SetEnabled(not locked and row.count < SUB_MAX)
	row.del:SetEnabled(not locked and row.count > 1)
end

local function CurList()
	return ns.Profiles.GetList(sel.pid, sel.mid)
end

local function Same(a, b)
	return a ~= nil and a.id == b.id and a.gid == b.gid and a.pid == b.pid and a.mid == b.mid
end

local function Save(box)
	local d = box.editing
	box.editing = nil
	if not d then return end
	local n = tonumber(box:GetText())
	if n and box.max then n = math.min(n, box.max) end
	if n and n ~= d[box.key] then
		C_Timer.After(0, function() box.set(d, n) end)
	else
		box:SetText(tostring(d[box.key]))
	end
end

local function RemoveEnter(b)
	GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
	GameTooltip:SetText(b:GetParent().data.id and T.REMOVE or T.DELETE_GROUP)
	GameTooltip:Show()
end

local function NumBox(row, key, set, letters, max)
	local box = EditBox(row, 36)
	box.key, box.set, box.max = key, set, max
	box:SetNumeric(true)
	box:SetMaxLetters(letters)
	box:SetJustifyH("CENTER")
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	box:SetScript("OnEscapePressed", function(self)
		self:SetText(tostring(self:GetParent().data[self.key]))
		self:ClearFocus()
	end)
	box:HookScript("OnEditFocusGained", function(self) self.editing = self:GetParent().data end)
	box:HookScript("OnEditFocusLost", Save)
	return box
end

local function RowBase(row, set, remove, letters, max)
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

	row.num = NumBox(row, "value", set, letters, max)

	row.name = Font(row, "GameFontHighlight")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.name:SetPoint("RIGHT", row.num, "LEFT", -10, 0)
	row.name:SetWordWrap(false)

	row:SetHighlightTexture(HIGHLIGHT, "ADD")
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function BindBox(box, e)
	local editing = box:HasFocus() and Same(box.editing, e)
	if box:HasFocus() and not editing then
		box.editing = nil
		box:ClearFocus()
	end
	if not editing then box:SetText(tostring(e[box.key] or "")) end
end

local function Bind(row, e)
	row.data = e
	BindBox(row.num, e)
	if row.rebuy then BindBox(row.rebuy, e) end
end

local function AddItem(id, gid)
	if not sel.pid then return end
	if not C_Item.GetItemInfoInstant(id) then
		ns.Print(T.UNKNOWN)
		return
	end
	local P = ns.Profiles
	local items = P.Items(sel.pid, sel.mid)
	if items and not items[id] then P.SetItem(sel.pid, sel.mid, id, 1) end
	if gid then P.MoveItem(sel.pid, sel.mid, id, gid) end
end

local function CursorItem()
	local kind, id = GetCursorInfo()
	if kind ~= "item" or type(id) ~= "number" then return end
	ClearCursor()
	return id
end

local function Drop()
	local id = CursorItem()
	if id then AddItem(id) end
end

local function RowDrop(row)
	local id = CursorItem()
	if id then AddItem(id, row.data.gid) end
end

local function BoxId(text)
	return tonumber(text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$"))
end

-- An id, a link or the chosen match of a name.
local function AddFromBox()
	local box = f.addBox
	local text = box:GetText()
	local id = BoxId(text)
	if not id and box:IsTextValidForSearch(text) then
		local e = box.matches[box.selectedIndex]
		if not e then
			ns.Print(T.NO_ITEM)
			return
		end
		id = e.id
	end
	if not id then
		ns.Print(T.ADD_HELP)
		return
	end
	box:SetText("")
	box:ClearFocus()
	AddItem(id)
end

local function FillItem(b, e)
	b.Icon:SetTexture(C_Item.GetItemIconByID(e.id) or QUESTION)
	b.Name:SetText(e.label)
	Colour(b.Name, C_Item.GetItemQualityByID(e.id))
end

local function FindItems(box, learn)
	if learn then ns.Search.Learn() end
	local text = box:GetText()
	local ok = box:HasFocus() and box:IsTextValidForSearch(text) and not BoxId(text)
	ShowMatches(box, ok and ns.Search.Items(text, #box:GetButtons()) or {}, FillItem)
end

local function PickItem(b)
	f.addBox:SetText("")
	f.addBox:Close()
	AddItem(b.data.id)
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

local function ByGroup(a, b)
	local x, y = a.name:lower(), b.name:lower()
	if x ~= y then return x < y end
	return a.gid < b.gid
end

local function Entry(id, e)
	local name, _, quality = C_Item.GetItemInfo(id)
	if not name then ns.LoadItem(id) end
	e.id, e.name, e.quality, e.pid, e.mid = id, name, quality, sel.pid, sel.mid
	return e
end

local function ItemData()
	local P, pid, mid = ns.Profiles, sel.pid, sel.mid
	local heads, out, singles, grouped = {}, {}, {}, {}
	for gid, g in pairs(P.Groups(pid, mid) or {}) do
		heads[#heads + 1] = { gid = gid, name = g.name, value = g.alarm, rebuy = g.rebuy, pid = pid, mid = mid, items = g.items }
	end
	table.sort(heads, ByGroup)
	for _, h in ipairs(heads) do
		out[#out + 1] = h
		local members = {}
		for id in pairs(h.items) do
			grouped[id] = true
			members[#members + 1] = Entry(id, { gid = h.gid })
		end
		table.sort(members, ByName)
		for _, e in ipairs(members) do out[#out + 1] = e end
	end
	local rebuy = P.Rebuys(pid, mid) or {}
	for id, count in pairs(P.Items(pid, mid) or {}) do
		if not grouped[id] then singles[#singles + 1] = Entry(id, { value = count, rebuy = rebuy[id] or count }) end
	end
	table.sort(singles, ByName)
	for _, e in ipairs(singles) do out[#out + 1] = e end
	return out
end

local function SetAlarm(d, n)
	if d.id then
		ns.Profiles.SetItem(d.pid, d.mid, d.id, n)
	else
		ns.Profiles.SetGroup(d.pid, d.mid, d.gid, n)
	end
end

local function SetRebuy(d, n)
	if d.id then
		ns.Profiles.SetRebuy(d.pid, d.mid, d.id, n)
	else
		ns.Profiles.SetGroup(d.pid, d.mid, d.gid, nil, n)
	end
end

local function NameFree(pid, mid, gid)
	return function(name)
		for id, g in pairs(ns.Profiles.Groups(pid, mid) or {}) do
			if id ~= gid and g.name == name then return false end
		end
		return true
	end
end

local function NewGroup()
	local pid, mid = sel.pid, sel.mid
	Prompt(T.NEW_GROUP, function(name) ns.Profiles.CreateGroup(pid, mid, name) end, NameFree(pid, mid))
end

local function RenameGroup(b)
	local d = b:GetParent().data
	Prompt(T.RENAME_GROUP, function(name) ns.Profiles.RenameGroup(d.pid, d.mid, d.gid, name) end,
		NameFree(d.pid, d.mid, d.gid), d.name, T.RENAME)
end

local function RemoveRow(b)
	local d = b:GetParent().data
	if d.id then
		ns.Profiles.SetItem(d.pid, d.mid, d.id, 0)
		return
	end
	local c = f.confirm
	c.text:SetText(T.DELETE_ASK:format("|cffffd100" .. d.name .. "|r"))
	c.yes = function() ns.Profiles.DeleteGroup(d.pid, d.mid, d.gid) end
	f.dialog:Hide()
	c:Show()
end

local function ItemEnter(row)
	if not row.data.id then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(row.data.id)
	GameTooltip:Show()
end

local function ItemClick(row)
	local id = row.data.id
	if GetCursorInfo() == "item" then
		RowDrop(row)
	elseif id and IsModifiedClick() then
		local _, link = C_Item.GetItemInfo(id)
		if link then HandleModifiedItemClick(link) end
	end
end

local function StopDrag()
	drag = nil
	f.ghost:Hide()
end

-- Over a group's header or member: into that group. Elsewhere over the list: out of its group.
local function DragStop()
	local d = drag
	if not d then return end
	StopDrag()
	if not f.items:IsMouseOver() then return end
	local over
	f.items:ForEachFrame(function(row)
		if row:IsMouseOver() then over = row.data end
	end)
	local gid = over and over.gid
	if gid ~= d.gid then ns.Profiles.MoveItem(d.pid, d.mid, d.id, gid) end
end

local function Follow(g)
	local x, y = GetCursorPosition()
	local s = g:GetEffectiveScale()
	g:ClearAllPoints()
	g:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
end

-- Also ends the drag when the button comes up without an OnDragStop.
local function GhostUpdate(g)
	if IsMouseButtonDown("LeftButton") then
		Follow(g)
	else
		DragStop()
	end
end

local function DragStart(row)
	local e = row.data
	if not e.id or GetCursorInfo() then return end
	drag = e
	GameTooltip:Hide()
	f.ghost.icon:SetTexture(C_Item.GetItemIconByID(e.id) or QUESTION)
	Follow(f.ghost)
	f.ghost:Show()
	-- The ghost takes over the drag, so it goes on when the list recycles the row.
	if not row:InterceptStartDrag(f.ghost) then StopDrag() end
end

local function ItemRow(row, e)
	if not row.icon then
		RowBase(row, SetAlarm, RemoveRow, 4)
		row.rebuy = NumBox(row, "rebuy", SetRebuy, 4)
		row.rebuy:SetPoint("RIGHT", row.del, "LEFT", -6, 0)
		row.num:SetPoint("RIGHT", row.rebuy, "LEFT", -10, 0)
		Tip(row.num, T.ALARM_TT)
		Tip(row.rebuy, T.REBUY_TT)
		row.pen = CreateFrame("Button", nil, row)
		row.pen:SetSize(14, 12)
		row.pen:SetPoint("RIGHT", row.num, "LEFT", -10, 0)
		row.pen:SetNormalTexture(PEN)
		row.pen:GetNormalTexture():SetVertexColor(1, 0.82, 0)
		row.pen:SetHighlightTexture(PEN, "ADD")
		row.pen:SetScript("OnClick", RenameGroup)
		Tip(row.pen, T.RENAME)
		row.name:SetPoint("RIGHT", row.pen, "LEFT", -4, 0)
		row:RegisterForDrag("LeftButton")
		row:SetScript("OnDragStart", DragStart)
		row:SetScript("OnEnter", ItemEnter)
		row:SetScript("OnClick", ItemClick)
		row:SetScript("OnReceiveDrag", RowDrop)
	end
	Bind(row, e)
	row:SetHighlightLocked(Marked(e))
	local head, member = e.id == nil, e.id ~= nil and e.gid ~= nil
	row.icon:SetShown(not head)
	row.icon:SetPoint("LEFT", member and 22 or 4, 0)
	row.name:SetPoint("LEFT", head and row or row.icon, head and "LEFT" or "RIGHT", 6, 0)
	row.num:SetShown(not member)
	row.rebuy:SetShown(not member)
	row.pen:SetShown(head)
	if head then
		row.name:SetText(e.name)
		row.name:SetTextColor(1, 0.82, 0)
		return
	end
	row.icon:SetTexture(C_Item.GetItemIconByID(e.id) or QUESTION)
	row.name:SetText(e.name or T.ITEM:format(e.id))
	Colour(row.name, e.quality)
end

local function BuildItems(p)
	f.items, f.itemsEmpty = ListArea(p, ItemRow, T.DROP_HINT, 14)
	f.items:SetScript("OnReceiveDrag", Drop)
	p:EnableMouse(true)
	p:SetScript("OnReceiveDrag", Drop)
	p:SetScript("OnMouseUp", Drop)
	Font(p, "GameFontNormalSmall", T.ALARM):SetPoint("BOTTOM", f.items, "TOPRIGHT", -94, 3)
	Font(p, "GameFontNormalSmall", T.REBUY):SetPoint("BOTTOM", f.items, "TOPRIGHT", -48, 3)

	f.addBox = SearchBox(p, T.ADD_HINT, FindItems, ItemEnter, PickItem)
	f.addBox:SetScript("OnEnterPressed", AddFromBox)
	f.addBox:SetScript("OnReceiveDrag", Drop)

	local add = Button(p, T.ADD, 70)
	add:SetPoint("LEFT", f.addBox, "RIGHT", 6, 0)
	add:SetScript("OnClick", AddFromBox)

	local group = Button(p, T.CREATE_GROUP, 110)
	group:SetPoint("LEFT", add, "RIGHT", 6, 0)
	group:SetScript("OnClick", NewGroup)

	f.confirm = ConfirmDialog()
	f.ghost = CreateFrame("Frame", nil, f)
	f.ghost:SetSize(24, 24)
	f.ghost:SetFrameStrata("TOOLTIP")
	f.ghost:Hide()
	f.ghost.icon = f.ghost:CreateTexture(nil, "ARTWORK")
	f.ghost.icon:SetAllPoints()
	f.ghost.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	f.ghost:SetScript("OnUpdate", GhostUpdate)
	f.ghost:SetScript("OnDragStop", DragStop)
	f:HookScript("OnHide", StopDrag)
end

local function RefreshItems()
	Fill(f.items, f.itemsEmpty, ItemData())
end

-- A consumable's buff with the consumable's name.
local function WithItem(name, item)
	return item and ("%s |cff808080(%s)|r"):format(name, item) or name
end

local function BuffName(key)
	local b = ns.BuffData.buffs[key]
	if b then return b.name end
	return WithItem(C_Spell.GetSpellName(key) or T.SPELL:format(key), ns.Buffs.Item(key))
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
	row:SetHighlightLocked(Marked(e))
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
	local lists, classes = { world = {} }, {}
	for key, b in pairs(ns.BuffData.buffs) do
		local group = ns.Buffs.Offered(b) and (b.world and "world" or b.class)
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
		for _, b in ipairs(ns.Buffs.Current()) do
			list[#list + 1] = { id = b.key, name = WithItem(b.name, ns.Buffs.Item(b.key)), icon = b.icon }
		end
		mine:SetScrollMode(400)
		AddBuffs(mine, list)
		if #list == 0 then mine:SetEnabled(false) end
	end)
end

local function FillBuff(b, e)
	b.Icon:SetTexture(C_Spell.GetSpellTexture(e.id) or QUESTION)
	b.Name:SetText(WithItem(e.name, e.item))
end

local function FindBuffs(box)
	local text = box:GetText()
	local ok = box:HasFocus() and box:IsTextValidForSearch(text)
	ShowMatches(box, ok and ns.Search.Buffs(text, #box:GetButtons()) or {}, FillBuff)
end

local function PickBuff(b)
	local id = b.data.id
	f.buffBox:SetText("")
	f.buffBox:Close()
	if not HasBuff(id) then ns.Profiles.SetBuff(sel.pid, sel.mid, id, 0) end
end

local function BuildBuffs(p)
	f.buffs, f.buffsEmpty = ListArea(p, BuffRow, T.NO_BUFFS)
	f.buffBox = SearchBox(p, T.BUFF_HINT, FindBuffs, BuffEnter, PickBuff)
	f.buffBox:RegisterUnitEvent("UNIT_AURA", "player")
	f.buffBox:HookScript("OnEvent", function(self)
		if self:HasFocus() then Refind(self, FindBuffs) end
	end)
	f.addBuff = Button(p, T.ADD_BUFF, 110)
	f.addBuff:SetPoint("LEFT", f.buffBox, "RIGHT", 6, 0)
	f.addBuff:SetScript("OnClick", BuffMenu)
end

local function RefreshBuffs()
	Fill(f.buffs, f.buffsEmpty, BuffRows())
end

local function LoadSpan(s)
	local now = date("*t")
	s.kind = s.kind == "once" and "once" or "weekly"
	s.days = s.days or {}
	s.date = s.date or { y = now.year, m = now.month, d = now.day }
	s.from, s.to = s.from or 0, s.to or 0
	return s
end

local function LoadTime(t)
	local out = { on = t ~= nil and t.on == true, spans = {} }
	for i, s in ipairs(t and t.spans or {}) do out.spans[i] = LoadSpan(CopyTable(s)) end
	if not out.spans[1] then out.spans[1] = LoadSpan({}) end
	return out
end

local function Span()
	return sched.spans[spans.sel]
end

local function SaveTime()
	ns.Profiles.SetTime(sel.pid, sel.mid, sched)
end

local function AddSpan()
	sched.spans[#sched.spans + 1] = LoadSpan({})
	SaveTime()
end

local function RemoveSpan(i)
	table.remove(sched.spans, i)
	SaveTime()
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
	Span().kind = self.kind
	SaveTime()
end

local function DayClick(self)
	Span().days[self.wday] = self:GetChecked() or nil
	SaveTime()
end

local function DateIs(v)
	return Span().date[v.part] == v.n
end

local function DateSet(v)
	local d = Span().date
	d[v.part] = v.n
	d.d = math.min(d.d, DaysIn(d.y, d.m))
	SaveTime()
end

local function DayMenu(_, root)
	local d = Span().date
	root:SetScrollMode(300)
	for n = 1, DaysIn(d.y, d.m) do root:CreateRadio(tostring(n), DateIs, DateSet, { part = "d", n = n }) end
end

local function MonthMenu(_, root)
	for n = 1, 12 do root:CreateRadio(T.MONTHS[n], DateIs, DateSet, { part = "m", n = n }) end
end

local function YearMenu(_, root)
	local y, now = Span().date.y, date("*t").year
	for n = math.min(y, now), math.max(y, now + 1) do root:CreateRadio(tostring(n), DateIs, DateSet, { part = "y", n = n }) end
end

local function TimeIs(v)
	local m = Span()[v.field]
	return (v.hour and math.floor(m / 60) or m % 60) == v.n
end

local function TimeSet(v)
	local s = Span()
	local m = s[v.field]
	s[v.field] = v.hour and v.n * 60 + m % 60 or m - m % 60 + v.n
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

	local box = CreateFrame("Frame", nil, p, "InsetFrameTemplate")
	box:SetPoint("TOPLEFT", 0, -60)
	box:SetPoint("TOPRIGHT", 0, -60)
	box:SetHeight(146)
	spans = Editor.SubTabs(box, T.ADD_SPAN, T.DELETE_SPAN, AddSpan, RemoveSpan)

	p.weekly = Check(box, T.WEEKLY, KindClick, "UIRadioButtonTemplate")
	p.weekly:SetPoint("TOPLEFT", 10, -10)
	p.weekly.kind = "weekly"
	p.days = {}
	for i, wday in ipairs(WEEK) do
		local cb = Check(box, T.DAYS[wday], DayClick)
		cb.wday = wday
		if i == 1 then
			cb:SetPoint("TOPLEFT", 24, -28)
		else
			cb:SetPoint("LEFT", p.days[i - 1].label, "RIGHT", 6, 0)
		end
		p.days[i] = cb
	end

	p.once = Check(box, T.ONCE, KindClick, "UIRadioButtonTemplate")
	p.once:SetPoint("TOPLEFT", 10, -68)
	p.once.kind = "once"
	p.date = { Dropdown(box, 52, DayMenu), Dropdown(box, 110, MonthMenu), Dropdown(box, 70, YearMenu) }
	p.date[1]:SetPoint("LEFT", p.once.label, "RIGHT", 12, 0)
	p.date[2]:SetPoint("LEFT", p.date[1], "RIGHT", 4, 0)
	p.date[3]:SetPoint("LEFT", p.date[2], "RIGHT", 4, 0)

	local from, to = Font(box, "GameFontHighlight", T.FROM), Font(box, "GameFontHighlight", T.TO)
	from:SetPoint("TOPLEFT", 14, -108)
	p.times = { TimeDropdown(box, "from", true), TimeDropdown(box, "from"), TimeDropdown(box, "to", true), TimeDropdown(box, "to") }
	p.times[1]:SetPoint("LEFT", from, "RIGHT", 8, 0)
	p.times[2]:SetPoint("LEFT", p.times[1], "RIGHT", 5, 0)
	to:SetPoint("LEFT", p.times[2], "RIGHT", 16, 0)
	p.times[3]:SetPoint("LEFT", to, "RIGHT", 8, 0)
	p.times[4]:SetPoint("LEFT", p.times[3], "RIGHT", 5, 0)
	p.times[1].label, p.times[3].label = from, to

	Font(p, "GameFontNormal", T.RAIDS):SetPoint("TOPLEFT", 4, -216)
	p.raids = {}
end

local function RefreshRaids(p, l)
	local list = ns.Raids.List()
	for i, r in ipairs(list) do
		local cb = p.raids[i]
		if not cb then
			cb = Check(p, nil, RaidClick)
			cb:SetPoint("TOPLEFT", 4 + (i - 1) % 2 * COLUMN, -234 - math.floor((i - 1) / 2) * 24)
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
	local words = {}
	for i, s in ipairs(sched.spans) do words[i] = s.kind == "once" and T.ONCE or T.WEEKLY_TAB end
	local on = sched.on
	Editor.SyncSubTabs(spans, words, not on)
	local s = Span()
	local weekly = s.kind == "weekly"
	p.on:SetChecked(on)
	p.weekly:SetChecked(weekly)
	p.once:SetChecked(not weekly)
	Shade(p.weekly, on)
	Shade(p.once, on)
	for _, cb in ipairs(p.days) do
		cb:SetChecked(s.days[cb.wday] == true)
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

local function ActiveClick(self)
	if not ns.Profiles.SetModeActive(sel.pid, sel.mid, self:GetChecked(), sel.char) then Editor.Refresh() end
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

local function Off(t)
	return t.modeOnly and sel.mid == nil
end

local function SyncTabs()
	for _, t in ipairs(tabs) do
		if t.key == cur and Off(t) then cur = "items" end
	end
	for _, t in ipairs(tabs) do
		if Off(t) then
			PanelTemplates_SetDisabledTabState(t.button)
		elseif t.key == cur then
			PanelTemplates_SelectTab(t.button)
		else
			PanelTemplates_DeselectTab(t.button)
		end
		t.panel:SetShown(t.key == cur)
	end
end

local function BaseTip(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(T.BASE_TT, 1, 1, 1, 1, true)
	GameTooltip:Show()
end

local function TabEnter(b)
	if Off(b.tab) then BaseTip(b) end
end

local function ActiveEnter(cb)
	if not sel.mid then BaseTip(cb) end
end

local function TabClick(self)
	PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
	cur = self.key
	Editor.Refresh()
end

local function MakeTab(t)
	local b = CreateFrame("Button", nil, f.right, "PanelTopTabButtonTemplate")
	b:SetText(t.label)
	PanelTemplates_TabResize(b, 15, nil, 70)
	b.key, b.tab = t.key, t
	b:SetScript("OnClick", TabClick)
	b:HookScript("OnEnter", TabEnter)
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

function Editor.AddTab(key, label, build, refresh, modeOnly)
	local t = { key = key, label = label, build = build, refresh = refresh, modeOnly = modeOnly }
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
	SyncTabs()
	if mark and (mark.pid ~= sel.pid or mark.mid ~= sel.mid or mark.tab ~= cur) then mark = nil end
	f.charDD:GenerateMenu()
	f.listDD:GenerateMenu()
	RefreshUse()
	f.renameMode:SetEnabled(sel.mid ~= nil)
	f.delMode:SetEnabled(sel.mid ~= nil)
	f.active:SetChecked(sel.mid == nil or P.IsModeActive(sel.pid, sel.mid, sel.char))
	Shade(f.active, sel.mid ~= nil)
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

local function BuildLeft()
	local title = Font(f, "GameFontNormal", T.PROFILES)
	title:SetPoint("TOPLEFT", 16, -34)

	local pane = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
	pane:SetPoint("TOPLEFT", 10, -52)
	pane:SetSize(200, H - 52 - 86)
	f.profiles = List(pane, 20, ProfileRow)

	f.profileName = NameBox(f, 186)
	f.profileName:SetPoint("BOTTOMLEFT", 18, 60)

	f.dialog = NameDialog()
	local new = Button(f, T.NEW, 98)
	new:SetPoint("BOTTOMLEFT", 10, 32)
	new:SetScript("OnClick", function()
		Prompt(T.NEW_PROFILE, function(name) Editor.Select(ns.Profiles.Create(name)) end)
	end)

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

	Font(r, "GameFontNormal", T.MODE):SetPoint("TOPLEFT", 4, -92)
	f.listDD = Dropdown(r, 200, function(_, root)
		root:SetScrollMode(400)
		root:CreateRadio(T.BASE, ListSelected, ListSet, 0)
		for _, m in ipairs(ns.Profiles.Modes(sel.pid)) do root:CreateRadio(m.name, ListSelected, ListSet, m.id) end
	end)
	f.listDD:SetPoint("TOPLEFT", 70, -86)

	f.active = Check(r, T.ACTIVE, ActiveClick)
	f.active:SetPoint("LEFT", f.listDD, "RIGHT", 8, 0)
	f.active:SetMotionScriptsWhileDisabled(true)
	f.active:SetScript("OnEnter", ActiveEnter)
	f.active:SetScript("OnLeave", GameTooltip_Hide)

	f.modeName = NameBox(r, 112)
	f.modeName:SetPoint("TOPLEFT", 288, -117)

	local newMode = Button(r, T.NEW_MODE, 90)
	newMode:SetPoint("TOPLEFT", 0, -116)
	newMode:SetScript("OnClick", function()
		local pid = sel.pid
		Prompt(T.NEW_MODE, function(name)
			local mid = ns.Profiles.CreateMode(pid, name)
			if not mid then return end
			ns.Profiles.SetModeActive(pid, mid, true, sel.char)
			if sel.pid == pid then ListSet(mid) end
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
	f:HookScript("OnHide", function() mark = nil end)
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
			if f.addBox:HasFocus() then Refind(f.addBox, FindItems) end
		end)
	end)
	ns.On("BAG_UPDATE_DELAYED", function()
		if f.addBox:HasFocus() then Refind(f.addBox, FindItems, true) end
	end)
end

function Editor.Open()
	if not f then Build() end
	sel.char = ns.charKey
	f:Show()
	f:Raise()
	Editor.Refresh()
end

-- A list of a profile on the tab items or buffs, with the row of id marked until another profile, mode or tab is
-- chosen or the editor closes.
function Editor.Show(pid, mid, tab, id)
	if not f then Build() end
	sel.pid, sel.mid, cur = pid, mid, tab
	mark = { pid = pid, mid = mid, tab = tab, id = id, scroll = true }
	Disarm(f.delete)
	Disarm(f.delMode)
	Editor.Open()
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
Editor.AddTab("schedule", T.SCHEDULE, BuildSchedule, RefreshSchedule, true)
