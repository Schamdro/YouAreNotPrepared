local ADDON, ns = ...
local Waypoints = {}; ns.Waypoints = Waypoints

local L = {
	DONE = "Route done.",
	OTHER = "Not on this continent: %s",
	NONE = "No known source on this continent for the missing items.",
	NO_POS = "Waypoints can't be set here.",
	NO_PIN = "The map pin can't be set for %s.",
	KIND = { vendor = "Vendor", ah = "Auction house", mail = "Mailbox", npc = "NPC", drop = "Drop" },
	ITEM = "Item %d",
	YARDS = "%d yd",
	AT = "%s, %s",
}

local CONT = { [0] = 1415, [1] = 1414 }
local ARRIVE, OPENED = 15, 30
local ICON = {
	vendor = "Interface\\GossipFrame\\VendorGossipIcon",
	ah = "Interface\\Minimap\\Tracking\\Auctioneer",
	mail = "Interface\\Minimap\\Tracking\\Mailbox",
	npc = "Interface\\GossipFrame\\AvailableQuestIcon",
	drop = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
}
local STOPS = { vendor = true, ah = true, npc = true, drop = true }
local OPENS = { MERCHANT_SHOW = "vendor", AUCTION_HOUSE_SHOW = "ah", MAIL_SHOW = "mail" }
local MARKER = "SuperTrackedFrame"
local HIDE_MAX = 12

local route, idx, ticker
local own, prev, setting
local missingCount = {}
local marker, mapWait

local function Dist(x1, y1, x2, y2)
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

-- A stop's item ID, or a group's key (its name).
local function ItemName(id)
	if type(id) == "string" then return id end
	return C_Item.GetItemNameByID(id) or L.ITEM:format(id)
end

local function Plain(v)
	if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
	return v
end

local function OnMap(m, x, y, mapID)
	local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, m, CreateVector2D(x, y), mapID)
	if ok and pos then return pos.x, pos.y end
end

local function InfoAt(m, x, y)
	local cont = CONT[m]
	if not cont then return end
	local px, py = OnMap(m, x, y, cont)
	if not px then return end
	local ok, info = pcall(C_Map.GetMapInfoAtPosition, cont, px, py)
	if ok and info then return info end
	return C_Map.GetMapInfo(cont)
end

function Waypoints.PlaceName(m, x, y)
	local info = InfoAt(m, x, y)
	return info and info.name
end

local function ToMap(m, x, y)
	local info = InfoAt(m, x, y)
	local id = info and info.mapID
	for _ = 1, 6 do
		if not id or id == 0 then return end
		local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, id)
		if ok and can then
			local mx, my = OnMap(m, x, y, id)
			if mx and mx > 0 and mx < 1 and my > 0 and my < 1 then return id, mx, my end
		end
		local up = C_Map.GetMapInfo(id)
		id = up and up.parentMapID
	end
end

local function ReadPin()
	local ok, point = pcall(C_Map.GetUserWaypoint)
	if not ok or type(point) ~= "table" or (canaccesstable and not canaccesstable(point)) then return end
	local map, pos = Plain(point.uiMapID), point.position
	if not map or not pos then return end
	local x, y = Plain(pos.x), Plain(pos.y)
	if x and y then return map, x, y end
end

local function IsTracking()
	local ok, on = pcall(C_SuperTrack.IsSuperTrackingUserWaypoint)
	return ok and Plain(on) == true
end

local function ShowsPin()
	local kind = Enum.SuperTrackingType and Enum.SuperTrackingType.UserWaypoint
	if not kind then return true end
	local ok, top = pcall(C_SuperTrack.GetHighestPrioritySuperTrackingType)
	top = ok and Plain(top) or nil
	return top == nil or top == kind
end

local function SetPin(map, x, y)
	local ok, point = pcall(UiMapPoint.CreateFromCoordinates, map, x, y)
	if not ok or not point then return false end
	setting = true
	pcall(C_Map.SetUserWaypoint, point)
	setting = false
	return true
end

local function ClearPin()
	setting = true
	pcall(C_Map.ClearUserWaypoint)
	setting = false
end

local function SetTracked(on)
	pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, on and true or false)
end

local function MapOpen()
	return WorldMapFrame and WorldMapFrame:IsShown()
end

local function Same(a, map, x, y)
	return a and a.map == map and math.abs(a.x - x) <= 0.0005 and math.abs(a.y - y) <= 0.0005
end

local function Sync()
	local stop = route and route[idx]
	if stop then
		local map, x, y = ToMap(stop.map, stop.x, stop.y)
		if not map then return end
		if not own then
			local pm, px, py = ReadPin()
			if pm then prev = { map = pm, x = px, y = py, tracked = IsTracking() } end
		end
		if not SetPin(map, x, y) then return end
		local rm, rx, ry = ReadPin()
		if rm and rm == map and math.abs(rx - x) <= 0.01 and math.abs(ry - y) <= 0.01 then
			own = { map = rm, x = rx, y = ry, stop = stop }
		else
			own = { map = map, x = x, y = y, stop = stop }
		end
		SetTracked(true)
		C_Timer.After(0.2, function()
			if own and route and not ns.InCombat() and not MapOpen() and not IsTracking() then SetTracked(true) end
		end)
	else
		if own then
			own = nil
			if prev then
				SetPin(prev.map, prev.x, prev.y)
				SetTracked(prev.tracked)
			else
				SetTracked(false)
				ClearPin()
			end
		end
		prev = nil
	end
end

local function Queue()
	ns.AfterCombat("YANP_Waypoint", function()
		if MapOpen() then
			if not mapWait then
				mapWait = true
				C_Timer.After(0.5, function()
					mapWait = false
					Queue()
				end)
			end
			return
		end
		Sync()
	end)
end

local fadeFrame, fade, fadeAlpha, fadeGuard, fadeAt, fadeN

local function MarkerAlpha(f, a)
	fadeGuard = true
	pcall(f.SetAlpha, f, a)
	fadeGuard = false
end

local function OnMarkerAlpha(f, a)
	if fadeGuard or f ~= fadeFrame then return end
	if type(Plain(a)) == "number" then fadeAlpha = a end
	if not fade then return end
	local now = GetTime()
	if fadeAt ~= now then fadeAt, fadeN = now, 0 end
	fadeN = fadeN + 1
	if fadeN <= HIDE_MAX then MarkerAlpha(f, 0) end
end

local function Fade(on)
	if on == (fade == true) then return end
	if on and not fadeFrame then
		local f = _G[MARKER]
		if type(f) ~= "table" or type(f.SetAlpha) ~= "function" then return end
		local ok, a = pcall(f.GetAlpha, f)
		if ok and type(Plain(a)) == "number" then fadeAlpha = a end
		if not pcall(hooksecurefunc, f, "SetAlpha", OnMarkerAlpha) then return end
		fadeFrame = f
	end
	if not fadeFrame then return end
	fade = on
	if on then
		MarkerAlpha(fadeFrame, 0)
	elseif fadeAlpha then
		MarkerAlpha(fadeFrame, fadeAlpha)
	end
end

local function StopItems(stop)
	local out = {}
	for _, id in ipairs(stop.items) do
		if missingCount[id] then out[#out + 1] = id end
	end
	return out
end

local function OnHitEnter(self)
	local stop = own and own.stop
	if not stop then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(stop.name or L.KIND[stop.kind])
	GameTooltip:AddLine(L.KIND[stop.kind], 0.8, 0.8, 0.8)
	for _, id in ipairs(StopItems(stop)) do
		GameTooltip:AddDoubleLine(ItemName(id), tostring(missingCount[id]), 1, 1, 1, 1, 1, 1)
	end
	GameTooltip:Show()
end

local function OnHitLeave(self)
	if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

local function BuildMarker()
	local f = CreateFrame("Frame", "YouAreNotPreparedMarker", UIParent)
	f:Hide()
	f:SetSize(64, 60)
	f:SetFrameStrata("BACKGROUND")
	f:EnableMouse(false)
	f:SetAlpha(0.9)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetSize(26, 26)
	f.icon:SetPoint("CENTER", f, "CENTER", 0, 6)
	f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.label:SetPoint("TOP", f.icon, "BOTTOM", 0, -2)
	f.label:SetWidth(220)
	f.label:SetWordWrap(false)
	f.where = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.where:SetPoint("TOP", f.label, "BOTTOM", 0, -1)
	f.where:SetWidth(220)
	f.where:SetWordWrap(false)
	local hit = CreateFrame("Frame", nil, f)
	hit:SetAllPoints(f.icon)
	hit:EnableMouse(false)
	if hit.SetMouseClickEnabled and hit.SetMouseMotionEnabled then
		hit:SetMouseClickEnabled(false)
		hit:SetMouseMotionEnabled(true)
		hit:SetScript("OnEnter", OnHitEnter)
		hit:SetScript("OnLeave", OnHitLeave)
		hit:SetScript("OnHide", OnHitLeave)
	end
	return f
end

local function HideMarker()
	if marker then marker:Hide() end
	Fade(false)
end

local function NavFrame()
	if not own or not IsTracking() or not ShowsPin() then return end
	local pm, px, py = ReadPin()
	if not pm or not Same(own, pm, px, py) then return end
	local ok, nav = pcall(C_Navigation.GetFrame)
	if ok and nav and not (issecretvalue and issecretvalue(nav)) then return nav end
end

local function UpdateMarker(stop, d)
	local nav = own and own.stop == stop and NavFrame()
	if not nav then return HideMarker() end
	marker = marker or BuildMarker()
	if marker.anchor ~= nav then
		marker:ClearAllPoints()
		marker:SetPoint("CENTER", nav, "CENTER", 0, -6)
		marker.anchor = nav
	end
	local names = {}
	for _, id in ipairs(StopItems(stop)) do names[#names + 1] = ItemName(id) end
	marker.icon:SetTexture(ICON[stop.kind])
	marker.label:SetText(table.concat(names, ", "))
	local name = stop.name or L.KIND[stop.kind]
	marker.where:SetText(d and L.AT:format(name, L.YARDS:format(d + 0.5)) or name)
	local okC, clamped = pcall(C_Navigation.WasClampedToScreen)
	local edge = okC and Plain(clamped) == true
	marker.label:SetShown(not edge)
	marker.where:SetShown(not edge)
	marker:Show()
	Fade(true)
end

local function Finish(done)
	route, idx = nil, nil
	if ticker then ticker:Cancel(); ticker = nil end
	HideMarker()
	Queue()
	if done then ns.Print(L.DONE) end
	ns.Fire("YANP_ROUTE_CHANGED")
end

local function ReadMissing()
	wipe(missingCount)
	for _, e in ipairs(ns.Profiles.Missing()) do missingCount[e.id] = e.missing end
	for _, g in ipairs(ns.Profiles.MissingGroups()) do missingCount[g.key] = g.missing end
end

local function Wanted(stop)
	return #StopItems(stop) > 0
end

function Waypoints.Next()
	if not route then return end
	ReadMissing()
	idx = idx + 1
	while route[idx] and not Wanted(route[idx]) do idx = idx + 1 end
	if not route[idx] then return Finish(true) end
	Queue()
	ns.Fire("YANP_ROUTE_CHANGED")
end

local function Tick()
	local stop = route and route[idx]
	if not stop then return end
	local m, x, y = ns.Loc.Player()
	local d = m and m == stop.map and Dist(x, y, stop.x, stop.y) or nil
	if d and d <= ARRIVE then return Waypoints.Next() end
	UpdateMarker(stop, d)
end

local function NearestMail(m, x, y)
	local best, bd
	for _, p in ipairs(ns.Sources.MailPoints()) do
		local d = p.map == m and Dist(x, y, p.x, p.y)
		if d and (not bd or d < bd) then best, bd = p, d end
	end
	return best
end

-- One stop per shown source; items in your mailbox go to the nearest mailbox.
function Waypoints.Start(missing, area)
	local m, px, py = ns.Loc.Player()
	if not m then return ns.Print(L.NO_POS) end
	area = area or ns.Sources.Here()
	local groups, list, other = {}, {}, {}
	local function Add(b, id)
		if b.map ~= m then
			other[#other + 1] = ItemName(id)
			return
		end
		local key = b.kind .. ":" .. tostring(b.npc or b.name) .. ":" .. b.x .. ":" .. b.y
		local g = groups[key]
		if g == nil then
			g = ToMap(b.map, b.x, b.y) ~= nil
				and { kind = b.kind, npc = b.npc, name = b.name, map = b.map, x = b.x, y = b.y, items = {} }
			groups[key] = g
			if g then list[#list + 1] = g else ns.Print(L.NO_PIN:format(b.name or L.KIND[b.kind])) end
		end
		if g then g.items[#g.items + 1] = id end
	end
	local mailbox = NearestMail(m, px, py)
	for _, e in ipairs(missing or ns.Profiles.Missing()) do
		local mail = ns.Stock.Mail(e.id)
		if mail > 0 and mailbox then Add(mailbox, e.id) end
		if e.missing > mail + ns.Stock.Bank(e.id) + ns.Stock.Account(e.id) then
			local b = ns.Sources.Best(e.id, m, px, py, area)
			if b and STOPS[b.kind] and b.x then Add(b, e.id) end
		end
	end
	for _, t in ipairs(ns.Profiles.MissingGroups()) do
		local mail, stock = 0, 0
		for _, id in ipairs(t.items) do
			local n = ns.Stock.Mail(id)
			mail, stock = mail + n, stock + n + ns.Stock.Bank(id) + ns.Stock.Account(id)
		end
		if mail > 0 and mailbox then Add(mailbox, t.key) end
		if t.missing > stock then
			local b = ns.Sources.GroupBest(t.items, m, px, py, area)
			if b and STOPS[b.kind] and b.x then Add(b, t.key) end
		end
	end
	if #other > 0 then ns.Print(L.OTHER:format(table.concat(other, ", "))) end
	local stops, cx, cy = {}, px, py
	while #list > 0 do
		local bi, bd
		for i, g in ipairs(list) do
			local d = Dist(cx, cy, g.x, g.y)
			if not bd or d < bd then bi, bd = i, d end
		end
		local g = table.remove(list, bi)
		stops[#stops + 1] = g
		cx, cy = g.x, g.y
	end
	if #stops == 0 then
		ns.Print(L.NONE)
		if route then Finish(false) end
		return
	end
	ReadMissing()
	route, idx = stops, 1
	if not ticker then ticker = C_Timer.NewTicker(0.25, Tick) end
	Queue()
	ns.Fire("YANP_ROUTE_CHANGED")
end

function Waypoints.Stop()
	if route then Finish(false) end
end

function Waypoints.Active()
	return route ~= nil
end

local function NearStop(range)
	local stop = route and route[idx]
	if not stop then return false end
	local m, x, y = ns.Loc.Player()
	return m == stop.map and Dist(x, y, stop.x, stop.y) <= range and stop
end

local function OnOpened(event)
	local stop = NearStop(OPENED)
	if stop and stop.kind == OPENS[event] then Waypoints.Next() end
end

local function Save()
	ns.char.wp = own and { own = { map = own.map, x = own.x, y = own.y }, prev = prev } or nil
end

local function Resume()
	local wp = ns.char.wp
	ns.char.wp = nil
	if route or own or type(wp) ~= "table" or type(wp.own) ~= "table" then return end
	local map, x, y = ReadPin()
	if map and Same(wp.own, map, x, y) then
		own, prev = wp.own, type(wp.prev) == "table" and wp.prev or nil
		Queue()
	end
end

ns.OnReady(function()
	local resumed
	ns.On("PLAYER_ENTERING_WORLD", function()
		if resumed then return end
		resumed = true
		Resume()
	end)
	ns.On("PLAYER_LOGOUT", Save)
	ns.On("MERCHANT_SHOW", OnOpened)
	ns.On("AUCTION_HOUSE_SHOW", OnOpened)
	ns.On("MAIL_SHOW", OnOpened)
	ns.On("YANP_NEEDS_CHANGED", function()
		if not route then return end
		C_Timer.After(0, function()
			if not route then return end
			ReadMissing()
			if not Wanted(route[idx]) then Waypoints.Next() end
		end)
	end)
	ns.On("USER_WAYPOINT_UPDATED", function()
		if setting or not own then return end
		local map, x, y = ReadPin()
		if not map then
			own = nil
			if route then C_Timer.After(0, Waypoints.Next) end
		elseif not Same(own, map, x, y) then
			prev = { map = map, x = x, y = y, tracked = IsTracking() }
			own = nil
		end
	end)
end)
