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
	ALL_SPECS = "All specs",
	NOW = "now: %s",
	ALSO = "Also used by: %s",
	LIST = "List",
	BASE = "Base items",
	NEW_MODE = "New mode",
	DELETE_MODE = "Delete mode",
	ADD = "Add",
	ADD_HINT = "Item id or shift-click",
	ADD_HELP = "Type an item id or shift-click an item.",
	DROP_HINT = "Drop items here from your bags, or add them by item id or shift-click.",
	UNKNOWN = "Unknown item.",
	ITEM = "Item %d",
	REMOVE = "Remove",
}

local FRAME_NAME = "YouAreNotPreparedEditor"
local NEW_NAME = "YouAreNotPreparedNewProfile"
local W, H = 640, 480
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local SLOTS = { "all", 1, 2 }
local POINTS = {
	TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
	RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

local f
local sel = {}
local pending = false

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
		out[#out + 1] = { id = id, count = count, pid = sel.pid, mid = sel.mid, name = name, quality = quality }
	end
	table.sort(out, ByName)
	return out
end

local function SameItem(a, b)
	return a ~= nil and a.id == b.id and a.pid == b.pid and a.mid == b.mid
end

local function SaveCount(box)
	local d = box.editing
	box.editing = nil
	if not d then return end
	local n = tonumber(box:GetText())
	if n and n ~= d.count then
		C_Timer.After(0, function() ns.Profiles.SetItem(d.pid, d.mid, d.id, n) end)
	else
		box:SetText(tostring(d.count))
	end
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

local function RemoveEnter(b)
	GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
	GameTooltip:SetText(T.REMOVE)
	GameTooltip:Show()
end

local function ItemRow(row, e)
	if not row.icon then
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", 4, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

		row.del = CreateFrame("Button", nil, row, "UIPanelCloseButton")
		row.del:SetSize(22, 22)
		row.del:SetPoint("RIGHT", -2, 0)
		row.del:SetScript("OnClick", function(self)
			local d = self:GetParent().data
			ns.Profiles.SetItem(d.pid, d.mid, d.id, 0)
		end)
		row.del:SetScript("OnEnter", RemoveEnter)
		row.del:SetScript("OnLeave", GameTooltip_Hide)

		row.count = EditBox(row, 36)
		row.count:SetPoint("RIGHT", row.del, "LEFT", -6, 0)
		row.count:SetNumeric(true)
		row.count:SetMaxLetters(4)
		row.count:SetJustifyH("CENTER")
		row.count:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
		row.count:SetScript("OnEscapePressed", function(self)
			self:SetText(tostring(self:GetParent().data.count))
			self:ClearFocus()
		end)
		row.count:HookScript("OnEditFocusGained", function(self) self.editing = self:GetParent().data end)
		row.count:HookScript("OnEditFocusLost", SaveCount)

		row.name = Font(row, "GameFontHighlight")
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.name:SetPoint("RIGHT", row.count, "LEFT", -10, 0)
		row.name:SetWordWrap(false)

		row:SetHighlightTexture(HIGHLIGHT, "ADD")
		row:SetScript("OnEnter", ItemEnter)
		row:SetScript("OnLeave", GameTooltip_Hide)
		row:SetScript("OnClick", ItemClick)
		row:SetScript("OnReceiveDrag", Drop)
	end
	local editing = row.count:HasFocus() and SameItem(row.count.editing, e)
	if row.count:HasFocus() and not editing then
		row.count.editing = nil
		row.count:ClearFocus()
	end
	row.data = e
	row.icon:SetTexture(C_Item.GetItemIconByID(e.id) or QUESTION)
	row.name:SetText(e.name or T.ITEM:format(e.id))
	local c = e.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[e.quality]
	if c then
		row.name:SetTextColor(c.r, c.g, c.b)
	else
		row.name:SetTextColor(1, 1, 1)
	end
	if not editing then row.count:SetText(tostring(e.count)) end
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

local function Check(parent, slot)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	local own = cb.Text or cb.text
	if own then own:SetText("") end
	cb.label = Font(parent, "GameFontHighlight")
	cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
	cb.slot = slot
	cb:SetScript("OnClick", function(self)
		if not ns.Profiles.Assign(sel.char, self.slot, self:GetChecked() and sel.pid or nil) then Editor.Refresh() end
	end)
	return cb
end

local function RefreshUse()
	local P = ns.Profiles
	local a = P.Assigned(sel.char)
	for i, slot in ipairs(SLOTS) do
		local cb, cur = f.checks[i], a[slot]
		cb:SetChecked(cur == sel.pid)
		local text = slot == "all" and T.ALL_SPECS or ns.SpecName(slot)
		local other = cur and cur ~= sel.pid and P.Get(cur)
		if other then text = text .. " |cff808080(" .. T.NOW:format(other.name) .. ")|r" end
		cb.label:SetText(text)
	end
	local names = {}
	for key, c in pairs(ns.db.chars) do
		if key ~= sel.char then
			local o = P.Assigned(key)
			if o.all == sel.pid or o[1] == sel.pid or o[2] == sel.pid then names[#names + 1] = c.name or key end
		end
	end
	table.sort(names)
	f.also:SetText(#names > 0 and T.ALSO:format(table.concat(names, ", ")) or "")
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

	if sel.mid and not P.Items(sel.pid, sel.mid) then sel.mid = nil end
	f.charDD:GenerateMenu()
	f.listDD:GenerateMenu()
	RefreshUse()
	f.renameMode:SetEnabled(sel.mid ~= nil)
	f.delMode:SetEnabled(sel.mid ~= nil)

	local items = ItemData()
	f.items:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition)
	f.itemsEmpty:SetShown(#items == 0)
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
	f.right = r

	Font(r, "GameFontNormal", T.USE_ON):SetPoint("TOPLEFT", 4, -10)
	f.charDD = CreateFrame("DropdownButton", nil, r, "WowStyle1DropdownTemplate")
	f.charDD:SetPoint("TOPLEFT", 70, -4)
	f.charDD:SetWidth(200)
	f.charDD:SetupMenu(function(_, root)
		root:SetScrollMode(400)
		for _, c in ipairs(Chars()) do root:CreateRadio(c.name, CharSelected, CharSet, c.key) end
	end)

	f.checks = {}
	for i, slot in ipairs(SLOTS) do
		local cb = Check(r, slot)
		cb:SetPoint("TOPLEFT", 0, -10 - 24 * i)
		f.checks[i] = cb
	end

	f.also = Font(r, "GameFontHighlightSmall")
	f.also:SetPoint("TOPLEFT", 4, -114)
	f.also:SetWidth(400)
	f.also:SetWordWrap(false)

	Font(r, "GameFontNormal", T.LIST):SetPoint("TOPLEFT", 4, -140)
	f.listDD = CreateFrame("DropdownButton", nil, r, "WowStyle1DropdownTemplate")
	f.listDD:SetPoint("TOPLEFT", 70, -134)
	f.listDD:SetWidth(200)
	f.listDD:SetupMenu(function(_, root)
		root:SetScrollMode(400)
		root:CreateRadio(T.BASE, ListSelected, ListSet, 0)
		for _, m in ipairs(ns.Profiles.Modes(sel.pid)) do root:CreateRadio(m.name, ListSelected, ListSet, m.id) end
	end)

	f.modeName = NameBox(r, 112)
	f.modeName:SetPoint("TOPLEFT", 288, -165)

	local newMode = Button(r, T.NEW_MODE, 90)
	newMode:SetPoint("TOPLEFT", 0, -164)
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

	local pane = CreateFrame("Frame", nil, r, "InsetFrameTemplate")
	pane:SetPoint("TOPLEFT", 0, -192)
	pane:SetPoint("BOTTOMRIGHT", 0, 28)
	pane:EnableMouse(true)
	pane:SetScript("OnReceiveDrag", Drop)
	pane:SetScript("OnMouseUp", Drop)
	f.items = List(pane, 24, ItemRow)
	f.items:SetScript("OnReceiveDrag", Drop)

	f.itemsEmpty = Font(pane, "GameFontDisable", T.DROP_HINT)
	f.itemsEmpty:SetPoint("CENTER")
	f.itemsEmpty:SetWidth(320)
	f.itemsEmpty:SetJustifyH("CENTER")

	f.addBox = EditBox(r, 220)
	f.addBox:SetPoint("BOTTOMLEFT", 6, 2)
	Placeholder(f.addBox, T.ADD_HINT)
	f.addBox:SetScript("OnEnterPressed", AddFromBox)
	f.addBox:SetScript("OnReceiveDrag", Drop)

	local add = Button(r, T.ADD, 70)
	add:SetPoint("LEFT", f.addBox, "RIGHT", 6, 0)
	add:SetScript("OnClick", AddFromBox)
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
