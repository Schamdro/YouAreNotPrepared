local ADDON, ns = ...
local Options = {}
ns.Options = Options

local T = {
	TITLE = "You Are Not Prepared",
	SEC_TRIGGERS = "When the popup appears",
	CITY_ENTER = "Entering a capital city",
	CITY_LEAVE = "Leaving a capital city",
	MAIL_ALT_CITY = "Near a mailbox while another character is in a capital city",
	MAIL_ALT_SOURCE = "Near a mailbox while another character is near a source and a mailbox",
	NEAR_SOURCE = "Near a vendor or auction house that sells missing items",
	FLIGHT = "Talking to a flight master near a vendor or auction house that sells missing items",
	FLIGHT_TT = "In a capital city the whole city counts, as well as the flight master range.",
	LEAVE = "Moving away from a vendor that sells missing items",
	TELEPORT = "About to teleport away from a vendor that sells missing items",
	TELEPORT_TT = "Within the leaving distance of the vendor. Casting a teleport, portal or hearthstone, using a teleport item, getting a summon, or pointing at a portal or teleport device. Walk-in portals and teleports from NPCs give no warning.",
	RANGE = "Nearby range",
	RANGE_TT = "How close a vendor, auction house or mailbox must be to count as nearby.",
	FLIGHT_RANGE = "Flight master range",
	FLIGHT_RANGE_TT = "How close a vendor or auction house must be to the flight master.",
	LEAVE_RANGE = "Leaving distance",
	LEAVE_RANGE_TT = "How far you must move away from a vendor that sells missing items before the popup appears.",
	YARDS = "%d yd",
	SEC_POPUP = "Popup",
	HIDE_COMBAT = "Hide in combat",
	HIDE_COMBAT_TT = "Hides the popup during combat and shows it again afterwards.",
	SOUND = "Play sound",
	LOCKED = "Lock popup",
	LOCKED_TT = "When unlocked, the popup can be dragged.",
	SCALE = "Popup scale",
	PERCENT = "%d %%",
	PREVIEW = "Preview and move the popup",
	TEST = "Test mode",
	SEC_ITEMS = "Items",
	MERGE = "Items in several lists",
	MERGE_TT = "How the counts combine when an item is in more than one active list.",
	ADD_UP = "Add up",
	HIGHEST = "Take the highest",
	SEC_PRICES = "Auction prices",
	PRICE_SOURCE = "Price source",
	FIRST = "First available",
	NOT_LOADED = "Not loaded.",
	SEC_PROFILES = "Profiles",
	EDITOR = "Open profile editor",
	SEC_MINIMAP = "Minimap",
	SHOW_MINIMAP = "Show minimap button",
	COMBAT = "The settings cannot be opened in combat.",
	FAILED = "The settings page could not be built.",
	PARTIAL = "Some settings could not be built.",
}

local function Changed(key)
	ns.Fire("YANP_OPTIONS_CHANGED", key)
	if key == "merge" then
		ns.Fire("YANP_NEEDS_CHANGED")
	elseif key == "priceSource" then
		ns.Fire("YANP_PRICES_CHANGED")
	end
end

local function TryControl(fn, ...)
	if not pcall(fn, ...) then Options.partial = true end
end

local function Loaded(key)
	for _, k in ipairs(ns.Prices.Available()) do
		if k == key then return true end
	end
	return false
end

local function MergeOptions()
	local c = Settings.CreateControlTextContainer()
	c:Add("stack", T.ADD_UP)
	c:Add("highest", T.HIGHEST)
	return c:GetData()
end

local function PriceOptions()
	local c = Settings.CreateControlTextContainer()
	c:Add("auto", T.FIRST)
	for _, key in ipairs(ns.Prices.KEYS) do
		c:Add(key, ns.Prices.Name(key), not Loaded(key) and T.NOT_LOADED or nil)
	end
	return c:GetData()
end

local function Register()
	local o, d = ns.db.options, ns.DEFAULTS.options
	local category, layout = Settings.RegisterVerticalLayoutCategory(T.TITLE)

	local function Layout()
		return layout or SettingsPanel:GetLayout(category)
	end

	local function Add(tbl, key, path, varType, label, default)
		local variable = "YANP_" .. path:gsub("%.", "_"):upper()
		local setting = Settings.RegisterAddOnSetting(category, variable, key, tbl, varType, label, default)
		setting:SetValueChangedCallback(function() Changed(path) end)
		return setting
	end

	local function Checkbox(tbl, key, path, label, default, tooltip)
		Settings.CreateCheckbox(category, Add(tbl, key, path, Settings.VarType.Boolean, label, default), tooltip)
	end

	local function Header(text)
		Layout():AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
	end

	local function ButtonRow(label, text, onClick)
		Layout():AddInitializer(CreateSettingsButtonInitializer(label, text, onClick, nil, false))
	end

	local function Slider(setting, lo, hi, step, fmt, tooltip)
		local opts = Settings.CreateSliderOptions(lo, hi, step)
		opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return fmt:format(math.floor(v + 0.5)) end)
		Settings.CreateSlider(category, setting, opts, tooltip)
	end

	local tr, dt = o.triggers, d.triggers
	TryControl(Header, T.SEC_TRIGGERS)
	TryControl(Checkbox, tr, "cityEnter", "triggers.cityEnter", T.CITY_ENTER, dt.cityEnter)
	TryControl(Checkbox, tr, "cityLeave", "triggers.cityLeave", T.CITY_LEAVE, dt.cityLeave)
	TryControl(Checkbox, tr, "mailAltCity", "triggers.mailAltCity", T.MAIL_ALT_CITY, dt.mailAltCity)
	TryControl(Checkbox, tr, "mailAltSource", "triggers.mailAltSource", T.MAIL_ALT_SOURCE, dt.mailAltSource)
	TryControl(Checkbox, tr, "nearSource", "triggers.nearSource", T.NEAR_SOURCE, dt.nearSource)
	TryControl(Checkbox, tr, "flightMaster", "triggers.flightMaster", T.FLIGHT, dt.flightMaster, T.FLIGHT_TT)
	TryControl(Checkbox, tr, "leaveVendor", "triggers.leaveVendor", T.LEAVE, dt.leaveVendor)
	TryControl(Checkbox, tr, "teleport", "triggers.teleport", T.TELEPORT, dt.teleport, T.TELEPORT_TT)
	TryControl(function()
		Slider(Add(o, "range", "range", Settings.VarType.Number, T.RANGE, d.range), 10, 100, 5, T.YARDS, T.RANGE_TT)
	end)
	TryControl(function()
		Slider(Add(o, "flightRange", "flightRange", Settings.VarType.Number, T.FLIGHT_RANGE, d.flightRange),
			20, 300, 10, T.YARDS, T.FLIGHT_RANGE_TT)
	end)
	TryControl(function()
		Slider(Add(o, "leaveRange", "leaveRange", Settings.VarType.Number, T.LEAVE_RANGE, d.leaveRange),
			10, 200, 5, T.YARDS, T.LEAVE_RANGE_TT)
	end)

	TryControl(Header, T.SEC_POPUP)
	TryControl(Checkbox, o, "hideInCombat", "hideInCombat", T.HIDE_COMBAT, d.hideInCombat, T.HIDE_COMBAT_TT)
	TryControl(Checkbox, o, "sound", "sound", T.SOUND, d.sound)
	TryControl(Checkbox, o, "locked", "locked", T.LOCKED, d.locked, T.LOCKED_TT)
	TryControl(function()
		local setting = Settings.RegisterProxySetting(category, "YANP_POPUP_SCALE", Settings.VarType.Number, T.SCALE, 100,
			function() return math.floor(ns.db.options.popup.scale * 100 + 0.5) end,
			function(v) ns.db.options.popup.scale = math.floor(v + 0.5) / 100 end)
		setting:SetValueChangedCallback(function() Changed("popup.scale") end)
		Slider(setting, 50, 200, 5, T.PERCENT)
	end)
	TryControl(ButtonRow, T.PREVIEW, T.TEST, function() ns.Popup.Test() end)

	TryControl(Header, T.SEC_ITEMS)
	TryControl(function()
		local setting = Add(o, "merge", "merge", Settings.VarType.String, T.MERGE, d.merge)
		Settings.CreateDropdown(category, setting, MergeOptions, T.MERGE_TT)
	end)

	TryControl(Header, T.SEC_PRICES)
	TryControl(function()
		local setting = Add(o, "priceSource", "priceSource", Settings.VarType.String, T.PRICE_SOURCE, d.priceSource)
		Settings.CreateDropdown(category, setting, PriceOptions)
	end)

	TryControl(Header, T.SEC_PROFILES)
	TryControl(ButtonRow, T.SEC_PROFILES, T.EDITOR, function() ns.Editor.Open() end)

	TryControl(Header, T.SEC_MINIMAP)
	TryControl(Checkbox, o.minimap, "show", "minimap.show", T.SHOW_MINIMAP, d.minimap.show)

	Settings.RegisterAddOnCategory(category)
	Options.category = category
end

function Options.Open()
	if ns.InCombat() then
		ns.Print(T.COMBAT)
		return
	end
	if not Options.category then
		ns.Print(T.FAILED)
		return
	end
	Settings.OpenToCategory(Options.category:GetID())
end

ns.OnReady(function()
	if not pcall(Register) then
		Options.category = nil
		ns.Print(T.FAILED)
	elseif Options.partial then
		ns.Print(T.PARTIAL)
	end
end)
