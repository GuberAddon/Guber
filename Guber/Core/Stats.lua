if select(2, ...).OFF then return end -- Module: Core.Stats
-- Purpose: trips, lifetime totals, W.Stats, rider tiers and milestones (data only).
-- API: W.DayInfo, W.PlaceKey, W.RebuildTotals, W.AddTrip, W.Stats, W.TIERS, W.Tier, W.TierName,
--   W.TierProgress, W.RiderLabel, W.RANKS, W.RankOf, W.TOP_RANK_RUNG, W.IsTopRank, W.MILESTONES, W.ListMedals, W.MilestoneInfo, W.CheckMilestones,
--   W.PlaceFamily, W.AddClick, W.ClickTotal, W.RodeWith
-- Internals: (none)
-- Uses: (none)
-- Later: (none)
-- Events: listens (none); fires MILESTONE
-- Standalone: no
-- Test: tests/core/stats_test.lua
-- From: Core.lua 275-529 (Wuber 2.2.1)
--
local _, W = ...
local Mod = W.Module("Core.Stats", {})

---------------------------------------------------------------------------
-- Trips, lifetime totals, stats, rider levels and milestones (data only; UI draws them)
---------------------------------------------------------------------------
-- W.db.rides keeps the last 100 trips; W.db.totals keeps lifetime counts so levels and
-- milestones survive the cap:
--   { rides, spent, saved, savedValue, places = { [placeKey] = true }, placeCount,
--     drivers = { [driverKey] = { name, n } }, firstAt, lastAt, lastDay, streak,
--     nightOwl, weekend, satDay, bestStreak (2.6.0: the longest run of days in a row) }
-- W.db.clicker = { all = every portal click made }: a missing table reads as 0 clicks; saved data of 2.6.0 without `all` starts at its `n`.

-- A local calendar day number, the hour and the weekday (1 Sunday .. 7 Saturday) of a
-- time() value. Without date(): UTC days, no hour or weekday.
local function dayInfo(at)
	at = tonumber(at)
	if not at then return nil end
	if type(date) == "function" then
		local ok, t = pcall(date, "*t", at)
		if ok and type(t) == "table" and t.year then
			local noon
			if type(time) == "function" then
				local ok2, v = pcall(time, { year = t.year, month = t.month, day = t.day, hour = 12 })
				if ok2 and type(v) == "number" then noon = v end
			end
			return math.floor((noon or at) / 86400), t.hour, t.wday
		end
	end
	return math.floor(at / 86400), nil, nil
end
W.DayInfo = dayInfo

local function placeKey(dest)
	dest = tostring(dest or "")
	if W.ExactPlace then
		local p = W.ExactPlace(dest)
		if p then dest = p.name end
	end
	if W.NormPlace then return W.NormPlace(dest) end
	return dest:lower()
end
W.PlaceKey = placeKey

local function newTotals()
	return { paidOnly = true, rides = 0, spent = 0, saved = 0, savedValue = 0, places = {}, placeCount = 0, drivers = {} }
end

-- Adds one trip to the lifetime totals.
local function countTrip(t, trip)
	if type(trip) ~= "table" then return end
	-- a ride ended without paying (End ride, or ended by itself) counts for nothing: no ride,
	-- place, level, milestone or time saved
	if trip.unpaid then return end
	t.rides = t.rides + 1
	t.spent = t.spent + math.max(0, tonumber(trip.price) or 0)
	t.saved = t.saved + math.max(0, tonumber(trip.saved) or 0)
	t.savedValue = t.savedValue + math.max(0, tonumber(trip.savedValue) or 0)
	-- the flight costs a summon spared: only what a flight master showed (exact); a cost
	-- from before that rule is left out (review 2.2 #10: never a number we can't back)
	local fc = tonumber(trip.flightCost)
	if fc and fc > 0 and tonumber(trip.flightExact) == 1 then
		t.flightSaved = (t.flightSaved or 0) + fc
		t.flightRides = (t.flightRides or 0) + 1
	end
	local pk = placeKey(trip.dest)
	if pk ~= "" and not t.places[pk] then
		t.places[pk] = true
		t.placeCount = t.placeCount + 1
	end
	local dk = trip.driverKey or (W.Key and W.Key(trip.driver))
	if dk then
		local e = t.drivers[dk] or { name = trip.driver, n = 0 }
		e.n = e.n + 1
		e.name = trip.driver or e.name
		t.drivers[dk] = e
	end
	local at = tonumber(trip.at)
	if at then
		if not t.firstAt or at < t.firstAt then t.firstAt = at end
		if not t.lastAt or at > t.lastAt then t.lastAt = at end
		local day, hour, wday = dayInfo(at)
		if hour and hour < 5 then t.nightOwl = true end
		if wday == 7 then t.satDay = day end
		if wday == 1 and t.satDay == day - 1 then t.weekend = true end
		if t.lastDay == day then
			-- same day: the streak stands
		elseif t.lastDay == day - 1 then
			t.streak = (t.streak or 0) + 1
			t.lastDay = day
		elseif not t.lastDay or day > t.lastDay then
			t.streak = 1
			t.lastDay = day
		end
		-- (2.6.0) the longest run so far, for the streak milestones (the current one may have ended)
		if (t.streak or 0) > (t.bestStreak or 0) then t.bestStreak = t.streak end
	end
	if trip.wuberHour then t.wuberHour = true end
end

-- (2.6.0) A place's family: "city", "town" or "dungeon" (W.PLACES kind), or nil (a whole zone, or a place
-- Wuber does not know). Read from the place table only: no client call.
function W.PlaceFamily(dest)
	if not W.ExactPlace then return nil end
	local ok, p = pcall(W.ExactPlace, tostring(dest or ""))
	local kind = ok and type(p) == "table" and p.kind or nil
	if kind == "city" or kind == "town" or kind == "dungeon" then return kind end
	return nil
end

-- (2.6.0) Saved totals from before 2.6.0 load unchanged: what the new milestones need is read from them, never
-- written back. The families of the places ridden to (from totals.places, every place ever, kept past the 100
-- trips), worked out again only when the count of places changes.
local famMemo = { count = -1, places = nil, fams = {} }
local function familiesOf(t)
	if famMemo.places == t.places and famMemo.count == t.placeCount then return famMemo.fams end
	local fams = {}
	for key in pairs(t.places) do
		local fam = W.PlaceFamily(key)
		if fam then fams[fam] = true end
	end
	famMemo.places, famMemo.count, famMemo.fams = t.places, t.placeCount, fams
	return fams
end

-- The longest run of days in a row the saved trips show (the last 100), for totals saved before 2.6.0 kept no
-- bestStreak. Worked out again only when the trip list changes.
local runMemo = { n = -1, last = nil, best = 0 }
local function bestFromTrips()
	local list = W.db and W.db.rides
	if type(list) ~= "table" then return 0 end
	local lastTrip = list[#list]
	if runMemo.n == #list and runMemo.last == lastTrip then return runMemo.best end
	local scratch = { rides = 0, spent = 0, saved = 0, savedValue = 0, places = {}, placeCount = 0, drivers = {} }
	for _, trip in ipairs(list) do pcall(countTrip, scratch, trip) end
	runMemo.n, runMemo.last, runMemo.best = #list, lastTrip, scratch.bestStreak or 0
	return runMemo.best
end

-- Builds W.db.totals again from the saved trips (first load after the update).
function W.RebuildTotals()
	local db = W.db or W.InitDB()
	local t = newTotals()
	for _, trip in ipairs(db.rides) do countTrip(t, trip) end
	db.totals = t
	return t
end

local function totals()
	local db = W.db or W.InitDB()
	if type(db.totals) ~= "table" then return W.RebuildTotals() end
	return db.totals
end

-- Saves a finished trip: { at = time(), driver, driverKey, dest, price, stars, saved
-- (seconds of flying saved, or nil), savedValue (copper, at the rate then), fromZone,
-- service }. Keeps the last 100 trips; the lifetime totals count every one.
function W.AddTrip(trip)
	local list = (W.db or W.InitDB()).rides
	local t = totals() -- built (from the trips so far) before this one is added: counted once
	-- totals saved before 2.6.0 kept no bestStreak: take it from the saved trips first, or this trip's streak replaces it
	if t.bestStreak == nil then t.bestStreak = math.max(tonumber(t.streak) or 0, bestFromTrips()) end
	trip.ruleset = trip.ruleset or W.Ruleset() -- whose drivers it may suggest later (W.SeenHere); stats count all
	if not trip.ruleset then trip.heardOn = W.ServerId() end
	list[#list + 1] = trip
	while #list > 100 do table.remove(list, 1) end
	countTrip(t, trip)
end

-- (3.0.0) A trip kept as unpaid is paid after all: it counts from now on, once. Whether it did.
function W.CountLateTrip(trip)
	if type(trip) ~= "table" or not trip.unpaid then return false end
	local t = totals() -- (built, if need be, while this trip still counts for nothing)
	if t.bestStreak == nil then t.bestStreak = math.max(tonumber(t.streak) or 0, bestFromTrips()) end -- (as W.AddTrip)
	trip.unpaid, runMemo.n = nil, -1
	countTrip(t, trip)
	return true
end

-- The rider's stats: { rides, places (distinct destinations), spent (copper), saved
-- (seconds), savedValue (copper), favouriteDriver (name), favouriteKey, favouriteCount,
-- firstAt, lastAt, streakDays (days in a row with a ride, up to today or yesterday),
-- nightOwl, weekend (booleans) }.
function W.Stats()
	local t = totals()
	local favKey, fav
	for k, e in pairs(t.drivers) do
		if not fav or e.n > fav.n or (e.n == fav.n and tostring(k) < tostring(favKey)) then favKey, fav = k, e end
	end
	local streak = 0
	if t.lastDay and type(time) == "function" then
		local ok, nowT = pcall(time)
		local today = ok and dayInfo(nowT)
		if today and today - t.lastDay <= 1 then streak = t.streak or 0 end
	end
	local best = math.max(tonumber(t.bestStreak) or 0, tonumber(t.streak) or 0)
	if not t.bestStreak then best = math.max(best, bestFromTrips()) end
	local fams = familiesOf(t)
	return {
		rides = t.rides, places = t.placeCount, spent = t.spent, saved = t.saved,
		savedValue = t.savedValue, favouriteDriver = fav and fav.name or nil, favouriteKey = favKey,
		favouriteCount = fav and fav.n or 0, firstAt = t.firstAt, lastAt = t.lastAt,
		streakDays = streak, nightOwl = t.nightOwl == true, weekend = t.weekend == true,
		flightSaved = t.flightSaved or 0, flightRides = t.flightRides or 0, flightAbout = false,
		-- (2.6.0) the longest run of days in a row, the place families ridden to, portal clicks
		bestStreak = best, city = fams.city == true, town = fams.town == true, dungeon = fams.dungeon == true,
		clicks = W.ClickTotal(),
		wuberHour = t.wuberHour == true,
	}
end

local function clickNum(v)
	return math.max(0, math.floor(tonumber(v) or 0))
end

-- (2.6.4) Every portal click this character has made (account-wide); old saved data without `all` reads `n`.
function W.ClickTotal()
	local c = W.db and W.db.clicker
	if type(c) ~= "table" then return 0 end
	local n = clickNum(c.n)
	if c.all == nil then return n end
	return math.max(n, clickNum(c.all))
end

-- Rider levels: Bronze from 3 rides, Silver from 10, Gold from 25.
W.TIERS = W.LWords(function() return { { name = W.L["Bronze"], at = 3 }, { name = W.L["Silver"], at = 10 }, { name = W.L["Gold"], at = 25 } } end)

-- The rider's level 0..3 (0: none yet), from `rides` or the lifetime total.
function W.Tier(rides)
	rides = tonumber(rides) or totals().rides
	local tier = 0
	for i, t in ipairs(W.TIERS) do
		if rides >= t.at then tier = i end
	end
	return tier
end

