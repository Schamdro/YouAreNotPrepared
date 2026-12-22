local ADDON, ns = ...
local MinimapButton = {}
ns.Minimap = MinimapButton

local T = {
	TITLE = "You Are Not Prepared",
	MODES = "Modes",
	NO_MODES = "No modes",
	SHOW = "Show missing items",
	CLEAR = "Clear waypoints",
	PROFILES = "Profiles",
	TEST = "Test mode",
	SETTINGS = "Settings",
	ACTIVE = "Profiles: %s",
	NO_PROFILE = "No active profile",
	ACTIVE_MODES = "Modes: %s",
	MISSING = "Missing items: %d",
	MISSING_BUFFS = "Missing buffs: %d",
	NOTHING = "Nothing is missing.",
	HINT_LEFT = "Left-click: profile editor",
	HINT_RIGHT = "Right-click: menu",
}

local BUTTON_NAME = "YouAreNotPreparedMinimapButton"
local ICON = "Interface\\Icons\\INV_Misc_Bag_07_Green"
local EDGE_OFFSET = 5
local GREY = "|cff808080%s|r"

local MINIMAP_SHAPES = {
	["ROUND"] = { true, true, true, true },
	["SQUARE"] = { false, false, false, false },
	["CORNER-TOPLEFT"] = { false, false, false, true },
	["CORNER-TOPRIGHT"] = { false, false, true, false },
	["CORNER-BOTTOMLEFT"] = { false, true, false, false },
	["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
	["SIDE-LEFT"] = { false, true, false, true },
	["SIDE-RIGHT"] = { true, false, true, false },
	["SIDE-TOP"] = { false, false, true, true },
	["SIDE-BOTTOM"] = { true, true, false, false },
	["TRICORNER-TOPLEFT"] = { false, true, true, true },
	["TRICORNER-TOPRIGHT"] = { true, false, true, true },
	["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
	["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function Plain(v)
	if ns.IsSecret(v) or type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
	return v
end

local function Saved()
	return ns.db.options.minimap
end

local function Shape()
	local shape = GetMinimapShape and GetMinimapShape()
	if ns.IsSecret(shape) then return MINIMAP_SHAPES.ROUND end
	return MINIMAP_SHAPES[shape] or MINIMAP_SHAPES.ROUND
end

local function Place(button, angle)
	local w = Plain(Minimap:GetWidth()) or 140
	local h = Plain(Minimap:GetHeight()) or 140
	local rad = math.rad(angle)
	local x, y = math.cos(rad), math.sin(rad)
	local q = 1
	if x < 0 then q = q + 1 end
	if y > 0 then q = q + 2 end
	local hw, hh = w / 2 + EDGE_OFFSET, h / 2 + EDGE_OFFSET
	if Shape()[q] then
		x, y = x * hw, y * hh
	else
		local dw = math.sqrt(2 * hw ^ 2) - 10
		local dh = math.sqrt(2 * hh ^ 2) - 10
		x = math.max(-hw, math.min(x * dw, hw))
		y = math.max(-hh, math.min(y * dh, hh))
	end
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local function CursorAngle()
	local cx, cy = Minimap:GetCenter()
	local px, py = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	cx, cy, px, py, scale = Plain(cx), Plain(cy), Plain(px), Plain(py), Plain(scale)
	if not (cx and cy and px and py and scale) or scale <= 0 then return nil end
	return math.deg(atan2(py / scale - cy, px / scale - cx)) % 360
end

local function SavedAngle()
	return (Plain(Saved().angle) or 225) % 360
end

local function ModeOn(data)
	return ns.Profiles.IsModeActive(data.pid, data.mid)
end

local function ModeToggle(data)
	ns.Profiles.SetModeActive(data.pid, data.mid, not ns.Profiles.IsModeActive(data.pid, data.mid))
end

local function Menu(_, root)
	root:CreateTitle(T.TITLE)
	local sub = root:CreateButton(T.MODES)
	local active = ns.Profiles.Active()
	local any = false
	for _, pid in ipairs(active) do
		local modes = ns.Profiles.Modes(pid)
		if #modes > 0 then
			if #active > 1 then sub:CreateTitle(ns.Profiles.Get(pid).name) end
			for _, m in ipairs(modes) do
				sub:CreateCheckbox(m.name, ModeOn, ModeToggle, { pid = pid, mid = m.id })
				any = true
			end
		end
	end
	if not any then sub:CreateButton(T.NO_MODES):SetEnabled(false) end
	root:CreateDivider()
	root:CreateButton(T.SHOW, function() ns.Popup.Show("manual") end)
	if ns.Waypoints.Active() then
		root:CreateButton(T.CLEAR, function() ns.Waypoints.Stop() end)
	end
	root:CreateButton(T.PROFILES, function() ns.Editor.Open() end)
	root:CreateButton(T.TEST, function() ns.Popup.Test() end)
	root:CreateButton(T.SETTINGS, function() ns.Options.Open() end)
end

local function OnClick(self, mouseButton)
	GameTooltip:Hide()
	if mouseButton == "RightButton" then
		MenuUtil.CreateContextMenu(self, Menu)
	else
		ns.Editor.Open()
	end
end

local function OnDragUpdate(self)
	local a = CursorAngle()
	if a then
		self.angle = a
		Place(self, a)
	end
end

local function OnDragStart(self)
	self:LockHighlight()
	self.angle = nil
	self:SetScript("OnUpdate", OnDragUpdate)
	GameTooltip:Hide()
end

local function OnDragStop(self)
	self:SetScript("OnUpdate", nil)
	self:UnlockHighlight()
	local a = self.angle or CursorAngle()
	if a then Saved().angle = math.floor(a * 10 + 0.5) / 10 end
	Place(self, SavedAngle())
end

local function OnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine(T.TITLE, 1, 0.82, 0)
	local P, names, modes = ns.Profiles, {}, {}
	for _, pid in ipairs(P.Active()) do
		names[#names + 1] = P.Get(pid).name
		for _, m in ipairs(P.Modes(pid)) do
			if P.IsModeActive(pid, m.id) then modes[#modes + 1] = P.Counts(pid, m.id) and m.name or GREY:format(m.name) end
		end
	end
	if #names > 0 then
		GameTooltip:AddLine(T.ACTIVE:format(table.concat(names, ", ")), 1, 1, 1, true)
	else
		GameTooltip:AddLine(T.NO_PROFILE, 1, 1, 1)
	end
	if #modes > 0 then GameTooltip:AddLine(T.ACTIVE_MODES:format(table.concat(modes, ", ")), 1, 1, 1, true) end
	local n, b = #ns.Profiles.Missing() + #ns.Profiles.MissingGroups(), #ns.Buffs.Missing()
	if n > 0 then GameTooltip:AddLine(T.MISSING:format(n), 1, 0.45, 0.4) end
	if b > 0 then GameTooltip:AddLine(T.MISSING_BUFFS:format(b), 1, 0.45, 0.4) end
	if n + b == 0 and #names > 0 then GameTooltip:AddLine(T.NOTHING, 0.35, 1, 0.35) end
	GameTooltip:AddLine(T.HINT_LEFT, 0.8, 0.8, 0.8)
	GameTooltip:AddLine(T.HINT_RIGHT, 0.8, 0.8, 0.8)
	GameTooltip:Show()
end

local function Create()
	local b = CreateFrame("Button", BUTTON_NAME, Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(24, 24)
	bg:SetPoint("CENTER")
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER")
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetSize(50, 50)
	border:SetPoint("TOPLEFT")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	b:SetScript("OnClick", OnClick)
	b:SetScript("OnDragStart", OnDragStart)
	b:SetScript("OnDragStop", OnDragStop)
	b:SetScript("OnHide", function(self)
		if self:GetScript("OnUpdate") then OnDragStop(self) end
	end)
	b:SetScript("OnEnter", OnEnter)
	b:SetScript("OnLeave", GameTooltip_Hide)
	MinimapButton.button = b
end

function MinimapButton.Refresh()
	local b = MinimapButton.button
	if not b then return end
	if Saved().show then
		Place(b, SavedAngle())
		b:Show()
	else
		b:Hide()
	end
end

ns.OnReady(function()
	if not Minimap then return end
	Create()
	MinimapButton.Refresh()
	ns.On("YANP_OPTIONS_CHANGED", MinimapButton.Refresh)
end)
