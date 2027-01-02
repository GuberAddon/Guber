-- Guber: who advertises in the Trade, Services or General channel, or with a /yell: Mages who sell portals to a city (Portals), and
-- summoners (Ads). Only listened to: nothing is sent.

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

-- { { name = a city of this character's side, words = { as it is written, ... } }, ... }; side: whose they are, as the game may not know yet
local cities, side
local function readCities()
	local now = W.Faction()
	if cities and side == now then return end
	cities, side = {}, now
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
	readCities()
	local names, here, zone = {}, nil, (readable(GetZoneText()) or ""):lower()
	for i, c in ipairs(cities) do
		names[i] = c.name
		if zone == (W.PlaceLabel(c.name) or c.name):lower() then here = c.name end
		for _, n in ipairs(c.words) do if n == zone then here = c.name end end
	end
	return names, here
end

-- The first price in a text of small letters, in copper, and where it ends: "50s", "1g 50s", "1.5g", "2 gold". nil: none.
local function firstPrice(s)
	local at, copper, stop
	local function try(pattern, worth)
		local i, j, a, b = s:find(pattern)
		if i and (not at or i < at) then
			local n = worth(tonumber(a), tonumber(b))
			if n and n > 0 and n <= 1000000 then at, copper, stop = i, n, j end
		end
	end
	try("%f[%d](%d+)%s*g%s*(%d%d?)s?%f[^%w]", function(g, sil) return g * 10000 + sil * 100 end) -- (first: at one spot it says more than "1g")
	try("%f[%d](%d+%.?%d*)%s*g%f[%A]", function(g) return g and math.floor(g * 10000 + 0.5) end)
	try("%f[%d](%d+%.?%d*)%s*gold%f[%A]", function(g) return g and math.floor(g * 10000 + 0.5) end)
	try("%f[%d](%d+)%s*s%f[%A]", function(sil) return sil * 100 end)
	try("%f[%d](%d+)%s*silver%f[%A]", function(sil) return sil * 100 end)
	return copper, stop
end

-- "Free ports", "Portals to UC free!": the portal itself is free, not the water that comes with it
local function isFree(low, line, portal)
	if low:find("?", 1, true) then return false end
	if line:find(" free portals? ") or line:find(" free ports? ") or line:find(" free mage port") then return true end
	local part = (low:sub(portal):match("^[^,;.!&+]+") or ""):gsub("%sand%s.*", "")
	local _, last = part:find("%f[%a]free%f[%A]")
	return last ~= nil and not part:find("^%s+%a", last + 1)
end

-- A line in small letters, with Ironforge in full: "IF" in capitals, and for the Alliance a small "if" that stands among cities or
-- after "to" ("sw/if/darn", "port to if 1g"), not the word "if" ("pst if you need one").
local AMONG, TALK = {}, {}
for w in ("sw stormwind darn darnassus theramore to from and or"):gmatch("%a+") do AMONG[w] = true end
for w in ("you u ur your youre ya yall interested need needed needing anyone someone any anybody not no i im id its it they he she we want wanted wanting the a an there that this possible ppl people can busy online looking"):gmatch("%a+") do TALK[w] = true end
local function small(text)
	local s = text:gsub("%f[%a]IF%f[%A]", "ironforge"):lower()
	if W.Faction() ~= "A" then return s end
	return (s:gsub("()%f[%a]if%f[%A]()", function(i, j)
		local before, after = s:sub(1, i - 1), s:sub(j)
		local last, following = before:match("(%w+)%W*$"), after:match("^%W*(%w+)")
		if TALK[following] then return nil end
		if before:find("[/,&+>|]%s*$") or after:find("^%s*[/,&+|]") or AMONG[last] or AMONG[following] then return "ironforge" end
	end))
end

-- What a line offers: the cities it goes to (empty: any), the city it starts in or nil, the price (0: free) or nil. nil: no offer of a portal.
function Portals.Read(text)
	local low = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "")
	low = small((low:gsub("[%-=]*>+", " to ")))
	local portal = low:find("%f[%a]portals?%f[%A]") or low:find("%f[%a]ports?%f[%A]")
	if not portal then return nil end
	local line = " " .. low:gsub("[^%w\128-\255]+", " ") .. " "
	local price = firstPrice(low:sub(portal)) or firstPrice(low) or isFree(low, line, portal) and 0 or nil
	local sells = hasOne(line, SELLS)
	if hasOne(line, ASKS) or not sells and hasOne(line, BUYS) or line:find(" wtb ", 1, true) and not line:find(" wts ", 1, true) then return nil end
	local many = line:find(" portals ", 1, true) and not low:find("?", 1, true)
	local offers = sells or price or many and line:find("^ +portals ") or (line:find(" portals? ") or line:find(" ports ", 1, true) and not low:find("?", 1, true)) and hasOne(line, OFFERS)
	if not offers and not many then return nil end
	readCities()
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

-- nil: the game doesn't know yet
local function classOf(guid)
	guid = readable(guid)
	if not guid or type(GetPlayerInfoByGUID) ~= "function" then return nil end
	local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
	return ok and readable(class) or nil
end

---------------------------------------------------------------------------
-- Summoners
---------------------------------------------------------------------------

local Ads = { by = {} } -- by[key] = { name, key, go = { place, ... }, price, more, note, at }; more: there are higher prices too
own.Ads = Ads

local SUMMON = { "summon", "summons", "summoning", "summonings", "summs", "sumon", "sumons" }
local SEEKS = { "wtb", "lf", "lfm", "lfg", "iso", "looking for", "need", "needs", "want", "wants", "buying", "paying", "pay", "pls", "plz", "please",
	"any lock", "any locks", "any warlock", "any warlocks", "anyone", "anybody", "can someone", "can i", "could i", "can you" }
local SEEKS_SELLER = { "anyone selling", "anybody selling", "someone selling", "who sells", "who is selling", "any lock selling", "any locks selling",
	"any warlock selling", "any warlocks selling" }
local NOT_A_RIDE = { "boost", "boosts", "boosting", "carry", "carries", "gdkp" }
local OPEN = { "available", "pst", "whisper", "w me", "msg me", "pm me", "open", "up", "cheap", "tips", "now", "taxi", "going" }

-- { { the words of a place, its name }, ... }, the longest first
local placeWords, placeSide
local function readPlaces()
	local now = W.Faction()
	if placeWords and placeSide == now then return end
	placeWords, placeSide = {}, now
	for _, p in ipairs(type(W.PLACES) == "table" and W.PLACES or {}) do
		if type(W.PlaceForMe) ~= "function" or W.PlaceForMe(p) then
			local seen = {}
			local function add(s)
				s = s:lower():gsub("'", ""):gsub("[^%w\128-\255]+", " ")
				if s ~= "" and s ~= "if" and not seen[s] then
					seen[s] = true
					placeWords[#placeWords + 1] = { " " .. s .. " ", p.name, #placeWords }
				end
			end
			add(p.name)
			for _, n in ipairs(p.names or {}) do add(n) end
		end
	end
	table.sort(placeWords, function(a, b)
		if #a[1] ~= #b[1] then return #a[1] > #b[1] end
		return a[3] < b[3]
	end)
end
-- The places a line names, in its order. Not the one it starts from: "from Org", "Org to BB".
local function placesIn(line)
	readPlaces()
	local hits, seen, out = {}, {}, {}
	for _, p in ipairs(placeWords) do
		local i, j = line:find(p[1], 1, true)
		if i then
			hits[#hits + 1] = { i, j, p[2] }
			line = line:sub(1, i) .. ("\1"):rep(j - i - 1) .. line:sub(j) -- (its words are no part of another place)
		end
	end
	table.sort(hits, function(a, b) return a[1] < b[1] end)
	for n, h in ipairs(hits) do
		local after = hits[n + 1]
		local start = line:sub(1, h[1]):find(" from $") or after and line:sub(h[2], h[2] + 3) == " to " and after[1] == h[2] + 3
		if not start and not seen[h[3]] then
			seen[h[3]] = true
			out[#out + 1] = h[3]
		end
	end
	return out
end

-- What a line offers: the places, the lowest price (0: free) or nil, whether there are higher ones, and how sure it is that it offers
-- summons: "sells" says so in as many words. nil: no offer of a summon.
function Ads.Read(text)
	-- (an item's or a quest's name is no word of the offer; a spell's is: [Ritual of Summoning])
	local low = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|Hitem:.-|h.-|h", " "):gsub("|Hquest:.-|h.-|h", " "):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "")
	low = small((low:gsub("[%-=]*>+", " to "))):gsub("'", "")
	local function asLine(s) return " " .. s:gsub("[^%w\128-\255]+", " ") .. " " end
	local line = asLine(low):gsub(" dm me ", " pst "):gsub(" dm for ", " pst for ")
	if not hasOne(line, SUMMON) or hasOne(line, NOT_A_RIDE) then return nil end
	local sells = hasOne(line, SELLS)
	-- "Need a summon? BB and Gadget 1g": what comes after the question counts
	local said = line
	local rest = low:match("^[^%?]*%?+(.*%w.*)$")
	if rest and (firstPrice(rest) or hasOne(asLine(rest), SUMMON)) then said = asLine(rest) end
	if hasOne(line, SEEKS_SELLER) or not sells and (hasOne(said, SEEKS) or said:find(" lf%d+m? ")) or line:find(" wtb ", 1, true) and not line:find(" wts ", 1, true) then return nil end
	local go = placesIn(line)
	local price, more
	local left = low
	while true do
		local p, stop = firstPrice(left)
		if not p then break end
		if price and p ~= price then price, more = math.min(p, price), true else price = p end
		left = left:sub(stop + 1)
	end
	if not price and line:find(" free summon", 1, true) then price = 0 end
	local question = said == line and low:find("?", 1, true) ~= nil
	local many = line:find(" summons ", 1, true) ~= nil and #go > 0
	if not sells and (question or not price and not many and not hasOne(line, OPEN)) then return nil end
	if not sells and line:find(" summon%a* stone ") then return nil end
	local sure = line:find(" wts %a* ?summon") or line:find(" selling %a* ?summon") or line:find(" sell %a* ?summon")
	return go, price, more, sure and "sells" or nil
end


---------------------------------------------------------------------------
-- What is kept
---------------------------------------------------------------------------

-- The offers that still stand, as { entry, ... }
local function standing(by)
	local out, now = {}, GetTime()
	for key, e in pairs(by) do
		if now - e.at > KEEP then by[key] = nil else out[#out + 1] = e end
	end
	return out
end
function Portals.List() return standing(Portals.by) end
function Ads.List() return standing(Ads.by) end
-- the entry for a name, made when it is new (the oldest one goes when there are too many)
local function keep(by, name, key, text)
	local all = standing(by)
	if #all >= MOST and not by[key] then
		table.sort(all, function(a, b) return a.at < b.at end)
		by[all[1].key] = nil
	end
	local e = by[key] or {}
	e.name, e.key, e.note, e.at, e.words = name, key, W.Clean(text, 255), GetTime(), nil
	by[key] = e
	return e
end

local function heard(event, text, sender, _, _, _, _, zoneID, _, channel, _, _, guid)
	text, sender = readable(text), readable(sender)
	if not text or not sender then return end
	local low = text:lower()
	local port, summon = low:find("port", 1, true), low:find("sum", 1, true)
	if not port and not summon then return end
	local near = event == "CHAT_MSG_YELL" -- (a yell and General are heard in the same city only)
	if event == "CHAT_MSG_CHANNEL" then
		channel = (readable(channel) or ""):lower()
		local known = not (type(canaccessvalue) == "function" and not canaccessvalue(zoneID))
		if known and (zoneID == 2 or zoneID == 42) then channel = "trade" elseif known and zoneID == 1 then channel = "general" end
		near = channel:find("^general") ~= nil
		if not near and not channel:find("trade", 1, true) and not channel:find("services", 1, true) then return end
	end
	local name = W.CleanName(sender)
	local key = name and W.Key(name)
	if not key or key == W.myKey then return end
	local class, new = classOf(guid), false
	local to, from, price
	if port and (class == nil or class == "MAGE") then to, from, price = Portals.Read(text) end
	if to then
		if not from and near then
			local _, here = Portals.Cities()
			from = here
		end
		local e = keep(Portals.by, name, key, text)
		e.to, e.from, e.price, new = to, from, price, true
	end
	if summon then
		local go, least, more, sure = Ads.Read(text)
		if go and (class == nil or class == "WARLOCK" or sure and class ~= "MAGE") then -- (a helper may advertise for the Warlock)
			local e = keep(Ads.by, name, key, text)
			e.go, e.price, e.more, new = go, least, more, true
		end
	end
	if not new then return end
	if Guber and Guber.Soon then Guber.Soon() end
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_CHANNEL")
events:RegisterEvent("CHAT_MSG_YELL")
events:SetScript("OnEvent", function(_, event, ...) heard(event, ...) end)
