local ADDON, ns = ...

local T = {
	TAB = "Triggers",
	WARN = "Warn when",
	MODES = { all = "All", any = "Any", none = "None" },
	ADD = "Add a tab",
	DELETE = "Delete tab",
	DELETE_ASK = "Do you want to delete the tab %s?",
	ZONE = "Zone",
	ZONES = "Zones",
	INSTANCES = "Instances",
	AREAS = "%d areas",
	SUBS = "Sub areas",
	SUBS_ALL = "All sub areas",
	SUBS_SOME = "%d of %d",
	SELECT_ALL = "Select all",
	DESELECT_ALL = "Deselect all",
	NO_TIME = "Set a timeframe for this mode first.",
	NO_NONE = "Not available with None.",
	LIMIT_ALL = "The mode counts only while this is true.",
	LIMIT_ANY = "The mode counts only while one of the ticked options is true.",
	LABELS = {
		area = "In area",
		leave = "Leaving area",
		member = "Group member in area",
		group = "In a group",
		raidGroup = "In a raid group",
		raid = "In a raid instance",
		ready = "Ready check",
		start = "Timeframe starts",
	},
	TIPS = {
		area = "You are in the area.",
		leave = "You leave the area.",
		member = "Another group member is in the area.",
		group = "You are in a party or raid.",
		raidGroup = "You are in a raid group.",
		raid = "You are inside a raid instance.",
		ready = "A ready check starts.",
		start = "The timeframe of this mode opens.",
	},
}

local MODES = { "all", "any", "none" }
local AREAS = { "area", "leave", "member" }
local STATES = { "group", "raidGroup", "raid" }
local EVENTS = { "ready", "start" }
local NOT_NONE = { leave = true, ready = true, start = true }
local LIMITS = { area = true, member = true, group = true, raidGroup = true, raid = true }
local COL = 162
local SCROLL = 400

local cur, row, ui

local function List()
	return cur and ns.Profiles.GetList(cur.pid, cur.mid)
end

local function Tabs()
	local list = List()
	local t = list and list.trig
	return t and t[1] and t or { { mode = "all" } }
end

local function Tab()
	return Tabs()[row.sel]
end

local function Timed()
	local list = List()
	return list and list.time and list.time.on or false
end

local function Edit(fn)
	if not List() then return end
	local tabs = CopyTable(Tabs())
	fn(tabs)
	ns.Profiles.SetTrig(cur.pid, cur.mid, tabs)
end

local function Change(fn)
	Edit(function(tabs) fn(tabs[row.sel]) end)
end

local function AddTab()
	Edit(function(tabs) tabs[#tabs + 1] = { mode = "all" } end)
end

local function RemoveTab(i)
	Edit(function(tabs) table.remove(tabs, i) end)
end

local function Find(list, zone)
	for i, o in ipairs(list or {}) do
		if o.zone == zone then return o, i end
	end
end

-- An unticked area option keeps its areas in kept, for when it is ticked again.
local function Keep(t, key)
	if not t[key] then return end
	t.kept = t.kept or {}
	t.kept[key], t[key] = t[key], nil
end

local function OnCheck(cb)
	local key, on = cb.key, cb:GetChecked()
	Change(function(t)
		if not on then
			if cb.area then Keep(t, key) end
			t[key] = nil
		elseif cb.area then
			local kept = t.kept and t.kept[key]
			if kept then
				t[key], t.kept[key] = kept, nil
				if not next(t.kept) then t.kept = nil end
			else
				local zone = ns.Area.Player()
				t[key] = zone and { { zone = zone, off = {} } } or nil
			end
		else
			t[key] = true
		end
	end)
end

local function OnEnter(cb)
	GameTooltip:SetOwner(cb, "ANCHOR_RIGHT")
	GameTooltip:AddLine(T.LABELS[cb.key], 1, 0.82, 0)
	GameTooltip:AddLine(T.TIPS[cb.key], 1, 1, 1, true)
	local t = Tab()
	if LIMITS[cb.key] and t.mode == "all" then
		GameTooltip:AddLine(T.LIMIT_ALL, 1, 1, 1, true)
	elseif LIMITS[cb.key] and t.mode == "any" and not (t.leave or t.ready or t.start) then
		GameTooltip:AddLine(T.LIMIT_ANY, 1, 1, 1, true)
	end
	if NOT_NONE[cb.key] and t.mode == "none" then
		GameTooltip:AddLine(T.NO_NONE, 1, 0.45, 0.4, true)
	elseif cb.key == "start" and not Timed() then
		GameTooltip:AddLine(T.NO_TIME, 1, 0.45, 0.4, true)
	end
	GameTooltip:Show()
end

local function Check(parent, key, x, y)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	cb:SetPoint("TOPLEFT", x, y)
	local own = cb.Text or cb.text
	if own then own:SetText("") end
	cb.label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
	cb.label:SetJustifyH("LEFT")
	cb.label:SetText(T.LABELS[key])
	cb.key = key
	cb:SetMotionScriptsWhileDisabled(true)
	cb:SetScript("OnClick", OnCheck)
	cb:SetScript("OnEnter", OnEnter)
	cb:SetScript("OnLeave", GameTooltip_Hide)
	parent.checks[key] = cb
	return cb
end

local function Dropdown(parent, default)
	local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if default then dd:SetDefaultText(default) end
	return dd
end

local function AreaRow(parent, key, y)
	local cb = Check(parent, key, 0, y)
	cb.area = true
	cb.label:SetPoint("RIGHT", cb, "LEFT", COL - 12, 0)

	local function Areas() return Tab()[key] end
	local function SetAll(zone, on)
		Change(function(t)
			local o = Find(t[key], zone)
			o.off = {}
			if not on then
				for _, s in ipairs(ns.Area.Subs(zone)) do o.off[s] = true end
			end
		end)
		return MenuResponse.Refresh
	end
	local function SubMenu(desc, zone)
		local function IsOn(s)
			local o = Find(Areas(), zone)
			return o ~= nil and not o.off[s]
		end
		local function Toggle(s)
			Change(function(t)
				local o = Find(t[key], zone)
				o.off[s] = not o.off[s] or nil
			end)
		end
		desc:SetScrollMode(SCROLL)
		desc:CreateButton(T.SELECT_ALL, function() return SetAll(zone, true) end)
		desc:CreateButton(T.DESELECT_ALL, function() return SetAll(zone, false) end)
		desc:CreateDivider()
		for _, s in ipairs(ns.Area.Subs(zone)) do desc:CreateCheckbox(strtrim(s), IsOn, Toggle, s) end
	end

	local subs = Dropdown(parent, T.SUBS)
	subs:SetWidth(96)
	subs:SetPoint("RIGHT", parent, "TOPRIGHT", -2, y - 12)
	subs:SetSelectionText(function()
		local a = Areas()
		if not a then return nil end
		local n, all = 0, 0
		for _, o in ipairs(a) do
			for _, s in ipairs(ns.Area.Subs(o.zone)) do
				all = all + 1
				if not o.off[s] then n = n + 1 end
			end
		end
		return n == all and T.SUBS_ALL or T.SUBS_SOME:format(n, all)
	end)
	subs:SetupMenu(function(_, root)
		local a = Areas()
		if not a then return end
		if a[2] then
			for _, o in ipairs(a) do SubMenu(root:CreateButton(o.zone), o.zone) end
		else
			SubMenu(root, a[1].zone)
		end
	end)

	local function IsZone(z) return Find(Areas(), z) ~= nil end
	local function ToggleZone(z)
		Change(function(t)
			local list = t[key] or {}
			local _, i = Find(list, z)
			if i then
				table.remove(list, i)
			else
				list[#list + 1] = { zone = z, off = {} }
			end
			t[key] = list[1] and list or nil
		end)
		if not Areas() then return MenuResponse.CloseAll end
	end

	local zone = Dropdown(parent, T.ZONE)
	zone:SetPoint("LEFT", parent, "TOPLEFT", COL, y - 12)
	zone:SetPoint("RIGHT", subs, "LEFT", -18, 0)
	zone:SetSelectionText(function()
		local a = Areas()
		return a and (a[2] and T.AREAS:format(#a) or a[1].zone)
	end)
	zone:SetupMenu(function(_, root)
		local zones, inst = root:CreateButton(T.ZONES), root:CreateButton(T.INSTANCES)
		zones:SetScrollMode(SCROLL)
		inst:SetScrollMode(SCROLL)
		for _, z in ipairs(ns.Area.Zones()) do
			local menu = z.instance and inst or zones
			menu:CreateCheckbox(z.name, IsZone, ToggleZone, z.name)
		end
	end)

	parent.zones[key], parent.subs[key] = zone, subs
end

local function IsMode(v) return Tab().mode == v end
local function SetMode(v)
	Change(function(t)
		t.mode = v
		if v == "none" then
			Keep(t, "leave")
			for key in pairs(NOT_NONE) do t[key] = nil end
		end
	end)
end

local function Build(panel)
	local box = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
	box:SetPoint("TOPLEFT", 0, -30)
	box:SetPoint("BOTTOMRIGHT")
	row = ns.Editor.SubTabs(box, T.ADD, T.DELETE, T.DELETE_ASK, AddTab, RemoveTab)
	ui = CreateFrame("Frame", nil, box)
	ui:SetPoint("TOPLEFT", 6, -6)
	ui:SetPoint("BOTTOMRIGHT", -6, 6)
	ui.checks, ui.zones, ui.subs = {}, {}, {}
	local label = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("LEFT", ui, "TOPLEFT", 4, -16)
	label:SetText(T.WARN)
	ui.warn = Dropdown(ui)
	ui.warn:SetWidth(180)
	ui.warn:SetPoint("LEFT", ui, "TOPLEFT", COL, -16)
	ui.warn:SetupMenu(function(_, root)
		for _, m in ipairs(MODES) do root:CreateRadio(T.MODES[m], IsMode, SetMode, m) end
	end)
	for i, key in ipairs(AREAS) do AreaRow(ui, key, -6 - 30 * i) end
	for i, key in ipairs(STATES) do Check(ui, key, 0, -102 - 24 * i) end
	for i, key in ipairs(EVENTS) do Check(ui, key, COL, -102 - 24 * i) end
end

local function Regen(dd)
	if not dd:IsMenuOpen() then dd:GenerateMenu() end
end

local function Refresh(_, sel)
	cur = sel
	if not List() then return end
	local words = {}
	for i, t in ipairs(Tabs()) do words[i] = T.MODES[t.mode] end
	ns.Editor.SyncSubTabs(row, words)
	local t, timed = Tab(), Timed()
	local none = t.mode == "none"
	for key, cb in pairs(ui.checks) do
		local off = none and NOT_NONE[key]
		cb:SetChecked(t[key] ~= nil)
		cb:SetEnabled(not off and (key ~= "start" or timed or t.start ~= nil))
		cb.label:SetFontObject((off or key == "start" and not timed) and "GameFontDisable" or "GameFontHighlight")
	end
	Regen(ui.warn)
	for _, key in ipairs(AREAS) do
		ui.zones[key]:SetEnabled(t[key] ~= nil)
		ui.subs[key]:SetEnabled(t[key] ~= nil)
		Regen(ui.zones[key])
		Regen(ui.subs[key])
	end
end

ns.Editor.AddTab("triggers", T.TAB, Build, Refresh, true)
