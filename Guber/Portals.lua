-- Guber: Mages who sell portals to a city in the Trade, Services or General channel, or with a /yell. Only listened to: nothing is sent.

local _, own = ...
local W = Wuber
local Portals = { by = {} } -- by[key] = { name, key, to = { city, ... }, from, price, note, at }
own.Portals = Portals

local KEEP, MOST = 600, 60 -- seconds an offer stays after it was last said; offers at most

local BUYS = { "wtb", "lf", "lfm", "lf1m", "iso", "looking for", "need", "want", "buying", "any mage", "any mages", "anyone", "can someone", "can i" }
local SELLS = { "wts", "selling", "sell", "sells", "offering", "for sale" }
local OFFERS = { "available", "pst", "whisper", "w me", "msg me", "open", "up", "tips", "cheap" } -- (with the word "portal", and nothing of BUYS)
local ASKS = { "anyone selling", "anybody selling", "mage selling", "mages selling", "someone selling", "who sells", "any free", "dark portal" }

local function readable(v)
	if type(canaccessvalue) == "function" and not canaccessvalue(v) then return nil end
	return type(v) == "string" and v ~= "" and v or nil
end
local function hasOne(line, list)
	for _, words in ipairs(list) do if line:find(" " .. words .. " ", 1, true) then return true end end
	return false
end

-- { { name = a city of this character's side, words = { as it is written, ... } }, ... }
local cities
local function readCities()
	cities = {}
	for _, p in ipairs(type(W.PLACES) == "table" and W.PLACES or {}) do
		if p.kind == "city" and (type(W.PlaceForMe) ~= "function" or W.PlaceForMe(p)) then
			local c = { name = p.name, words = { p.name:lower() } }
			for _, n in ipairs(p.names or {}) do c.words[#c.words + 1] = n end
			cities[#cities + 1] = c
		end
	end
end

-- The cities of this character's side by name, and the one the player is in or nil
function Portals.Cities()
	if not cities then readCities() end
	local names, here, zone = {}, nil, (readable(GetZoneText()) or ""):lower()
	for i, c in ipairs(cities) do
		names[i] = c.name
		if zone == (W.PlaceLabel(c.name) or c.name):lower() then here = c.name end
		for _, n in ipairs(c.words) do if n == zone then here = c.name end end
	end
	return names, here
end

-- The first price in a text of small letters, in copper: "50s", "1g 50s", "1.5g", "2 gold". nil: none.
local function firstPrice(s)
	local at, copper
	local function try(pattern, worth)
		local i, _, a, b = s:find(pattern)
		if i and (not at or i < at) then
			local n = worth(tonumber(a), tonumber(b))
			if n and n > 0 and n <= 1000000 then at, copper = i, n end
		end
	end
	try("%f[%d](%d+)%s*g%s*(%d%d?)s?%f[^%w]", function(g, sil) return g * 10000 + sil * 100 end) -- (first: at one spot it says more than "1g")
	try("%f[%d](%d+%.?%d*)%s*g%f[%A]", function(g) return g and math.floor(g * 10000 + 0.5) end)
	try("%f[%d](%d+%.?%d*)%s*gold%f[%A]", function(g) return g and math.floor(g * 10000 + 0.5) end)
	try("%f[%d](%d+)%s*s%f[%A]", function(sil) return sil * 100 end)
	try("%f[%d](%d+)%s*silver%f[%A]", function(sil) return sil * 100 end)
	return copper
end

-- "Free ports", "Portals to UC free!": the portal itself is free, not the water that comes with it
local function isFree(low, line, portal)
	if low:find("?", 1, true) then return false end
	if line:find(" free portals? ") or line:find(" free ports? ") or line:find(" free mage port") then return true end
	local part = (low:sub(portal):match("^[^,;.!&+]+") or ""):gsub("%sand%s.*", "")
	local _, last = part:find("%f[%a]free%f[%A]")
	return last ~= nil and not part:find("^%s+%a", last + 1)
end

-- What a line offers: the cities it goes to (empty: any), the city it starts in or nil, the price (0: free) or nil. nil: no offer of a portal.
function Portals.Read(text)
	local low = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "")
	-- ("if" is Ironforge only in capitals)
	low = low:gsub("%f[%a]IF%f[%A]", "ironforge"):lower():gsub("[%-=]*>+", " to ")
	local portal = low:find("%f[%a]portals?%f[%A]") or low:find("%f[%a]ports?%f[%A]")
	if not portal then return nil end
	local line = " " .. low:gsub("[^%w\128-\255]+", " ") .. " "
	local price = firstPrice(low:sub(portal)) or firstPrice(low) or isFree(low, line, portal) and 0 or nil
	local sells = hasOne(line, SELLS)
	if hasOne(line, ASKS) or not sells and hasOne(line, BUYS) or line:find(" wtb ", 1, true) and not line:find(" wts ", 1, true) then return nil end
	local many = line:find(" portals ", 1, true) and not low:find("?", 1, true)
	local offers = sells or price or many and line:find("^ +portals ") or (line:find(" portals? ") or line:find(" ports ", 1, true) and not low:find("?", 1, true)) and hasOne(line, OFFERS)
	if not offers and not many then return nil end
	if not cities then readCities() end
	local to, from = {}, nil
	for _, c in ipairs(cities) do
		local first
		for _, n in ipairs(c.words) do
			local start = 1
			while n ~= "if" do
				local i, j = line:find(" " .. n .. " ", start, true)
				if not i then break end
				local word = line:sub(1, i - 1):match("(%S+)$")
				if word == "from" or word == "in" or word == "at" or line:sub(j, j + 3) == " to " then from = c.name
				elseif not first or i < first then first = i end
				start = j
			end
		end
		if first then to[#to + 1] = { first, c.name } end
	end
	if not offers and #to == 0 then return nil end -- ("portals to UC and TB" is an offer, "I like portals" is none)
	table.sort(to, function(a, b) return a[1] < b[1] end)
	for i, t in ipairs(to) do to[i] = t[2] end
	return to, from, price
end

local function isMage(guid)
	guid = readable(guid)
	if not guid or type(GetPlayerInfoByGUID) ~= "function" then return true end
	local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
	class = ok and readable(class) or nil
	return class == nil or class == "MAGE" -- (the game doesn't know yet: the words count)
end

-- The offers that still stand, as { entry, ... }
function Portals.List()
	local out, now = {}, GetTime()
	for key, e in pairs(Portals.by) do
		if now - e.at > KEEP then Portals.by[key] = nil else out[#out + 1] = e end
	end
	return out
end

local function heard(event, text, sender, _, _, _, _, zoneID, _, channel, _, _, guid)
	text, sender = readable(text), readable(sender)
	if not text or not sender or not text:lower():find("port", 1, true) then return end
	local near = event == "CHAT_MSG_YELL" -- (a yell and General are heard in the same city only)
	if event == "CHAT_MSG_CHANNEL" then
		channel = (readable(channel) or ""):lower()
		local known = not (type(canaccessvalue) == "function" and not canaccessvalue(zoneID))
		if known and (zoneID == 2 or zoneID == 42) then channel = "trade" elseif known and zoneID == 1 then channel = "general" end
		near = channel:find("^general") ~= nil
		if not near and not channel:find("trade", 1, true) and not channel:find("services", 1, true) then return end
	end
	local to, from, price = Portals.Read(text)
	if not to or not isMage(guid) then return end
	local name = W.CleanName(sender)
	local key = name and W.Key(name)
	if not key or key == W.myKey then return end
	if not from and near then
		local _, here = Portals.Cities()
		from = here
	end
	local list = Portals.List()
	if #list >= MOST and not Portals.by[key] then
		table.sort(list, function(a, b) return a.at < b.at end)
		Portals.by[list[1].key] = nil
	end
	local e = Portals.by[key] or {}
	e.name, e.key, e.to, e.from, e.price, e.note, e.at, e.words = name, key, to, from, price, W.Clean(text, 255), GetTime(), nil
	Portals.by[key] = e
	if Guber and Guber.Soon then Guber.Soon() end
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_CHANNEL")
events:RegisterEvent("CHAT_MSG_YELL")
events:SetScript("OnEvent", function(_, event, ...) heard(event, ...) end)
