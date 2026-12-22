local ADDON, ns = ...
local Raids = {}
ns.Raids = Raids

local L = {
	TITLE = "You are not prepared!",
	CONTEXT = "No mode is set for these raids this week.",
	MUTE = "Mute",
	TOMORROW = "Mute until tomorrow",
	RESET = "Mute until reset",
	OFF = "Mute until turned on",
	OPEN = "Open Profile",
	NEVER = "Never show this again",
}

local FIXED = {
	{ id = 249, name = "Onyxia's Lair" },
	{ id = 2981, name = "Hyjal Summit" },
	{ id = 3052, name = "The Barrow Deeps" },
}
local NAME = "YouAreNotPreparedRaids"
local W, TOP, ROW_H, BOTTOM = 320, 56, 24, 44
local DELAY, WAIT = 5, 30
local POINTS = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true, TOPLEFT = true,
	TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }

local frame, due, read, done

function Raids.List()
	local out, seen, more = {}, {}, {}
	for i, r in ipairs(FIXED) do
		out[i] = { id = r.id, name = r.name }
		seen[r.id] = true
	end
	local n = GetNumSavedInstances()
	if ns.IsSecret(n) or type(n) ~= "number" then n = 0 end
	for i = 1, n do
		local name, _, _, _, locked, extended, _, isRaid, _, _, _, _, _, id = GetSavedInstanceInfo(i)
		if not (ns.IsSecret(name) or ns.IsSecret(isRaid) or ns.IsSecret(id) or ns.IsSecret(locked) or ns.IsSecret(extended))
			and isRaid and (locked or extended) and type(id) == "number" and type(name) == "string" and not seen[id] then
			seen[id] = true
			more[#more + 1] = { id = id, name = name }
		end
	end
	table.sort(more, function(a, b) return a.name < b.name end)
	for _, r in ipairs(more) do out[#out + 1] = r end
	return out
end

local function Mutes()
	if type(ns.char.mute) ~= "table" then ns.char.mute = {} end
	return ns.char.mute
end

local function Warned()
	local set, off, mute, now = ns.Profiles.RaidLists(ns.charKey), ns.db.options.raidOff, Mutes(), time()
	local out = {}
	for _, r in ipairs(Raids.List()) do
		if type(mute[r.id]) ~= "number" or mute[r.id] <= now then mute[r.id] = nil end
		if not (set[r.id] or off[r.id] or mute[r.id]) then out[#out + 1] = r end
	end
	return out
end

local function MaxLevel()
	return UnitLevel("player") >= GetMaxPlayerLevel()
end

local function Until(kind)
	if kind == "reset" then
		local _, stop = ns.Schedule.WeekBounds()
		return stop
	end
	local t = date("*t")
	return time({ year = t.year, month = t.month, day = t.day + 1, hour = 0 })
end

local function Place()
	local o = ns.db.options.popup
	frame:SetScale(math.min(2, math.max(0.5, tonumber(o.scale) or 1)))
	frame:ClearAllPoints()
	if ns.Popup.IsShown() then
		frame:SetPoint("TOP", YouAreNotPreparedPopup, "BOTTOM", 0, -4)
	else
		local p = POINTS[o.p] and o.p or "TOP"
		local rp = POINTS[o.rp] and o.rp or p
		frame:SetPoint(p, UIParent, rp, tonumber(o.x) or 0, tonumber(o.y) or -160)
	end
end

-- The first profile this character uses, on its first mode with raids ticked, else its first mode.
local function OpenProfile()
	local P = ns.Profiles
	local used = P.Assigned(ns.charKey)
	for _, e in ipairs(P.List()) do
		if used[e.id] then
			local modes, mid = P.Modes(e.id)
			for _, m in ipairs(modes) do
				if not mid and next(P.GetList(e.id, m.id).raids) then mid = m.id end
			end
			ns.Editor.Show(e.id, mid or modes[1] and modes[1].id, "schedule")
			return
		end
	end
	ns.Editor.Open()
end

local Refresh

local function Mute(id, kind)
	if kind == "off" then
		ns.db.options.raidOff[id] = true
		ns.Fire("YANP_OPTIONS_CHANGED", "raidOff")
	else
		Mutes()[id] = Until(kind)
	end
	Refresh()
end

local function OpenMenu(button)
	local id = button.id
	MenuUtil.CreateContextMenu(button, function(_, root)
		root:CreateButton(L.TOMORROW, function() Mute(id, "tomorrow") end)
		root:CreateButton(L.RESET, function() Mute(id, "reset") end)
		root:CreateButton(L.OFF, function() Mute(id, "off") end)
	end)
end

local function Row(i)
	local row = CreateFrame("Frame", nil, frame)
	row:SetSize(W - 20, ROW_H)
	row:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -TOP - (i - 1) * ROW_H)
	row.mute = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.mute:SetSize(70, 22)
	row.mute:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	row.mute:SetText(L.MUTE)
	row.mute:SetScript("OnClick", OpenMenu)
	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.name:SetPoint("LEFT", row, "LEFT", 4, 0)
	row.name:SetPoint("RIGHT", row.mute, "LEFT", -6, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	frame.rows[i] = row
	return row
end

function Refresh()
	if not (frame and frame:IsShown()) then return end
	local list = Warned()
	if #list == 0 then
		frame:Hide()
		return
	end
	for i, r in ipairs(list) do
		local row = frame.rows[i] or Row(i)
		row.name:SetText(r.name)
		row.mute.id = r.id
		row:Show()
	end
	for i = #list + 1, #frame.rows do frame.rows[i]:Hide() end
	frame.never:SetChecked(not ns.db.options.raidWarn)
	frame:SetHeight(TOP + #list * ROW_H + BOTTOM)
end

local function Build()
	local f = CreateFrame("Frame", NAME, UIParent, "BackdropTemplate")
	f:Hide()
	f:SetWidth(W)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	f:SetBackdropColor(0.05, 0.05, 0.05, 0.9)
	f:SetBackdropBorderColor(1, 0.82, 0, 1)
	tinsert(UISpecialFrames, NAME)

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", f, "TOP", 0, -14)
	title:SetText(L.TITLE)

	local context = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	context:SetPoint("TOP", title, "BOTTOM", 0, -6)
	context:SetWidth(W - 40)
	context:SetText(L.CONTEXT)

	local open = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	open:SetSize(110, 22)
	open:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
	open:SetText(L.OPEN)
	open:SetScript("OnClick", OpenProfile)

	local never = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	never:SetSize(24, 24)
	never:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 9)
	local own = never.Text or never.text
	if own then own:SetText("") end
	local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("LEFT", never, "RIGHT", 2, 0)
	label:SetText(L.NEVER)
	never:SetScript("OnClick", function(self)
		ns.db.options.raidWarn = not self:GetChecked()
		ns.Fire("YANP_OPTIONS_CHANGED", "raidWarn")
	end)

	f.never = never
	f.rows = {}
	frame = f
end

local function Check()
	if done or not (due and read) then return end
	done = true
	if not (ns.db.options.raidWarn and MaxLevel()) or #Warned() == 0 then return end
	if not frame then Build() end
	frame:Show()
	Place()
	Refresh()
end

ns.On("PLAYER_ENTERING_WORLD", function(_, isLogin)
	if not isLogin then return end
	RequestRaidInfo()
	C_Timer.After(DELAY, function() due = true; Check() end)
	C_Timer.After(WAIT, function() read = true; Check() end)
end)

ns.On("UPDATE_INSTANCE_INFO", function()
	read = true
	Check()
	Refresh()
end)

ns.OnReady(function()
	ns.On("YANP_NEEDS_CHANGED", Refresh)
	ns.On("YANP_OPTIONS_CHANGED", function()
		if frame and frame:IsShown() then Place() end
		Refresh()
	end)
	hooksecurefunc(ns.Popup, "Show", function()
		if frame and frame:IsShown() then Place() end
	end)
end)
