local ADDON, ns = ...

local T = {
	PREFIX = "|cff66ff33You Are Not Prepared|r: ",
	PRIMARY = "Primary",
	SECONDARY = "Secondary",
	HELP = "Commands:",
	HELP_LINES = {
		"/yanp - open or close the profile editor",
		"/yanp show - show the missing items",
		"/yanp test - test mode for the popup",
		"/yanp settings - open the settings",
		"/yanp clear - clear the waypoints",
	},
}

ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"

local function IsSecret(v)
	return issecretvalue ~= nil and issecretvalue(v) == true
end
ns.IsSecret = IsSecret

local function ReportError(err)
	local handler = geterrorhandler and geterrorhandler()
	if handler then handler(err) end
end

local frame = CreateFrame("Frame")
local handlers = {}

local function Dispatch(event, ...)
	local list = handlers[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], event, ...)
		if not ok then ReportError(err) end
	end
end
frame:SetScript("OnEvent", function(_, event, ...) Dispatch(event, ...) end)

function ns.On(event, fn)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
		if event:sub(1, 5) ~= "YANP_" then pcall(frame.RegisterEvent, frame, event) end
	end
	list[#list + 1] = fn
end

function ns.Fire(msg, ...)
	Dispatch(msg, ...)
end

local DEFAULTS = {
	nextId = 1,
	profiles = {},
	chars = {},
	prefs = {},
	accountBank = {},
	accountItems = {},
	learned = { vendors = {}, ah = {}, mail = {}, bank = {} },
	options = {
		triggers = { cityEnter = true, cityLeave = false, mailAltCity = true, mailAltSource = false, nearSource = false,
			flightMaster = true, leaveVendor = true, teleport = true, classBuff = true },
		range = 30, flightRange = 100, leaveRange = 50, hideInCombat = false, sound = true, locked = true,
		merge = "stack", otherChars = true,
		priceSource = "auto",
		classBuffCapital = false, classBuffAlways = false,
		raidWarn = true, raidOff = {},
		buyVendor = true, buyAuction = true, priceWarn = 20,
		minimap = { show = true, angle = 225 },
		popup = { p = "TOP", rp = "TOP", x = 0, y = -160, scale = 1 },
		editor = {},
	},
}
ns.DEFAULTS = DEFAULTS

local function Fill(db, defaults)
	for key, default in pairs(defaults) do
		if type(db[key]) ~= type(default) then
			db[key] = type(default) == "table" and {} or default
		end
		if type(default) == "table" then Fill(db[key], default) end
	end
end

local function OneOf(v, default, ...)
	for i = 1, select("#", ...) do
		if v == select(i, ...) then return v end
	end
	return default
end

local function InRange(v, lo, hi, default)
	if v ~= v or v < lo or v > hi then return default end
	return v
end

local function InitDB()
	if type(YouAreNotPreparedDB) ~= "table" then YouAreNotPreparedDB = {} end
	local db = YouAreNotPreparedDB
	Fill(db, DEFAULTS)
	local o, d = db.options, DEFAULTS.options
	o.merge = OneOf(o.merge, d.merge, "stack", "highest")
	o.priceSource = OneOf(o.priceSource, d.priceSource, "auto", "tsm", "auctionator", "fojji")
	o.range = InRange(o.range, 10, 100, d.range)
	o.flightRange = InRange(o.flightRange, 20, 300, d.flightRange)
	o.leaveRange = InRange(o.leaveRange, 10, 200, d.leaveRange)
	o.priceWarn = InRange(o.priceWarn, 5, 100, d.priceWarn)
	for id, v in pairs(o.raidOff) do
		if type(id) ~= "number" or v ~= true then o.raidOff[id] = nil end
	end
	for id, v in pairs(db.prefs) do
		if type(id) ~= "number" or (v ~= "vendor" and v ~= "ah") then db.prefs[id] = nil end
	end
	o.popup.scale = InRange(o.popup.scale, 0.5, 2, d.popup.scale)
	o.minimap.angle = InRange(o.minimap.angle, -1e6, 1e6, d.minimap.angle)
	db.nextId = InRange(math.floor(db.nextId), 1, 1e9, 1)
	ns.db = db
end

local function CharKey()
	local name, second = UnitName("player")
	if IsSecret(name) or type(name) ~= "string" or name == "" then return "Unknown" end
	if not IsSecret(second) and type(second) == "string" and second ~= "" and not second:find("%d") then
		return name .. " " .. second
	end
	return name
end

local function SetupChar()
	ns.charKey = CharKey()
	local c = ns.db.chars[ns.charKey]
	if type(c) ~= "table" then
		c = {}
		ns.db.chars[ns.charKey] = c
	end
	local faction = UnitFactionGroup("player")
	local _, class = UnitClass("player")
	ns.faction = not IsSecret(faction) and faction or nil
	c.name = ns.charKey
	c.faction = ns.faction or c.faction or ""
	c.class = not IsSecret(class) and class or c.class or ""
	if type(c.assign) ~= "table" then c.assign = {} end
	if type(c.modes) ~= "table" then c.modes = {} end
	if type(c.last) ~= "table" then c.last = {} end
	ns.char = c
end

local ready, waiting, lastGroup = false, {}, nil

function ns.OnReady(fn)
	if ready then
		local ok, err = pcall(fn)
		if not ok then ReportError(err) end
	else
		waiting[#waiting + 1] = fn
	end
end

local function Start()
	if ready or not ns.db or not IsLoggedIn() then return end
	SetupChar()
	lastGroup = ns.SpecGroup()
	ready = true
	for i = 1, #waiting do
		local ok, err = pcall(waiting[i])
		if not ok then ReportError(err) end
	end
	waiting = nil
end

ns.On("ADDON_LOADED", function(_, name)
	if name ~= ADDON or ns.db then return end
	InitDB()
	Start()
end)
ns.On("PLAYER_LOGIN", Start)

function ns.SpecGroup()
	local g = C_SpecializationInfo.GetActiveSpecGroup()
	return g == 2 and 2 or 1
end

function ns.NumSpecGroups()
	local n = GetNumSpecGroups and GetNumSpecGroups()
	if IsSecret(n) or type(n) ~= "number" then return 1 end
	return n >= 2 and 2 or 1
end

function ns.SpecName(group)
	if group == 2 then return DUAL_SPEC_SECONDARY or T.SECONDARY end
	return DUAL_SPEC_PRIMARY or T.PRIMARY
end

ns.On("ACTIVE_TALENT_GROUP_CHANGED", function()
	lastGroup = ns.SpecGroup()
	if ready then ns.Fire("YANP_NEEDS_CHANGED") end
end)
ns.On("PLAYER_TALENT_UPDATE", function()
	local g = ns.SpecGroup()
	if lastGroup and g ~= lastGroup and ready then ns.Fire("YANP_NEEDS_CHANGED") end
	lastGroup = g
end)

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(T.PREFIX .. tostring(msg))
end

function ns.Money(copper)
	copper = math.max(0, math.floor((tonumber(copper) or 0) + 0.5))
	local f = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or GetCoinTextureString
	if f then
		local ok, text = pcall(f, copper)
		if ok and not IsSecret(text) and type(text) == "string" and text ~= "" then return text end
	end
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	if g > 0 then return ("%dg %ds %dc"):format(g, s, c) end
	if s > 0 then return ("%ds %dc"):format(s, c) end
	return ("%dc"):format(c)
end

-- Asks the client to load an item, but not again once a load of it failed.
local failed = {}
function ns.LoadItem(id)
	if not failed[id] then C_Item.RequestLoadItemDataByID(id) end
end
ns.On("ITEM_DATA_LOAD_RESULT", function(_, id, ok)
	if not ok then failed[id] = true end
end)

function ns.InCombat()
	local a = UnitAffectingCombat("player")
	local b = InCombatLockdown()
	if IsSecret(a) or IsSecret(b) then return true end
	return (a or b) and true or false
end

local queue = {}

function ns.AfterCombat(key, fn)
	for i = #queue, 1, -1 do
		if queue[i].key == key then table.remove(queue, i) end
	end
	if not ns.InCombat() then
		fn()
	else
		queue[#queue + 1] = { key = key, fn = fn }
	end
end

ns.On("PLAYER_REGEN_ENABLED", function()
	local list = queue
	queue = {}
	for i = 1, #list do
		local ok, err = pcall(list[i].fn)
		if not ok then ReportError(err) end
	end
end)

local COMMANDS = {
	show = function() ns.Popup.Show("manual") end,
	test = function() ns.Popup.Test() end,
	settings = function() ns.Options.Open() end,
	clear = function() ns.Waypoints.Stop() end,
}

SLASH_YOUARENOTPREPARED1 = "/yanp"
SlashCmdList.YOUARENOTPREPARED = function(msg)
	local cmd = strtrim(msg or ""):lower()
	if cmd == "" then
		ns.Editor.Toggle()
	elseif COMMANDS[cmd] then
		COMMANDS[cmd]()
	else
		ns.Print(T.HELP)
		for _, line in ipairs(T.HELP_LINES) do DEFAULT_CHAT_FRAME:AddMessage("  " .. line) end
	end
end
