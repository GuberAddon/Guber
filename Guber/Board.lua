-- Guber's window for booking summons. The network under it is the addon Wuber's (by Anita Lift, GPL-3.0-only).
-- This file is GPL-3.0-only too. It is not made or supported by Wuber's author.
--
-- Wuber does all the networking, whispering and group handling. This file only draws a window from Wuber's public
-- table (the global `Wuber`) and tells Wuber which drawn buttons are "request" and "cancel" (UI.Slot). Wuber then
-- lays its own secure button over them, with all of its price and double-click checks.

local _, own = ...
local W = Wuber -- Guber's own copy of Wuber's network, or the installed Wuber when that is on (Boot.lua)
local ALONE = W ~= nil and W == own
local VERSION = "1.8.32"
local Board = {}
Guber = Board

local WIDTH, BARE, PAD = 350, 316, 14 -- BARE: the window's height without the rows of its list
local FEWEST, USUAL, MOST, ROW_H = 4, 6, 16, 42 -- rows the list can have
local ROWS = USUAL -- rows it has now: the player drags the window's bottom edge (setRows)
local SMALLEST, BIGGEST = 0.7, 1.5 -- the window's size: the player drags its corner (setSize)
local CHIPS, CHIP_ROWS, CHIP_H = 30, 6, 30 -- town buttons at most, their rows at most, and a row's height

local latin = not ({ koKR = true, zhCN = true, zhTW = true, ruRU = true })[GetLocale and GetLocale() or "enUS"]
local TITLE_FONT = latin and "Fonts\\FRIZQT__.TTF" or STANDARD_TEXT_FONT
local BODY_FONT = latin and "Fonts\\ARIALN.TTF" or STANDARD_TEXT_FONT

local C = {
	panel = { 0.090, 0.078, 0.067 }, header = { 0.137, 0.118, 0.094 }, menu = { 0.169, 0.145, 0.114 },
	field = { 0.051, 0.043, 0.035 }, border = { 0.42, 0.337, 0.188 }, line = { 0.231, 0.2, 0.153 },
	edge = { 0.522, 0.459, 0.322 }, red = { 0.49, 0.086, 0.063 }, redHot = { 0.62, 0.12, 0.09 }, redEdge = { 0.753, 0.541, 0.18 },
	gold = { 1, 0.82, 0 }, warn = { 1, 0.42, 0.34 }, text = { 0.925, 0.898, 0.839 }, muted = { 0.722, 0.678, 0.596 }, dim = { 0.627, 0.584, 0.498 },
	driver = { 0.639, 0.643, 0.96 }, mage = { 0.41, 0.8, 0.94 },
}

local f -- the window
local state = { query = "", sort = "price", offset = 0 } -- key: the picked driver; hand: the player picked them
local mine = {} -- ride id -> true: booked while this window was open

---------------------------------------------------------------------------
-- Drawing helpers
---------------------------------------------------------------------------

local function fill(parent, color, layer)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND")
	t:SetColorTexture(color[1], color[2], color[3], 1)
	return t
end

-- A line is 1 thick, or as much as one pixel of the screen takes: in a small window the game would leave thinner ones out.
local thin, hairs = 1, {}
local function hair(t, upright)
	hairs[t] = upright and t.SetWidth or t.SetHeight
	hairs[t](t, thin)
end
local function setThin()
	local _, high = (GetPhysicalScreenSize or function() end)()
	local now = type(high) == "number" and high > 0 and math.max(1, 768 / (high * f:GetEffectiveScale())) or 1
	if now == thin then return end
	thin = now
	for t, set in pairs(hairs) do set(t, thin) end
end

local function box(frame, color, edge)
	frame.bg = fill(frame, color, "BACKGROUND")
	frame.bg:SetAllPoints(frame)
	if not edge then return end
	for i = 1, 4 do
		local t = fill(frame, edge, "BORDER")
		if i <= 2 then
			hair(t)
			local p = i == 1 and "TOP" or "BOTTOM"
			t:SetPoint(p .. "LEFT", frame, p .. "LEFT", 0, 0)
			t:SetPoint(p .. "RIGHT", frame, p .. "RIGHT", 0, 0)
		else
			hair(t, true)
			local p = i == 3 and "LEFT" or "RIGHT"
			t:SetPoint("TOP" .. p, frame, "TOP" .. p, 0, 0)
			t:SetPoint("BOTTOM" .. p, frame, "BOTTOM" .. p, 0, 0)
		end
	end
end

local function label(parent, size, color, font, justify)
	local s = parent:CreateFontString(nil, "OVERLAY")
	s:SetFont(font or BODY_FONT, size, "")
	s:SetTextColor(color[1], color[2], color[3])
	s:SetJustifyH(justify or "LEFT")
	return s
end

local function rule(parent, y, inset)
	local t = fill(parent, C.line, "ARTWORK")
	hair(t)
	t:SetPoint("TOPLEFT", parent, "TOPLEFT", inset or 0, y)
	t:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -(inset or 0), y)
	return t
end

-- kind: "main" (red and gold), "plain" (outlined), "bare" (text only)
local function button(parent, kind, text, size, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:RegisterForClicks("LeftButtonUp")
	local rest = kind == "main" and C.red or kind == "plain" and C.header or nil
	local hot = kind == "main" and C.redHot or C.menu
	if rest then box(b, rest, kind == "main" and C.redEdge or C.edge) end
	b.label = label(b, size or 14, kind == "main" and C.gold or C.text, nil, "CENTER")
	b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
	b.label:SetText(text or "")
	b:SetScript("OnEnter", function(self)
		if self.bg and not self.chosen then self.bg:SetColorTexture(hot[1], hot[2], hot[3], 1)
		elseif not self.bg then self.label:SetAlpha(0.7) end
	end)
	b:SetScript("OnLeave", function(self)
		if self.bg and not self.chosen then self.bg:SetColorTexture(rest[1], rest[2], rest[3], 1)
		elseif not self.bg then self.label:SetAlpha(1) end
	end)
	if onClick then b:SetScript("OnClick", onClick) end
	return b
end

local function shown(region, on) if on then region:Show() else region:Hide() end end

-- The game lays a text out again at every SetText, so one that says the same already is left alone.
local function say(s, text)
	if s.said ~= text then
		s.said = text
		s:SetText(text)
	end
end
local function tint(s, c)
	if s.tint ~= c then
		s.tint = c
		s:SetTextColor(c[1], c[2], c[3])
	end
end

---------------------------------------------------------------------------
-- What Wuber knows
---------------------------------------------------------------------------

local UI, Secure, Kit -- Wuber's own parts, looked up at login
local theirUI -- beside an installed Wuber: its own table of screens (countWindow)

-- nil when everything this window needs is there, else what is missing (a Wuber update may move things)
local function missing()
	if type(W) ~= "table" then return "Wuber" end
	UI = theirUI or W.UI
	local mod = type(W.Mod) == "function" and W.Mod or function() end
	Secure, Kit = mod("UI.Secure"), mod("UI.Kit")
	if type(UI) ~= "table" then return "UI" end
	for _, name in ipairs({ "Slot", "Picked", "Drivers", "Driver", "Ride", "Show", "Toggle", "Dismiss", "PayTotal", "SyncSecure" }) do
		if type(UI[name]) ~= "function" then return "UI." .. name end
	end
	for _, name in ipairs({ "MoneyShown", "PlaceLabel", "PlaceFromWords", "Listen", "IsWatched", "ToggleWatch" }) do
		if type(W[name]) ~= "function" then return name end
	end
	if type(Secure) ~= "table" or type(Secure.requestBlock) ~= "function" or type(Secure.BLOCK_TEXT) ~= "table" then return "UI.Secure" end
	if type(Kit) ~= "table" or type(Kit.cancellable) ~= "function" or type(Kit.rideActive) ~= "function"
		or type(Kit.S) ~= "function" or type(Kit.N) ~= "function" then return "UI.Kit" end
	return nil
end

local function onTheHouse(d)
	return type(W.GuildRideWith) == "function" and W.GuildRideWith(d) == true
end
local function priceOf(d) return onTheHouse(d) and "Free" or W.MoneyShown(d.price) end

local STATE = { open = 1, busy = 2, paused = 3 }

-- The zones a place lies in, from Wuber's own place list. A dungeon inside a city is in the city's zone too.
-- NEAR: what that list leaves out. Farholde Keep has no zone there, and Blackrock Mountain has a door to each of two zones.
local NEAR = { ["Farholde Keep"] = "The Riverglades", ["Blackrock Mountain"] = "Searing Gorge" }
local zonesOf -- [place name] = { zone name, ... }
local function readZones()
	zonesOf = {}
	local parent, list = {}, type(W.PLACES) == "table" and W.PLACES or {}
	for _, p in ipairs(list) do parent[p.name] = p.zone end
	for _, p in ipairs(list) do
		local z = {}
		for _, zone in ipairs({ p.zone or false, p.also or false, NEAR[p.name] or false, p.zone and parent[p.zone] or false }) do
			if zone then z[#z + 1] = zone end
		end
		zonesOf[p.name] = z
	end
end
local function zones(dest)
	if not zonesOf then readZones() end
	local p = type(W.PlaceNamed) == "function" and W.PlaceNamed(dest) or nil
	return zonesOf[type(p) == "table" and p.name or dest] or {}
end
local function inZone(dest, zone)
	for _, z in ipairs(zones(dest)) do if z == zone then return true end end
	return false
end
-- a zone's name as it is searched: small letters, no apostrophes, no "the"
local function plain(s) return (s:lower():gsub("'", ""):gsub("^the ", "")) end
local function zoneWords(dest)
	local s = ""
	for _, z in ipairs(zones(dest)) do s = s .. " " .. plain(z) .. " " .. plain(W.PlaceLabel(z) or z) end
	return s
end

-- Every driver Wuber lists, as one small table each that is kept and filled again: making new ones at every redraw was
-- nearly all this window cost. "rows" are Wuber's own (only read here), without the full view it makes for its own pages.
local pool, round, all = {}, 0, {}
local function gather()
	round = round + 1
	local n = 0
	for _, raw in ipairs(UI.Drivers(nil, "rows")) do
		local name = Kit.S(raw.name)
		local key = Kit.S(raw.key) or name and W.Key(name)
		local d = key and pool[key]
		if name and key and not (d and d.round == round) then
			if not d then
				d = { key = key }
				pool[key] = d
			end
			d.round = round
			local dest, price, free = Kit.S(raw.dest) or "Unknown", math.max(0, Kit.N(raw.price) or 0), onTheHouse(raw)
			if d.name ~= name or d.dest ~= dest then
				d.name, d.dest = name, dest
				d.short = W.ShowName(name, "driver")
				d.place = W.PlaceLabel(dest) or dest
				d.words = (d.place .. "\n" .. dest .. "\n" .. name):lower()
				d.zones = zoneWords(dest)
				local zone = zones(dest)[1]
				zone = zone and (W.PlaceLabel(zone) or zone) or ""
				d.zone = not d.place:find(zone, 1, true) and zone or "" -- (not said twice: "Excavation Site: Wetlands")
			end
			if d.price ~= price or d.free ~= free then
				d.price, d.free, d.cost = price, free, free and 0 or price
				d.fare = free and "Free" or W.MoneyShown(price)
			end
			local s = Kit.S(raw.state)
			d.state = s and STATE[s] and s or "paused"
			d.told = raw.told == true -- (known only from another driver's list: price and state may be old)
			n = n + 1
			all[n] = d
		end
	end
	for i = #all, n + 1, -1 do all[i] = nil end
	for key, d in pairs(pool) do if d.round ~= round then pool[key] = nil end end
end

-- The same price: a number drawn for each driver decides, not the name, or the same names would win every time.
-- It is drawn once until the next login or reload, so the rows don't move while the player looks at them.
local luck = {}
local function luckOf(key)
	local n = luck[key]
	if not n then
		n = math.random()
		luck[key] = n
	end
	return n
end
local function before(a, b)
	local sa, sb = STATE[a.state], STATE[b.state]
	if sa ~= sb then return sa < sb end
	if state.sort == "place" and a.place ~= b.place then return a.place < b.place end
	if a.cost ~= b.cost then return a.cost < b.cost end
	if a.told ~= b.told then return b.told end
	local la, lb = luckOf(a.key), luckOf(b.key)
	if la ~= lb then return la < lb end
	return a.key < b.key
end

-- The drivers for what is typed: open ones first, then by price (or place, then price). At the same price those heard themselves come before those known from another driver, then a random order. Nobody is moved up for any other reason.
-- Worked out again only when Wuber had news, something was typed or the order changed (and every 5 s, to be sure).
local rows, open, query, order, gatheredAt = {}, 0, nil, nil, 0
local named = {} -- the towns that the typed words may mean ("og", "rachet"), where the words themselves are on no row

-- Words that match nothing at all: the nearest name is shown as a question, and nobody is picked for the player.
local guess = {} -- place = its name, or key = a driver's; name = what is asked
local function wipeGuess() guess.place, guess.key, guess.name = nil, nil, nil end
-- How far q is from a name, nil: too far. One letter off for four or five letters, two for six or seven, three from eight on; more than
-- one only when the first letter is right. half: the name's beginning counts too, for a name that is still being typed.
local function off(q, name, half)
	local most = #q < 6 and 1 or #q < 8 and 2 or 3
	local n = W.EditDistance(q, name, most)
	if n <= most and (n < 2 or q:byte() == name:byte()) then return n end
	if not half then return nil end
	local first = name:match("^%S+")
	n = most > 1 and #first > 5 and #first < #name and W.EditDistance(q, first, most - 1) or most -- (one letter less: "summon" is not the Summit of Eternity)
	if n < most and (n < 2 or q:byte() == first:byte()) then return n + 0.5 end
	if #name > #q then
		n = W.EditDistance(q, name:sub(1, #q), 1)
		if n == 0 or n == 1 and #q > 4 then return n + 0.5 end
	end
	return nil
end
local function makeGuess(q)
	if #q < 4 or type(W.EditDistance) ~= "function" then return end
	q = plain(q)
	local least, place
	for _, p in ipairs(type(W.PLACES) == "table" and W.PLACES or {}) do
		local n = off(q, plain(p.name), true)
		for _, other in ipairs(p.names or {}) do
			local m = #other > 4 and off(q, other) or nil
			if m and (not n or m < n) then n = m end
		end
		if n and (not least or n < least) then least, place = n, p end
	end
	for _, d in ipairs(all) do
		local name = d.name:lower()
		local n, m = off(q, name), off(q, name:match("^[^%s%-]+") or name)
		if m and (not n or m < n) then n = m end
		if n and (not least or n < least) then least, place, guess.key, guess.name = n, nil, d.key, d.short end
	end
	if place then
		guess.key, guess.name = nil, nil
		-- (the other faction's town: nothing is guessed instead of it)
		if type(W.PlaceForMe) ~= "function" or W.PlaceForMe(place) then guess.place, guess.name = place.name, W.PlaceLabel(place.name) or place.name end
	end
end

-- A zone is asked for by its busiest place: the question holds one place only, and few drivers name the zone itself.
local function busiest(zone)
	local count, best = {}, nil
	for _, d in ipairs(all) do
		if d.state == "open" and (d.dest == zone or inZone(d.dest, zone)) then count[d.dest] = (count[d.dest] or 0) + 1 end
	end
	for dest, n in pairs(count) do
		if not best or n > count[best] or n == count[best] and dest < best then best = dest end
	end
	return best or zone
end
-- Reads the typed words as a town or a zone. Wuber's network asks after the drivers of the one town that is looked at (UI.RiderPlaces).
local function readTown(q)
	wipeGuess()
	local place, choices
	if q ~= "" then place, choices = W.PlaceFromWords(q, true) end
	if ALONE then Kit.ui.wherePlace = type(place) == "table" and (place.kind == "zone" and busiest(place.name) or Kit.S(place.name)) or nil end
	for i = #named, 1, -1 do named[i] = nil end
	if q == "" then return end
	if #q > 3 then -- (a short name may be a part of anything: it always counts. A longer one only when no row has the words)
		for _, d in ipairs(all) do if d.words:find(q, 1, true) then return end end
	end
	for _, p in ipairs(type(place) == "table" and { place } or type(choices) == "table" and choices or {}) do
		if type(p) == "table" and Kit.S(p.name) then named[#named + 1] = p.name end
	end
	if #named > 0 then return end
	for _, d in ipairs(all) do if d.zones:find(" " .. plain(q), 1, true) then return end end
	makeGuess(q)
	if not guess.place then return end
	named[1] = guess.place
	if ALONE then
		Kit.ui.wherePlace = guess.place
		for _, p in ipairs(W.PLACES) do if p.name == guess.place and p.kind == "zone" then Kit.ui.wherePlace = busiest(p.name) end end
	end
end
local function fits(d, q)
	if q == "" or d.words:find(q, 1, true) or d.key == guess.key then return true end
	if #q > 2 and d.zones:find(" " .. plain(q), 1, true) then return true end -- (the start of a word: "tan" is Tanaris, "ana" is not)
	for _, name in ipairs(named) do if W.GoesTo(d.dest, name) or inZone(d.dest, name) then return true end end
	return false
end

local topPlaces
local function drivers()
	local fresh = f.stale or GetTime() - gatheredAt >= 5
	if fresh then
		f.stale, gatheredAt = false, GetTime()
		gather()
		f.towns = topPlaces(all)
	end
	if fresh or query ~= state.query or order ~= state.sort then
		query, order, open = state.query, state.sort, 0
		local q, n = query:lower():gsub("^%s+", ""):gsub("%s+$", ""), 0
		readTown(q)
		for _, d in ipairs(all) do
			if fits(d, q) then
				n = n + 1
				rows[n] = d
				if d.state == "open" then open = open + 1 end
			end
		end
		for i = #rows, n + 1, -1 do rows[i] = nil end
		table.sort(rows, before)
	end
	return rows, open, all
end

-- What the list shows. Ride: the drivers, and under them the Warlocks from the game's own Looking For Group window (Lfg.lua) in a
-- random order: their price stands only in their note, which the game lets an addon show but not read. Then the summoners who advertise
-- in the chat (Portals.lua), by price. Portals: the Mages who sell portals in the chat, by price. others: all that are no drivers.
local LFG_KEEP = 600 -- seconds
local list, others = {}, {}
local lfgHead, adsHead = { head = true, state = "head" }, { head = true, state = "head" }
local function near(e, q, names)
	if q == "" or e.words:find(q, 1, true) then return true end
	if e.to and #e.to == 0 then -- (a Mage who names no city goes to any)
		for _, name in ipairs(names) do
			local p = type(W.PlaceNamed) == "function" and W.PlaceNamed(name)
			if type(p) == "table" and p.kind == "city" and name ~= e.from then return true end
		end
		return false
	end
	for _, name in ipairs(names) do
		for _, at in ipairs(e.go or { e.area }) do
			if W.GoesTo(at, name) or inZone(at, name) or not e.to and inZone(name, at) then return true end
		end
	end
	return false
end
local function listed(e) return not pool[e.key] and e.key ~= W.myKey and not (W.HiddenByMe and W.HiddenByMe(e.key)) end -- (a driver of the list above is there already)
local function byPrice(a, b)
	local pa, pb = a.price or math.huge, b.price or math.huge
	if pa ~= pb then return pa < pb end
	local la, lb = luckOf(a.key), luckOf(b.key)
	if la ~= lb then return la < lb end
	return a.key < b.key
end
local function append(head, some)
	table.sort(some, byPrice)
	if head then list[#list + 1] = head end
	for _, e in ipairs(some) do list[#list + 1], others[#others + 1] = e, e end
end
local function warlocks(q, names, drivers)
	local Lfg = own.Lfg
	if not Lfg.at or GetTime() - Lfg.at > LFG_KEEP then return end
	local some, total = {}, 0
	for _, e in ipairs(Lfg.list) do
		if not e.key then
			e.key, e.other, e.state, e.fare = W.Key(e.name) or e.name, true, "open", "LFG"
			e.short = W.ShowName(e.name, "driver", "full")
			e.place = e.area and (W.PlaceLabel(e.area) or e.area) or "Somewhere"
			e.words = (e.place .. "\n" .. (e.area or "") .. "\n" .. e.name):lower()
		end
		if listed(e) then
			total = total + 1
			if near(e, q, names) then some[#some + 1] = e end
		end
	end
	if #some == 0 and (total == 0 or drivers == 0) then return end
	lfgHead.place = #some == 0 and "From LFG: none there, " .. total .. " elsewhere"
		or "From LFG: " .. (#some == 1 and "1 warlock" or #some .. " warlocks") .. ", price in the note"
	append(lfgHead, some)
end
local function ads(q, names, drivers)
	local some, total = {}, 0
	for _, e in ipairs(own.Ads.List()) do
		if not e.words then
			local to = {}
			for i, name in ipairs(e.go) do to[i] = W.PlaceLabel(name) or name end
			e.other, e.ad, e.state = true, true, "open"
			e.fare = e.price == 0 and "Free" or e.price and W.MoneyShown(e.price) .. (e.more and "+" or "") or "Ask"
			e.short = W.ShowName(e.name, "driver", "full")
			e.place = #to > 0 and table.concat(to, ", ") or "Ask where to"
			e.words = (table.concat(to, "\n") .. "\n" .. table.concat(e.go, "\n") .. "\n" .. e.name):lower()
		end
		local there = false -- (who is in LFG as well stands there already)
		for _, x in ipairs(others) do there = there or x.key == e.key end
		if listed(e) and not there then
			total = total + 1
			if near(e, q, names) then some[#some + 1] = e end
		end
	end
	if #some == 0 and (total == 0 or drivers == 0) then return end
	adsHead.place = #some == 0 and "From chat: none there, " .. total .. " elsewhere"
		or "From chat: " .. (#some == 1 and "1 summoner" or #some .. " summoners")
	append(adsHead, some)
end
local function typed() return (state.query:lower():gsub("^%s+", ""):gsub("%s+$", "")) end
-- the places that the typed words may mean, added to names
local function meant(q, names)
	if q == "" then return names end
	local place, choices = W.PlaceFromWords(q, true)
	for _, p in ipairs(type(place) == "table" and { place } or type(choices) == "table" and choices or {}) do names[#names + 1] = p.name end
	return names
end
local function empty()
	for i = #list, 1, -1 do list[i] = nil end
	for i = #others, 1, -1 do others[i] = nil end
end
local function withOthers(rows)
	empty()
	for i, d in ipairs(rows) do list[i] = d end
	f.lfgAt = #list -- (what a check of the LFG window found begins after this row)
	local q = typed()
	local names = meant(q, { guess.place })
	warlocks(q, names, #rows)
	ads(q, names, #rows)
	return list, others
end

-- The Mages for what is typed; the city the player is in (here) is left out of all of it. Also: how many there are in all, the cities
-- to go to, the city that the typed words mean, the name of the nearest city when the words are none, and whether they mean here.
-- A Mage can open a portal to any city, so for a city all are listed: those who offer it first (their number is the last answer).
local function portals()
	empty()
	local some, total, cities, there = {}, 0, {}, false
	local all, here = own.Portals.Cities()
	for _, name in ipairs(all) do if name ~= here then cities[#cities + 1] = W.PlaceLabel(name) or name end end
	if f.here ~= here then
		f.here = here
		if here and typed() == (W.PlaceLabel(here) or here):lower() then -- (the player has arrived in the city that was looked for)
			state.query, state.other = "", nil
			f.search:SetText("")
		end
	end
	local q = typed()
	local names, near1 = meant(q, {}), nil
	if q ~= "" and #names == 0 and #q > 3 and type(W.EditDistance) == "function" then
		local least
		for _, p in ipairs(type(W.PLACES) == "table" and W.PLACES or {}) do
			local n = p.kind == "city" and (type(W.PlaceForMe) ~= "function" or W.PlaceForMe(p)) and off(plain(q), plain(p.name), true) or nil
			if n and (not least or n < least) then least, names[1], near1 = n, p.name, W.PlaceLabel(p.name) or p.name end
		end
	end
	for i = #names, 1, -1 do
		if names[i] == here then
			there = true
			table.remove(names, i)
		end
	end
	local goal
	for _, name in ipairs(names) do for _, city in ipairs(all) do if name == city then goal = goal or name end end end
	local more = {}
	for _, e in ipairs(own.Portals.List()) do
		if not e.words or e.seenIn ~= here then
			local to = {}
			e.go, e.seenIn = {}, here
			for _, name in ipairs(e.to) do
				if name ~= here then e.go[#e.go + 1], to[#to + 1] = name, W.PlaceLabel(name) or name end
			end
			e.place = #to > 0 and table.concat(to, ", ") or "Any city"
			e.words = (e.place .. "\n" .. table.concat(e.go, "\n") .. "\n" .. e.name):lower()
			e.other, e.chat, e.state, e.fare = true, true, "open", e.price == 0 and "Free" or e.price and W.MoneyShown(e.price) or "Ask"
			e.short = W.ShowName(e.name, "driver", "full")
			e.line = e.short .. (e.from and " in " .. (W.PlaceLabel(e.from) or e.from) or "")
		end
		if e.key ~= W.myKey and (#e.go > 0 or #e.to == 0) and not (W.HiddenByMe and W.HiddenByMe(e.key)) then
			total = total + 1
			if near(e, q, names) then some[#some + 1] = e elseif goal then more[#more + 1] = e end
		end
	end
	append(nil, some)
	append(nil, more)
	return list, total, cities, goal, near1, there and (W.PlaceLabel(here) or here) or nil, #some
end
-- the one the player picked, while it is listed
local function pickedOther()
	if not state.other then return nil end
	for _, e in ipairs(others) do if e.key == state.other then return e end end
	state.other, state.hand = nil, false
	return nil
end

-- the places with an open driver, those with the most first
function topPlaces(all)
	local count, list = {}, {}
	for _, d in ipairs(all) do
		if d.state == "open" then
			if not count[d.place] then
				count[d.place] = 0
				list[#list + 1] = d.place
			end
			count[d.place] = count[d.place] + 1
		end
	end
	table.sort(list, function(a, b)
		if count[a] ~= count[b] then return count[a] > count[b] end
		return a < b
	end)
	return list
end

-- the place an alert would be for: the one typed, or any driver at all when nothing is typed
local function alertPlace()
	if state.query:gsub("%s", "") == "" then return W.WATCH_ANY end
	local place, choices = W.PlaceFromWords(state.query, true)
	place = place or (type(choices) == "table" and choices[1]) or nil
	return type(place) == "table" and type(place.name) == "string" and place.name or guess.place
end
-- On or off. A zone's alert is one for the zone itself and one for each place in it that this character can use.
local function toggleAlert(place)
	local on = not W.IsWatched(place)
	W.ToggleWatch(place)
	if place == W.WATCH_ANY then return end
	for _, p in ipairs(type(W.PLACES) == "table" and W.PLACES or {}) do
		if p.name == place and p.kind ~= "zone" then return end
	end
	for _, p in ipairs(type(W.PLACES) == "table" and W.PLACES or {}) do
		if inZone(p.name, place) and (type(W.PlaceForMe) ~= "function" or W.PlaceForMe(p)) and W.IsWatched(p.name) ~= on then W.ToggleWatch(p.name) end
	end
end

local function sayAlert(b, place)
	shown(b, place ~= nil)
	if place then say(b.label, W.IsWatched(place) and "Alert on. Click to turn off" or "Tell me when one opens") end
end

---------------------------------------------------------------------------
-- The one screen: search on top, the drivers, and under them the picked driver or the ride under way
---------------------------------------------------------------------------

local redraw

-- the player did something: what the last ride said has been read
local function seen()
	local rv = UI.Ride()
	if rv and not Kit.rideActive(rv) then state.seen = rv.id end
end

local function search(text)
	state.query, state.offset, state.key, state.hand, state.skip = text, 0, nil, false, nil
	if state.tab ~= "portals" then state.other = nil end -- (a Mage stays picked while the new words list them)
	seen()
	redraw()
end

local function buildTop(p)
	local e = CreateFrame("EditBox", nil, p)
	e:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -10)
	e:SetSize(WIDTH - PAD * 2, 32)
	box(e, C.field, C.edge)
	e:SetFont(BODY_FONT, 15, "")
	e:SetTextColor(C.text[1], C.text[2], C.text[3])
	e:SetTextInsets(10, 10, 0, 0)
	e:SetAutoFocus(false)
	e:SetMaxLetters(40)
	e.hint = label(e, 14, C.dim)
	e.hint:SetPoint("LEFT", e, "LEFT", 10, 0)
	e.hint:SetText("Where to? Town, zone or driver")
	e:SetScript("OnTextChanged", function(self)
		local text = self:GetText() or ""
		shown(self.hint, text == "")
		if text ~= state.query then search(text) end
	end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	f.search = e

	f.chips = {}
	for i = 1, CHIPS do
		local b = button(p, "plain", "", 12)
		b:SetSize(60, 26)
		b:Hide()
		b.label:SetWordWrap(false)
		b:SetScript("OnClick", function(self)
			local place = not (state.tab == "portals" and self.chosen) and self.place or "" -- (Portals has no "Anywhere": the same city again)
			e:ClearFocus()
			search(place)
			e:SetText(place)
		end)
		f.chips[i] = b
	end

	local low = f.low
	f.count = label(low, 13, C.muted)
	f.count:SetPoint("TOPLEFT", low, "TOPLEFT", PAD, -88)
	f.count:SetWidth(WIDTH - PAD * 2 - 115)
	f.count:SetWordWrap(false)
	f.sort = button(low, "bare", "", 13, function()
		state.sort, state.offset = state.sort == "price" and "place" or "price", 0
		redraw()
	end)
	f.sort:SetSize(110, 24)
	f.sort:SetPoint("TOPRIGHT", low, "TOPRIGHT", -PAD, -83)
	f.sort.label:ClearAllPoints()
	f.sort.label:SetPoint("RIGHT", f.sort, "RIGHT", 0, 0)
	f.sort.label:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
	f.check = button(low, "bare", "Check LFG", 13, function()
		own.Lfg.Check()
		redraw()
	end)
	f.check:SetSize(66, 24)
	f.check:SetPoint("TOPRIGHT", low, "TOPRIGHT", -PAD - 116, -83)
	f.check.label:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
	-- (Portals, in the place of the sort button) the game lets an addon yell on a real click only
	f.yell = button(low, "plain", "Yell for one", 13, function() Board.Yell() end)
	f.yell:SetSize(100, 24)
	f.yell:SetPoint("TOPRIGHT", low, "TOPRIGHT", -PAD, -83)
	f.yell:Hide()
end

-- The words for a Mage, short enough to be seen whole: they always say where to, the city that is looked for or the only one the Mage
-- offers. None as long as that is not known (the box asks for a city then, and nothing is sent).
local function askPortal(d)
	local to = f.goal or #d.go == 1 and d.go[1] or nil
	return to and "Hi! Portal to " .. (W.PlaceLabel(to) or to) .. " please?" or ""
end
-- The words for a summoner: the town too, when it is the only one in the ad or the one that was typed
local function askSummon(d)
	local to = d.ad and #d.go == 1 and d.go[1] or nil
	local p = d.ad and not to and W.PlaceFromWords(state.query, true)
	for _, name in ipairs(type(p) == "table" and d.go or {}) do if name == p.name then to = name end end
	return to and "Hi! Can I get a summon to " .. (W.PlaceLabel(to) or to) .. " please?" or "Hi! Can I get a summon please?"
end
local function setWords(text)
	f.words:SetText(text)
	f.words:SetCursorPosition(0) -- (a long text shows its beginning)
end

local function buildList(p)
	local list = CreateFrame("Frame", nil, p)
	list:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -110)
	list:SetSize(WIDTH - 2, ROWS * ROW_H + 2)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		state.offset = math.max(0, state.offset - delta)
		redraw()
	end)
	rule(list, 0)
	f.list, f.rows = list, {}
	function f.addRow(i)
		local r = CreateFrame("Button", nil, list)
		r:RegisterForClicks("LeftButtonUp")
		r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * ROW_H - 1)
		r:SetSize(WIDTH - 2, ROW_H)
		r.bg = fill(r, C.menu, "BACKGROUND")
		r.bg:SetAllPoints(r)
		r.bar = fill(r, C.gold, "ARTWORK")
		r.bar:SetWidth(3)
		r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
		r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 1)
		rule(r, -ROW_H + 1)
		r.place = label(r, 15, C.text)
		r.place:SetPoint("TOPLEFT", r, "TOPLEFT", PAD, -5)
		r.place:SetWidth(200)
		r.place:SetWordWrap(false)
		r.zone = label(r, 12, C.muted)
		r.zone:SetWordWrap(false)
		r.name = label(r, 13, C.driver)
		r.name:SetPoint("TOPLEFT", r, "TOPLEFT", PAD, -23)
		r.name:SetWidth(200)
		r.name:SetWordWrap(false)
		r.price = label(r, 15, C.text, nil, "RIGHT")
		r.price:SetPoint("TOPRIGHT", r, "TOPRIGHT", -PAD, -5)
		r.zone:SetPoint("BOTTOMLEFT", r.place, "BOTTOMRIGHT", 6, 1)
		r.zone:SetPoint("RIGHT", r.price, "LEFT", -8, 0) -- (a name too long for the row ends in dots)
		r.away = label(r, 13, C.muted, nil, "RIGHT")
		r.away:SetPoint("TOPRIGHT", r, "TOPRIGHT", -PAD, -23)
		r:SetScript("OnEnter", function(self)
			if self.driver and self.driver.state == "open" and not state.riding then self.bg:Show() end
		end)
		r:SetScript("OnLeave", function(self) shown(self.bg, self.chosen) end)
		r:SetScript("OnClick", function(self)
			local d = self.driver
			if not d or d.state ~= "open" or state.riding then return end
			if GetTime() - (f.movedAt or 0) < 0.4 then return end -- (the list has just moved under the mouse)
			state.key, state.other, state.hand = not d.other and d.key or nil, d.other and d.key or nil, true
			seen()
			if d.other then
				f.search:ClearFocus()
				if d.chat then f.asked = askPortal(d) end
				setWords(d.chat and f.asked or askSummon(d))
				return redraw()
			end
			f.search:ClearFocus()
			UI.Picked("request")
			redraw()
		end)
		f.rows[i] = r
	end
	for i = 1, ROWS do f.addRow(i) end
	f.thumb = fill(list, C.edge, "OVERLAY")
	f.thumb:SetWidth(3)

	local none = CreateFrame("Frame", nil, p)
	none:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -110)
	none:SetSize(WIDTH, ROWS * ROW_H)
	none.title = label(none, 18, C.text, TITLE_FONT)
	none.title:SetPoint("TOPLEFT", none, "TOPLEFT", 28, -40)
	none.title:SetWidth(WIDTH - 56)
	none.help = label(none, 14, C.muted)
	none.help:SetPoint("TOPLEFT", none.title, "BOTTOMLEFT", 0, -8)
	none.help:SetWidth(WIDTH - 56)
	none.alert = button(none, "plain", "", 15, function()
		local place = alertPlace()
		if place then toggleAlert(place) end
		redraw()
	end)
	none.alert:SetSize(WIDTH - 56, 38)
	none.alert:SetPoint("TOPLEFT", none, "TOPLEFT", 28, -140)
	f.none = none
end

-- What the last ride came to, until the player picks or types something: words, or nil
local ENDS = { declined = "%s said no", timeout = "%s didn't answer", cancelled = "Summon cancelled",
	failed = "That summon didn't work", done = "All done" }
local function lastRide()
	local rv = UI.Ride()
	if not rv or Kit.rideActive(rv) then return nil end
	if rv.state ~= "done" and rv.driverKey and state.after ~= rv.id then
		state.after = rv.id
		state.skip = state.skip or {}
		state.skip[rv.driverKey] = true -- (not picked by itself again; a click on their row still does)
		if state.key == rv.driverKey then state.key, state.hand = nil, false end
	end
	local gone = UI.state and UI.state.dismissed
	if state.seen == rv.id or type(gone) == "table" and gone[rv.id] then return nil end
	return (ENDS[rv.state] or ENDS.failed):format(rv.short)
end

-- Picks the cheapest ready driver by itself, but only once the search leaves one town. The player's own pick always stays.
local function autoPick(rows)
	if state.hand then return end
	local best, town
	if state.query:gsub("%s", "") ~= "" and not guess.name then -- (a guess is the player's to confirm)
		for _, d in ipairs(rows) do
			if d.state == "open" then
				if town and town ~= d.place then best = nil break end
				town = d.place
				if not (state.skip and state.skip[d.key]) and (not best or before(d, best)) then
					best = d
				end
			end
		end
	end
	if best and not state.key and f.alert:IsVisible() and f.alert:IsMouseOver() then return end -- (Summon would come where they click for an alert)
	if state.key and best and f.ask:IsShown() and f.ask:IsMouseOver() then -- (about to click: nobody is swapped under the mouse)
		for _, d in ipairs(rows) do if d.key == state.key and d.state == "open" then return end end
	end
	state.key = best and best.key or nil
end

-- The list starts under this many rows of town buttons. The panel stays at the bottom of the window, however many rows there is room for.
local function placeList(n)
	f.listAt = n
	f.low:ClearAllPoints()
	f.low:SetPoint("TOPLEFT", f.low:GetParent(), "TOPLEFT", 0, -(n - 1) * CHIP_H)
	f.panel:ClearAllPoints()
	f.panel:SetPoint("TOPLEFT", f.low, "TOPLEFT", 1, -(114 + ROWS * ROW_H + (f.chipRows - n) * CHIP_H))
end

-- The window grows downward: its top left corner stays where it is.
local function pin(left, top)
	if not (left and top) then return end
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
end

-- As many rows as the player wants (GuberDB.rows), or as the screen has room for.
local function setRows()
	local chips = (f.chipRows - 1) * CHIP_H
	local want = type(GuberDB.rows) == "number" and GuberDB.rows or USUAL
	local fit = math.floor((UIParent:GetHeight() / f:GetScale() - BARE - chips) / ROW_H)
	ROWS = math.max(FEWEST, math.min(MOST, math.floor(want), fit))
	f:SetHeight(BARE + ROWS * ROW_H + chips)
	for i = #f.rows + 1, ROWS do f.addRow(i) end
	f.list:SetHeight(ROWS * ROW_H + 2)
	f.none:SetHeight(ROWS * ROW_H)
	f.none.alert:SetPoint("TOPLEFT", f.none, "TOPLEFT", 28, -math.min(140, ROWS * ROW_H - 44))
	placeList(f.listAt or 1)
end

-- The window and all in it, bigger or smaller (GuberDB.scale). One that is higher than the screen with the fewest rows is made to fit.
local function fitSize(s)
	local most = UIParent:GetHeight() / (BARE + FEWEST * ROW_H + (CHIP_ROWS - 1) * CHIP_H)
	return math.max(SMALLEST, math.min(type(s) == "number" and s or 1, BIGGEST, most))
end

-- Room for this many rows of town buttons.
local function fitTowns(n)
	if n == f.chipRows then return end
	f.chipRows, f.movedAt = n, GetTime()
	pin(f:GetLeft(), f:GetTop())
	setRows()
end

local function drawTowns(places, only) -- only: without "Anywhere"
	local q = state.query:lower()
	local sign = (only and "only|" or "") .. q .. "|" .. table.concat(places, "|")
	if sign ~= f.townSign or f.opening then
		f.townSign = sign
		local x, line = PAD, 1
		for i, b in ipairs(f.chips) do
			if only then b.place = places[i] else b.place = i == 1 and "" or places[i - 1] end
			if b.place then
				local on = q == b.place:lower()
				local bg, fg = on and C.gold or C.header, on and C.panel or C.text
				b.chosen = on
				b.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
				b.label:SetTextColor(fg[1], fg[2], fg[3])
				say(b.label, b.place == "" and "Anywhere" or b.place)
				-- each as wide as its name; the next row when it does not fit any more
				local w = math.min(WIDTH - PAD * 2, math.ceil(b.label:GetStringWidth()) + 16)
				if x + w > WIDTH - PAD and x > PAD then x, line = PAD, line + 1 end
				if line > CHIP_ROWS then
					b.place = nil
				else
					b:SetWidth(w)
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", b:GetParent(), "TOPLEFT", x, -50 - (line - 1) * CHIP_H)
					x = x + w + 5
				end
			end
			shown(b, b.place ~= nil)
		end
		line = math.min(line, CHIP_ROWS)
		-- (while it is open it only grows: nothing jumps up and down as drivers come and go)
		local grow = line > f.chipRows or f.opening
		if grow then fitTowns(line) end
		placeList(only and line or f.chipRows) -- (Portals has one row where Ride may have six: no gap is left)
		if grow then pcall(UI.SyncSecure) end -- (Wuber's own button goes along with Summon and Cancel)
		f.opening = false
	end
end

local function drawRows(show)
	state.offset = math.max(0, math.min(state.offset, #show - ROWS))
	for i, r in ipairs(f.rows) do
		local d = i <= ROWS and show[i + state.offset] or nil
		shown(r, d ~= nil)
		r.driver = d
		r.chosen = d ~= nil and not d.head and not state.riding and d.key == (d.other and state.other or not d.other and state.key)
		shown(r.bg, r.chosen)
		shown(r.bar, r.chosen)
		if d then
			local lfg = d.other and not d.chat
			tint(r.place, d.head and C.gold or C.text)
			tint(r.name, lfg and C.text or d.chat and C.mage or C.driver)
			tint(r.zone, lfg and C.driver or C.muted)
			tint(r.price, lfg and not d.price and C.muted or C.text)
			local most = d.head and WIDTH - PAD * 2 or d.chat and 250 or d.ad and 165 or 200
			say(r.place, d.place)
			r.place:SetWidth(most)
			r.place:SetWidth(math.min(most, math.ceil(r.place:GetStringWidth()) + 1))
			r.name:SetWidth(d.ad and WIDTH - PAD * 2 - 80 or (d.head or lfg) and WIDTH - PAD * 2 - 2 or d.chat and 240 or 200)
			say(r.zone, lfg and d.short or d.zone or "")
			r.zone:SetAlpha(d.state == "open" and 1 or 0.6)
			say(r.name, d.head and "" or lfg and (d.note or "No note") or d.line or d.short)
			say(r.price, d.fare or "")
			local ago = d.at and d.other and math.floor((GetTime() - d.at) / 60) or 0
			say(r.away, (d.chat or d.ad) and (ago < 1 and "Just now" or ago .. " min ago") or d.state == "busy" and "Busy" or d.state == "paused" and "Paused" or "")
			r.place:SetAlpha((d.head or d.state == "open") and 1 or 0.6)
			r.price:SetAlpha(d.state == "open" and 1 or 0.6)
		end
	end
	local more = #show > ROWS
	shown(f.thumb, more)
	if more then
		local track = ROWS * ROW_H
		local h = math.max(24, track * ROWS / #show)
		f.thumb:SetHeight(h)
		f.thumb:ClearAllPoints()
		f.thumb:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", -1, -(track - h) * state.offset / (#show - ROWS))
	end
end

local function drawList(rows, open, all, note, show)
	drawTowns(f.towns)
	local any = #rows > 0
	local status = own.Lfg.Status()
	local c = (status or note) and C.gold or C.muted
	tint(f.count, c)
	say(f.count, status or note or any and guess.name and "Did you mean " .. guess.name .. "?"
		or any and (open == 1 and "1 driver ready" or open .. " drivers ready") or "")
	say(f.sort.label, state.sort == "price" and "Sorted by price" or "Sorted by place")
	shown(f.sort, any)
	shown(f.yell, false)
	shown(f.check, not status and not state.riding and f.count:GetStringWidth() < 124) -- (a longer line has its place)
	shown(f.list, #show > 0)
	shown(f.none, #show == 0 and not state.riding)
	f.list:SetAlpha(state.riding and 0.4 or 1)
	if #show == 0 then
		local none, typed = f.none, state.query:gsub("%s", "") ~= ""
		local place = alertPlace()
		say(none.title, typed and guess.name and "Nobody is driving to " .. guess.name or typed and "Nobody is driving there now" or "No drivers found yet")
		say(none.help, place and "Set an alert and you can close this window. It lasts 24 hours."
			or typed and "No town, zone or driver by that name." or "Still looking.")
		sayAlert(none.alert, place)
		return
	end
	if own.Lfg.fresh then
		own.Lfg.fresh = false
		if #show > f.lfgAt then state.offset = f.lfgAt end -- (what was asked for comes into view)
	end
	drawRows(show)
end

local STEPS = { "Asked", "Accepted", "In group", "Portal", "Arrived" }

local function buildPanel(p)
	local a = CreateFrame("Frame", nil, f.low)
	a:SetPoint("TOPLEFT", f.low, "TOPLEFT", 1, -(114 + ROWS * ROW_H))
	a:SetSize(WIDTH - 2, 132)
	box(a, C.header)
	rule(a, 0)
	a.title = label(a, 19, C.text, TITLE_FONT)
	a.title:SetPoint("TOPLEFT", a, "TOPLEFT", PAD, -12)
	a.title:SetWidth(218)
	a.title:SetWordWrap(false)
	a.price = label(a, 18, C.gold, nil, "RIGHT")
	a.price:SetPoint("TOPRIGHT", a, "TOPRIGHT", -PAD, -12)
	a.help = label(a, 14, C.text)
	a.help:SetPoint("TOPLEFT", a, "TOPLEFT", PAD, -37)
	a.help:SetWidth(WIDTH - PAD * 2)
	a.help:SetWordWrap(false)
	a.small = label(a, 13, C.muted)
	a.small:SetPoint("TOPLEFT", a, "TOPLEFT", PAD, -57)
	a.small:SetWidth(WIDTH - PAD * 2)
	a.small:SetWordWrap(false)

	f.ask = button(a, "main", "", 17) -- (its click is Wuber's: UI.Slot)
	f.ask:SetSize(WIDTH - PAD * 2 - 2, 42)
	f.ask:SetPoint("BOTTOMLEFT", a, "BOTTOMLEFT", PAD, 8)
	f.leave = button(a, "plain", "Leave group", 15, function(self)
		if GetTime() - (self.came or 0) < 0.5 then return end -- (a click meant for Summon, which was here a moment ago)
		local booking = W.Mod("UI.Rider.Booking")
		local leave = UI.LeaveGroup or type(booking) == "table" and booking.leaveGroup -- (alone: UI/Shell.lua; else Wuber's own)
		if type(leave) ~= "function" then return end
		Board.Goodbye(leave)
	end)
	f.leave:SetSize(WIDTH - PAD * 2 - 2, 42)
	f.leave:SetPoint("BOTTOMLEFT", a, "BOTTOMLEFT", PAD, 8)
	f.leave:Hide()
	f.leave:SetScript("OnShow", function(self) self.came = GetTime() end)
	-- drivers are listed, but none is ready
	f.alert = button(a, "plain", "", 15, function(self)
		if GetTime() - (self.came or 0) < 0.5 then return end -- (a click meant for Summon, which was here a moment ago)
		local place = alertPlace()
		if place then toggleAlert(place) end
		redraw()
	end)
	f.alert:SetSize(WIDTH - PAD * 2 - 2, 42)
	f.alert:SetPoint("BOTTOMLEFT", a, "BOTTOMLEFT", PAD, 8)
	f.alert:Hide()
	f.alert:SetScript("OnShow", function(self) self.came = GetTime() end)
	-- (up in the corner, never where Summon was: a double click must not ask and cancel)
	f.cancel = button(a, "plain", "Cancel", 13)
	f.cancel:SetSize(70, 26)
	f.cancel:SetPoint("TOPRIGHT", a, "TOPRIGHT", -PAD, -8)

	-- a Warlock from LFG or a Mage from the chat is asked with a whisper, sent by the player's own click
	a.note = label(a, 14, C.text)
	a.note:SetPoint("TOPLEFT", a, "TOPLEFT", PAD, -38)
	a.note:SetSize(WIDTH - PAD * 2 - 2, 36)
	a.note:SetJustifyV("TOP")
	local e = CreateFrame("EditBox", nil, a)
	e:SetSize(WIDTH - PAD * 2 - 100, 36)
	e:SetPoint("BOTTOMLEFT", a, "BOTTOMLEFT", PAD, 11)
	box(e, C.field, C.edge)
	e:SetFont(BODY_FONT, 13, "")
	e:SetTextColor(C.text[1], C.text[2], C.text[3])
	e:SetTextInsets(8, 8, 0, 0)
	e:SetAutoFocus(false)
	e:SetMaxLetters(120)
	f.words = e
	e.hint = label(e, 13, C.gold)
	e.hint:SetPoint("LEFT", e, "LEFT", 8, 0)
	e.hint:SetText("Pick a city at the top first")
	e.hint:Hide()
	e:SetScript("OnTextChanged", function(self)
		local none = (self:GetText() or "") == ""
		shown(self.hint, none and state.view == "portals")
		f.send:SetAlpha(none and 0.45 or 1)
	end)
	f.send = button(a, "main", "Whisper", 15, function() Board.Whisper() end)
	f.send:SetSize(92, 36)
	f.send:SetPoint("BOTTOMRIGHT", a, "BOTTOMRIGHT", -PAD, 11)
	e:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		Board.Whisper()
	end)
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

	a.steps = {}
	local w = (WIDTH - PAD * 2 - 18) / #STEPS
	for i, name in ipairs(STEPS) do
		local t = fill(a, C.line, "ARTWORK")
		t:SetSize(w, 6)
		t:SetPoint("TOPLEFT", a, "TOPLEFT", PAD + (i - 1) * (w + 4), -88)
		local s = label(a, 12, C.dim, nil, "CENTER")
		s:SetPoint("TOP", t, "BOTTOM", 0, -5)
		s:SetText(name)
		a.steps[i] = { bar = t, name = s }
	end
	f.panel = a

	local links = { { "Ride", "ride" }, { "Portals", "portals" }, { "Trips", "trips" }, { "Settings", "settings" } }
	f.links = {}
	local lw = (WIDTH - 2) / #links
	for i, it in ipairs(links) do
		local b = button(p, "bare", it[1], 13, function()
			f.view(it[2])
			redraw()
		end)
		b.view = it[2]
		b:SetSize(lw, 28)
		b:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 1 + (i - 1) * lw, 2)
		tint(b.label, C.muted)
		f.links[i] = b
	end
end

-- "Tell my party when I leave" (on until the player turns it off): one line in the group's own chat, on the click on "Leave group"
local toldAt
local function tellParty()
	local d = state.key and UI.Driver(state.key) or nil
	if GuberDB.tellParty == false or not IsInGroup() or toldAt and GetTime() - toldAt < 10 then return end
	if type(W.Restricted) == "function" and W.Restricted() then -- (the game takes no chat from an addon in a fight)
		return print("|cffffd100Guber:|r your party was not told: the game takes no messages from an addon right now.")
	end
	local text = d and "Leaving the group to get a Guber summon to " .. (W.PlaceLabel(d.dest) or d.dest) .. "."
		or "Leaving the group to get a Guber summon."
	local queue = IsInGroup(2) and not IsInGroup(1) -- (a group the game put together has a chat of its own)
	local send = type(C_ChatInfo) == "table" and C_ChatInfo.SendChatMessage or SendChatMessage
	if not pcall(send, text, queue and "INSTANCE_CHAT" or IsInRaid() and "RAID" or "PARTY") then return end
	toldAt = GetTime()
	return text
end
Board.TellParty = tellParty

-- Who leaves in the same moment is out of the group before the line gets there. So: tell them, leave once the line is back in the
-- player's own chat, or after HEARD seconds without it.
local HEARD = 2
local ear, going = CreateFrame("Frame"), nil
local function go()
	local now = going
	going = nil
	ear:UnregisterAllEvents()
	if now and IsInGroup() then now.leave() end
end
ear:SetScript("OnEvent", function(_, _, text)
	if going and W.Plain(text) == going.text then C_Timer.After(0, go) end
end)
function Board.Goodbye(leave)
	if going then return end -- (clicked again while it waits)
	local text = tellParty()
	if not text then return leave() end
	local mine = { text = text, leave = leave }
	going = mine
	C_Timer.After(HEARD, function() if going == mine then go() end end)
	for _, kind in ipairs({ "PARTY", "PARTY_LEADER", "RAID", "RAID_LEADER", "INSTANCE_CHAT", "INSTANCE_CHAT_LEADER" }) do
		pcall(ear.RegisterEvent, ear, "CHAT_MSG_" .. kind)
	end
end

local sent = {} -- [key] = when: nobody is whispered twice by a double click
function Board.Whisper()
	local e = pickedOther()
	local text = e and f.words:GetText():gsub("^%s+", ""):gsub("%s+$", "") or ""
	if text == "" or #text > 255 or sent[e.key] and GetTime() - sent[e.key] < 15 then return end
	local chat = type(C_ChatInfo) == "table" and C_ChatInfo or {}
	if type(chat.InChatMessagingLockdown) == "function" and chat.InChatMessagingLockdown() then
		return print("|cffffd100Guber:|r the game takes no whispers from an addon in here.")
	end
	if pcall(chat.SendChatMessage or SendChatMessage, text, "WHISPER", nil, W.Tell(e.name)) then sent[e.key] = GetTime() end
	redraw()
end
-- A yell for a portal from the city the player is in (f.here) to the picked one (f.goal), at most one in YELL_WAIT s
local YELL_WAIT = 30
local yelledAt, askCity
local function yellWords()
	if not f.here or not f.goal then return nil end
	return "WTB portal from " .. (W.PlaceLabel(f.here) or f.here) .. " to " .. (W.PlaceLabel(f.goal) or f.goal) .. ", please whisper me!"
end
local function yellRest() return yelledAt and math.max(0, math.ceil(YELL_WAIT - (GetTime() - yelledAt))) or 0 end
function Board.Yell()
	if yellRest() > 0 then return end
	local _, now = own.Portals.Cities()
	if now ~= f.here then return redraw() end -- (the player has just travelled: the words are for the city before)
	local text = yellWords()
	if not text then
		askCity = GetTime() + 4
		return redraw()
	end
	local chat = type(C_ChatInfo) == "table" and C_ChatInfo or {}
	if type(chat.InChatMessagingLockdown) == "function" and chat.InChatMessagingLockdown() then
		return print("|cffffd100Guber:|r the game takes no yells from an addon in here.")
	end
	if pcall(chat.SendChatMessage or SendChatMessage, text, "YELL") then yelledAt = GetTime() end
	redraw()
end

local function drawOther(e)
	local a = f.panel
	a.title:SetWidth(262) -- (no Cancel beside it)
	local long = e.chat or e.ad
	a.note:SetHeight(long and 45 or 36)
	say(a.title, e.short)
	say(a.price, e.fare)
	a.note:SetFont(BODY_FONT, long and #e.note > 90 and 12 or 14, "") -- (a long line from the chat: three rows of it fit)
	say(a.note, e.note or "No note")
	say(a.help, "")
	say(a.small, "")
	shown(f.alert, false)
	shown(f.leave, false)
	shown(f.ask, false)
	local done = sent[e.key] and GetTime() - sent[e.key] < 15
	say(f.send.label, done and "Sent" or "Whisper")
	local none = f.words:GetText() == ""
	shown(f.words.hint, none and state.view == "portals")
	f.send:SetAlpha((done or none) and 0.45 or 1)
	UI.Slot("request", f.ask, nil, "gone")
end

local function drawPick(all, waiting) -- waiting: drivers are listed, and none of them is ready ("other": only those from LFG or the chat are)
	local a = f.panel
	local d = state.key and UI.Driver(state.key) or nil
	local place = waiting and alertPlace() or nil
	sayAlert(f.alert, place)
	if waiting then
		say(a.title, waiting == "other" and "No drivers found" or "Nobody is ready now")
		say(a.help, waiting == "other" and "The summoners above are from LFG or chat." or "The drivers above are busy or paused.")
		tint(a.small, C.muted)
		say(a.small, place and "Set an alert and you can close this window." or "Type a town to set an alert.")
		say(a.price, "")
		shown(f.leave, false)
		shown(f.ask, false)
		UI.Slot("request", f.ask, nil, "gone")
		return
	end
	if not d then
		local lost = state.key ~= nil
		say(a.title, lost and "They went offline" or "Pick a driver")
		say(a.help, lost and "Pick another driver from the list." or #all > 0 and "Click one above, or type where you want to go." or "")
		say(a.small, "")
		say(a.price, "")
		shown(f.leave, false)
		shown(f.ask, false)
		UI.Slot("request", f.ask, nil, "gone")
		return
	end
	local why = Secure.requestBlock(d.key)
	if not why and d.state ~= "open" then why = "busy" end
	say(a.title, W.PlaceLabel(d.dest) or d.dest)
	say(a.price, priceOf(d))
	say(a.help, "With " .. (d.short or d.name))
	local words = why == "busy" and "They are busy now. Pick another driver."
		or why and (Secure.BLOCK_TEXT[why] or "This driver can't take you right now.") or "You pay when you arrive, in the trade window."
	if why == "purse" and Secure.needWords and W.DriverList and W.DriverList.Lacks then
		words = Secure.needWords(W.DriverList.Lacks(d))
	end
	local c = why and C.gold or C.muted
	tint(a.small, c)
	say(a.small, words)
	shown(f.leave, why == "group")
	shown(f.ask, why ~= "group")
	f.ask:SetAlpha(why and 0.45 or 1)
	say(f.ask.label, why and "Summon me" or onTheHouse(d) and "Summon me for free" or "Summon me for " .. W.MoneyShown(d.price))
	if not why then
		UI.Slot("request", f.ask, { key = d.key, price = d.price, place = d.dest, house = onTheHouse(d) or nil })
	else
		UI.Slot("request", f.ask, nil, why == "busy" and words or why)
	end
end

-- The Portals tab: the list and the panel of the Ride tab, with the Mages from the chat
local function drawPortals()
	local show, total, cities, goal, near1, there, first = portals()
	local a, any = f.panel, #show > 0
	f.goal = goal
	drawTowns(cities, true)
	tint(f.count, any and near1 and C.gold or C.muted)
	say(f.count, not any and "" or near1 and "Did you mean " .. near1 .. "?" or first < #show and (first > 0 and first .. " offer it, " .. #show - first .. " more to ask" or "Nobody offers it, but you can ask")
		or #show == 1 and "1 mage selling portals" or #show .. " mages, cheapest first")
	shown(f.sort, false)
	shown(f.check, false)
	local rest, words = yellRest(), yellWords()
	shown(f.yell, f.here ~= nil)
	say(f.yell.label, rest > 0 and "Again in " .. rest .. "s" or "Yell for one")
	tint(f.yell.label, rest == 0 and words and C.gold or C.muted)
	if words then askCity = nil end
	if askCity and GetTime() < askCity then
		tint(f.count, C.gold)
		say(f.count, "Pick a city at the top first")
	end
	shown(f.list, any)
	shown(f.none, not any)
	f.list:SetAlpha(1)
	if any then drawRows(show)
	else
		say(f.none.title, there and "You are in " .. there .. " already" or total > 0 and "No portals there now" or "No portals heard yet")
		say(f.none.help, (total > 0 or there) and "Clear the search to see every mage." or "Guber listens to Trade, Services, General and /yell. Mages who sell portals show up here." .. (f.here and " You can also yell for one." or ""))
		shown(f.none.alert, false)
	end
	local e = pickedOther()
	if e and f.words:GetText() == f.asked and askPortal(e) ~= f.asked then -- (another city is looked for now; the player's own words stay)
		f.asked = askPortal(e)
		setWords(f.asked)
	end
	for _, s in ipairs({ a.note, f.words, f.send }) do shown(s, e ~= nil) end
	for _, s in ipairs(a.steps) do
		shown(s.bar, false)
		shown(s.name, false)
	end
	shown(f.cancel, false)
	if e then return drawOther(e) end
	say(a.title, any and "Pick a mage" or words and "Yell for a portal" or "")
	say(a.help, any and not words and "Click one above to whisper them." or "")
	tint(a.small, C.muted)
	say(a.small, any and not words and "You need to be in the same city as the mage." or "")
	if words then -- (what a click on the button says out loud)
		shown(a.note, true)
		a.note:SetFont(BODY_FONT, 14, "")
		a.note:SetHeight(70)
		say(a.note, (any and "Click one above to whisper them, or yell:\n" or "Yell for one says:\n") .. words)
	end
	say(a.price, "")
	shown(f.leave, false)
	shown(f.ask, false)
	shown(f.alert, false)
end

-- the headline, the line under it and the step now
local function rideWords(rv)
	local s = rv.state
	if rv.portalUp then
		-- (the game's own box is asked where it leads: a summoner who stands somewhere else is said)
		local good, fine, where = pcall(W.SummonerMapOK or function() end, rv.raw)
		if good and fine == false then
			return "Check first", type(where) == "string" and "Your summoner is in " .. where .. "." or "Nobody in your group is at that place.", 4
		end
		return "Click Accept", "The game is asking if you want to be summoned.", 4
	end
	if rv.raw.otherGroup and (s == "accepted" or s == "invited") then
		return "Leave your group first", "Then " .. rv.short .. " can invite you.", 2
	end
	if s == "requesting" then return "Asking " .. rv.short, "Waiting for a reply.", 1 end
	if s == "accepted" then return "Driver accepted", "A group invite is next.", 2 end
	if s == "invited" then
		return "Join their group", rv.raw.autoAccepted and "Your invite is being accepted for you." or "Accept the group invite.", 2
	end
	if s == "arrived" or s == "paying" then
		if rv.raw.paid then return "You have arrived", "Paid. Thank you!", 6 end
		local due = UI.PayTotal(rv) or 0
		if due <= 0 then return "You have arrived", "Nothing to pay.", 5 end
		return "You have arrived", "Pay " .. (rv.payto or rv.short) .. " " .. W.MoneyShown(due) .. " in the trade window.", 5
	end
	return "Stay where you are", "The portal is being opened for you.", 3
end

-- what is wrong with the open trade (somebody else's, or far too much gold), or nil. (An installed Wuber says it under the trade.)
local function tradeWarning()
	local pay, t = ALONE and W.Mod("UI.Rider.Pay") or nil, TradeFrame
	if not pay or not pay.Strip or not (t and t:IsShown()) then return nil end
	local s = pay.Strip({})
	return (s.warn or s.once) and "Don't pay this trade: it isn't your driver." or s.over
end

local function drawRide(rv)
	local a = f.panel
	local title, help, at = rideWords(rv)
	say(a.title, title)
	say(a.price, "")
	say(a.help, help)
	local bad = tradeWarning()
	tint(a.small, bad and C.warn or C.muted)
	say(a.small, bad or rv.short .. " to " .. (W.PlaceLabel(rv.dest) or rv.dest)
		.. (rv.price and rv.price > 0 and ", " .. W.MoneyShown(rv.price) or ""))
	for i, s in ipairs(a.steps) do
		local c = i == at and C.gold or i < at and C.redEdge or C.line
		s.bar:SetColorTexture(c[1], c[2], c[3], 1)
		c = i == at and C.gold or i < at and C.text or C.dim
		tint(s.name, c)
	end
	shown(f.leave, false)
	shown(f.ask, false)
	shown(f.alert, false)
	UI.Slot("request", f.ask, nil, "active")
end

---------------------------------------------------------------------------
-- The trips, in the place of the drivers: three numbers, and every ride under them
---------------------------------------------------------------------------

local TRIP_TOP, TRIP_ROWS = 104, 23 -- the room over the list, and the most rows a tall window has room for

local function buildTrips(p)
	local a = CreateFrame("Frame", nil, p)
	a:SetPoint("TOPLEFT", p, "TOPLEFT", 1, 0)
	a:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -1, 32)
	a:Hide()
	a:EnableMouseWheel(true)
	a:SetScript("OnMouseWheel", function(_, delta)
		state.tripOffset = math.max(0, (state.tripOffset or 0) - delta)
		redraw()
	end)
	a.sums = {}
	local w = (WIDTH - 2 - PAD * 2) / 3
	for i, name in ipairs({ "Rides", "Time saved", "Spent" }) do
		local n = label(a, 19, C.gold, TITLE_FONT)
		n:SetPoint("TOPLEFT", a, "TOPLEFT", PAD + (i - 1) * w, -16)
		n:SetWidth(w - 4)
		n:SetWordWrap(false)
		local s = label(a, 13, C.muted)
		s:SetPoint("TOPLEFT", a, "TOPLEFT", PAD + (i - 1) * w, -40)
		s:SetText(name)
		a.sums[i] = n
	end
	a.most = label(a, 13, C.text)
	a.most:SetPoint("TOPLEFT", a, "TOPLEFT", PAD, -72)
	a.most:SetWidth(WIDTH - PAD * 2)
	a.most:SetWordWrap(false)
	a.none = label(a, 14, C.muted)
	a.none:SetPoint("TOPLEFT", a, "TOPLEFT", PAD, -TRIP_TOP - 16)
	a.none:SetText("No trips yet. Your first ride shows up here.")
	rule(a, -TRIP_TOP + 1)
	a.rows = {}
	function a.addRow(i)
		local r = CreateFrame("Frame", nil, a)
		r:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -TRIP_TOP - (i - 1) * ROW_H)
		r:SetSize(WIDTH - 2, ROW_H)
		rule(r, -ROW_H + 1)
		r.place = label(r, 15, C.text)
		r.place:SetPoint("TOPLEFT", r, "TOPLEFT", PAD, -5)
		r.place:SetWidth(210)
		r.place:SetWordWrap(false)
		r.sub = label(r, 13, C.muted)
		r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", PAD, -23)
		r.sub:SetWidth(WIDTH - PAD * 2)
		r.sub:SetWordWrap(false)
		r.price = label(r, 15, C.text, nil, "RIGHT")
		r.price:SetPoint("TOPRIGHT", r, "TOPRIGHT", -PAD, -5)
		a.rows[i] = r
	end
	a.thumb = fill(a, C.edge, "OVERLAY")
	a.thumb:SetWidth(3)
	f.trips = a
end

-- the rides that are kept, the newest first (one that ended unpaid is no trip): what each row says
local function day(at)
	at = Kit.N(at)
	if not at or at <= 0 then return nil end
	local short = W.Locale and W.Locale.ShortDate and W.Locale.ShortDate(at)
	return short or (date("%d %b", at):gsub("^0", ""))
end
local function readTrips()
	local list, rides = {}, type(W.db) == "table" and type(W.db.rides) == "table" and W.db.rides or {}
	for i = #rides, 1, -1 do
		local t = rides[i]
		if type(t) == "table" and not t.unpaid then
			local who, dest, when = Kit.S(t.driver), Kit.S(t.dest), day(t.at)
			list[#list + 1] = { title = dest and (W.PlaceLabel(dest) or dest) or "Somewhere",
				sub = "with " .. (who and W.ShowName(who, "driver") or "a driver") .. (when and " · " .. when or ""),
				price = t.guild and "On the house" or t.gift and "Gift" or W.MoneyShown(Kit.N(t.price) or 0) }
		end
	end
	return list
end

local trips = {} -- list: the rows' words; count, at: when it was read
local function drawTrips()
	local a = f.trips
	local kept = type(W.db) == "table" and type(W.db.rides) == "table" and #W.db.rides or 0
	if trips.count ~= kept or not trips.at or GetTime() - trips.at >= 5 then
		trips.list, trips.stats, trips.count, trips.at = readTrips(), W.Stats(), kept, GetTime()
	end
	local list, s = trips.list, trips.stats
	local saved = math.floor((Kit.N(s.saved) or 0) / 60 + 0.5)
	say(a.sums[1], tostring(Kit.N(s.rides) or 0))
	say(a.sums[2], saved >= 60 and math.floor(saved / 60) .. "h " .. saved % 60 .. "m" or saved .. "m")
	say(a.sums[3], W.MoneyShown(Kit.N(s.spent) or 0))
	local most, times = Kit.S(s.favouriteDriver), Kit.N(s.favouriteCount) or 0
	say(a.most, most and times >= 2 and "You ride most with " .. W.ShowName(most, "driver") .. " (" .. times .. " rides)" or "")
	shown(a.none, #list == 0)
	local room = math.max(1, math.min(TRIP_ROWS, math.floor((f:GetHeight() - 39 - 32 - TRIP_TOP) / ROW_H)))
	state.tripOffset = math.max(0, math.min(state.tripOffset or 0, #list - room))
	for i = #a.rows + 1, math.min(room, #list) do a.addRow(i) end
	for i, r in ipairs(a.rows) do
		local t = i <= room and list[i + state.tripOffset] or nil
		shown(r, t ~= nil)
		if t then
			say(r.place, t.title)
			say(r.sub, t.sub)
			say(r.price, t.price)
		end
	end
	shown(a.thumb, #list > room)
	if #list > room then
		local track = room * ROW_H
		local h = math.max(24, track * room / #list)
		a.thumb:SetHeight(h)
		a.thumb:ClearAllPoints()
		a.thumb:SetPoint("TOPRIGHT", a, "TOPRIGHT", -1, -TRIP_TOP - (track - h) * state.tripOffset / (#list - room))
	end
end

---------------------------------------------------------------------------
-- The settings, in the same place: only what changes a ride. All of them are Wuber's own saved ones
---------------------------------------------------------------------------

local SET_H = 46

local function plain(key) -- on until the player turns it off
	return function() return W.db[key] ~= false end, function(on)
		W.db[key] = on
		W.Fire("SETTINGS", key)
	end
end
-- where the minimap button's place and its switch are kept (UI/Button.lua): beside Wuber apart from those of Wuber's button
function Board.ButtonStore()
	if ALONE then return W.db end
	if type(GuberDB) ~= "table" then GuberDB = {} end
	return GuberDB
end
local SETS = {
	{ "Sounds", "Chimes and the summon alert", plain("sound") },
	{ "Join my driver's group", "Accepts your booked driver's invite", plain("autoAccept") },
	{ "Leave the group after I pay", "A few seconds after your payment", plain("autoLeave") },
	{ "Tell my party when I leave", "Says you're getting a Guber summon", function() return GuberDB.tellParty ~= false end, function(on)
		GuberDB.tellParty = on
	end },
	{ "Thank my driver", "A short whisper after you pay", function()
		return W.db.thankWhisper ~= false and W.db.thankText ~= ""
	end, function(on)
		W.db.thankWhisper = on
		if on and W.db.thankText == "" then W.db.thankText = W.THANK_TEXT or "Thank you, {driver}! o/" end
		W.Fire("SETTINGS", "thankWhisper")
	end },
	{ "Ask my guild and group", "Hidden messages that find drivers", plain("groupShare") },
	{ "Minimap button", "/guber opens this window too", function() return not Board.ButtonStore().minimapHidden end, function(on)
		Board.ButtonStore().minimapHidden = not on
		W.Fire("SETTINGS", "minimapHidden")
	end },
}

local function buildSettings(p)
	local a = CreateFrame("Frame", nil, p)
	a:SetPoint("TOPLEFT", p, "TOPLEFT", 1, 0)
	a:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -1, 32)
	a:Hide()
	a.rows = {}
	for i = 1, #SETS + 1 do -- (the last one: the drivers the player blocked, while there are any)
		local it = SETS[i]
		local r = CreateFrame("Button", nil, a)
		r:RegisterForClicks("LeftButtonUp")
		r:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -(i - 1) * SET_H)
		r:SetSize(WIDTH - 2, SET_H)
		r.bg = fill(r, C.header, "BACKGROUND")
		r.bg:SetAllPoints(r)
		r.bg:Hide()
		rule(r, -SET_H + 1)
		r.name = label(r, 15, C.text)
		r.name:SetPoint("TOPLEFT", r, "TOPLEFT", PAD, -7)
		r.name:SetWidth(WIDTH - PAD * 2 - 70)
		r.name:SetWordWrap(false)
		r.help = label(r, 13, C.muted)
		r.help:SetPoint("TOPLEFT", r, "TOPLEFT", PAD, -25)
		r.help:SetWidth(WIDTH - PAD * 2 - 60)
		r.help:SetWordWrap(false)
		r:SetScript("OnEnter", function(self) self.bg:Show() end)
		r:SetScript("OnLeave", function(self) self.bg:Hide() end)
		if it then
			r.name:SetText(it[1])
			r.help:SetText(it[2])
			local s = CreateFrame("Frame", nil, r)
			s:SetSize(40, 20)
			s:SetPoint("RIGHT", r, "RIGHT", -PAD, 0)
			box(s, C.field, C.edge)
			s.knob = fill(s, C.dim, "ARTWORK")
			s.knob:SetSize(16, 14)
			r.switch = s
			r:SetScript("OnClick", function()
				it[4](not it[3]())
				redraw()
			end)
		else
			r.name:SetText("Blocked drivers")
			r.undo = label(r, 14, C.gold, nil, "RIGHT")
			r.undo:SetPoint("RIGHT", r, "RIGHT", -PAD, 0)
			r.undo:SetText("Unblock all")
			r:SetScript("OnClick", function()
				W.ShowAllDrivers()
				f.stale = true
				redraw()
			end)
		end
		a.rows[i] = r
	end
	a.about = label(a, 12, C.dim, nil, "CENTER")
	a.about:SetPoint("BOTTOMLEFT", a, "BOTTOMLEFT", PAD, 8)
	a.about:SetWidth(WIDTH - 2 - PAD * 2)
	f.settings = a
end

local function drawSettings()
	local a = f.settings
	for i, it in ipairs(SETS) do
		local s, on = a.rows[i].switch, it[3]() and true or false
		if s.on ~= on then
			s.on = on
			local bg, knob = on and C.gold or C.field, on and C.panel or C.dim
			s.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
			s.knob:SetColorTexture(knob[1], knob[2], knob[3], 1)
			s.knob:ClearAllPoints()
			s.knob:SetPoint(on and "RIGHT" or "LEFT", s, on and "RIGHT" or "LEFT", on and -3 or 3, 0)
		end
	end
	local r, n = a.rows[#SETS + 1], 0
	for _ in pairs(type(W.db.hidden) == "table" and W.db.hidden or {}) do n = n + 1 end
	shown(r, n > 0 and type(W.ShowAllDrivers) == "function")
	say(r.help, n == 1 and "1 driver is hidden from your list" or n .. " drivers are hidden from your list")
	say(a.about, "Guber " .. VERSION)
end

-- Ride and Portals share the search, the list and the panel; each keeps what was typed and picked in it. state.tab: whose these are now
local KEEP, HINT = { "query", "offset", "key", "hand", "skip", "other" }, { ride = "Where to? Town, zone or driver", portals = "Where to? City or mage" }
local kept = { ride = { query = "", offset = 0 }, portals = { query = "", offset = 0 } }
local function tab(name)
	local old, new = kept[state.tab or "ride"], kept[name]
	if not new or name == (state.tab or "ride") then return end
	for _, k in ipairs(KEEP) do old[k], state[k] = state[k], new[k] end
	old.words = f.words:GetText()
	setWords(new.words or "")
	state.tab = name
	f.search.hint:SetText(HINT[name])
	f.search:SetText(state.query)
end

-- "ride" (the drivers), "portals", "trips" or "settings": what the window shows
local function view(name)
	if state.view == name then return end
	tab(name)
	state.view, state.tripOffset, trips.at = name, 0, nil
	f.search:ClearFocus()
	f.words:ClearFocus()
	shown(f.trips, name == "trips")
	shown(f.settings, name == "settings")
	shown(f.top, kept[name] ~= nil)
	shown(f.low, kept[name] ~= nil)
	for _, b in ipairs(f.links) do tint(b.label, b.view == name and C.gold or C.muted) end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- Beside an installed Wuber its own hidden buttons are used, and those don't know that the open map lies over this window.
local function underMap(b)
	local m = not ALONE and WorldMapFrame
	if type(m) ~= "table" or not m:IsVisible() then return false end
	local ms, bs = Kit.StrataRank(m:GetFrameStrata()), Kit.StrataRank(b:GetFrameStrata())
	if ms < bs or ms == bs and m:GetFrameLevel() < b:GetFrameLevel() then return false end
	local k, s = m:GetEffectiveScale(), b:GetEffectiveScale()
	local ml, mb, l, bo = m:GetLeft(), m:GetBottom(), b:GetLeft(), b:GetBottom()
	if not (ml and mb and l and bo) then return false end
	return ml * k < (l + b:GetWidth()) * s and (ml + m:GetWidth()) * k > l * s and mb * k < (bo + b:GetHeight()) * s and (mb + m:GetHeight()) * k > bo * s
end

local function draw()
	if not (f and f:IsShown()) then return end
	f.dirty, f.waited = false, 0
	local rv = UI.Ride()
	rv = rv and Kit.rideActive(rv) and rv or nil
	-- a ride that begins or goes on is never missed over the other pages
	local mark = rv and rv.id .. "/" .. tostring(rv.state) .. (rv.portalUp and "/up" or "") or nil
	local ended = not mark and state.mark and UI.Ride()
	if mark and mark ~= state.mark or ended and ended.state ~= "done" then view("ride") end
	state.mark = mark
	f.panel.title:SetWidth(218)
	state.riding = rv ~= nil and state.view ~= "portals"
	if rv then
		mine[rv.id] = true
		if state.tab ~= "portals" then state.key, state.hand, state.other = rv.driverKey, false, nil end
	end
	if state.view ~= "ride" then
		if state.view == "trips" then drawTrips() elseif state.view == "portals" then drawPortals() else drawSettings() end
		UI.Slot("request", f.ask, nil, rv and "active" or "gone")
		UI.Slot("cancel", f.cancel, nil)
		if state.view == "portals" then pcall(UI.SyncSecure) end
		return
	end
	local rows, open, all = drivers()
	local note = lastRide() -- (first: it lets go of a driver who said no)
	if not rv then autoPick(rows) end
	local show, found = withOthers(rows)
	local other = not rv and pickedOther() or nil
	drawList(rows, open, all, note, show)
	for _, s in ipairs({ f.panel.note, f.words, f.send }) do shown(s, other ~= nil) end
	for _, s in ipairs(f.panel.steps) do
		shown(s.bar, state.riding)
		shown(s.name, state.riding)
	end
	local can = rv ~= nil and Kit.cancellable(rv) and true or false
	shown(f.cancel, can)
	if rv then drawRide(rv)
	elseif other then drawOther(other)
	else drawPick(all, #rows > 0 and open == 0 or #rows == 0 and #found > 0 and "other") end
	UI.Slot("cancel", f.cancel, can and not underMap(f.cancel) and {} or nil)
	if underMap(f.ask) then UI.Slot("request", f.ask, nil, "gone") end
	pcall(UI.SyncSecure) -- (the hidden buttons go away while the map lies over them, and come back after it)
end

function redraw()
	local ok, err = pcall(draw)
	if not ok and Board.error ~= err then
		Board.error = err
		print("|cffffd100Guber:|r something went wrong. " .. tostring(err))
	end
end
Board.Redraw = redraw

local function savePlace()
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then GuberDB.place = { "TOPLEFT", "BOTTOMLEFT", left, top } end
end

-- The player drags the bottom edge for more or fewer rows, or the corner for a bigger or smaller window. Not in a fight: the game's own
-- button over Summon could not go along. A double click on either puts both back.
local sizing -- while the mouse is down: where it and the window were (in UIParent's measure)
local function mouse()
	local x, y = GetCursorPosition()
	local k = UIParent:GetEffectiveScale()
	return x / k, y / k
end
local function setSize(s, left, top) -- left, top: the corner that stays, in UIParent's measure
	f:SetScale(s)
	pin(left / s, top / s)
	setThin()
	setRows()
end
local function corner()
	local s = f:GetScale()
	return (f:GetLeft() or 0) * s, (f:GetTop() or 0) * s
end
local function stopSizing()
	if not sizing then return end
	local grip = sizing.grip
	sizing = nil
	if not grip:IsMouseOver() then grip.light(false) end
	savePlace()
	redraw()
	pcall(UI.SyncSecure)
end
local function resize()
	if InCombatLockdown() then return stopSizing() end
	local s, x, y = sizing, mouse()
	if s.edge then
		local n = math.max(FEWEST, math.min(MOST, math.floor(s.rows + (s.y - y) / (ROW_H * s.scale) + 0.5)))
		if n == s.now then return end
		s.now, GuberDB.rows = n, n
		setRows()
		GuberDB.rows = ROWS -- (no more than there is room for)
		return redraw()
	end
	-- how far the mouse went along the line from the corner that stays to the one that is dragged
	local w, h = WIDTH * s.scale, s.height * s.scale
	local new = s.scale * (1 + ((x - s.x) * w + (s.y - y) * h) / (w * w + h * h))
	new = math.floor(new * 100 + 0.5) / 100
	if math.abs(new - 1) <= 0.03 then new = 1 end -- (the usual size is easy to find again)
	new = fitSize(new)
	if new == s.now then return end
	s.now, GuberDB.scale = new, new
	local rows = ROWS
	setSize(new, s.left, s.top)
	if ROWS ~= rows then redraw() end
end
local function buildGrip(edge)
	local g = CreateFrame("Frame", nil, f)
	g:SetFrameLevel(f:GetFrameLevel() + 20)
	g:EnableMouse(true)
	local marks = {}
	local function mark(w, h, ...)
		local t = fill(g, C.edge, "OVERLAY")
		t:SetSize(w, h)
		t:SetPoint(...)
		marks[#marks + 1] = t
	end
	if edge then
		g:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, 5)
		g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, -5)
		mark(36, 2, "BOTTOM", f, "BOTTOM", 0, 3)
	else
		g:SetPoint("TOPLEFT", f, "BOTTOMRIGHT", -16, 16)
		g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 5, -5)
		for i = 0, 2 do
			for j = 0, 2 - i do mark(2, 2, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -3 - i * 4, 3 + j * 4) end
		end
	end
	function g.light(on)
		local c = on and C.gold or C.edge
		for _, t in ipairs(marks) do t:SetColorTexture(c[1], c[2], c[3], 1) end
	end
	g:SetScript("OnEnter", function() g.light(true) end)
	g:SetScript("OnLeave", function() if not (sizing and sizing.grip == g) then g.light(false) end end)
	g:SetScript("OnMouseDown", function(_, which)
		if which ~= "LeftButton" or InCombatLockdown() then return end
		local left, top = corner()
		if GetTime() - (f.gripAt or -1) < 0.4 then
			f.gripAt, GuberDB.rows, GuberDB.scale = nil, nil, nil
			setSize(fitSize(), left, top)
			savePlace()
			redraw()
			return pcall(UI.SyncSecure)
		end
		f.gripAt = GetTime()
		if Secure.hideOverlays then pcall(Secure.hideOverlays) end
		local x, y = mouse()
		sizing = { grip = g, edge = edge, x = x, y = y, left = left, top = top, rows = ROWS, scale = f:GetScale(), height = f:GetHeight() }
		sizing.now = edge and ROWS or sizing.scale
		pin(f:GetLeft(), f:GetTop())
	end)
	g:SetScript("OnMouseUp", stopSizing)
	return g
end

local function build()
	f = CreateFrame("Frame", "GuberFrame", UIParent)
	f:Hide()
	f:SetScale(fitSize(GuberDB.scale)) -- (first: the saved place is in this measure)
	f:SetSize(WIDTH, BARE + ROWS * ROW_H)
	setThin()
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	box(f, C.panel, C.border)
	local at = GuberDB.place
	if type(at) == "table" and type(at[1]) == "string" and type(at[3]) == "number" and type(at[4]) == "number" then
		f:SetPoint(at[1], UIParent, at[2] or at[1], at[3], at[4])
	else
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
	end

	local head = CreateFrame("Frame", nil, f)
	head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
	head:SetSize(WIDTH - 2, 38)
	box(head, C.header)
	head:EnableMouse(true)
	head:RegisterForDrag("LeftButton")
	head:SetScript("OnDragStart", function()
		if Secure.hideOverlays then pcall(Secure.hideOverlays) end
		f:StartMoving()
	end)
	head:SetScript("OnDragStop", function()
		f:StopMovingOrSizing()
		savePlace()
		pcall(UI.SyncSecure)
	end)
	local title = label(head, 17, C.gold, TITLE_FONT)
	title:SetPoint("LEFT", head, "LEFT", PAD, 0)
	title:SetText("Guber")
	local close = button(head, "bare", "X", 15, function() f:Hide() end)
	close:SetSize(34, 36)
	close:SetPoint("RIGHT", head, "RIGHT", -2, 0)
	local p = CreateFrame("Frame", nil, f)
	p:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -39)
	p:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
	-- (everything under the town buttons: it moves down as they fill more rows)
	f.low = CreateFrame("Frame", nil, p)
	f.low:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
	f.low:SetSize(WIDTH, 10)
	f.chipRows = 1
	f.top = CreateFrame("Frame", nil, p)
	f.top:SetAllPoints(p)
	buildTop(f.top)
	buildList(f.low)
	buildPanel(p)
	buildTrips(p)
	buildSettings(p)
	f.edge, f.corner = buildGrip(true), buildGrip(false)
	setRows()
	f.view = view
	view("ride")

	f.waited = 0
	f:SetScript("OnUpdate", function(self, dt)
		if sizing then resize() end
		self.waited = self.waited + dt
		if self.waited >= (self.dirty and 0.5 or 1) then redraw() end
	end)
	f:SetScript("OnShow", function()
		f.opening, f.stale = true, true
		setThin()
		setRows() -- (the screen may be another size by now)
		view("ride")
		redraw()
	end)
	f:SetScript("OnHide", function()
		stopSizing()
		f.search:ClearFocus()
	end)
	UISpecialFrames[#UISpecialFrames + 1] = "GuberFrame" -- (Escape closes it)
end

function Board.Show()
	local lost = missing()
	if lost then
		return print("|cffffd100Guber:|r this version of Wuber has changed (" .. lost .. "). Turn Wuber off in the AddOns list and Guber will use its own copy.")
	end
	if not f then build() end
	if f:IsShown() then view("ride") end
	if not ALONE and UI.IsShown and UI.IsShown() then UI.Toggle(false) end
	f:Show()
end
function Board.Hide() if f then f:Hide() end end
function Board.IsShown() return f ~= nil and f:IsShown() end
-- something changed: drawn again within half a second (now: in a tenth of one)
function Board.Soon(now)
	if not f then return end
	f.dirty = true
	if now then f.waited = math.max(f.waited, 0.4) end
end
function Board.Trips()
	Board.Show()
	if not f then return end
	view("trips")
	redraw()
end
function Board.Search(words)
	Board.Show()
	if not f then return end
	f.search:SetText(words or "")
	search(words or "")
end
function Board.Pick(key)
	Board.Search("")
	if not f or state.riding or not UI.Driver(key) then return end
	state.key, state.hand, state.other = key, true, nil
	redraw()
end

function Board.Settings()
	Board.Show()
	if not f then return false end
	view("settings")
	redraw()
	return true
end

function Board.Toggle()
	if f and f:IsShown() then f:Hide() else Board.Show() end
end

-- Beside an installed Wuber: it opens its own window by itself when you arrive with something to pay. For a ride booked here,
-- this one opens instead. (Alone there is no other window: UI/Shell.lua leads everything here.)
local function holdWuber()
	local theirs = UI.Toggle
	UI.Toggle = function(show, from, ...)
		if show == true and from == nil then
			local rv = UI.Ride()
			if rv and mine[rv.id] and (rv.state == "arrived" or rv.state == "paying") then return Board.Show() end
		end
		return theirs(show, from, ...)
	end
end

-- The network looks for drivers only while a window is open. So that the list is not empty when this one opens, it is told so for
-- LOOK_LONG s about every LOOK_EVERY s while the window is shut: a handful of hidden messages each time.
local LOOK_FIRST, LOOK_EVERY, LOOK_LONG = 45, 600, 20
local lookAt, lookTill

function Board.Looking() return lookTill ~= nil and GetTime() < lookTill end

local function says(name)
	local fn = W[name]
	return type(fn) == "function" and fn() and true or false
end
-- (not in a fight, a dungeon or on a ride, nor while the player is away or drives with Wuber)
local function mayLook()
	local me = type(W.Char) == "function" and W.Char() or nil
	return not (says("InCombat") or says("InInstance") or says("RideActive") or type(me) == "table" and me.drive == true
		or type(W.Plain) == "function" and W.Plain(UnitIsAFK("player")) == true)
end
local function look()
	local t = GetTime()
	if Board.IsShown() then
		lookAt, lookTill = t + LOOK_EVERY, nil
	elseif not mayLook() then
		lookTill = nil
	elseif t >= lookAt then -- (not all players at the same moment)
		lookAt, lookTill = t + LOOK_EVERY * (0.9 + math.random() * 0.2), t + LOOK_LONG
	end
end

-- Beside an installed Wuber its network asks W.UI whether a window is open, and knows only Wuber's. This one, and a look, count too.
-- Wuber's own screens keep the table they have, so nothing changes for them.
local function countWindow()
	theirUI = W.UI
	W.UI = setmetatable({ IsShown = function()
		return type(theirUI.IsShown) == "function" and theirUI.IsShown() == true or Board.IsShown() or Board.Looking()
	end }, { __index = theirUI, __newindex = theirUI })
end

-- Beside Wuber: the lowest price that is listed, as Core/Base.lua has it alone. Wuber's own (50s) while the player drives with it: a
-- driver's Wuber sends its list to others, whose Wuber takes no lower price.
local LOWEST, theirLowest = 2500, nil
local function setLowest()
	if ALONE then return end
	theirLowest = theirLowest or W.MIN_PRICE_HEARD
	local me = type(W.Char) == "function" and W.Char() or nil
	W.MIN_PRICE_HEARD = type(me) == "table" and me.drive == true and theirLowest or LOWEST
end

-- Wuber leaves out drivers who ask less than 1g (an older Wuber lets them ask from 50s). Guber shows them (alone: Net/Beacons.lua has
-- no such rule). Both windows read one list, so Wuber's shows them too while Guber is on; nothing of it is saved.
local function showCheap()
	local net = W.Mod("Net.Beacons")
	if type(net) == "table" and type(net.tooLow) == "function" then net.tooLow = function() return false end end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event)
	if type(GuberDB) ~= "table" then GuberDB = {} end
	if event == "PLAYER_LOGOUT" then
		-- Until Guber has run without Wuber once, it takes Wuber's settings, favourites and trips along
		if not ALONE and not GuberDB.alone and type(WuberDB) == "table" then GuberData = WuberDB end
		return
	end
	if ALONE then GuberDB.alone = true end
	if missing() then return end -- (said when the player opens the window)
	if not ALONE then
		holdWuber()
		countWindow()
		showCheap()
		setLowest()
	end
	lookAt = GetTime() + LOOK_FIRST + math.random() * 30
	C_Timer.NewTicker(5, function()
		setLowest()
		look()
	end)
	local function soon() if f then f.dirty, f.stale = true, true end end
	for _, name in ipairs({ "DRIVERS", "SETTINGS", "NETWORK" }) do W.Listen(name, soon) end
	W.Listen("RIDE", redraw)
	if not GuberDB.greeted then
		GuberDB.greeted = true
		print("|cffffd100Guber|r is ready. Type /guber to open it.")
	end
end)

SLASH_GUBER1 = "/summons"
SLASH_GUBER2 = "/guber"
SlashCmdList["GUBER"] = function(msg)
	msg = type(msg) == "string" and msg:gsub("^%s+", ""):gsub("%s+$", "") or ""
	local word = msg:lower()
	if msg == "" then return Board.Toggle() end
	if word == "settings" or word == "options" then return Board.Settings() end
	if word == "trips" then return Board.Trips() end
	Board.Search(msg) -- (a town or a driver)
end
BINDING_HEADER_GUBER = "Guber"
BINDING_NAME_GUBER_TOGGLE = "Open or close Guber"
