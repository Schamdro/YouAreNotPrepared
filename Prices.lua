local ADDON, ns = ...
local P = {}
ns.Prices = P

local T = {
	tsm = "TradeSkillMaster",
	auctionator = "Auctionator",
	fojji = "FojjiCore",
}

P.KEYS = { "tsm", "auctionator", "fojji" }
local TSM_STRING, CALLER = "dbminbuyout", "YouAreNotPrepared"
local ATR_LIFE, THROTTLE = 30, 2
local floor, max, pcall, type = math.floor, math.max, pcall, type

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function readable(t)
	return not secret(t) and type(t) == "table" and not (canaccesstable and not canaccesstable(t))
end
local function copper(v)
	if secret(v) or type(v) ~= "number" or not (v > 0) or v >= 1e13 then return nil end
	return max(1, floor(v + 0.5))
end

local function TSM()
	local api = TSM_API
	return readable(api) and type(api.GetCustomPriceValue) == "function" and api or nil
end
local function ATR()
	local a = Auctionator
	local api = readable(a) and readable(a.API) and a.API.v1
	return readable(api) and type(api.GetAuctionPriceByItemID) == "function" and api or nil
end
local function FOJJI()
	local fc = FojjiCoreNS
	if not readable(fc) or secret(fc.IsForever) or not fc.IsForever then return nil end
	local ah = fc.Auctions
	return readable(ah) and type(ah.Price) == "function" and ah or nil
end
local PRESENT = { tsm = TSM, auctionator = ATR, fojji = FOJJI }

local function TSMPrice(id)
	local api = TSM()
	if not api then return nil end
	local ok, v = pcall(api.GetCustomPriceValue, TSM_STRING, "i:" .. id)
	return ok and copper(v) or nil
end

local atr, atrAt = {}, nil
local function AuctionatorPrice(id)
	local api = ATR()
	if not api then return nil end
	local t = GetTime()
	if not atrAt or t - atrAt > ATR_LIFE or t < atrAt then atr, atrAt = {}, t end
	local v = atr[id]
	if v == nil then
		local ok, p = pcall(api.GetAuctionPriceByItemID, CALLER, id)
		v = ok and copper(p) or false
		atr[id] = v
	end
	return v or nil
end

-- FojjiCore's own scan only: AH.Price would hand out TSM's and Auctionator's prices.
local function FojjiPrice(id)
	local ah = FOJJI()
	if not ah or type(ah.Store) ~= "function" then return nil end
	local ok, v = pcall(function()
		local e = ah.Store().items[id]
		return e and (e.fair or e.min)
	end)
	return ok and copper(v) or nil
end

local GET = { tsm = TSMPrice, auctionator = AuctionatorPrice, fojji = FojjiPrice }

function P.Name(key)
	return T[key] or tostring(key)
end

function P.Available()
	local out = {}
	for _, k in ipairs(P.KEYS) do
		if PRESENT[k]() then out[#out + 1] = k end
	end
	return out
end

function P.Get(id)
	if type(id) ~= "number" or not IsLoggedIn() then return nil end
	local want = ns.db.options.priceSource
	for _, key in ipairs(P.KEYS) do
		if want == "auto" or want == key then
			local v = GET[key](id)
			if v then return v, key end
		end
	end
	return nil
end

local last, scheduled = nil, false
local function Fire()
	last, scheduled = GetTime(), false
	ns.Fire("YANP_PRICES_CHANGED")
end
local function Changed()
	local t = GetTime()
	if last and t >= last and t - last < THROTTLE then
		if not scheduled then
			scheduled = true
			C_Timer.After(THROTTLE - (t - last), Fire)
		end
		return
	end
	Fire()
end

ns.OnReady(function()
	local ah = FOJJI()
	if ah and type(ah.OnChange) == "function" then pcall(ah.OnChange, Changed) end
	local api = ATR()
	if api and type(api.RegisterForDBUpdate) == "function" then
		pcall(api.RegisterForDBUpdate, CALLER, function()
			atr, atrAt = {}, nil
			pcall(Changed)
		end)
	end
end)
