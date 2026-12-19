local ADDON, ns = ...

local T = {
	TAB = "Triggers",
	WARN = "Warn when",
	ALL = "All ticked options",
	ANY = "Any ticked option",
	ZONE = "Zone",
	ZONES = "Zones",
	INSTANCES = "Instances",
	SUBS = "Sub areas",
	SUBS_ALL = "All sub areas",
	SUBS_SOME = "%d of %d",
	SELECT_ALL = "Select all",
	DESELECT_ALL = "Deselect all",
	NO_TIME = "Set a timeframe for this list first.",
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
		start = "The timeframe of this list opens.",
	},
}

local AREAS = { "area", "leave", "member" }
local STATES = { "group", "raidGroup", "raid" }
local EVENTS = { "ready", "start" }
local COL = 162
local SCROLL = 400

local cur

local function List()
	return cur and ns.Profiles.GetList(cur.pid, cur.mid)
end

local function Trig()
	local list = List()
	return list and list.trig or {}
end

local function Timed()
	local list = List()
	return list and list.time and list.time.on or false
end

local function Change(fn)
	if not List() then return end
	local t = CopyTable(Trig())
	fn(t)
	local used = t.any
	for key in pairs(T.LABELS) do
		if t[key] then used = true end
	end
	ns.Profiles.SetTrig(cur.pid, cur.mid, used and t or nil)
end

local function OnCheck(cb)
	local key, on = cb.key, cb:GetChecked()
	Change(function(t)
		if not on then
			t[key] = nil
		elseif cb.area then
			t[key] = { zone = (ns.Area.Player()), off = {} }
		else
			t[key] = true
		end
	end)
end

local function OnEnter(cb)
	GameTooltip:SetOwner(cb, "ANCHOR_RIGHT")
	GameTooltip:AddLine(T.LABELS[cb.key], 1, 0.82, 0)
	GameTooltip:AddLine(T.TIPS[cb.key], 1, 1, 1, true)
	if cb.key == "start" and not Timed() then GameTooltip:AddLine(T.NO_TIME, 1, 0.45, 0.4, true) end
	GameTooltip:Show()
end

local function Check(panel, key, x, y)
	local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	cb:SetPoint("TOPLEFT", x, y)
	local own = cb.Text or cb.text
	if own then own:SetText("") end
	cb.label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
	cb.label:SetJustifyH("LEFT")
	cb.label:SetText(T.LABELS[key])
	cb.key = key
	cb:SetMotionScriptsWhileDisabled(true)
	cb:SetScript("OnClick", OnCheck)
	cb:SetScript("OnEnter", OnEnter)
	cb:SetScript("OnLeave", GameTooltip_Hide)
	panel.checks[key] = cb
	return cb
end

local function Dropdown(panel, default)
	local dd = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
	if default then dd:SetDefaultText(default) end
	return dd
end

local function AreaRow(panel, key, y)
	local cb = Check(panel, key, 0, y)
	cb.area = true
	cb.label:SetPoint("RIGHT", cb, "LEFT", COL - 12, 0)

	local function Opt() return Trig()[key] end
	local function IsZone(z)
		local o = Opt()
		return o ~= nil and o.zone == z
	end
	local function SetZone(z)
		if not IsZone(z) then Change(function(t) t[key] = { zone = z, off = {} } end) end
	end
	local function IsOn(s)
		local o = Opt()
		return o ~= nil and not (o.off and o.off[s])
	end
	local function Toggle(s)
		Change(function(t)
			local o = t[key]
			o.off = o.off or {}
			o.off[s] = not o.off[s] or nil
		end)
	end
	local function SetAll(on)
		Change(function(t)
			local o = t[key]
			o.off = {}
			if not on then
				for _, s in ipairs(ns.Area.Subs(o.zone)) do o.off[s] = true end
			end
		end)
		return MenuResponse.Refresh
	end

	local subs = Dropdown(panel, T.SUBS)
	subs:SetWidth(96)
	subs:SetPoint("RIGHT", panel, "TOPRIGHT", -2, y - 12)
	subs:SetSelectionText(function()
		local o = Opt()
		if not o then return nil end
		local list, n = ns.Area.Subs(o.zone), 0
		for _, s in ipairs(list) do
			if IsOn(s) then n = n + 1 end
		end
		return n == #list and T.SUBS_ALL or T.SUBS_SOME:format(n, #list)
	end)
	subs:SetupMenu(function(_, root)
		local o = Opt()
		if not o then return end
		root:SetScrollMode(SCROLL)
		root:CreateButton(T.SELECT_ALL, function() return SetAll(true) end)
		root:CreateButton(T.DESELECT_ALL, function() return SetAll(false) end)
		root:CreateDivider()
		for _, s in ipairs(ns.Area.Subs(o.zone)) do root:CreateCheckbox(strtrim(s), IsOn, Toggle, s) end
	end)

	local zone = Dropdown(panel, T.ZONE)
	zone:SetPoint("LEFT", panel, "TOPLEFT", COL, y - 12)
	zone:SetPoint("RIGHT", subs, "LEFT", -18, 0)
	zone:SetupMenu(function(_, root)
		local zones, inst = root:CreateButton(T.ZONES), root:CreateButton(T.INSTANCES)
		zones:SetScrollMode(SCROLL)
		inst:SetScrollMode(SCROLL)
		for _, z in ipairs(ns.Area.Zones()) do
			local menu = z.instance and inst or zones
			menu:CreateRadio(z.name, IsZone, SetZone, z.name)
		end
	end)

	panel.zones[key], panel.subs[key] = zone, subs
end

local function IsAny(v) return (Trig().any and "any" or "all") == v end
local function SetAny(v) Change(function(t) t.any = v == "any" end) end

local function Build(panel)
	panel.checks, panel.zones, panel.subs = {}, {}, {}
	local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("LEFT", panel, "TOPLEFT", 4, -16)
	label:SetText(T.WARN)
	panel.warn = Dropdown(panel)
	panel.warn:SetWidth(180)
	panel.warn:SetPoint("LEFT", panel, "TOPLEFT", COL, -16)
	panel.warn:SetupMenu(function(_, root)
		root:CreateRadio(T.ALL, IsAny, SetAny, "all")
		root:CreateRadio(T.ANY, IsAny, SetAny, "any")
	end)
	for i, key in ipairs(AREAS) do AreaRow(panel, key, -6 - 30 * i) end
	for i, key in ipairs(STATES) do Check(panel, key, 0, -102 - 24 * i) end
	for i, key in ipairs(EVENTS) do Check(panel, key, COL, -102 - 24 * i) end
end

local function Regen(dd)
	if not dd:IsMenuOpen() then dd:GenerateMenu() end
end

local function Refresh(panel, sel)
	cur = sel
	local list = List()
	if not list then return end
	local t = list.trig or {}
	for key, cb in pairs(panel.checks) do cb:SetChecked(t[key] ~= nil) end
	local start, timed = panel.checks.start, Timed()
	start:SetEnabled(timed or t.start ~= nil)
	start.label:SetFontObject(timed and "GameFontHighlight" or "GameFontDisable")
	Regen(panel.warn)
	for _, key in ipairs(AREAS) do
		panel.zones[key]:SetEnabled(t[key] ~= nil)
		panel.subs[key]:SetEnabled(t[key] ~= nil)
		Regen(panel.zones[key])
		Regen(panel.subs[key])
	end
end

ns.Editor.AddTab("triggers", T.TAB, Build, Refresh)
