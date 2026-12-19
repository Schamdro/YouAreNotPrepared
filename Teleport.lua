local ADDON, ns = ...

local L = {
	CASTING = "Casting %s",
	SUMMON_FROM = "Summon from %s to %s",
	SUMMON_TO = "Summon to %s",
	SUMMON = "Summon",
}

local SPELLS = {
	[3561] = "Teleport: Stormwind",
	[3562] = "Teleport: Ironforge",
	[3563] = "Teleport: Undercity",
	[3565] = "Teleport: Darnassus",
	[3566] = "Teleport: Thunder Bluff",
	[3567] = "Teleport: Orgrimmar",
	[1297659] = "Teleport: Dalaran",
	[1308652] = "Teleport: Dalaran",
	[10059] = "Portal: Stormwind",
	[11416] = "Portal: Ironforge",
	[11417] = "Portal: Orgrimmar",
	[11418] = "Portal: Undercity",
	[11419] = "Portal: Darnassus",
	[11420] = "Portal: Thunder Bluff",
	[556] = "Astral Recall",
	[18960] = "Teleport: Moonglade",
	[8690] = "Hearthstone",
	[1315212] = "Scarlet Hearthstone",
	[1312670] = "Crumbling Hearthstone",
	[1235126] = "Hearthstone of the Dawn",
	[419417] = "A Place Very Homelike",
	[23442] = "Dimensional Ripper - Everlook",
	[23453] = "Ultrasafe Transporter: Gadgetzan",
	[1269339] = "Dimensional Transporter - Mt. Hyjal",
	[1226215] = "Semisafe Transporter: New Avalon",
	[1231024] = "Pile of Portiporters",
	[465789] = "Teleport: Elsewhen",
	[461124] = "Answer Call",
	[28148] = "Portal: Karazhan",
	[26373] = "Lunar Festival Invitation",
}

local OBJECTS = {
	["Orb of Command"] = true,
	["Unstable Rift Crystal"] = true,
	["Skyborne Portal to Dalaran"] = true,
}

local SKIP_OBJECTS = {
	["Portal to Inner Maraudon"] = true,
}

local HOVER_AGAIN = 60
local hovered = {}

local function On() return ns.db.options.triggers.teleport end

local function Warn(text)
	local near = ns.Triggers.NearSellers()
	return near ~= nil and ns.Triggers.Fire("teleport", { near = near, context = text })
end

local function Plain(v)
	if ns.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
	return v
end

ns.On("UNIT_SPELLCAST_SENT", function(_, unit, _, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) or not On() then return end
	local name = SPELLS[spellID]
	if name then Warn(L.CASTING:format(name)) end
end)

ns.On("CONFIRM_SUMMON", function()
	if not On() then return end
	local who = Plain(C_SummonInfo.GetSummonConfirmSummoner())
	local where = Plain(C_SummonInfo.GetSummonConfirmAreaName())
	if who and where then
		Warn(L.SUMMON_FROM:format(who, where))
	elseif where then
		Warn(L.SUMMON_TO:format(where))
	else
		Warn(L.SUMMON)
	end
	C_Timer.After(0, function()
		local dialog = StaticPopup_FindVisible("CONFIRM_SUMMON")
		if dialog then dialog:Raise() end
	end)
end)

local function IsTeleporter(name)
	if SKIP_OBJECTS[name] then return false end
	return OBJECTS[name] or name:find("^Portal to ") ~= nil
end

local function OnObjectTooltip(_, data)
	if not On() then return end
	local line = data and data.lines and data.lines[1]
	local name = line and Plain(line.leftText)
	if not name or not IsTeleporter(name) then return end
	local now = GetTime()
	if hovered[name] and now - hovered[name] < HOVER_AGAIN then return end
	if Warn(name) then hovered[name] = now end
end

ns.OnReady(function()
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, OnObjectTooltip)
end)
