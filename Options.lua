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
	CITY_LEAVE_TT = "Only while something missing can still be bought there or waits in your mailbox or bank.",
	MAIL_ALT_TT = "Not in capital cities, and only while Other characters under Items is on.",
	NEAR_SOURCE = "Near a vendor, auction house or NPC that has missing items",
	NEAR_SOURCE_TT = "In a capital city only when the popup has not opened since you entered it.",
	FLIGHT = "Talking to a flight master near a vendor or auction house that sells missing items",
	FLIGHT_TT = "In a capital city the whole city counts, as well as the flight master range.",
	LEAVE = "Moving away from a vendor that sells missing items",
	TELEPORT = "About to teleport away from where missing items are sold",
	TELEPORT_TT = "Within the leaving distance of a vendor, or anywhere in a capital city that sells them. Casting a teleport, portal or hearthstone, using a teleport item, getting a summon, or pointing at a portal or teleport device. Walk-in portals and teleports from NPCs give no warning.",
	CLASS_BUFF = "Near a group member who can give you a missing class buff",
	RANGE = "Nearby range",
	RANGE_TT = "How close a vendor, auction house, mailbox or group member must be to count as nearby.",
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
	OTHER_CHARS = "Other characters",
	OTHER_CHARS_TT = "Shows what your other characters of this faction have and tells you to log onto them to get it. A character you were told to log onto then shows what to get for the other one. The two mailbox triggers about another character also need it.",
	SEC_BUFFS = "Buffs",
	CLASS_CAPITAL = "Show class buffs in capital cities",
	CLASS_CAPITAL_TT = "Missing class buffs also show while you are in a capital city.",
	CLASS_ALWAYS = "Always show class buffs",
	CLASS_ALWAYS_TT = "Shows missing class buffs even when no one nearby can cast them.",
	SEC_PRICES = "Auction prices",
	PRICE_SOURCE = "Price source",
	FIRST = "First available",
	NOT_LOADED = "Not loaded.",
	SEC_BUY = "Buy lists",
	BUY_VENDOR = "Vendor list",
	BUY_VENDOR_TT = "Near a vendor that sells missing items, shows what to buy there with the total cost and the buy buttons.",
	BUY_AUCTION = "Auction house list",
	BUY_AUCTION_TT = "At the auction house, shows what to buy there with the total cost and the buy buttons.",
	PRICE_WARN = "Price warning",
	PRICE_WARN_TT = "Warns when an auction costs this much more than your last price data.",
	SEC_RAIDS = "Raids",
	RAID_WARN = "Warn at login about raids with no mode",
	RAID_WARN_TT = "Only on max-level characters. Lists the raids that no mode of this character is set up for this week.",
	RAID_ON_TT = "Untick to mute this raid until you tick it again.",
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

	local function Add(tbl, key, path, varType, label, default)
		local variable = "YANP_" .. path:gsub("%.", "_"):upper()
		local setting = Settings.RegisterAddOnSetting(category, variable, key, tbl, varType, label, default)
		setting:SetValueChangedCallback(function() Changed(path) end)
		return setting
	end

	local function Checkbox(tbl, key, path, label, default, tooltip)
		return Settings.CreateCheckbox(category, Add(tbl, key, path, Settings.VarType.Boolean, label, default), tooltip)
	end

	-- Greyed out while Other characters is off.
	local function OtherChars(key, label)
		local init = Checkbox(o.triggers, key, "triggers." .. key, label, d.triggers[key], T.MAIL_ALT_TT)
		init:AddModifyPredicate(function() return o.otherChars end)
		init:AddEvaluateStateCVar("YANP_OTHERCHARS")
	end

	local function Header(text)
		layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
	end

	local function ButtonRow(label, text, onClick)
		layout:AddInitializer(CreateSettingsButtonInitializer(label, text, onClick, nil, false))
	end

	local function Slider(setting, lo, hi, step, fmt, tooltip)
		local opts = Settings.CreateSliderOptions(lo, hi, step)
		opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return fmt:format(math.floor(v + 0.5)) end)
		Settings.CreateSlider(category, setting, opts, tooltip)
	end

	local function RaidRow(id, name)
		local setting = Settings.RegisterProxySetting(category, "YANP_RAID_" .. id, Settings.VarType.Boolean, name, true,
			function()
				local m = ns.char.mute and ns.char.mute[id]
				return not ns.db.options.raidOff[id] and not (type(m) == "number" and m > time())
			end,
			function(v)
				ns.db.options.raidOff[id] = not v or nil
				if v and ns.char.mute then ns.char.mute[id] = nil end
			end)
		setting:SetValueChangedCallback(function() Changed("raidOff") end)
		Settings.CreateCheckbox(category, setting, T.RAID_ON_TT)
	end

	local tr, dt = o.triggers, d.triggers
	TryControl(Header, T.SEC_TRIGGERS)
	TryControl(Checkbox, tr, "cityEnter", "triggers.cityEnter", T.CITY_ENTER, dt.cityEnter)
	TryControl(Checkbox, tr, "cityLeave", "triggers.cityLeave", T.CITY_LEAVE, dt.cityLeave, T.CITY_LEAVE_TT)
	TryControl(OtherChars, "mailAltCity", T.MAIL_ALT_CITY)
	TryControl(OtherChars, "mailAltSource", T.MAIL_ALT_SOURCE)
	TryControl(Checkbox, tr, "nearSource", "triggers.nearSource", T.NEAR_SOURCE, dt.nearSource, T.NEAR_SOURCE_TT)
	TryControl(Checkbox, tr, "flightMaster", "triggers.flightMaster", T.FLIGHT, dt.flightMaster, T.FLIGHT_TT)
	TryControl(Checkbox, tr, "leaveVendor", "triggers.leaveVendor", T.LEAVE, dt.leaveVendor, T.NEAR_SOURCE_TT)
	TryControl(Checkbox, tr, "teleport", "triggers.teleport", T.TELEPORT, dt.teleport, T.TELEPORT_TT)
	TryControl(Checkbox, tr, "classBuff", "triggers.classBuff", T.CLASS_BUFF, dt.classBuff)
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
	TryControl(Checkbox, o, "otherChars", "otherChars", T.OTHER_CHARS, d.otherChars, T.OTHER_CHARS_TT)

	TryControl(Header, T.SEC_BUFFS)
	TryControl(Checkbox, o, "classBuffCapital", "classBuffCapital", T.CLASS_CAPITAL, d.classBuffCapital, T.CLASS_CAPITAL_TT)
	TryControl(Checkbox, o, "classBuffAlways", "classBuffAlways", T.CLASS_ALWAYS, d.classBuffAlways, T.CLASS_ALWAYS_TT)

	TryControl(Header, T.SEC_PRICES)
	TryControl(function()
		local setting = Add(o, "priceSource", "priceSource", Settings.VarType.String, T.PRICE_SOURCE, d.priceSource)
		Settings.CreateDropdown(category, setting, PriceOptions)
	end)

	TryControl(Header, T.SEC_BUY)
	TryControl(Checkbox, o, "buyVendor", "buyVendor", T.BUY_VENDOR, d.buyVendor, T.BUY_VENDOR_TT)
	TryControl(Checkbox, o, "buyAuction", "buyAuction", T.BUY_AUCTION, d.buyAuction, T.BUY_AUCTION_TT)
	TryControl(function()
		Slider(Add(o, "priceWarn", "priceWarn", Settings.VarType.Number, T.PRICE_WARN, d.priceWarn),
			5, 100, 5, T.PERCENT, T.PRICE_WARN_TT)
	end)

	TryControl(Header, T.SEC_RAIDS)
	TryControl(Checkbox, o, "raidWarn", "raidWarn", T.RAID_WARN, d.raidWarn, T.RAID_WARN_TT)
	TryControl(function()
		local seen, off = {}, {}
		for _, r in ipairs(ns.Raids.List()) do
			seen[r.id] = true
			RaidRow(r.id, r.name)
		end
		for id in pairs(o.raidOff) do
			if not seen[id] then off[#off + 1] = id end
		end
		table.sort(off)
		for _, id in ipairs(off) do
			local name = GetRealZoneText(id)
			RaidRow(id, name ~= "" and name or tostring(id))
		end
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
