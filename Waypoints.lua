local ADDON, ns = ...
local Waypoints = {}; ns.Waypoints = Waypoints

local L = {
	DONE = "Route done.",
	OTHER = "Not on this continent: %s",
	NONE = "No known source on this continent for the missing items.",
	NO_POS = "Waypoints can't be set here.",
	NO_PIN = "The map pin can't be set for %s.",
	KIND = { vendor = "Vendor", ah = "Auction house", mail = "Mailbox", bank = "Banker", npc = "NPC", drop = "Drop" },
	ITEM = "Item %d",
	YARDS = "%d yd",
	AT = "%s, %s",
}

local CONT = { [0] = 1415, [1] = 1414, [2991] = 2521 }
local ARRIVE, OPENED, LEAVE = 15, 30, 50
local ICON = {
	vendor = "Interface\\GossipFrame\\VendorGossipIcon",
	ah = "Interface\\Minimap\\Tracking\\Auctioneer",
	mail = "Interface\\Minimap\\Tracking\\Mailbox",
	bank = "Interface\\Minimap\\Tracking\\Banker",
	npc = "Interface\\GossipFrame\\AvailableQuestIcon",
	drop = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
}
local STOPS = { vendor = true, ah = true, npc = true, drop = true }
local OPENS = { MERCHANT_SHOW = "vendor", AUCTION_HOUSE_SHOW = "ah", MAIL_SHOW = "mail", BANKFRAME_OPENED = "bank" }
local MARKER = "SuperTrackedFrame"
local HIDE_MAX = 12

local route, idx, routeMap, ticker
local own, prev, setting
-- [itemID, group key or character:key] = { n = up to the rebuy, mail = in your mailbox, bank = in your bank and the
-- Account Bank }; for another character's needs also char and id, the item ID or group name.
local need = {}
local marker, mapWait

local function Dist(x1, y1, x2, y2)
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

-- A stop's item ID, or a group's key (its name).
local function ItemName(key)
	local t = need[key]
	local id = t and t.id or key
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
	local point = C_Map.GetUserWaypoint()
	if type(point) ~= "table" or (canaccesstable and not canaccesstable(point)) then return end
	local map, pos = Plain(point.uiMapID), point.position
	if not map or not pos then return end
	local x, y = Plain(pos.x), Plain(pos.y)
	if x and y then return map, x, y end
end

local function IsTracking()
	return Plain(C_SuperTrack.IsSuperTrackingUserWaypoint()) == true
end

local function ShowsPin()
	local kind = Enum.SuperTrackingType and Enum.SuperTrackingType.UserWaypoint
	if not kind then return true end
	local top = Plain(C_SuperTrack.GetHighestPrioritySuperTrackingType())
	return top == nil or top == kind
end

local function SetPin(map, x, y)
	local ok, point = pcall(UiMapPoint.CreateFromCoordinates, map, x, y)
	if not ok or not point then return false end
	setting = true
	C_Map.SetUserWaypoint(point)
	setting = false
	return true
end

local function ClearPin()
	setting = true
	C_Map.ClearUserWaypoint()
	setting = false
end

local function SetTracked(on)
	C_SuperTrack.SetSuperTrackedUserWaypoint(on and true or false)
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

-- At a mailbox or banker what is there, elsewhere what they do not cover.
local function Left(kind, t)
	if kind == "mail" then return t.mail > 0 end
	if kind == "bank" then return t.bank > 0 end
	return t.n > t.mail + t.bank
end

-- The last mailbox also takes what other characters still lack, to send it.
local function StopItems(stop)
	local out = {}
	for _, id in ipairs(stop.items) do
		local t = need[id]
		if t and (stop.send and t.char or Left(stop.kind, t)) then out[#out + 1] = id end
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
		GameTooltip:AddDoubleLine(ItemName(id), tostring(need[id].n), 1, 1, 1, 1, 1, 1)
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

local function Need(n, ids)
	local St, t = ns.Stock, { n = n, mail = 0, bank = 0 }
	for _, id in ipairs(ids) do
		t.mail, t.bank = t.mail + St.Mail(id), t.bank + St.Bank(id) + St.Account(id)
	end
	return t
end

local function Errand(o)
	return o.char .. ":" .. o.key
end

local function ReadMissing()
	wipe(need)
	for _, e in ipairs(ns.Profiles.Missing()) do need[e.id] = Need(e.rebuy - e.have, { e.id }) end
	for _, g in ipairs(ns.Profiles.MissingGroups()) do need[g.key] = Need(g.rebuy - g.have, g.items) end
	for _, o in ipairs(ns.Others.Needs()) do
		need[Errand(o)] = { n = o.buy + o.mail + o.bank, mail = o.mail, bank = o.bank, char = o.char, id = o.id or o.key }
	end
end

local function Wanted(stop)
	return #StopItems(stop) > 0
end

local function Key(b)
	return b.kind .. ":" .. tostring(b.npc or b.name) .. ":" .. b.x .. ":" .. b.y
end

local function NewStop(b)
	if ToMap(b.map, b.x, b.y) then
		return { kind = b.kind, npc = b.npc, name = b.name, map = b.map, x = b.x, y = b.y, items = {}, key = Key(b) }
	end
	ns.Print(L.NO_PIN:format(b.name or L.KIND[b.kind]))
end

local function Nearest(points, m, x, y)
	local best, bd
	for _, p in ipairs(points) do
		local d = p.map == m and Dist(x, y, p.x, p.y)
		if d and (not bd or d < bd) then best, bd = p, d end
	end
	return best
end

-- Nearest first from x, y; a mailbox after the auction houses, as what you buy there goes to your mailbox, and the
-- mailbox that sends to other characters last.
local function Order(list, x, y)
	local out, ah, send = {}, 0, nil
	for i = #list, 1, -1 do
		if list[i].send then
			send = table.remove(list, i)
		elseif list[i].kind == "ah" then
			ah = ah + 1
		end
	end
	while #list > 0 do
		local bi, bd
		for i, s in ipairs(list) do
			local d = Dist(x, y, s.x, s.y)
			if (ah == 0 or s.kind ~= "mail") and (not bd or d < bd) then bi, bd = i, d end
		end
		local s = table.remove(list, bi)
		if s.kind == "ah" then ah = ah - 1 end
		out[#out + 1] = s
		x, y = s.x, s.y
	end
	out[#out + 1] = send
	return out
end

-- You, or the stop at idx when you are not on the route's map.
local function From()
	local m, x, y = ns.Loc.Player()
	if m == routeMap then return x, y end
	return route[idx].x, route[idx].y
end

-- The stops from i on nearest first from where you are, without those with nothing left to fetch.
local function Reorder(i)
	local x, y = From()
	local rest = {}
	for k = i, #route do
		if Wanted(route[k]) then rest[#rest + 1] = route[k] end
		route[k] = nil
	end
	for _, s in ipairs(Order(rest, x, y)) do route[#route + 1] = s end
end

-- "Route done." only when no stop, passed ones included, has anything left to fetch.
local function Advance()
	ReadMissing()
	Reorder(idx + 1)
	idx = idx + 1
	if not route[idx] then
		for _, s in ipairs(route) do
			if Wanted(s) then return Finish(false) end
		end
		return Finish(true)
	end
	Queue()
	ns.Fire("YANP_ROUTE_CHANGED")
end

function Waypoints.Next()
	if route then Advance() end
end

-- The route moves on when the stop has nothing left to fetch.
local function Check()
	ReadMissing()
	if not Wanted(route[idx]) then Advance() end
end

-- It also moves on when you walk away from a stop you have been to.
local function Tick()
	local stop = route and route[idx]
	if not stop then return end
	local m, x, y = ns.Loc.Player()
	local d = m and m == stop.map and Dist(x, y, stop.x, stop.y) or nil
	if stop.reached and not (d and d <= LEAVE) then return Advance() end
	if d and d <= ARRIVE then stop.reached = true end
	UpdateMarker(stop, d)
end

local function WasAt(key)
	for _, s in ipairs(route) do
		if s.reached and s.key == key then return true end
	end
	return false
end

local function Has(list, v)
	for _, x in ipairs(list) do
		if x == v then return true end
	end
	return false
end

-- What is in your mailbox goes to the mailbox stop left in the route, else to the nearest mailbox unless the route
-- has been there. True when that adds a stop.
local function AddMail()
	local ids = {}
	for id, t in pairs(need) do
		if t.mail > 0 then ids[#ids + 1] = id end
	end
	if #ids == 0 then return false end
	local stop
	for i = idx, #route do
		if route[i].kind == "mail" then stop = route[i] end
	end
	local added = not stop
	if added then
		local x, y = From()
		local p = Nearest(ns.Sources.MailPoints(), routeMap, x, y)
		stop = p and not WasAt(Key(p)) and NewStop(p)
		if not stop then return false end
		route[#route + 1] = stop
	end
	for _, id in ipairs(ids) do
		if not Has(stop.items, id) then stop.items[#stop.items + 1] = id end
	end
	return added
end

-- Bought at the auction house: on its way to your mailbox.
local function Bought()
	if not route then return end
	ReadMissing()
	if AddMail() and not route[idx].reached then
		Reorder(idx)
		Queue()
		ns.Fire("YANP_ROUTE_CHANGED")
	end
	Check()
end

-- One stop per shown source; what is in your mailbox, bank or the Account Bank at the nearest mailbox or banker. What
-- other characters lack is sent from that mailbox at the end.
function Waypoints.Start(missing, area)
	local m, px, py = ns.Loc.Player()
	if not m then return ns.Print(L.NO_POS) end
	area = area or ns.Sources.Here()
	ReadMissing()
	local S, stops, list, other = ns.Sources, {}, {}, {}
	local function Add(b, id)
		if b.map ~= m then
			other[#other + 1] = ItemName(id)
			return
		end
		local key = Key(b)
		local s = stops[key]
		if s == nil then
			s = NewStop(b) or false
			stops[key] = s
			if s then list[#list + 1] = s end
		end
		if s and not Has(s.items, id) then s.items[#s.items + 1] = id end
		return s
	end
	local mailbox = Nearest(ns.Sources.MailPoints(), m, px, py)
	local banker = Nearest(ns.Sources.BankPoints(), m, px, py)
	-- Stops at the mailbox and banker; true when they do not cover what is missing.
	local function FromStock(id, t)
		if t.mail > 0 and mailbox then Add(mailbox, id) end
		if t.bank > 0 and banker then Add(banker, id) end
		return t.n > t.mail + t.bank
	end
	local function Buy(id, b)
		if b and STOPS[b.kind] and b.x then Add(b, id) end
	end
	for _, e in ipairs(missing or ns.Profiles.Missing()) do
		if FromStock(e.id, Need(e.rebuy - e.have, { e.id })) then Buy(e.id, S.Best(e.id, m, px, py, area)) end
	end
	for _, g in ipairs(ns.Profiles.MissingGroups()) do
		if FromStock(g.key, Need(g.rebuy - g.have, g.items)) then Buy(g.key, S.GroupBest(g.items, m, px, py, area)) end
	end
	local function Source(o)
		if o.items then return S.GroupBest(o.items, m, px, py, area) end
		return S.Best(o.id, m, px, py, area)
	end
	for _, o in ipairs(ns.Others.Needs()) do
		local key = Errand(o)
		if FromStock(key, need[key]) then Buy(key, Source(o)) end
		local s = mailbox and Add(mailbox, key)
		if s then s.send = true end
	end
	if #other > 0 then ns.Print(L.OTHER:format(table.concat(other, ", "))) end
	if #list == 0 then
		ns.Print(L.NONE)
		if route then Finish(false) end
		return
	end
	route, idx, routeMap = Order(list, px, py), 1, m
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
	if stop and stop.kind == OPENS[event] then stop.reached = true end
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
	for event in pairs(OPENS) do ns.On(event, OnOpened) end
	for _, event in ipairs({ "YANP_NEEDS_CHANGED", "YANP_STOCK_CHANGED" }) do
		ns.On(event, function()
			if not route then return end
			C_Timer.After(0, function()
				if route then Check() end
			end)
		end)
	end
	ns.On("COMMODITY_PURCHASE_SUCCEEDED", Bought)
	ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", Bought)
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
