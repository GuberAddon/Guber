if select(2, ...).OFF then return end -- Module: Net.DriverList
-- Purpose: the data side of the rider's driver list: the driver's note (D field 23, opt-in), the rider's
--   sorted and filtered roster (price, ready now, best, offer, free only), the open drivers' prices for the driver's price
--   sheet (PriceRange, 2.6.0) and the per-place counts of drivers seen in
--   the last 48 hours (from this PC's own seenDrivers; nothing is sent or asked for).
-- API: W.DriverList, W.DriverList.NOTE_MAX, W.DriverList.CleanNote, W.DriverList.Note, W.DriverList.NoteWire,
--   W.DriverList.Full, W.DriverList.Heard, W.DriverList.Sorted, W.DriverList.FreeOnly, W.DriverList.OpenFor,
--   W.DriverList.RecentPlaces, W.DriverList.SeenToday, W.DriverList.PriceRange, W.DriverList.PlaceSummary, W.DriverList.AtFlightMaster (2.7.0),
--   W.DriverList.PlaceGroups, W.DriverList.MANY_THRESHOLD, W.DriverList.Quiet, W.DriverList.QuietLast,
--   W.DriverList.Needs, W.DriverList.Lacks, W.DriverList.WithinPurse, W.DriverList.CloseTo (3.0.0)
-- Internals: waiting (2.9.11), readyRank, look, apart, steps, closeTo, shareCloseFares, tieBefore, bestBefore, quietKeys, lowKeys, refreshQuiet, fareKind, countedFares, heardOf, noteOf, mine, isSummonDriver, canonPlace, median; hook slots set on Net.Beacons: noteWire (our note for beaconArgs), noteHeard
--   (field 23 of a heard D)
-- Uses: Net.Base, Net.Beacons
-- Later: Net.Rides (W.LetDown, W.SeenWaiting), UI.Rider.ListBar (Build B), Settings (Build C), Net.BusyZones (HourByPlace), Net.Bounty (Demand)
-- Events: listens DRIVERS, BUSYZONES, BOUNTY, SETTINGS, WUBER_HOUR_CHANGED; fires (none)
-- Standalone: no
-- Test: tests/driverlist/a_roster_test.lua, tests/net/quiet_price_test.lua
-- From: new in Wuber 2.4.4
--
-- The note: this character's own short line for riders (W.Char().driverNote, absent = none). It rides D as
-- field 23 (fields 17-22 are "" below it when unused), only while set. At most NOTE_MAX bytes after cleaning,
-- ASCII letters, digits, spaces and ' - , . ! ? : ( ) only, cut at a whole character; no link, no gold-seller
-- digits (W.SentenceSpam with own = true), no colour codes or textures. A note change is not part of the
-- beacon's change signature: it rides the next regular beacon. If a D with the note would pass 250 bytes the
-- note is left out of that beacon (nothing else is shortened) and Full() says so.
-- The rider's client cleans what it hears again (never trust the wire): a refused or over-long (48 bytes) note
-- is no note.

local _, W = ...
local Mod = W.Module("Net.DriverList", { "Net.Base", "Net.Beacons" })
local BaseMod = W.Mod("Net.Base")
local num = W.Num

local DL = {}
W.DriverList = DL

-- The riders ahead and in the queue as they count here: what the row says, or (2.9.11) the riders this player saw waiting with that
-- driver when the row said less (W.SeenWaiting: one of them ahead, the others in the queue).
local function waiting(d)
	local n = W.SeenWaiting(d.key)
	return math.max(d.ahead or 0, math.min(1, n)), math.max(d.queue or 0, n - 1)
end

-- Free to take a rider now: open, nobody waiting, seats left (seats unknown, nil, counts as room: only a driver's own 0 is full).
function DL.FreeOnly(d)
	if type(d) ~= "table" then return false end
	if d.state ~= "open" then return false end
	local ahead, queue = waiting(d)
	if queue > 0 then return false end
	if ahead > 0 then return false end
	if d.seats == 0 then return false end
	return true
end

local function readyRank(d)
	if d.state == "open" then return 0 end
	if d.state == "busy" then return 1 end
	return 2
end

-- driver table -> let this player down (W.LetDown), the price "ready" and "best" compare, and the first things
-- "best" goes by as one number: worked out once for each driver (look, below), not at every comparison of a sort
local down, cost, lead, tie = {}, {}, {}, {} -- (tie: W.TieRank)
local even = {} -- (2.9.8, "offer" only) driver table -> counts as the cheapest while asking more: the founder's mark does not go before the others' turn

-- (3.0.0) The drivers whose fare is very low now ([key] = true): filled by refreshQuiet below, read here at every comparison.
-- lowKeys: the same with everybody open counted as another one, riders waiting or not: only for the fares drivers read of each other
-- (fareKind), so that nobody is asked to go under a very low one while the others are full.
local quietKeys, lowKeys = {}, {}

-- (2.9.6) A driver known only from others' tables stands below every open one heard first-hand, in both orders (W.RowStanding).
local function apart(a, b)
	if (a.told == true) == (b.told == true) then return nil end
	return W.RowStanding(a) < W.RowStanding(b)
end

-- The price as "best" compares it (2.9.6; W.OrderPrice: a lowered one settles first). The price is the one thing a driver is held to: it is what the player pays. A
-- complete crew and many summons are shown on the row and decide nothing here; the riders a driver has
-- ahead or waiting do: each makes them 15 % dearer (at most 2 ahead, 4 waiting).
local function steps(d)
	local ahead, queue = waiting(d)
	return W.OrderPrice(d) * (100 + 15 * math.min(2, ahead) + 15 * math.min(4, queue))
end

-- Works out what a sort compares of one driver. lead, the smaller the better: how the driver stands (W.RowStanding: open, then busy,
-- then paused, each heard first-hand before told), (3.0.0) a very low fare after the others, let down after the others, then the
-- ride on the house and WUBER HOUR (W.VigStanding, 0 to 4). shown: "list", the order of the driver list on the screen.
local function look(d, best, shown)
	if W.LetDown(d.key) or W.Unchecked(d.key) then down[d] = true end -- (2.9.14: or not known yet whether a whisper gets there)
	cost[d], tie[d] = best and steps(d) or W.OrderPrice(d), W.TieRank(d.key)
	if best then lead[d] = W.RowStanding(d) * 32 + (quietKeys[d.key] and 16 or 0) + (down[d] and 8 or 0) + W.VigStanding(d, shown) end
end
local function lookAt(list, best, shown)
	for d in pairs(cost) do down[d], cost[d], lead[d], even[d], tie[d] = nil, nil, nil, nil, nil end -- (the tables stay: no garbage)
	for _, d in ipairs(list) do look(d, best, shown) end
end

-- (2.9.8) Who is OFFERED at a place: fares close to the cheapest count as the same fare, so those drivers share the riders evenly
-- (W.TieRank: one rider always has the same one first). Until 2.9.7 a copper less took every rider of the place.
-- Close: at most CLOSE_FARE above the cheapest, and at most half as much again, where the cheapest counts as the next full step
-- (10 silver below 1 gold, 25 silver from there on; an exact step is itself): 1g 98s counts as 2g, so 3g is still close. A few
-- copper less by one driver then push nobody out; a real cut does. (CLOSE_FARE 0: off, for tests where every copper counts.)
DL.CLOSE_FARE = 10000
local function closeTo(low, price)
	if DL.CLOSE_FARE <= 0 then return false end
	local step = low < 10000 and 1000 or 2500
	local from = math.ceil(low / step) * step
	return price - from <= DL.CLOSE_FARE and price * 2 <= from * 3
end
DL.CloseTo = closeTo
-- Worked out once for a sort, from the cheapest of those bestBefore compares by price (an open driver of the same standing, lead: a
-- driver only named by others, one who let this player down, one in WUBER HOUR never sets the fare for the rest, nor, 3.0.0, does
-- a very low fare: it is last, and what 50 silver counts as close to must not part two drivers at 1g and 1g 40s). Only a
-- driver free now (DL.FreeOnly) comes in; whoever has riders ahead or waiting keeps the cost steps gives, so stays behind them.
local function shareCloseFares(list)
	local low, group = {}, {}
	for _, d in ipairs(list) do
		if d.state == "open" then
			local g = lead[d] + (d.wuberHour == true and 256 or 0) + (W.IsFav and W.IsFav(d.key) and 512 or 0)
			local p = W.OrderPrice(d)
			group[d] = g
			if not low[g] or p < low[g] then low[g] = p end
		end
	end
	for d, g in pairs(group) do
		local p = W.OrderPrice(d)
		if p > low[g] and DL.FreeOnly(d) and closeTo(low[g], p) then cost[d], even[d] = low[g] * 100, true end
	end
end

-- Two drivers alike: the founder, then this player's own steady number (W.TieRank).
local function tieBefore(a, b)
	local ca, cb = a.creator == true and not even[a], b.creator == true and not even[b]
	if ca ~= cb then return ca end
	local ta, tb = tie[a], tie[b]
	if ta ~= tb then return ta < tb end
	return tostring(a.key) < tostring(b.key)
end

-- "Best" (2.6.0, 2.9.6): ready now (open, then busy, then paused), (3.0.0) a very low fare (DL.Quiet) after the others as ready
-- as it is, who let this player down after those, (2.9.8) WUBER HOUR (W.VigStanding;
-- all this is lead), then the lowest price as steps gives it, then
-- tieBefore. It is what a booking asks by itself. Call refreshQuiet and look before a sort by it.
local function bestBefore(a, b)
	if lead[a] ~= lead[b] then return lead[a] < lead[b] end
	if cost[a] ~= cost[b] then return cost[a] < cost[b] end
	return tieBefore(a, b)
end

-- Warlock summon drivers only (excludes any Mage / Wuber Eats / raid beacon if ever present).
local function isSummonDriver(d)
	if type(d) ~= "table" then return false end
	if d.eats == true or d.isEats == true or d.kind == "eats" or d.service == "eats" or d.mode == "raid" then return false end
	if type(d.class) == "string" and d.class:upper() == "MAGE" then return false end
	return true
end

-- (3.0.0) Very low fares are quiet: nobody has to race to the bottom to be seen. The fare itself is never changed or hidden, and
-- the driver can be booked as ever; they only lead nothing (bestBefore) and the screens draw a plain row (DL.Quiet). Very low is
-- under W.MIN_PRICE, the lowest fare Wuber lets a driver set (an older Wuber lets them ask 50s). From there on a fare is like any
-- other, however much less it is than the fares around it (24 December: "under half of the usual one" was very low too until then).
-- Never: a driver in WUBER HOUR, the rider's favourite, a guild ride on the house, a place where no other driver can take the rider now
-- (DL.FreeOnly: beside one with a line of riders a free driver is no second choice).
-- One pass over W.drivers answers for every row; the tables are kept, so asking makes no garbage.
local quietState = { dirty = true, at = nil, places = {}, placeKeys = {}, placeN = 0, mine = {} }
local PLACES_KEPT = 200 -- (place names come over the network: the kept ones are thrown away at this many)

-- The place a booking means by this text (DL.PlaceGroups groups by the same rule).
local function quietPlace(dest)
	if type(dest) ~= "string" or dest == "" then dest = "Unknown" end
	local key = quietState.placeKeys[dest]
	if key then return key end
	local known = W.ExactPlace(dest)
	key = W.NormPlace(known and known.name or dest)
	if key == "" then key = dest end
	quietState.placeKeys[dest], quietState.placeN = key, quietState.placeN + 1
	return key
end

-- Whether the rider has this driver in the list at all (as W.DriversSorted) and it summons.
local function listed(key, d, ours)
	if not isSummonDriver(d) or key == W.myKey then return false end
	local theirs = d.ruleset
	if ours and theirs and theirs ~= "" and theirs ~= ours then return false end
	return not (W.IsHidden and W.IsHidden(key))
end

-- How this driver counts as another one at their place: 1 when open, and 1 more when free to take the rider now, both only if heard by
-- this client. Hearsay (a told row) counts for nothing, or one made-up row could make an honest driver quiet; the row itself can be quiet.
local function counts(d)
	if W.RINGS_ON and W.Mod("Net.RingRider").isTold(d) then return 0, 0 end -- rings
	if d.state ~= "open" then return 0, 0 end
	return 1, DL.FreeOnly(d) and 1 or 0
end

-- Whether the fare is very low, and whether that puts the driver behind others who are free now (never the second without the first)
local function veryLow(key, d, place)
	local price = num(d.price)
	if not price or price <= 0 or d.wuberHour == true or not place then return false end
	if price >= W.MIN_PRICE then return false end
	local open, free = counts(d)
	if place.open - open < 1 then return false end
	if W.IsFav and W.IsFav(key) then return false end
	if W.GuildRideWith and W.GuildRideWith(d) then return false end
	return true, place.free - free >= 1
end

-- Works out who is quiet now. force: also within the same moment (the drivers may have changed without an event yet).
local function refreshQuiet(force)
	local t = BaseMod.now and BaseMod.now() or 0
	if not force and not quietState.dirty and quietState.at == t then return end
	quietState.dirty, quietState.at = false, t
	for key in pairs(lowKeys) do quietKeys[key], lowKeys[key] = nil, nil end
	if quietState.placeN >= PLACES_KEPT then quietState.places, quietState.placeKeys, quietState.placeN = {}, {}, 0 end
	for _, place in pairs(quietState.places) do place.open, place.free = 0, 0 end
	local ours = type(W.RulesetSure) == "function" and W.RulesetSure() or nil -- (as W.DriversSorted: never a guess, nor a type others doubt)
	if ours == "" then ours = nil end
	local rows = quietState.mine -- (the drivers this rider has in the list at all: asked once for each)
	for key in pairs(rows) do rows[key] = nil end
	for key, d in pairs(W.drivers or {}) do
		if listed(key, d, ours) then rows[key] = d end
		local open, free = 0, 0
		if rows[key] then open, free = counts(d) end
		if open > 0 then
			local at = quietPlace(d.dest)
			local place = quietState.places[at]
			if not place then
				place = { open = 0, free = 0 }
				quietState.places[at] = place
			end
			place.open, place.free = place.open + open, place.free + free
		end
	end
	for key, d in pairs(rows) do
		local low, behind = veryLow(key, d, quietState.places[quietPlace(d.dest)])
		if low then lowKeys[key], quietKeys[key] = true, behind or nil end
	end
end

-- Whether this driver's fare is very low now, so that they are shown quietly: a shorter plain row, no card, never picked for a
-- headline, a suggestion or the island. d: an entry of W.drivers, a screen's row of one (row.raw), or a driver's key. A lookup:
-- ask it for every row, in the page's [data] part.
function DL.Quiet(d)
	local key = d
	if type(d) == "table" then key = d.key or (type(d.raw) == "table" and d.raw.key) or nil end
	if key == nil then return false end
	refreshQuiet()
	return quietKeys[key] == true
end

-- The drivers in the order asked: "price" (W.DriversSorted as it is), "ready" (open, then busy by
-- queue, then paused, who let this player down after the others of the same state; WUBER HOUR, the riders ahead or waiting, price, then tieBefore), "best" (above),
-- "list" (the driver list on the screen when the player asked for no other: "best", but a ride on the house stands by its price)
-- or "offer" (2.9.8: "best" with close fares as one, shareCloseFares: whom Wuber offers at ONE place; the lists stay cheapest first).
-- Whatever Wuber picks or suggests by itself goes by "best" or "offer", never by "list".
-- "price" and "ready" are what the player asked to sort by: a very low fare stands where it belongs.
-- filter: nil, a function(d) -> boolean, or { free = true, match = function(d) }. Returns a new list of the driver tables (read only).
function DL.Sorted(order, filter)
	local best = order == "best" or order == "offer" or order == "list"
	local list = W.DriversSorted(best or order == "ready") -- (3.0.3: these are sorted below, by rules that never leave two alike)
	local fn
	if type(filter) == "function" then
		fn = filter
	elseif type(filter) == "table" then
		local free, match = filter.free == true, filter.match
		if free or match then
			fn = function(d)
				if free and not DL.FreeOnly(d) then return false end
				if match and not match(d) then return false end
				return true
			end
		end
	end
	if fn then
		local kept = {}
		for _, d in ipairs(list) do
			if fn(d) then kept[#kept + 1] = d end
		end
		list = kept
	end
	if best then refreshQuiet(true) end
	if order == "ready" or best then lookAt(list, best, order == "list") end
	if order == "offer" then shareCloseFares(list) end
	if order == "ready" then
		table.sort(list, function(a, b)
			local own = apart(a, b)
			if own ~= nil then return own end
			local ra, rb = readyRank(a), readyRank(b)
			if ra ~= rb then return ra < rb end
			if down[a] ~= down[b] then return down[b] == true end
			local wa, wb = a.wuberHour == true, b.wuberHour == true
			if wa ~= wb then return wa end
			local aheadA, queueA = waiting(a)
			local aheadB, queueB = waiting(b)
			if ra == 0 and aheadA ~= aheadB then return aheadA < aheadB end
			if ra == 1 and queueA ~= queueB then return queueA < queueB end
			if cost[a] ~= cost[b] then return cost[a] < cost[b] end
			return tieBefore(a, b)
		end)
	elseif best then
		table.sort(list, bestBefore)
	end
	return list
end

-- Open drivers for `place` at or under `maxCopper` (optional; by the present price), favourites first (`W.IsFav`), then "offer" (very low
-- fares last); last of all, whoever it is, who let this player down (W.LetDown: no answer, a refusal), so a booking asks the others first.
-- Excludes self, hidden drivers (`W.DriversSorted` already drops them), and drivers when the rider is in another group.
-- busyToo: busy drivers stay in (a booking already under way: a busy driver takes new riders into her line).
-- houseMax (3.0.0): who gives this rider the ride on the house counts up to this usual fare instead (the button named the others' alone).
function DL.OpenFor(place, maxCopper, busyToo, houseMax)
	place = W.Str(place)
	if not place or place == "" then return {} end
	local cap = maxCopper ~= nil and num(maxCopper) or nil
	local inOtherGroup = W.InGroup and W.InGroup()
	local goes = {} -- [a driver's place] = whether that is the one asked for (many drivers share a place: asked once each)
	local list = DL.Sorted("offer", function(d)
		if type(d) ~= "table" or not (d.state == "open" or (busyToo and d.state == "busy")) then return false end
		if W.RINGS_ON and W.Mod("Net.RingRider").isTold(d) then return false end -- rings
		if not d.dest then return false end
		if goes[d.dest] == nil then goes[d.dest] = W.GoesTo(d.dest, place) and true or false end
		if not goes[d.dest] then return false end
		if d.key == W.myKey then return false end
		if W.IsHidden and W.IsHidden(d.key) then return false end
		if inOtherGroup and not (W.InGroupWith and W.InGroupWith(d.key)) then return false end
		local fare = num(d.price) or 0
		if cap and fare > cap and not (houseMax and fare <= houseMax and W.GuildRideWith(d)) then return false end
		return true
	end)
	local favs, rest, last = {}, {}, {}
	for _, d in ipairs(list) do
		if down[d] then
			last[#last + 1] = d
		elseif W.IsFav and W.IsFav(d.key) then
			favs[#favs + 1] = d
		else
			rest[#rest + 1] = d
		end
	end
	for _, d in ipairs(rest) do favs[#favs + 1] = d end
	for _, d in ipairs(last) do favs[#favs + 1] = d end
	return favs
end

---------------------------------------------------------------------------
-- (3.0.0) The rider's purse against the fare, before anybody is asked. What is in it stays here: these say what a ride costs, never what
-- the rider has, and it is neither sent nor saved nor logged.
---------------------------------------------------------------------------

-- copper, when the purse holds less than that; nil when it is enough, when nothing is due, or when the game doesn't say what is in it
function DL.Needs(copper)
	copper = num(copper)
	if not copper or copper <= 0 or type(GetMoney) ~= "function" then return nil end
	local fine, held = pcall(GetMoney)
	held = fine and num(held) or nil
	return held and held < copper and copper or nil
end

-- What a ride with driver d would cost the rider now, when the purse can't pay it (else nil): nothing for a guild ride on the house or a crew
-- ride. d: an entry of W.drivers, or a screen's row of one.
function DL.Lacks(d)
	if type(d) == "table" and type(d.raw) == "table" then d = d.raw end
	if type(d) ~= "table" then return nil end
	local due = num(d.price) or 0
	if not DL.Needs(due) then return nil end
	if W.GuildRideWith and W.GuildRideWith(d) then return nil end
	return DL.Needs(due)
end

-- The drivers of the list whom the purse can pay, in the same order; and the least that one of the others would cost (nil: there is none).
-- For whom Wuber picks by itself only: a list on the screen keeps them all.
function DL.WithinPurse(list)
	local out, least = {}, nil
	for _, d in ipairs(list) do
		local need = DL.Lacks(d)
		if need then least = math.min(least or need, need) else out[#out + 1] = d end
	end
	return out, least
end

-- Canonical place name (uses W.CleanDest + W.ValidDest, falls back to cleaned string; nil for empty/"Unknown").

-- (2.9.2) Unified calm per-place board combining live Warlock summon drivers (W.drivers), rolling 60-min asks
-- (W.BusyZones.HourByPlace), and unserved bounties (W.Bounty.Demand). Memoized with dirty flag + SUMMARY_TTL (0
-- idle allocations). No player names or keys anywhere in the output.
-- (2.9.5) My own beacon counts as one driver at a place on the board (its row says mine = true): it never adds a row by
-- itself, is never in the prices (other drivers' only) and never makes a place "crowded".
-- (3.0.0) lo, mid, hi and priceCount leave very low fares out, as PriceRange does.

local function markSummaryDirty()
	quietState.dirty = true
end
for _, ev in ipairs({ "DRIVERS", "SETTINGS", "WUBER_HOUR_CHANGED" }) do
	W.Listen(ev, markSummaryDirty)
end

