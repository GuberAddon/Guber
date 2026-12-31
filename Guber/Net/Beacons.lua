if select(2, ...).OFF then return end -- Module: Net.Beacons
-- Purpose: D/X/Q both ways: drivers heard by riders (heardBeacon, W.DriversSorted,
--   W.Prominence, W.Ping) and the driver side (provider/engine, W.SendBeacon, the
--   whisper push to riders, Q answers, W.SetDriving).
-- API: W.hiddenDrivers, W.ExpireDrivers, W.HiddenByMe, W.IsHidden, W.HeardDriver, W.DriversChanged, W.DriversSorted,
--   W.OwnWordFirst, W.LowerFare, W.OwnWordRows, W.RowStanding (2.9.6: a driver's own word counts before others'),
--   W.VigStanding, W.PickBefore (2.9.8: who goes before the price is compared),
--   NETK.{PLACE_FAR,PLACE_ZONE,PLACE_WINDOW,PLACE_RETURNS,PLACE_SETTLE,PLACE_MOVES,PLACE_NAMES} (2.9.9: a driver stays at one place),
--   W.EvenNumber, W.TieRank (2.9.6: who comes first at one price), W.OrderPrice (2.9.6: a lowered price settles before it
--   counts for the order),
--   W.Prominence, CX.ping, W.Ping, W.provider, W.engine, W.DriverImpl, W.SetEngine,
--   W.SetLocalDriver, W.Provider, W.DriverBeacon, W.BeaconFor, W.PriceOk, W.RealmHere,
--   W.CleanRealm, CX.isolated, CX.beacon, CX.found, W.SendBeacon, W.RiderBooked,
--   W.SetDriving, W.ChannelTestD (Net.Channels' test of a name: her unchanged D there),
--   W.RealmClaimTag, W.HeardRealmClaim, W.RealmClaims, W.ResetRealmClaims (2.9.0: realm type learned from other players, D field 32, Q field 9),
--   W.GlowTier, W.GlowOf (2.9.0 GLOW UP: a driver's tier as heard),
--   W.Unchecked, NETK.{REACH_AGAIN,REACH_SETTLE,REACH_SILENT,REACH_SAVED}, Mod.bounced, Mod.reached, Mod.restoreReach (2.9.14: whom my whispers get to),
--   Mod.list, Mod.waiting, Mod.waitsFor, Mod.takenBack, W.AskingDrivers, NETK.{REACH_GATE,REACH_HOLD,REACH_MOSTLY,REACH_TOLD,REACH_OPEN,REACH_QUEUE} (2.9.15: the one way onto the list), Mod.toldFirst, NETK.REACH_FIRST (2.9.21), Mod.checking (3.0.0), Mod.tooLow (3.0.1),
--   Mod.answeredClosed, Mod.sayClosed (3.0.3: "closed" as the answer to a request, heard and said), Mod.turnSigns (3.0.3), NETK.PAUSE_GAP,
--   W.InMyGuild, W.GuildRideWith (2.8.2: "Guild rides on the house", D field 31), NETK.{PRICE_SETTLE,PRICE_SLIP,PRICE_KEEP,RIDER_KEEP,PUSH_MAX,REPLY_QUIET,REPLY_CAP,STAGGER_MAX,BOOKED_FOR,DRIVER_TTL_WHISPER,PRICE_GRACE_WHISPER}
-- Internals: glowRow, otherType, askerBooked, beaconFor, chanFlag, dangerLevel, heardBeacon, heardPing, heardWhisperPing, impl, tickBeacon,
--   tickPass (the passphrase flag to whisper riders riding with us), whisperBeacon; hook slots noteOnline (set by Net.Favourites), noteDirectory (Net.Discovery),
--   noteWire (our D field 23, the driver's note) and noteHeard (field 23 of a heard D), both set by Net.DriverList; noteFull (set here: the note was left out, D too long),
--   Mod.Riding, Mod.OwnEcho, Mod.LastSaid, Mod.SpeakOn, Mod.RidesHere, Mod.RidesElsewhere, Mod.HereFor,
--   Mod.MayBeHere, Mod.HeardHere (2.9.9: for Drive.AutoReply and Net.Inbox);
--   noteInvite (nothing sets it since round 12, when community invites were forbidden; still
--   called when set), turnTable (2.6.5: the table of a table question, set by the list build; turnAnswer sends it);
--   priceHeard (2.9.6: a driver's own price goes into her record: called here, and for her own row in her own table);
--   standHeard (2.9.9: the same two callers: whether the driver keeps to one place; d.saidState is the state as said, on a row
--   shown as paused for it: every message to others reads that one), noteStand (tests: a place alone);
--   sentD, anyMarked (set by Net.Vig, 2.9.6: my D went to the channel; some driver is left out of the lists);
--   firstOwed (2.9.15, for Net.Vig: whether a rider without a row of mine waits for an answer);
--   scaleHold, scaleEvery, scaleWire, scaleHeard (set by Net.ChannelScale, 2.6.5: the LIVE channel's bounded traffic,
--   D field 27); scaleThere, scaleClosed, scaleNews, scalePass, scaleRead (the same, 2.9.11: both channel names, D field 35;
--   it calls dThere, dSoon)
-- Uses: Net.Base, Net.Community, Net.Transport
-- Later: Net.Counts (W.CountBelieved: D field 22), Net.Vig (fit: a D that takes a row), Net.DriverList (W.DriverList.Quiet), FX.Emblem (W.EmblemHeard: beacon D field 20, W.EmblemFlag: our D field 20 and Q field 2), Net.Channels (dirty, room,
--   dirtySent: a dropped D goes once when one would pass)
-- Events: listens On PLAYER_GUILD_UPDATE, On GUILD_ROSTER_UPDATE (W.GuildRideWith's kept answers), Listen SETTINGS
--   ("ruleset": the realm type was picked); fires ADVERT,
--   DRIVERS, ENGINE, SETTINGS; sets Net.Base.onJoined
-- Standalone: no
-- Test: tests/net/beacons_test.lua, tests/v299/one_place_test.lua
-- From: Net.lua 1174-1829 (Wuber 2.2.1)
--
---------------------------------------------------------------------------
-- Drivers (what a rider hears)
---------------------------------------------------------------------------

local _, W = ...
local Mod = W.Module("Net.Beacons", { "Net.Base", "Net.Community", "Net.Transport" })
local BaseMod = W.Mod("Net.Base")
local CommunityMod = W.Mod("Net.Community")
local TransportMod = W.Mod("Net.Transport")
local NETK, STATES, call, clamp, fb = BaseMod.NETK, BaseMod.STATES, BaseMod.call, BaseMod.clamp, BaseMod.fb
local localInt, netInt, now, rememberSeen = BaseMod.localInt, BaseMod.netInt, BaseMod.now, BaseMod.rememberSeen
local CX, comm = CommunityMod.CX, CommunityMod.comm
local whisperKind = TransportMod.whisperKind
local plain, str, num = W.Plain, W.Str, W.Num
local qArgs

W.hiddenDrivers = W.hiddenDrivers or {} -- beacons of hidden drivers (shown again at once if unhidden)

NETK.DRIVER_TTL_WHISPER = 660 -- whisper/guild/group drivers stay listed past one closed-window round (600 s) plus jitter
NETK.REACH_PING_GAP = 1800 -- 1-per-30m reachability ping whisper for channel drivers nothing vouches for (Reach, below)

local function driverTTL(d)
	return (d and d.via ~= nil and d.via ~= "CHANNEL") and NETK.DRIVER_TTL_WHISPER or NETK.DRIVER_TTL
end

-- Drops drivers not heard from for 150 s (and 660 s since whisperAt when heard by whisper). Fires "DRIVERS" if any went.
function W.ExpireDrivers()
	if W.RINGS_ON then return W.Mod("Net.Rings").expire() end -- rings
	local t, gone = now(), false
	for key, d in pairs(W.drivers) do
		if t - (d.heard or 0) > NETK.DRIVER_TTL and (d.whisperAt == nil or t - d.whisperAt > NETK.DRIVER_TTL_WHISPER) then
			W.drivers[key] = nil
			gone = true
		end
	end
	for key, d in pairs(W.hiddenDrivers) do
		if t - (d.heard or 0) > NETK.DRIVER_TTL and (d.whisperAt == nil or t - d.whisperAt > NETK.DRIVER_TTL_WHISPER) then W.hiddenDrivers[key] = nil end
	end
	if gone then W.Fire("DRIVERS") end
	return gone
end

-- Whether the player hid this driver ("Hide this driver" on the card's menu).
function W.HiddenByMe(key)
	local h = W.db and W.db.hidden
	if type(h) ~= "table" or next(h) == nil then return false end -- (the usual: asked for every row of every list)
	key = W.Key(key)
	return key ~= nil and h[key] == true
end

-- (3.0.1) The lowest fare is W.MIN_PRICE for everybody: whether this row asks less. Never in WUBER HOUR, which has a lower fare of
-- its own. A row known from others' tables carries no mark of that hour: then the hour's price in that hour says enough.
function Mod.tooLow(d)
	local price = tonumber(d.price)
	if not price or price <= 0 or price >= W.MIN_PRICE or d.wuberHour == true then return false end
	return not (d.told and price <= W.WUBER_HOUR_PRICE and W.WuberHourHeard())
end
-- The same for a driver by key (d: their row, when it is not on the list yet). Not the driver of my ride: it goes on until it is cleared.
local function cheap(key, d)
	d = d or key and (W.drivers[key] or W.hiddenDrivers[key])
	if type(d) ~= "table" or not Mod.tooLow(d) then return false end
	local r = W.ride
	return not (type(r) == "table" and W.Key(r.driverKey) == key)
end

-- Whether this driver is not offered to the player: hidden by them, (3.0.1) a fare under the lowest one, or left out because their D
-- fits no version (Net.Vig fit). Every list, pin, card and suggestion asks this; what is no offer (a crew, a clicker, a rider) asks W.HiddenByMe.
function W.IsHidden(key)
	if W.HiddenByMe(key) then return true end
	key = W.Key(key)
	return cheap(key) or Mod.anyMarked == true and W.VigHides(key) == true
end

-- The row of a driver heard now, offered to me or not.
function W.HeardDriver(key)
	return key and (W.drivers[key] or W.hiddenDrivers[key]) or nil
end
local ownIsHidden = W.IsHidden
-- (speed) true when some driver may be hidden; false only when W.IsHidden is this file's own and nobody is in the list,
-- so the per-driver lookups can be skipped (a replaced W.IsHidden is always asked)
local function maybeHidden()
	if W.IsHidden ~= ownIsHidden or Mod.anyMarked then return true end
	local h = W.db and W.db.hidden
	return type(h) == "table" and next(h) ~= nil
end

-- "DRIVERS" once for a burst of beacons: 80 beacons in 2 s make
-- one map / list / nameplate pass, not 80. A tenth of a second later.
-- (2.6.5) Mod.firstSoon (a hook slot, set by UI.Window): true while the open window's list is empty and a driver has just
-- been listed. That first driver is told at the next frame instead: she is what the rider is waiting for, and there is no
-- burst to gather yet. Everything after her is gathered as before.
local driversSoon = false
function W.DriversChanged()
	if driversSoon then return end
	driversSoon = true
	W.After(0.1, function()
		driversSoon = false
		W.Fire("DRIVERS")
	end)
end

-- (2.9.6) A lowered price settles before it counts for the order. For the ORDER alone a driver stands at the highest price
-- heard from them in the last NETK.PRICE_SETTLE s: a lower one counts once that has passed, a raise at once. What is shown,
-- asked for, agreed and paid, and every price limit of the rider, is the present price (d.price) as ever. Every sort and every
-- pick by price asks W.OrderPrice; d.orderPrice is on a row only while it stands higher than its price.
-- What counts is a driver's own word to this client (a beacon, their own row in their own table: priceHeard), never what
-- another says of them. Nothing is saved, sent or asked for: a client that has just logged in knows no older price.
--   another place   the first change of place in PRICE_SETTLE s starts anew there: a driver who has travelled may have
--                   another price at once. A second change within that time: everything heard counts again, at any place.
--   a slip          a price up to PRICE_SLIP s old that is lowered again is forgotten, when the price had been steady before
--                   it (or nobody knew them here before): what was heard before the slip still counts.
--   WUBER HOUR      while a row wears the mark it has a record of its own (fb.hourPrices) that starts at the hour's price, or
--                   below when they already stood lower; the usual record waits as it was, so the hour leaves no trace.
--   the community   its channel crosses worlds, where somebody else may have the name: what is heard there changes no record of
--                   a driver heard here, and their first word here starts one anew.
-- A record: price, place, since (when that price came), calm (steady before it), changed, hop, free (what ended by then does
-- not count), at (last heard: the record goes PRICE_KEEP s after it, Net.Discovery), and from 1 on the older prices, oldest
-- first ({ price, from, till }), those of one minute as one: never more than about a dozen.
NETK.PRICE_SETTLE = 600
NETK.PRICE_SLIP = 60
NETK.PRICE_KEEP = 720 -- (longer than any row stays listed without a word from its driver)
fb.prices, fb.hourPrices = {}, {}

-- The price a record stands at, and when that changes by time alone (nil: it does not).
local function standsAt(r, t)
	local top, till = r.price, nil
	for i = 1, #r do
		local e = r[i]
		if e.price > top and t - e.till < NETK.PRICE_SETTLE and not (r.free and e.till <= r.free) then top, till = e.price, e.till end
	end
	return top, till and till + NETK.PRICE_SETTLE
end

local function recordOf(book, key, t)
	local r = book[key]
	if r and t - r.at > NETK.PRICE_KEEP then book[key], r = nil, nil end
	return r
end

-- A price heard now goes into the record.
local function sayPrice(r, price, place, t)
	local moved = place ~= r.place and not W.SamePlace(place, r.place)
	local fresh = moved and not (r.hop and t - r.hop < NETK.PRICE_SETTLE)
	if price ~= r.price or fresh then
		if not (price < r.price and not moved and r.calm and t - r.since <= NETK.PRICE_SLIP) then
			local last = r[#r]
			if last and t - last.from < 60 and not (r.free and last.from <= r.free) then
				last.price, last.till = math.max(last.price, r.price), t
			else
				while r[1] and t - r[1].till >= NETK.PRICE_SETTLE do table.remove(r, 1) end
				r[#r + 1] = { price = r.price, from = t, till = t }
			end
		end
		r.calm = fresh or not (r.changed and t - r.changed < NETK.PRICE_SETTLE)
		if price ~= r.price then r.changed = t end
		r.price, r.since = price, t
	end
	if moved then r.hop, r.free = t, fresh and t or nil end
	r.place, r.at = place, t
end

-- The book this row goes by now: the hour's while it wears the mark, at a price of the hour.
local function bookOf(d)
	return d.wuberHour == true and (d.price or 0) <= W.WUBER_HOUR_PRICE and fb.hourPrices or fb.prices
end

-- Writes d.orderPrice anew: whether it changed, and when it will by time alone (nil: not).
local function settle(d, t)
	local r = recordOf(bookOf(d), d.key, t)
	local was, top, at = d.orderPrice, nil, nil
	if r then top, at = standsAt(r, t) end
	d.orderPrice = top and top > (d.price or 0) and top or nil
	return d.orderPrice ~= was, at
end

-- One timer, set for the moment the next row moves: the lists are told once then, and never in between.
local priceDue, priceGen = nil, 0
local function priceLook(at)
	if priceDue and priceDue <= at then return end
	priceDue, priceGen = at, priceGen + 1
	local gen = priceGen
	W.After(math.max(1, at - now() + 0.1), function()
		if gen ~= priceGen then return end
		priceDue = nil
		local t, moved, soonest = now(), false, nil
		for _, rows in ipairs({ W.drivers, W.hiddenDrivers }) do
			for _, d in pairs(rows) do
				if d.orderPrice then
					local changed, later = settle(d, t)
					if changed and rows == W.drivers then moved = true end
					if later and not (soonest and soonest <= later) then soonest = later end
				end
			end
		end
		if soonest then priceLook(soonest) end
		if moved then W.DriversChanged() end
	end)
end

-- The driver of this row has just said d.price themselves (d.dest and d.wuberHour as they are now).
function Mod.priceHeard(d, viaComm)
	local t, book = now(), bookOf(d)
	local usual, r = recordOf(fb.prices, d.key, t), recordOf(book, d.key, t)
	if not viaComm then -- (their first word here itself: nothing from the community counts)
		if usual and usual.comm then usual = nil end
		if r and r.comm then r = nil end
	end
	if not r then
		local before = book == fb.hourPrices and usual or nil -- (the mark is new: where they stood until now, at most the hour's price)
		local from = before and math.max(d.price, math.min(W.WUBER_HOUR_PRICE, (standsAt(before, t)))) or d.price
		r = { price = from, place = d.dest, since = t, at = t, calm = not before, comm = viaComm or nil }
		book[d.key] = r
	end
	if r.comm or not viaComm then
		sayPrice(r, d.price, d.dest, t)
		if usual then usual.at = t end -- (in the hour the usual record waits)
	end
	local _, at = settle(d, t)
	if at then priceLook(at) end
end

-- The price a driver stands at in every order and pick: the present one, or the higher one it still settles from. Takes the
-- driver's table, or a screen's view of it (raw).
function W.OrderPrice(d)
	local row = type(d.raw) == "table" and d.raw or d
	local price, order = W.Num(d.price) or 0, row.orderPrice
	return order and order > price and order or price
end
local function orderPrice(d) -- (the same for a row, in the sorts)
	local price, order = d.price or 0, d.orderPrice
	return order and order > price and order or price
end

-- (2.9.9) A driver stays at one place. One who goes back and forth among places far apart, again and again within half an hour,
-- is shown as paused (so not offered, and at the end of the list) until they have stayed at one of them for PLACE_SETTLE s.
-- What counts is only the driver's own "open" to this client, kept under the sender the game names: never what another says of
-- them, never the community's channel, which crosses worlds. Nothing is saved, sent or asked for.
--   a move     from one place to another with at least PLACE_FAR yards of land between them, or on another continent. A zone counts
--              with all its land, so a border, an entrance beside its zone and two names of one spot are no move. Neither is a
--              place that cannot be put on the map.
--   a return   a move to a place these moves have named before (the same known place, by any of its names), PLACE_WINDOW s back at
--              most. Moving on is none, however far or often, nor is a place that only lies near an earlier one.
--   a round    trips from one place and back to it are a driver with a base, and a crew at three places is on the list at the first
--              one that is open just now (Drive/Net.lua). So whichever one place is left out, PLACE_RETURNS returns must be left,
--              between more than one pair of places. That takes four places and nine moves in half an hour; fewer never do.
-- The driver of my own ride and a favourite stand as they say. The record of a sender: dest, named (its
-- place), spot (where this stay began), node (the same among the moves: places near each other are one, so that a base stays one),
-- at (last heard), movedAt, roams (shown as paused), and from 1 on the moves, oldest first: { t, from, to (nodes), left, named (places) }.
NETK.PLACE_FAR = 3500
NETK.PLACE_ZONE = 3000 -- how far a zone reaches whose map is not known here
NETK.PLACE_WINDOW = 1800
NETK.PLACE_RETURNS = 3
NETK.PLACE_SETTLE = 900
NETK.PLACE_MOVES = 24 -- moves kept of one driver
NETK.PLACE_NAMES = 300 -- drivers kept
fb.stands = {}

-- Where a known place is: { continent, x, y, how far it reaches }, or nil. Kept once known.
local spots = {}
local function spotOf(name)
	local p = W.ExactPlace(name or "")
	if not p or spots[p] then return p and spots[p] end
	local reach, cont, x, y = 0, W.PlaceWorld(p)
	if p.kind == "zone" then
		local _, cx, cy = W.WorldPos(p.mapID, 0, 0)
		reach = cont and cx and math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2) or NETK.PLACE_ZONE
		if not cont then -- (a zone whose map this client does not give: one of its towns says where it is)
			for _, town in ipairs(W.PLACES) do
				if town.zone == p.name and not cont then cont, x, y = W.PlaceWorld(town) end
			end
		end
	end
	if cont then spots[p] = { cont, x, y, reach } end
	return spots[p]
end
local function farApart(a, b)
	return a[1] ~= b[1] or math.sqrt((a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) - a[4] - b[4] >= NETK.PLACE_FAR
end

-- Whether these moves are a round: whichever one place is taken for the base, PLACE_RETURNS returns do not touch it, and not all of
-- them between the same two places. (Judged by the moves kept alone: an earlier stay no longer among them makes nothing a return.)
local function isRound(r)
	local nodes, named, backs = { [r[1].from] = true }, {}, {}
	for _, m in ipairs(r) do
		named[m.left] = true
		if named[m.named] then backs[#backs + 1] = m end
		named[m.named], nodes[m.to] = true, true
	end
	for base in pairs(nodes) do
		local n, one, other = 0, nil, false
		for _, m in ipairs(backs) do
			if m.from ~= base and m.to ~= base then
				n, one = n + 1, one or m
				other = other or not (m.from == one.from and m.to == one.to or m.from == one.to and m.to == one.from)
			end
		end
		if n < NETK.PLACE_RETURNS or not other then return false end
	end
	return true
end

-- This sender is open at dest now. Returns their record (nil: none yet).
function Mod.noteStand(addr, dest, t)
	local r = fb.stands[addr]
	if r then r.at = t end
	local spot = not (r and r.dest == dest) and spotOf(dest)
	if not spot then return r end
	if not r then
		local n, oldest = 0, nil
		for k, o in pairs(fb.stands) do
			if t - o.at >= NETK.PLACE_WINDOW then
				fb.stands[k] = nil
			else
				n = n + 1
				if not oldest or o.at < fb.stands[oldest].at then oldest = k end
			end
		end
		if n >= NETK.PLACE_NAMES then fb.stands[oldest] = nil end
		r = { dest = dest, named = spot, spot = spot, node = spot, at = t }
		fb.stands[addr] = r
		return r
	end
	local left = r.named
	r.dest, r.named = dest, spot
	if not farApart(r.spot, spot) then return r end
	while r[1] and (t - r[1].t >= NETK.PLACE_WINDOW or #r >= NETK.PLACE_MOVES) do table.remove(r, 1) end
	if not r[1] then r.roams = nil end -- (no move for as long as moves count: nothing is left of it)
	local node
	for i = #r, 1, -1 do
		node = node or not farApart(r[i].from, spot) and r[i].from or not farApart(r[i].to, spot) and r[i].to or nil
	end
	r[#r + 1] = { t = t, from = r.node, to = node or spot, left = left, named = spot }
	r.spot, r.node, r.movedAt = spot, node or spot, t
	if isRound(r) then r.roams = true end
	return r
end

-- The driver of this row has just spoken themselves (d.state as they said it).
function Mod.standHeard(d, viaComm)
	d.saidState = nil
	local t = now()
	local addr = (d.addr or d.key):lower():gsub("[%s%-]+", "-") -- (one sender, also when the game writes a space as a "-")
	local r = fb.stands[addr]
	if d.state == "open" and not viaComm then r = Mod.noteStand(addr, d.dest, t) end
	if r and r.roams and t - r.movedAt >= NETK.PLACE_SETTLE then -- (they stayed: it starts from nothing)
		for i = #r, 1, -1 do r[i] = nil end
		r.roams = nil
	end
	if not (r and r.roams) or d.state == "paused" or W.IsFav(d.key) then return end
	if type(W.ride) == "table" and W.ride.driverKey == d.key then return end -- (my ride goes on as it is until it is cleared)
	d.saidState, d.state = d.state, "paused"
end

-- D: dest, mapID, x, y, price, service, state, team, seats, faction, ver, badge, queue
-- A driver table: { key, name, addr, dest (the name to show: a known place, the driver's
-- map name, the place at its position, or "Unknown"), destWire (the beaconed text, used in
-- R), destOk (destWire passed the whitelist: whisper it as is), mapID, x, y, price,
-- service (anti-spam filtered), serviceRefused, state, team, seats, faction, ver, badge
-- ("" none), queue (nil if not sent), creator (W.CREATOR, checked locally), proto, heard,
-- danger (2.3.0 field 18: 0, 1 enemy players seen, 2 a fight), dangerAt (GetTime() of it),
-- dangerSecs (how long before the beacon, as sent), avgSummon (2.3.4 field 21: the driver's average
-- summon in whole seconds, 20..900, or nil), rank (2.4 field 22: verified summons, 1..99999, or nil) }
-- via: "CHANNEL", or "WHISPER" (the whisper fallback: the driver answering our Q, or telling
-- us of a change). Field 14 (whisper fallback): "1" when the driver hears others on the channel.
-- 2.7.2 (Item 18): 1-letter wire code for W.Ruleset() in D field 29 (<= 2 bytes on the wire).
local RULESET_TO_CODE = {
	["EU-PvE"] = "A", ["EU-PvP"] = "B", ["EU-RP"] = "C", ["EU-RPPvP"] = "D", ["EU-HC"] = "E",
	["US-PvE"] = "F", ["US-PvP"] = "G", ["US-RP"] = "H", ["US-RPPvP"] = "I", ["US-HC"] = "J",
}
local CODE_TO_RULESET = {}
for rs, code in pairs(RULESET_TO_CODE) do CODE_TO_RULESET[code] = rs end

-- 2.8.2: learning the realm type from other Wuber players. A client whose own realm type is known (W.RulesetSure: the
-- game named it, the player picked it, or the founders' list holds the server; never a guess) adds "<code><server id>"
-- to its D (field 32; 30 is GLOW UP's, 31 the guild flag) and Q (field 9), as "B6939"; older clients read no such field. A client with no known type keeps,
-- for its own server id only, each other player's latest claim this session (never from the community channel, which
-- crosses worlds); once one type has CLAIM_NEED players and more than twice the players of any other, it is saved as
-- that server's heard type (W.db.serverRulesetHeard, a guess in W.Ruleset: never sent on, never above the player's own
-- pick). Returns the tag, or nil. (2.9.8) A client whose type is the player's own pick listens too: W.RulesetDoubt.
local CLAIM_NEED, CLAIM_MAX = 3, 200
local claims = { n = 0, by = {}, server = nil, at = {}, addr = {} }
function W.RealmClaimTag()
	local rs = type(W.RulesetSure) == "function" and W.RulesetSure() or nil
	local id = rs and type(W.ServerId) == "function" and W.ServerId() or nil
	local code = rs and RULESET_TO_CODE[rs]
	if not (code and id and id > 0 and id < 10000000) then return nil end
	return code .. string.format("%d", id)
end

function W.HeardRealmClaim(key, tag, addr)
	if type(key) ~= "string" or type(tag) ~= "string" or #tag > 9 then return false end
	local code, sid = tag:match("^(%u)(%d+)$")
	local rs, id = code and CODE_TO_RULESET[code], tonumber(sid)
	local mine = W.ServerId()
	if not (rs and id and mine and id == mine) then return false end
	local from = W.RulesetSource()
	local picked = from == "chosen"
	if from == "named" or from == "founders" or from == "servers" or from == "memory" then return false end -- (known here already: nothing to learn)
	if claims.server ~= mine then W.ResetRealmClaims() claims.server = mine end
	if claims.by[key] == nil then
		if claims.n >= CLAIM_MAX then return false end
		claims.n = claims.n + 1
	end
	claims.by[key], claims.at[key], claims.addr[key] = rs, now(), addr
	local count = {}
	for _, v in pairs(claims.by) do count[v] = (count[v] or 0) + 1 end
	local top, topN, second = nil, 0, 0
	for v, c in pairs(count) do
		if c > topN or (c == topN and top and v < top) then
			if top then second = math.max(second, topN) end
			top, topN = v, c
		else
			second = math.max(second, c)
		end
	end
	if not top or topN < CLAIM_NEED or topN <= 2 * second then return false end
	local d0 = W.db
	if type(d0) ~= "table" then return false end
	if type(d0.serverRulesetHeard) ~= "table" then d0.serverRulesetHeard = {} end
	if d0.serverRulesetHeard[mine] == top then return false end
	local doubt = W.RulesetDoubt()
	d0.serverRulesetHeard[mine] = top
	if picked and W.RulesetDoubt() == doubt then return true end -- (they say what I picked: nothing changes)
	W.Fire("SETTINGS", "ruleset")
	W.Fire("DRIVERS")
	return true
end

function W.ResetRealmClaims() claims.n, claims.by, claims.server, claims.at, claims.addr = 0, {}, nil, {}, {} end

-- Whether a claim (D field 32) names the server I play on.
local function fromMyServer(tag)
	local id = type(tag) == "string" and #tag <= 9 and tonumber(tag:match("^%u(%d+)$")) or nil
	return id ~= nil and id == W.ServerId()
end

-- (2.9.24) The realm type a claim names (nil: none, or one from my own server, where one of us picked the wrong type), and whether
-- it is another one than mine, which I must know. For the messages other than a D.
function Mod.claimType(tag)
	local code = type(tag) == "string" and #tag <= 9 and tag:match("^(%u)%d+$")
	if not code or fromMyServer(tag) then return nil, false end
	local theirs, ours = CODE_TO_RULESET[code], W.RulesetSure()
	return theirs, theirs ~= nil and ours ~= nil and theirs ~= ours
end

local function unlist(key)
	if W.drivers[key] then
		W.drivers[key] = nil
		W.Fire("DRIVERS")
	end
end

-- A driver whose own word names another realm type than mine (known, never a guess): no driver for us.
fb.saidOther = {} -- key -> { at, type }: left out for the type they said (fb.rejected[key] is that at)
local function otherType(key, theirs)
	fb.rejected[key] = now()
	fb.saidOther[key] = { at = fb.rejected[key], type = theirs }
	W.hiddenDrivers[key] = nil
	local saved = W.db and W.db.seenDrivers and W.db.seenDrivers[key]
	if saved then saved.ruleset, saved.heardOn = theirs, nil end -- (heard before: W.SeenHere now leaves it out)
	unlist(key)
end
-- (3.0.0) The realm type a D names: its letter (field 29), else its realm's name; the second result: whether by the letter.
local function typeOf(f)
	local raw = W.Str(f[29])
	local wire = raw and (CODE_TO_RULESET[raw] or W.RulesetOf(raw)) or nil
	return wire or W.RulesetOf(W.CleanRealm(f[15])), wire ~= nil
end
-- (3.0.0) A channel names a player without their server, and two servers may each have one of that name. Whether a D that would
-- take a listed driver off is the other one's: nobody changes faction, Wuber sends no fare below the lowest, and a driver of
-- another realm type on a realm of another name than the row's is somebody else. The row stays, by the listed driver's own word.
function Mod.namesake(key, f)
	local d = W.drivers[key] or W.hiddenDrivers[key]
	if not d or d.told then return false end
	local mine = W.Faction()
	if d.faction and d.faction == mine and (f[10] == "H" or f[10] == "A") and f[10] ~= mine then return true end
	if netInt(f[5], 0, NETK.MAX_PRICE, 0) < W.MIN_PRICE_HEARD then return true end
	local ours, realm = W.RulesetSure(), W.CleanRealm(f[15])
	local theirs = typeOf(f)
	return ours ~= nil and ours ~= "" and theirs ~= nil and theirs ~= ours and d.saidType == ours
		and d.realm ~= nil and realm ~= "" and realm ~= d.realm and not fromMyServer(f[32])
end
-- (3.0.0) A name left out for what a D of it said (fb.saidWrong: faction or fare; fb.saidOther: realm type) is heard again as
-- soon as a D of it says my faction, my realm type and a fare: only that driver's own word was against them. A name whose
-- whisper bounced stays out its time (Reach).
fb.saidWrong = {} -- key -> fb.rejected[key] of a D that named the other faction or a fare below the lowest
local function saysMine(key, f)
	local at, other = fb.rejected[key], fb.saidOther[key]
	local byType = other ~= nil and other.at == at
	if not byType and fb.saidWrong[key] ~= at then return false end
	local ours, theirs = W.RulesetSure(), typeOf(f)
	if f[10] ~= W.Faction() or netInt(f[5], 0, NETK.MAX_PRICE, 0) < W.MIN_PRICE_HEARD then return false end
	if theirs ~= ours and (byType or theirs ~= nil) then return false end
	fb.rejected[key], fb.saidOther[key], fb.saidWrong[key] = nil, nil, nil
	return true
end
-- (2.9.6) The player picked the realm type: the drivers listed until now who said another one go at once, not at their next word.
-- was: the type known before. When that was a wrong pick, what it did is undone: those it left out are heard again now, not
-- after 30 minutes, and whoever was saved under it with no word of their own gets the new type.
W.Listen("SETTINGS", function(what, was)
	if what ~= "ruleset" then return end
	local ours = W.RulesetSure()
	for key in pairs(claims.by) do  end
	if not ours then -- (2.9.8: my pick is in doubt: whoever it left out is heard again now)
		for key, o in pairs(fb.saidOther) do
			if fb.rejected[key] == o.at then fb.rejected[key] = nil end
			fb.saidOther[key] = nil
		end
		return
	end
	for key, o in pairs(fb.saidOther) do
		if o.type == ours then
			if fb.rejected[key] == o.at then fb.rejected[key] = nil end
			fb.saidOther[key] = nil
		end
	end
	if was and was ~= ours then
		local id = W.ServerId()
		for _, name in ipairs({ "seenDrivers", "peers" }) do
			for _, s in pairs(id and type(W.db[name]) == "table" and W.db[name] or {}) do
				if type(s) == "table" and s.ruleset == was and s.heardOn == id then s.ruleset = ours end
			end
		end
		for _, rows in ipairs({ W.drivers, W.hiddenDrivers, fb.direct }) do
			for _, d in pairs(rows) do
				if d.ruleset == was and not (d.saidType or d.said) then d.ruleset = ours end
			end
		end
	end
	local go = {}
	for _, rows in ipairs({ W.drivers, W.hiddenDrivers }) do
		for key, d in pairs(rows) do
			if d.saidType and d.saidType ~= ours then go[key] = d.saidType end
		end
	end
	for key, theirs in pairs(go) do otherType(key, theirs) end
end)

-- (2.9.6) WUBER HOUR marks last as long as the hour: while a row wears one, a look every 10 s; past the hour they all go
-- (a driver who says so themselves is sooner).
local hourWatched = false
local function hourLook()
	if W.WuberHourHeard() then W.After(10, hourLook) return end
	hourWatched = false
	local any = false
	for _, rows in ipairs({ W.drivers, W.hiddenDrivers }) do
		for _, d in pairs(rows) do
			if d.wuberHour then
				d.wuberHour, any = nil, true
				local _, at = settle(d, now()) -- (from now on they stand where the usual record has them)
				if at then priceLook(at) end
			end
		end
	end
	if not any then return end
	for key, d in pairs(W.drivers) do -- (3.0.1: the hour's fare is under the lowest one again)
		if cheap(key, d) then
			W.hiddenDrivers[key] = d
			W.drivers[key] = nil
		end
	end
	W.DriversChanged()
end
local function watchHour()
	if hourWatched then return end
	hourWatched = true
	W.After(10, hourLook)
end

-- What a D says of where its driver is and how they stand. One reader for others' rows and for our own words as they came back
-- (2.9.9 Mod.OwnEcho), so that a driver never reads themselves otherwise than the others do.
local function readPlace(d, f)
	local mapID = W.Int(f[2])
	d.mapID = (mapID and mapID > 0) and mapID or nil
	local x, y = W.Int(f[3]), W.Int(f[4])
	d.x = x and clamp(x, 0, 1000) / 1000 or nil
	d.y = y and clamp(y, 0, 1000) / 1000 or nil
	local wire = W.CleanDest(f[1])
	d.destWire = wire ~= "" and wire or nil
	d.dest, d.destOk = W.ValidDest(wire, d.mapID, d.x, d.y)
	if not d.destWire then d.destWire = d.dest end
	-- (2.7.0) a zone said at a flight master's town of my side: that town (destWire stays as sent: the R names it back)
	if W.PlaceFromBeacon then d.dest = W.PlaceFromBeacon(d.dest, d.mapID, d.x, d.y) end
end
local function readStand(d, f)
	d.state = STATES[f[7] or ""] and f[7] or "paused"
	local ver = (f[11] or ""):gsub("%-.*$", ""):gsub("[^%d%.]", "") -- "2.3.3-rc1": 2.3.3, never 2.3.31
	d.ver = ver ~= "" and ver:sub(1, 12) or nil
	d.queue = netInt(f[13], 0, 40, nil)
	-- 2.7.2: field 28 = riders ahead while open (1 or 2; absent or out of range: nil)
	local ahead = (f[28] or ""):match("^%d+$") and W.Int(f[28]) or nil
	d.ahead = (d.state == "open" and ahead and ahead >= 1 and ahead <= 2) and ahead or nil
end

-- Whether a title is the name of somebody else who counts: another driver on the list, or a driver with a proven mark. (3.0.0) Also one that only
-- looks like it: "Bjorn" for Björn, a Cyrillic letter in a Latin name (W.SameLook).
local function posesAs(title, key)
	local titled = W.Key(title)
	if not titled or titled == key then return false end
	if W.HeardDriver(titled) or W.IsFounder(titled) or W.IsVig(titled) then return true end
	for _, all in ipairs({ W.drivers, W.hiddenDrivers }) do
		for k in pairs(all) do if k ~= key and W.SameLook(title, k) then return true end end
	end
	for k in pairs(W.CREATOR) do if k ~= key and W.SameLook(title, k) and W.IsFounder(k) then return true end end
	if W.myKey and W.myKey ~= key and W.SameLook(title, W.myKey) and W.IsVig(W.myKey) then return true end
	return W.VigLooks ~= nil and W.VigLooks(title, key)
end

---------------------------------------------------------------------------
-- (2.9.14) Reach: whom my whispers get to. A channel carries drivers of other server types too, and to them every whisper is
-- answered by the game as one to somebody offline: "No player named". Listed as open, they refused every request at once, one
-- after the other. Who is asked once, by whisper:
--   a driver who says no server type (since 2.7.2), or another than mine (listed only while mine is in doubt, W.RulesetDoubt: an
--   old servers table of the Helper is enough)
--   (2.9.24) a driver who says a type while mine is not known or in doubt
--   for 30 minutes after a driver bounced who had just been heard (Reach.doubt): everybody listed whom nothing vouches for
-- They are listed all the while; until that question went and brought no such line, the row stands behind the others in what Wuber
-- offers (W.Unchecked, Net.DriverList; never a favourite). A name that bounced is listed again when a whisper gets there:
-- their next word on the channel gets them asked, it lists nobody by itself, also after a /reload (W.db.unreached). Who was only
-- logged out answers at once; a driver of another type never does.
-- (2.9.15) A driver I know from another driver's word alone (their table, or their D for the other channel name) says neither a
-- type nor a server: Mod.list, the one way onto the list, keeps them off it until a whisper got there (Reach.admit). It is asked
-- after all those heard first-hand, out of what they leave (Reach.askTold). Nobody stays off for want of a question: after
-- NETK.REACH_HOLD seconds without one the row is listed all the same, below the others (W.Unchecked), and asked when there is room;
-- at once where whispers do get to nearly everybody I am told of (Reach.mostly): most servers.
---------------------------------------------------------------------------
NETK.REACH_AGAIN = { 45, 300, 1800 } -- seconds from the 1st, 2nd, 3rd (and any later) bounce of a name that speaks on to its next question
NETK.REACH_SETTLE = 3 -- seconds a question is given to bounce before the row counts as checked
NETK.REACH_SILENT = 660 -- seconds without a word after which a bounced name's next word is of somebody who may just be back (a driver on the
-- walk's names speaks every 300 s, at most 540 in a crowd: Net.ChannelScale K.EVERY, K.FLOOR_MAX)
NETK.REACH_SAVED = 100 -- names kept over a /reload
NETK.REACH_GATE = true -- (2.9.15) false: passed-on drivers are listed unasked, as before (the tests of the lists' own rules)
NETK.REACH_HOLD = 30 -- (2.9.15) seconds a passed-on driver waits off the list for a question that finds no room
NETK.REACH_MOSTLY = { 3, 4 } -- whispers got to that many of them in the last half hour, and to that many times as many as bounced
NETK.REACH_TOLD = 12 -- questions to passed-on drivers in any 70 s; in the minute of an opening round more, up to NETK.REACH_OPEN
NETK.REACH_OPEN = 28 -- (2.9.18) ... and there only while fewer than this many whispered Qs in all went in that minute
NETK.REACH_QUEUE = 4 -- (2.9.18) of these questions wait in the outbox at most: who speaks up on the channel meanwhile is not asked
NETK.REACH_MAP = 5 -- (3.0.0) so many of them for the world map alone, and none once whispers get to most (NETK.REACH_MOSTLY), nor after it closed
NETK.REACH_FIRST = 4 -- (2.9.21) the first of these questions in 70 s that go ahead of those to drivers of other days (one more than NETK.REACH_MOSTLY asks for)
local heardBeacon
-- wait: key -> { mark, back, due }: whose question is still to go or to settle. mark: a listed driver nothing vouches for; back: a
-- bounced one who spoke again and is not listed (Reach.out), asked from `due` on
-- (2.9.15) told: a passed-on driver: { told, at (since when), word (last told), by = { { teller, lists the row on that word }, ... in
-- the order they came }, shown (listed before the question settled) }
-- outs, thru: when names bounced, and when whispers got to those I was only told of
-- closed (3.0.3): key -> when they answered "closed", while a question about it is still to go (Mod.answeredClosed)
local Reach = { wait = {}, on = false, outs = {}, thru = {}, closed = {} }
-- (3.0.0: an open driver whose window is shown looks for drivers as a rider does, and is none here)
function Reach.driving()
	if W.RINGS_ON and W.Mod("Net.RingRider").looks() then return false end -- rings
	return false
end

-- Sends the one question if the budget has room: NETK.Q_CAP less 4, as ever (back, somebody who may be back: all of it); while an
-- opening round runs, that round's own NETK.OPEN_MAX, so its questions to known names no longer use up the room of these.
function Reach.ask(key, addr, t, back)
	if W.net.cantSend or not addr or (TransportMod.kRoom and not TransportMod.kRoom()) then return false end
	local D, sent = W.Mod("Net.Discovery"), fb.reachSent
	local left = D.capLeft(fb.qSent, t, NETK.Q_CAP, 70) - (back and 0 or 4)
	D.capLeft(sent, t, 0, 70) -- (drops the old ones)
	local opening = left - #sent <= 0
	if opening and (t - D.round.lastOpen >= 60 or #fb.qSent + #sent >= NETK.OPEN_MAX) then return false end
	if not W.SendTo(addr, "Q", unpack(qArgs())) then return false end
	fb.reachPingAt[key], fb.qAt[key], fb.qAddr[key] = t, t, addr
	local list = opening and sent or fb.qSent
	list[#list + 1] = t
	return true
end

-- (2.9.18) Whether a question to key waits in the outbox (one that has not left after 20 s counts no longer).
function Reach.queued(key, t)
	local at = fb.reachPingAt[key]
	return at ~= nil and t - at < 20 and at > (fb.bounceAt[key] or -1) and at > (fb.whispered[key] or -1)
end

-- The same for a passed-on driver. Their times are kept apart (fb.toldSent) and count against these questions alone: no
-- question to somebody heard first-hand ever waits for them.
function Reach.askTold(key, t)
	if W.net.cantSend or (TransportMod.kRoom and not TransportMod.kRoom()) then return false end
	if Reach.queued(key, t) then return true end
	local n = 0
	for k, row in pairs(Reach.wait) do if row.told and Reach.queued(k, t) then n = n + 1 end end
	if n >= NETK.REACH_QUEUE then return false end
	local D, sent = W.Mod("Net.Discovery"), fb.toldSent
	D.capLeft(sent, t, 0, 70) -- (drops the old ones, as below)
	D.capLeft(fb.reachSent, t, 0, 70)
	if D.mapOnly() and (not D.mapHolds() or D.mapListens() or Reach.mostly(t) or #sent >= NETK.REACH_MAP) then return false end
	local left = math.min(D.capLeft(fb.qSent, t, NETK.Q_CAP, 70) - 4, NETK.REACH_TOLD) - #sent
	if left <= 0 and (t - D.round.lastOpen >= 60 or #fb.qSent + #fb.reachSent + #sent >= NETK.REACH_OPEN) then return false end
	local addr = Reach.wait[key].addr
	Reach.wait[key].first = #sent < NETK.REACH_FIRST and not Reach.mostly(t)
	if not W.SendTo(addr, "Q", unpack(qArgs())) then return false end
	fb.reachPingAt[key], fb.qAt[key], fb.qAddr[key] = t, t, addr
	sent[#sent + 1] = t
	return true
end

-- HOOK (Net.Transport enqueue): where a whispered question to `target` goes into the outbox, `at` being where it would go. (2.9.21) Once
-- whispers got to three drivers I was told of, all the others are listed at once (Reach.mostly); those three waited behind the
-- questions to drivers of other days, one a second and most of them not online, with dozens of rows in hand. So did whoever bounced
-- on another day and was just heard on the channel again (row.back). These, and of the told ones the first NETK.REACH_FIRST, go ahead
-- of those now, and of nobody else: not of a favourite, or of anybody I heard myself (so of no table question: only a listed driver
-- gets one).
function Mod.toldFirst(target, queue, at)
	local row = Reach.wait[W.Key(target) or ""]
	if not (row and (row.back or row.told and row.first)) then return at end
	while at > 1 do
		local it = queue[at - 1]
		local key = it.kind == "Q" and it.chan == "WHISPER" and W.Key(it.target)
		if not key or W.drivers[key] or Reach.wait[key] or W.IsFav(key) then break end
		at = at - 1
	end
	return at
end

-- Whether a whisper of mine went to key after the last bounce and was not answered "No player named" for `secs`. (3.0.0) A question
-- for a VIG proof alone (Net.Vig) is none: it vouches for nobody.
function Reach.through(key, t, secs)
	local out = fb.whispered[key]
	if out and out == fb.proofOut[key] then out = fb.proofWas[key] end
	return out ~= nil and out > (fb.bounceAt[key] or -1) and t - out >= secs
end

function Reach.tick()
	Reach.on = false
	local t = now()
	local back, own, first, later, there = {}, {}, {}, {}, {} -- (who is back, a favourite, those nothing vouches for, the rest)
	local told, list, driving = {}, {}, Reach.driving() -- (passed on: to be asked; to be listed now)
	for key, row in pairs(Reach.wait) do
		local d, m = W.drivers[key], fb.unreached[key]
		if row.told then
			if d and not (d.told and row.shown) or not d and (row.shown or t - row.word >= NETK.DRIVER_TTL) or W.IsHidden(key) or driving then
				Reach.wait[key] = nil -- (heard first-hand meanwhile, or nobody says it any more; an open driver with the window closed keeps no such row)
			elseif Reach.through(key, t, NETK.REACH_SETTLE) then
				Reach.thru[#Reach.thru + 1] = t
				if d then Reach.wait[key] = nil else list[#list + 1] = key end
			elseif not Reach.through(key, t, 0) then
				told[#told + 1] = key
			end
		elseif row.back then
			if not (m and m.word) or t - m.spoke > NETK.DRIVER_TTL then -- (no room for the question all that time: their next word earns it anew)
				Reach.wait[key] = nil
				if m then m.word = nil end
			elseif Reach.through(key, t, NETK.REACH_SETTLE) then there[#there + 1] = m.word
			elseif not Reach.through(key, t, 0) and t >= (row.due or 0) then back[#back + 1] = { key = key, addr = m.word[1], m = m } end
		elseif not d or d.whisperAt or Reach.through(key, t, NETK.REACH_SETTLE) then Reach.wait[key] = nil
		elseif not Reach.through(key, t, 0) then
			local to = W.IsFav(key) and own or row.mark and first or later
			to[#to + 1] = d
		end
	end
	for _, word in ipairs(there) do
		Reach.wait[word[3]] = nil
		W.Safe("back", heardBeacon, unpack(word, 1, 7)) -- (one that fails never holds up those who still wait)
	end
	for _, list in ipairs({ back, own, first, later }) do
		for _, d in ipairs(list) do if Reach.ask(d.key, d.addr, t, list == back) and d.m then d.m.asked = t end end
	end
	if #told > 0 then
		-- (a name that bounced is never listed for want of a question: only a whisper that got there lists it again)
		local open = Reach.mostly(t)
		for _, key in ipairs(told) do
			local row = Reach.wait[key]
			if not row.shown and (W.net.cantSend or not fb.unreached[key] and (open or t - row.at >= NETK.REACH_HOLD)) then row.shown, list[#list + 1] = true, key end
		end
		-- (a favourite, then in an order of each player's own, so that not everybody asks the same few)
		table.sort(told, function(a, b)
			if W.IsFav(a) ~= W.IsFav(b) then return W.IsFav(a) == true end
			local ta, tb = W.TieRank(a), W.TieRank(b)
			if ta ~= tb then return ta < tb end
			return a < b
		end)
		for _, key in ipairs(told) do if not Reach.askTold(key, t) then break end end
	end
	if #list > 0 then
		table.sort(list)
		for _, key in ipairs(list) do Reach.show(key) end
		W.DriversChanged()
	end
	if next(Reach.wait) ~= nil then Reach.start() end
end
function Reach.start()
	if Reach.on then return end
	Reach.on = true
	W.After(1, Reach.tick)
end

-- A driver listed on a channel's word: 1 = nothing vouches for them, 2 = they say my type, but mine is no more than a pick or
-- theirs may be a wrong one (asked in the background, never set back for it), nil = no question.
function Reach.needs(key, d)
	local tag = (fb.lastBeacon[key] or {}).tag
	if d.via ~= "CHANNEL" or d.whisperAt or fromMyServer(tag) then return nil end
	local mine = W.Ruleset()
	if mine and d.saidType ~= mine then return 1 end -- (another type: listed while mine is in doubt or a guess, see W.RulesetDoubt)
	if d.saidType and not W.RulesetSure() then return 1 end -- (2.9.24: a type I cannot judge, for mine is not known or in doubt)
	if not (Reach.doubt and now() - Reach.doubt < NETK.REACH_PING_GAP) then return nil end
	if not d.saidType or not W.RulesetSure() then return 1 end
	local from = W.RulesetSource()
	if from == "named" then return nil end
	local id = tonumber(tostring(tag or ""):match("^%u(%d+)$"))
	if (from == "founders" or from == "servers") and (not id or W.SERVER_TYPES[id] == mine) then return nil end
	return 2
end
function Reach.check(key, d)
	local told = Reach.wait[key] ~= nil and Reach.wait[key].told
	if told and d.told then return end
	local need = Reach.needs(key, d)
	if told then -- (2.9.15: their own word now; the question may be on its way already)
		Reach.wait[key] = nil
		if d.via == "WHISPER" then Reach.thru[#Reach.thru + 1] = now() end
	end
	if not need or Reach.wait[key] then return end
	local t, last = now(), fb.reachPingAt[key]
	if Reach.through(key, t, NETK.REACH_SETTLE) or last and not told and last > (fb.bounceAt[key] or -1) and t - last < NETK.REACH_PING_GAP then return end
	Reach.wait[key] = { mark = need == 1 }
	if not Reach.through(key, t, 0) then Reach.ask(key, d.addr, t) end
	Reach.start()
end

-- (2.9.15) A row on another driver's word (from): true when it may be listed now. Else it is not taken (their own word named
-- another type, or their name bounced lately), or it waits for its question: again() lists it.
function Reach.admit(key, addr, from, again)
	local t, row, out, other = now(), Reach.wait[key], fb.unreached[key], fb.saidOther[key]
	if row and row.pass or not NETK.REACH_GATE or W.net.cantSend or Reach.driving() or Reach.through(key, t, NETK.REACH_SETTLE) or fromMyServer((fb.lastBeacon[key] or {}).tag) then return true end
	if other and fb.rejected[key] == other.at and t - other.at < NETK.REACH_PING_GAP then return false end
	if out and (out.word or t - out.at < math.max(NETK.OFFLINE_FOR, NETK.REACH_AGAIN[math.min(math.max(out.n, 1), #NETK.REACH_AGAIN)])) then return false end
	if row and not row.told then return false end
	local new = not row
	if new then
		row = { told = true, at = t, addr = addr, by = {}, shown = not out and Reach.mostly(t) or nil }
		Reach.wait[key] = row
	end
	row.word = t
	if not again then row.shown = true end -- (nobody told of them just now: a hidden one shown again, who stood in the list a moment ago)
	if not row.shown then
		row.by[#row.by + 1] = { from, again }
		if #row.by > 12 then table.remove(row.by, 1) end
	end
	if new then
		if not Reach.through(key, t, 0) then Reach.askTold(key, t) end
		Reach.start()
		if next(W.drivers) == nil then W.DriversChanged() end -- (an empty list says that somebody is being asked)
	end
	return row.shown == true
end
-- Whether my whispers do get to nearly everybody I am told of: then they stand in the list while their questions go out.
function Reach.mostly(t)
	local D = W.Mod("Net.Discovery")
	D.capLeft(Reach.outs, t, 0, NETK.REACH_PING_GAP)
	D.capLeft(Reach.thru, t, 0, NETK.REACH_PING_GAP)
	return #Reach.thru >= NETK.REACH_MOSTLY[1] and #Reach.thru >= NETK.REACH_MOSTLY[2] * #Reach.outs
end
-- Lists a waiting row on every word that came of it meanwhile, as if they came now one after the other.
function Reach.show(key)
	local row = Reach.wait[key]
	row.pass = true
	for _, e in ipairs(row.by) do W.Safe("told", e[2]) end -- (one that fails never holds up the others)
	row.pass, row.by = nil, {}
	if not row.shown then Reach.wait[key] = nil end
end
-- How many wait off the list without this one: on one teller's word alone (from), or all of them; and that a teller (nil: the
-- driver) takes the word back.
function Mod.waiting(from, without)
	local n = 0
	for key, row in pairs(Reach.wait) do
		if row.told and not row.shown and key ~= without then
			local alone = true
			for _, e in ipairs(from and row.by or {}) do alone = alone and e[1] == from end
			if alone then n = n + 1 end
		end
	end
	return n
end
-- Whether a driver waits off the list on this one teller's word alone.
function Mod.waitsFor(key, from)
	local row = Reach.wait[key]
	if not (row and row.told) or row.shown or #row.by == 0 then return false end
	for _, e in ipairs(row.by) do if e[1] ~= from then return false end end
	return true
end
function Mod.takenBack(key, from)
	if not from then Reach.closed[key] = nil end
	local row = Reach.wait[key]
	if not (row and row.told) then return end
	for i = #row.by, 1, -1 do if not from or row.by[i][1] == from then table.remove(row.by, i) end end
	if #row.by == 0 and not row.shown then Reach.wait[key] = nil end
end
-- Whether a question to key is still to go or to settle (Net.Vig: no question for a proof until then).
function Mod.checking(key) return Reach.wait[key] ~= nil end
-- Whether drivers I was told of are being asked and not listed yet: an empty list is no "nobody" then.
function W.AskingDrivers()
	for _, row in pairs(Reach.wait) do if row.told and not row.shown then return true end end
	return false
end

-- The one way onto the list (2.9.15). d: the row; from, again: whose word it is when it is not the driver's own, and what lists
-- it later (nil: a row that was kept aside comes back). Whether it is listed now.
function Mod.list(key, d, from, again)
	if d.told and not Reach.admit(key, d.addr, from, again) then  return false end
	W.drivers[key] = d
	if not d.told then Reach.check(key, d) end -- (2.7.2 Item 19: a driver with no realm type is asked once; 2.9.14: above)
	return true
end

-- (3.0.3) A driver answered "closed" to my request (Net.Rides): off the list until something newer is heard of them, as after their X.
-- What others heard before that answer lists nobody (their X is kept for that). Whispers cross: their D of the last NETK.CLOSED_CROSS s,
-- heard since I asked, may be the newer word, and the row stays. The same answer comes from a driver who is paused or summons
-- somewhere else by now, and older drivers say no more than that: with no X behind it they are asked, once more when nothing comes of
-- it (that whisper, or their answer, may be lost), and their D lists them.
NETK.CLOSED_CROSS = 6  -- seconds (Net.Inbox ORDER_KEEP: so long do whispers cross)
NETK.CLOSED_ASK = 3    -- seconds their X has to come before they are asked ...
NETK.CLOSED_AGAIN = 10 -- ... and to the next try while there is no room for a question, ...
NETK.CLOSED_TRY = 600  -- ... for so long
NETK.CLOSED_MORE = 17  -- seconds after that question to the second and last one
function Mod.answeredClosed(key, addr, askedAt)
	local t, d = now(), W.HeardDriver(key)
	if d and not d.told and (d.heard or 0) > math.max(askedAt or 0, t - NETK.CLOSED_CROSS) then return end
	local x
	if W.RINGS_ON then x = W.Mod("Net.RingList").saidXAt(key) end -- rings
	W.hiddenDrivers[key], fb.direct[key] = nil, nil
	Mod.takenBack(key)
	unlist(key)
	if x and x >= (askedAt or 0) then return end -- (their X was quicker than the answer)
	if W.RINGS_ON then W.Mod("Net.RingList").saidX(key, true) end -- rings
	Reach.closed[key] = t
	local asked = false
	local function ask()
		if Reach.closed[key] ~= t then return end -- (their X came, or a later answer)
		local u, last = now(), fb.lastBeacon[key]
		if last and last.at >= t or BaseMod.away(key, u) then Reach.closed[key] = nil return end
		if not Reach.ask(key, addr, u, true) then
			if u - t < NETK.CLOSED_TRY then W.After(NETK.CLOSED_AGAIN, ask) else Reach.closed[key] = nil end
			return
		end
		if asked then Reach.closed[key] = nil return end
		asked = true
		W.After(NETK.CLOSED_MORE, ask)
	end
	W.After(NETK.CLOSED_ASK, ask)
end

-- Somebody who is heard on the channel bounced: they are not offline, so the others may be out of reach as well.
function Reach.suspect(who, t)
	local was = Reach.doubt
	Reach.doubt = t
	if was and t - was < NETK.REACH_PING_GAP then return end
	for key, d in pairs(W.drivers) do if key ~= who then Reach.check(key, d) end end
end

-- Whether a listed driver nothing vouches for still waits for that question. Never a favourite; nobody while I can't whisper at all.
function W.Unchecked(key)
	local row = Reach.wait[key]
	return row ~= nil and (row.mark == true or row.told == true) and not (W.net.cantSend or W.IsFav(key))
end

-- A whisper of theirs came, or one of mine got there: every word of theirs counts again.
function Reach.back(key)
	if not fb.unreached[key] then return end
	fb.unreached[key], fb.rejected[key] = nil, nil
	if type(W.db) == "table" and type(W.db.unreached) == "table" then W.db.unreached[key] = nil end
end

-- A bounced name's word on the channel: true while it lists nobody. word: what heardBeacon was given, heard again when the
-- question brought neither an answer nor a bounce. The first word after a silence is of somebody who may just be back: asked at
-- once, before all others. Who speaks on and on and bounces is out of reach: NETK.REACH_AGAIN.
function Reach.out(key, addr, word)
	local m, t = fb.unreached[key], now()
	if not m then return false end
	if Reach.through(key, t, NETK.REACH_SETTLE) then Reach.back(key) return false end
	if W.net.cantSend or Reach.driving() then -- (nobody is asked then: the 30 minutes, as before)
		if t - m.at < NETK.REACH_PING_GAP then return true end
		Reach.back(key)
		return false
	end
	local silent = not m.spoke or t - m.spoke >= NETK.REACH_SILENT
	m.spoke = t
	if m.word then m.word = word return true end -- (waits for its question or for what comes of it)
	if t - fb.bounceAt[key] < 5 then return true end -- (their last word, overtaken by the bounce)
	local due = m.at + NETK.REACH_AGAIN[math.min(m.n, #NETK.REACH_AGAIN)]
	if silent and (m.n < 3 or t - m.at >= NETK.REACH_AGAIN[2]) then due = t end
	if t < due and m.n > 1 then return true end -- (after the first bounce this word is kept and asked about when it is time)
	m.word = word
	Reach.wait[key] = { back = true, due = due }
	if t >= due and Reach.ask(key, addr, t, true) then m.asked = t end
	Reach.start()
	return true
end

-- "No player named" for a whisper of mine (Net.Rides). d: the row it takes off the list, if any; name: it was one to take as a
-- driver. fb.unreached[key]: at, n (when, and the how manieth bounce in a row counted: the first, then only one of a question their own
-- word had just earned: a silent name is simply offline, however often others ask it), heard (listed by their own word, or such a question
-- bounced), spoke (their last word on a channel); word, asked: the earned question.
function Mod.bounced(key, d, name)
	local t, was = now(), fb.unreached[key]
	local late = was and t - fb.bounceAt[key] < 5
	fb.bounceAt[key] = t
	local told = Reach.wait[key] ~= nil and Reach.wait[key].told == true -- (2.9.15: passed on to me)
	if not (d or name or was or told) or late and not was.asked then return end -- (no driver to me, or one more line of the same burst)
	Reach.wait[key] = nil
	if d or told then Reach.outs[#Reach.outs + 1] = t end -- (a name out of a saved list says nothing: many of those are not on)
	if told then W.DriversChanged() end
	local own, again = d and not d.told, was and (was.asked or told)
	was = was or { at = t, n = 0, spoke = (fb.lastBeacon[key] or {}).at }
	local count = was.n == 0 or again and (told or was.asked - was.spoke < 10) -- (asked long after that word: off again meanwhile, it may be)
	local m = { at = count and t or was.at, n = was.n + (count and 1 or 0), spoke = was.spoke, heard = own or again or told or was.heard or nil,
		told = (told or was.told) and not own or nil }
	fb.unreached[key] = m
	if own or again then Reach.suspect(key, t) end
	if m.heard and type(W.db) == "table" then -- (a /reload or a new login brought them all back as open)
		if type(W.db.unreached) ~= "table" then W.db.unreached = {} end
		W.db.unreached[key] = { at = time() - (t - m.at), n = m.n, server = W.ServerId(), told = m.told }
	end
end
Mod.reached = Reach.back

-- At the login: whom no whisper got to in the last NETK.BOUNCE_KEEP seconds, on this server; at most NETK.REACH_SAVED, the latest.
function Mod.restoreReach()
	if type(W.db) ~= "table" then return end
	local list = type(W.db.unreached) == "table" and W.db.unreached or {}
	local t, wall, rows = now(), time(), {}
	for key, e in pairs(list) do
		local at = type(key) == "string" and type(e) == "table" and tonumber(e.at)
		if at and at <= wall and wall - at < NETK.BOUNCE_KEEP then rows[#rows + 1] = { key = key, at = at, e = e } end
	end
	table.sort(rows, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.key < b.key end)
	W.db.unreached = {}
	for i = 1, math.min(#rows, NETK.REACH_SAVED) do
		local key, e, at = rows[i].key, rows[i].e, t - (wall - rows[i].at)
		W.db.unreached[key] = e
		if e.server == W.ServerId() and not fb.unreached[key] then
			fb.bounceAt[key] = at
			fb.unreached[key] = { at = at, n = math.max(1, tonumber(e.n) or 1), heard = true, told = e.told == true or nil }
			if not e.told then Reach.doubt = math.max(Reach.doubt or at, at) end
		end
	end
end

function heardBeacon(addr, name, key, f, proto, via, viaComm)
	-- (3.0.0) A D that only answers my question for their VIG proof: what it says of the offer counts, but it lists nobody and is no newer word
	-- of theirs: a driver without a mark would not have been asked. since: the row's own times, put back below
	local vig, since = W.Mod("Net.Vig"), nil
	if via == "WHISPER" and vig.answers and vig.answers(key) then
		since = W.HeardDriver(key)
		if not since or since.told then return end
		since = { heard = since.heard, via = since.via, viaComm = since.viaComm }
	end
	fb.unconfirmed[key] = nil -- the driver himself: confirmed (or filtered out below)
	if via == "WHISPER" or fromMyServer(f[32]) then Reach.back(key)
	elseif Reach.out(key, addr, { addr, name, key, f, proto, via, viaComm }) then  return end
	-- (2.9.12: not a driver whose own word names my server: whispers reach them, so "No player named" only meant they were offline)
	if (via == "CHANNEL" or via == nil) and fb.rejected[key] and now() - fb.rejected[key] < (NETK.REACH_PING_GAP or 1800) and not fromMyServer(f[32])
		and not saysMine(key, f) then
		return
	end
	local faction, mine = f[10], W.Faction()
	if (faction == "H" or faction == "A") and mine ~= "" and faction ~= mine then
		-- the other faction: not a driver for us
		fb.rejected[key] = now() -- and not taken from a K again for 30 min (no Q, D, Q... each K)
		fb.saidWrong[key] = fb.rejected[key]
		unlist(key)
		return
	end
	-- 2.7.1/2.7.2: a driver whose trailing ruleset (field 29, 1-letter code) or own realm name (field 15) reads as another ruleset is not a driver for us
	local theirs, wireRuleset = typeOf(f)
	local ours = theirs and W.RulesetSure() -- (2.9.6: never a guess: a driver is left out only on what I know)
	-- (2.9.8) a driver who names my own server plays where I do, so one of us tapped the wrong type: listed, as one who said none
	if ours and theirs ~= ours and wireRuleset and fromMyServer(f[32]) then theirs, ours = nil, nil end
	if ours and ours ~= "" and theirs ~= ours then otherType(key, theirs) return end
	local old = W.drivers[key] or W.hiddenDrivers[key]
	if W.RINGS_ON and old and old.told then old = W.Mod("Net.RingRider").firstHand(old) end -- rings
	local was = old and { state = old.state, dest = old.dest, listed = W.drivers[key] ~= nil }
	if via == "WHISPER" and not (was and was.listed) then
		-- asked by whisper only every few minutes (window closed): a driver who dropped off
		-- the list in between was online all along (no "is online" toast each time)
		local m = fb.lastBeacon[key]
		if m and now() - m.at < 330 then was = { state = m.state, dest = m.dest, listed = true } end
	end
	local d = old or {}
	d.key, d.name, d.addr = key, name, addr
	readPlace(d, f)
	d.price = netInt(f[5], 0, NETK.MAX_PRICE, 0)
	if d.price < W.MIN_PRICE_HEARD then
		-- below the lowest fare that is heard: not shown to riders at all
		fb.rejected[key] = now()
		fb.saidWrong[key] = fb.rejected[key]
		W.hiddenDrivers[key] = nil
		if W.drivers[key] then
			W.drivers[key] = nil
			W.Fire("DRIVERS")
		end
		return
	end
	d.service, d.serviceRefused = W.CleanService(f[6], name)
	-- (2.9.6) a row never carries the name of another driver on the list, or of one with a proven mark, as its title
	if posesAs(d.service, key) then d.service = W.CleanService("", name) end
	readStand(d, f)
	d.team = netInt(f[8], 1, 3, 1)
	d.seats = netInt(f[9], 0, 40, nil) -- (empty or garbled: unknown, never 0 = "Group full"; only her own 0 is full)
	d.faction = (faction == "H" or faction == "A") and faction or nil
	d.badge = W.ValidBadge(f[12])
	d.creator = false
	d.proto = proto
	d.heard = now()
	local realm = W.CleanRealm(f[15])
	d.realm = realm ~= "" and realm or nil -- the driver's internal realm (shown only)
	d.via = (via == "CHANNEL" or via == nil) and "CHANNEL" or via
	d.viaComm = (d.via == "CHANNEL" and viaComm) and true or nil -- last heard over the Wuber community
	if Mod.scaleHeard then Mod.scaleHeard(d, f, d.via) end -- (2.6.5 Net.ChannelScale: field 27, the row's channel life)
	if d.via == "WHISPER" then
		if not since then d.whisperAt, fb.answeredAt[key] = d.heard, d.heard end
		if f[14] == "1" then fb.peerOnChanAt = d.heard end
	end
	fb.lastBeacon[key] = { state = d.state, dest = d.dest, at = since and since.heard or d.heard, tag = f[32], hears = f[14] }
	-- heard from the driver himself: may go in a K (only a client that says its version: a test
	-- double or anything that doesn't is never passed on)
	d.unlisted = f[16] == "0" or nil -- opted out of the starter list (Settings)
	-- 2.1: the Warlock who summons for a runner of another class ("Summoned by Bea")
	-- (2.9.6: only what W.SaidName takes for a player's name is shown)
	local saidName = W.SaidName
	local summoner = f[17] and type(saidName) == "function" and saidName(f[17]) or nil
	d.summoner = (summoner and summoner ~= "" and W.Key(summoner)) and summoner or nil
	-- (2.9.6: a driver with a proven mark is named by themselves alone, never in somebody else's beacon)
	if d.summoner and W.Key(d.summoner) ~= key and (W.IsFounder(W.Key(d.summoner)) or W.IsVig(W.Key(d.summoner))) then d.summoner = nil end
	-- 2.3.0: field 18 "level:seconds" (PvP near the summon spot: 1 enemy players seen, 2 a
	-- fight); absent or garbled: 0
	local lvl, secs = (f[18] or ""):match("^(%d):(%d+)$")
	lvl, secs = W.Int(lvl), W.Int(secs)
	d.danger = lvl and clamp(lvl, 0, 2) or 0
	d.dangerAt = (d.danger > 0 and secs) and (d.heard - clamp(secs, 0, 3600)) or nil
	d.dangerSecs = d.dangerAt and clamp(secs, 0, 3600) or nil
	-- round 9: field 19 "1" = this driver shows riders the ride passphrase (absent, an older driver: off)
	d.showPass = f[19] == "1" or nil
	-- 2.3.4 (FEAT-01): field 21 = the driver's average summon, whole seconds request to arrival (3+ rides);
	-- absent (older drivers, fewer rides), not plain digits or outside 20..900: not sent, never clamped
	-- (2.9.9: under 20 s is too short to be a whole ride, request to arrival. This is the one place the time comes in)
	local avg = (f[21] or ""):match("^%d+$") and W.Int(f[21]) or nil
	d.avgSummon = (avg and avg >= 20 and avg <= 900) and avg or nil
	-- 2.4: field 22 = the driver's verified summons (1..99999); absent, not plain digits or out of range: nil
	-- (2.9.6: over the community's channel, which crosses worlds, somebody else may have this name: the row's count stays as it
	-- was; else no more than an honest driver can have by now)
	if not viaComm then
		local rank = (f[22] or ""):match("^%d+$") and W.Int(f[22]) or nil
		d.rank = (rank and rank >= 1 and rank <= 99999) and rank or nil
		if W.CountBelieved then d.rank = W.CountBelieved(key, d.rank) end
	end
	-- Build A of the driver list: field 23 = the driver's note (opt-in; absent, an older driver: none)
	-- 2.6.2: field 24 "1" = this driver is open with their crew on call (absent, an older driver: off)
	d.onCall = f[24] == "1" or nil
	-- 2.6.3: field 25 "1" claims the VIG mark; 2.9.6: field 34 "1" says the driver holds the proof (Net.Vig)
	if W.VigHeard then W.Safe("vig", W.VigHeard, key, f[25], d, f[34]) end
	if since then d.heard, d.via, d.viaComm = since.heard, since.via, since.viaComm end
	-- 2.9.0: field 30 = GLOW UP, one character ("1".."9" bars, "X" SUPERNOVA, "0" switched off); absent (an older driver,
	-- nothing lit) or anything else: nil. The tier is worked out once here, not per repaint.
	local glow = f[30]
	local heldTier = (old and old.ver) and (old.glowTier or 0) or nil -- the tier this client held (nil: the first beacon heard)
	d.glow = type(glow) == "string" and glow:match("^[0-9X]$") or nil
	d.glowTier = d.glow and (d.glow == "0" and 0 or W.GlowTier(d.glow)) or nil
	-- when the tier rose against the held one (FX.Nameplates plays the burst on a holder made just after it, e.g. 0 to LIT)
	if heldTier ~= nil and (d.glowTier or 0) > heldTier then d.glowRoseAt = W.Now() end
	-- 2.8.2: field 31 "1" = this driver's guild rides on the house (absent, an older driver or off: nil)
	d.guildHouse = f[31] == "1" or nil
	-- 2.9.1: field 33 "1" = WUBER HOUR active (absent, an older driver or off: nil; never gated on W.VERSION)
	-- (2.9.6: it counts in that hour by the realm's clock and at its price; the marks go when the hour is over)
	d.wuberHour = f[33] == "1" and d.price <= W.WUBER_HOUR_PRICE and W.WuberHourHeard() or nil
	if d.wuberHour then watchHour() end
	Mod.priceHeard(d, viaComm)
	Mod.standHeard(d, viaComm)
	d.saidType = theirs -- (their own word alone)
	d.ruleset = theirs or W.RulesetSure() -- (2.8.2: a guess is never saved beside a driver: the Helper sends these on)
	if d.ver and not since then
		fb.direct[key] = { name = name, at = d.heard, ruleset = d.ruleset, said = theirs ~= nil or nil }
		rememberSeen(key, name, addr, d.ruleset, d.unlisted, d.destOk and d.dest or nil, theirs ~= nil)
		if Mod.noteDirectory then Mod.noteDirectory(key, name, d) end
	end
	local adv = fb.advertHeard and fb.advertHeard[key]
	if adv and not adv.confirmed and not (was and was.listed) then
		adv.confirmed = true
		W.Fire("ADVERT", "confirmed", name)
	end
	-- round 9 (C10): the ride keeps its driver's passphrase flag, so the line doesn't vanish when
	-- this entry expires (whisper fallback) or the driver closes while finishing the group
	local ride = W.ride
	if type(ride) == "table" and ride.driverKey == key then ride.showPass = d.showPass == true or nil end
	-- (2.9.9: does it fit the version it names? Only a D that got this far is judged: it takes the row, W.IsHidden says which)
	if vig.fit then W.Safe("vig", vig.fit, key, addr, f, viaComm) end
	if cheap(key, d) or W.IsHidden(key) then
		-- kept aside: no card, pin, toast or nameplate badge
		W.hiddenDrivers[key] = d
		if W.drivers[key] then
			W.drivers[key] = nil
			W.Fire("DRIVERS")
		end
		return
	end
	W.hiddenDrivers[key] = nil
	Mod.list(key, d)
	if Mod.scaleRead and f[35] then W.Safe("both names", Mod.scaleRead, d, f) end -- (2.9.11 Net.ChannelScale: field 35)
	if W.RINGS_ON and not viaComm then W.Safe("facts", W.Mod("Net.RingRider").keepFacts, d, f[32]) end -- rings
	W.DriversChanged()
	if Mod.noteOnline then Mod.noteOnline(d, was) end
	end

-- (2.9.6) A driver's own word counts before others': a driver I know only from other drivers' tables (told) never stands
-- above, and never names a price before, an open driver I heard myself. With told rows alone everything is as without this.
-- Each takes the driver's table, or a screen's view of it (raw).
local function isTold(d)
	return (type(d.raw) == "table" and d.raw or d).told == true
end

-- Whether a goes before b for this alone: true, false, or nil (no difference: compare on).
function W.OwnWordFirst(a, b)
	local ta, tb = isTold(a), isTold(b)
	if ta == tb then return nil end
	return tb
end

-- (2.9.8) A number that a comparison of two drivers reads before their price; the smaller goes first: 2 in WUBER HOUR, 4 everybody
-- else. (3.0.0) A VIG mark is a look and changes no order.
-- (3.0.0) 0: a driver who can take this rider now and gives them the ride on the house (W.GuildRideWith: nothing to pay).
-- Takes the driver's table, or a screen's view of it. shown: for the list a player looks through (W.DriverList "list"); whom a
-- booking asks is never worked out with it.
function W.VigStanding(d, shown)
	local hour = d.wuberHour == true
	local DL = W.DriverList
	if not shown and DL and W.GuildRideWith(d) and DL.FreeOnly(type(d.raw) == "table" and d.raw or d) then return 0 end
	return hour and 2 or 4
end

-- Whether a goes before b (both open) before their price is compared: true, false, or nil (no difference: compare on). Their
-- own word first, (3.0.0) a very low fare (W.DriverList.Quiet) after the others, one who let this player down (W.LetDown) after the
-- others, then W.VigStanding: as W.DriverList's "best", so whoever is named or picked by this is whom a booking asks first,
-- but for close fares at one place, which take turns ("offer").
function W.PickBefore(a, b)
	local own = W.OwnWordFirst(a, b)
	if own ~= nil then return own end
	local DL = W.DriverList
	if type(DL) == "table" and DL.Quiet then
		local qa, qb = DL.Quiet(a), DL.Quiet(b)
		if qa ~= qb then return qb end
	end
	local da, db = W.LetDown(a.key), W.LetDown(b.key)
	if da ~= db then return db end
	local va, vb = W.VigStanding(a), W.VigStanding(b)
	if va ~= vb then return va < vb end
	return nil
end

-- Whether a's fare is the one to name, not b's (both open): W.PickBefore, then the lower price as the order has it
-- (W.OrderPrice; its words show the present price). It names the lowest fare of a place: a booking may ask a driver close to it
-- first (W.DriverList.Sorted "offer"), and its button says that driver's own fare. No b: yes.
function W.LowerFare(a, b)
	if not b then return true end
	local first = W.PickBefore(a, b)
	if first ~= nil then return first end
	return W.OrderPrice(a) < W.OrderPrice(b)
end

-- Where a row stands against one of the other kind in the lists that put open before busy before paused (two rows of one
-- kind keep the list's own order): open, told open, busy, told busy, paused, told paused. (A mark changes nothing here.)
function W.RowStanding(d)
	local told = isTold(d)
	if d.state == "open" then return told and 4 or 2 end
	if d.state == "busy" then return told and 6 or 5 end
	return told and 8 or 7
end

-- (2.9.6) A number made from a text, spread evenly: one letter more, less or other gives quite another number (the three
-- rounds at the end do that for the last letters).
function W.EvenNumber(text)
	local h = 7
	for i = 1, #text do h = (h * (h % 9973 + 33) + text:byte(i)) % 2147483647 end
	for i = 1, 3 do h = (h * (h % 9973 + 33) + i) % 2147483647 end
	return h
end

-- (2.9.6) Who comes first at one price: a number from this player's name and the driver's. The order is steady for one
-- player and another one for the next, so no name is first for everybody (the alphabet was).
local ties = { me = false, n = 0 } -- driver key -> number, for this character
function W.TieRank(key)
	local me = W.myKey or ""
	if ties.me ~= me or ties.n >= 400 then ties = { me = me, n = 0, of = {} } end
	key = tostring(key)
	local v = ties.of[key]
	if not v then
		v = W.EvenNumber(me .. "|" .. key)
		ties.of[key], ties.n = v, ties.n + 1
	end
	return v
end

-- All known drivers in one order: whose own word was heard, then WUBER HOUR, the price (as W.OrderPrice has it), then W.TieRank
-- (the tables themselves: read only); drivers known only from others' tables last. Hidden drivers are never in the list.
-- (3.0.3, the memory and CPU hotfix) Every screen asks for it at every news of a driver, and little has moved since: so the list is
-- laid out in the order of the last answer and only what no longer fits is moved. What a comparison reads is looked up once a driver,
-- in tables kept from call to call; the list itself is a new one each time (the callers keep it).
local stand, fare, tie, lastOrder = {}, {}, {}, {}
local function sortedBefore(a, b)
	local sa, sb = stand[a], stand[b]
	if sa ~= sb then return sa < sb end
	local pa, pb = fare[a], fare[b]
	if pa ~= pb then return pa < pb end
	local wa, wb = a.wuberHour == true, b.wuberHour == true
	if wa ~= wb then return wa end
	local ca, cb = a.creator == true, b.creator == true
	if ca ~= cb then return ca end
	local ta, tb = tie[a], tie[b]
	if ta ~= tb then return ta < tb end
	return tostring(a.key) < tostring(b.key)
end
-- table.sort's answer for an order with no two alike, cheap when the list is nearly in it already.
local function sortNearly(list, before)
	local n, moves = #list, 0
	for i = 2, n do
		local d, j = list[i], i - 1
		while j >= 1 and before(d, list[j]) do
			list[j + 1] = list[j]
			j = j - 1
		end
		list[j + 1] = d
		moves = moves + i - 1 - j
		if moves > 4 * n then return table.sort(list, before) end
	end
end
-- plain: the same drivers in no order, for a caller that sorts them by a rule of its own (Net.DriverList).
function W.DriversSorted(plain)
	-- stand: own word before told, then WUBER HOUR. (That and the fare are looked up once, not at every comparison)
	local list = {}
	for d in pairs(stand) do stand[d], fare[d], tie[d] = nil, nil, nil end
	local anyHidden = maybeHidden() -- nobody hidden (the usual): no key needs looking up
	local ours = type(W.RulesetSure) == "function" and W.RulesetSure() or nil -- (never a guess)
	if ours == "" then ours = nil end
	local function take(key, d)
		local drs = type(d) == "table" and d.ruleset or nil
		if not (anyHidden and W.IsHidden(key)) and not cheap(key, d) and not (ours and drs and drs ~= "" and drs ~= ours) then
			list[#list + 1] = d
			if plain then return end
			stand[d] = (d.told == true and 2 or 0) + (d.wuberHour == true and d.state == "open" and 0 or 1)
			fare[d], tie[d] = orderPrice(d), W.TieRank(d.key)
		end
	end
	local rows = W.drivers
	if plain then
		for key, d in pairs(rows) do take(key, d) end
		return list
	end
	for i = 1, #lastOrder do
		local key = lastOrder[i]
		local d = rows[key]
		if d ~= nil and not stand[d] then take(key, d) end
	end
	for key, d in pairs(rows) do
		if not stand[d] then take(key, d) end
	end
	sortNearly(list, sortedBefore)
	for i = 1, math.max(#list, #lastOrder) do lastOrder[i] = list[i] and list[i].key end
	return list
end

local lastPing, lastQHeard = -1000, -1000
-- (qArgs is forward-declared at the top of the file, defined below after chanFlag)

local function channelPing()
	if not W.OnNetwork() then return false, "offline" end
	local t = now()
	local wait = NETK.PING_GAP - (t - lastPing)
	if wait > 0 then return false, math.ceil(wait) end
	if t - lastQHeard < NETK.PING_GAP then return true, "recent" end
	lastPing = t
	W.SendChannel("Q", unpack(qArgs("")))
	fb.pingAt = t
	return true
end

---------------------------------------------------------------------------
-- Being a driver: beacons
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- (2.8.2) Guild rides on the house
---------------------------------------------------------------------------

-- Whether key k is an online member of this character's own guild by the game's live guild roster: true, false,
-- or nil when the game lists nobody (not in a guild, or the roster not loaded yet). A roster entry that is offline
-- never matches: whoever asks under that name now is not that guild member. Second: true when it lists them offline.
local function rosterHas(k)
	if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then return nil end
	local okN, n = pcall(GetNumGuildMembers)
	n = okN and tonumber(plain(n)) or 0
	if n <= 0 then return nil end
	for i = 1, math.min(n, 1000) do
		local r = { pcall(GetGuildRosterInfo, i) }
		local name = r[1] and str(r[2])
		if name and W.Key(name) == k then -- (online: true; nil, the game did not say)
			local online = plain(r[10]) ~= false
			return online, not online
		end
	end
	return false
end

-- (3.0.0) The game's guild roster is empty until something asks for it, and then stands still until it is asked again
-- (docs/FIELD-NOTES-WOW-FOREVER.md 12.6), so a guild member could read as a stranger until the guild window was opened.
-- Asked for, as that window does, only when it is empty or shows as offline somebody who is here now; the answer is
-- GUILD_ROSTER_UPDATE. At most every 15 s (the game itself answers about every 10). Nobody else hears of it.
local rosterAskedAt
local function askRoster()
	local ask = type(C_GuildInfo) == "table" and C_GuildInfo.GuildRoster or nil
	if type(ask) ~= "function" or rosterAskedAt and now() - rosterAskedAt < 15 then return end
	rosterAskedAt = now()
	pcall(ask)
end

-- The group unit of key k ("party2", "raid7"), or nil.
local function groupUnit(k)
	if type(UnitName) ~= "function" then return nil end
	local raid = type(IsInRaid) == "function" and plain(call(IsInRaid)) == true
	for i = 1, raid and 40 or 4 do
		local u = (raid and "raid" or "party") .. i
		local ok, n, realm = pcall(UnitName, u)
		n = ok and str(n)
		if n and W.Key(n) == k then return u end
		if n and str(realm) and W.Key(n .. "-" .. str(realm)) == k then return u end
	end
	return nil
end

-- Whether `name` belongs to this character's own guild, read live from the game every time: the guild roster
-- first; when the roster does not settle it, a group member's GetGuildInfo against our own (guild name and realm
-- both). No guild of our own, or a rider the game cannot place: false. The driver's check when it takes a ride.
-- Second (3.0.0), with false: true while the game can't say yet, as it has no guild list, or one that shows them offline.
function W.InMyGuild(name)
	local k = W.Key(str(name))
	if not k or k == W.myKey then return false end
	if type(IsInGuild) ~= "function" or plain(call(IsInGuild)) ~= true then return false end
	local listed, offline = rosterHas(k)
	if listed then return true end
	local unsure = listed == nil or offline
	if unsure then askRoster() end
	if type(GetGuildInfo) ~= "function" then return false, unsure end
	local u = groupUnit(k)
	if not u then return false, unsure end
	local okM, myGuild, _, _, myRealm = pcall(GetGuildInfo, "player")
	local okT, theirGuild, _, _, theirRealm = pcall(GetGuildInfo, u)
	myGuild, theirGuild = okM and str(myGuild), okT and str(theirGuild)
	if not (myGuild and theirGuild) then return false, unsure end
	if myGuild ~= theirGuild then return false end
	return (str(myRealm) or "") == (str(theirRealm) or "")
end

-- (rider) Whether driver d's rides are on the house for us: the driver says so (D field 31) and is in our own
-- guild. Only words on the rider's screens: the driver's own check when it takes the ride decides. The guild
-- answer is kept 30 s per driver (screens ask on every paint).
-- (3.0.0) Said only of a driver on PROMISED or later. One before it asks its game once, as it takes the ride, and never asks for the
-- guild list: it may charge the fare after all. Theirs is shown as the ordinary fare; their yes then says that the ride is free.
local PROMISED = "3.0.0"
local guildSeen = {}
function W.GuildRideWith(d)
	if type(d) == "table" and type(d.raw) == "table" then d = d.raw end -- a screen's driver view (UI.Driver): its heard row
	if type(d) ~= "table" or not d.guildHouse or not d.key or not W.VerAtLeast(d.ver, PROMISED) then return false end
	local t = now()
	local kept = guildSeen[d.key]
	if kept and t - kept.at < 30 then return kept.yes end
	local yes = W.InMyGuild(d.name or d.key) == true
	guildSeen[d.key] = { at = t, yes = yes }
	return yes
end
W.On("PLAYER_GUILD_UPDATE", function() guildSeen = {} end)
W.On("GUILD_ROSTER_UPDATE", function() guildSeen = {} end)

-- Whether we hear anyone else on the channel (sent as D's field 14, for the whisper
-- fallback's rejoin check): "1" or "0".
local function chanFlag()
	local t = fb.chanOthersAt
	return (t ~= nil and now() - t < 180 and W.OnNetwork()) and "1" or "0"
end

-- The fields of every question this client sends (a whispered Q, the channel's and the community's copy, the guild and
-- group route, the ring check): 1 the channel flag (first; nil: chanFlag(), "" on the channel itself), 2 "0" for a hidden
-- Pioneer emblem, 3 "1" for the VIG flag, 4 to 6 EMPTY, 7 my version (2.6.5). Fields 4 to 6 stay empty on purpose: 2.6.4
-- reads field 5 as "a list question" (l, s, d) and field 6 as codes, so anything there would turn a plain question into a
-- list question on a 2.6.4 driver. No released version reads field 7 (2.5.3 reads 1 and 2, 2.6.3 1 to 3, 2.6.4 also 5 and
-- 6; the decoder has no field count); a 2.6.5 driver reads it as "this asker reads tables and needs no name lists".
-- Field 8 is a 2.6.5 cold ask's id (Net.ChannelSlots fills it); 9 (2.8.2) the realm claim (W.RealmClaimTag), only with a
-- version, field 8 then "" (a cold ask's id needs 4 letters or digits: an empty one is no cold ask). 11 (2.9.6) "1" asks a
-- driver for the proof of their VIG mark (Net.Vig adds it).
function qArgs(first)
	if first == nil then first = chanFlag() end
	local vig = W.VigFlag and W.VigFlag() -- 2.6.3: field 3 "1" (cosmetic VIG flag)
	local ver = type(W.VERSION) == "string" and W.Clean(W.VERSION, 12) or ""
	if ver == "" then -- (no version to say: the question as 2.6.4 sent it)
		if vig then return { first, "", vig } end
		return { first }
	end
	local claim = W.RealmClaimTag and W.RealmClaimTag()
	if claim then return { first, "", vig or "", "", "", "", ver, "", claim } end
	return { first, "", vig or "", "", "", "", ver }
end

function W.CleanRealm(r)
	r = str(r)
	if not r then return "" end
	r = r:gsub("[^%w ]", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	return r:sub(1, 32)
end

-- The community channel just became usable: ask the drivers there, and beacon there.

-- (2.9.9) Whether a driver's row tells of a ride on the way: riders ahead (field 28, sent while open and taking the next
-- rider) beyond those who only wait in the queue (field 13). It is that driver's DR.Busy, as the others can read it.
function Mod.Riding(d)
	return d.state == "open" and (tonumber(d.ahead) or 0) > (tonumber(d.queue) or 0)
end

---------------------------------------------------------------------------
-- Being a driver: the whisper fallback (riders who can't hear us on the channel)
---------------------------------------------------------------------------

local fallbackWaiting = TransportMod.answersWaiting -- (2.6.5: a waiting K, which goes last, no longer holds an answer back)

NETK.RIDER_KEEP = 330   -- a rider who whispered us a Q is told when we open or close for this long (5.5 min: riders ask a quiet driver every 5 min)
NETK.PUSH_MAX = 600     -- memory cap of fb.riders (oldest go first)
NETK.BOOKED_FOR = 600   -- a rider who booked with us gets no answers or notices for this long

-- Our beacon by addon whisper to one rider. Returns whether it was queued. asked: she asked for it herself (2.6.6:
-- Net.Transport askedAgain).
local function whisperBeacon(addr, b, asked) return false end

-- Whether a rider has a ride with us: they asked us for a ride (R) or their ride with us ended
-- paid/done in the last 10 min (fb.booked), or we accepted their request.
local function hasRide(key)
	local at = fb.booked[key]
	if at and now() - at < NETK.BOOKED_FOR then return true end
	fb.booked[key] = nil
	return false
end

-- Whether a rider has booked already: a ride with us, or they are in our group.
local function booked(key)
	return hasRide(key) or W.InGroupWith(key)
end
W.RiderBooked = booked

-- Booked, unless that ride ended before this question: whether a rider who asked us gets no answer and no pushes
-- (the list questions use this too). asked: when the question arrived; without it, the rider's last whispered Q. Not the group
-- check: a rider with a ride under way never sends a Q (W.WhisperRound), so a group member who asks is not riding
-- with us (a player's own second account, grouped on another layer) and is answered like any rider.
local function askerBooked(key, asked)
	-- 2.6.5: a ride with us that ended (paid/done) holds back pushes, not the answer to a question the rider asks after it
	-- ended: they look for a driver again (the 12 Dec steps: six questions in the 10 minutes after a ride, none answered)
	local ended = fb.ended and fb.ended[key]
	asked = asked or (fb.riders[key] and fb.riders[key].at)
	if ended and asked and fb.booked[key] == ended and asked > ended then
		return false
	end
	return hasRide(key)
end

local owed = {} -- [key] = { key, addr, at, repeats, turn }: riders we owe our beacon (or X); turn: a table question's fields

local function pruneRiders(t)
	local count = 0
	for key, r in pairs(fb.riders) do
		if t - r.at > NETK.RIDER_KEEP then
			fb.riders[key] = nil
		else
			count = count + 1
		end
	end
	if count > NETK.PUSH_MAX then
		local list = {}
		for _, r in pairs(fb.riders) do list[#list + 1] = r end
		table.sort(list, function(a, b)
			if a.at ~= b.at then return a.at < b.at end
			return a.key < b.key
		end)
		for i = 1, count - NETK.PUSH_MAX do
			fb.riders[list[i].key] = nil
		end
	end
end

-- Drains owed riders at the outbox's own pace, topping up to a watermark of 2 waiting whispers.
-- Order: repeat askers (untold) newest first, first-time askers (untold) newest first, already-told newest first; then, only
-- when no question waits for its answer, the open and close notices (r.notice) newest first.
local function drainOwed(base)
	if not next(owed) then return end
	local slots = 2 - fallbackWaiting()
	if slots <= 0 then return end
	local t, list = now(), {}
	for key, r in pairs(owed) do
		if t - r.at > NETK.RIDER_KEEP or askerBooked(key, r.at) then owed[key] = nil else list[#list + 1] = r end
	end
	table.sort(list, function(a, b) -- (newest first)
		if a.at ~= b.at then return a.at > b.at end
		return a.key < b.key
	end)
	for i = 1, math.min(slots, #list) do
		local r = list[i]
		TransportMod.askedAgain(r.addr, 0)
		if whisperKind(r.addr, "X") then
			owed[r.key] = nil
			fb.replyAt[r.key] = t
		elseif BaseMod.away(r.key, t) then
			owed[r.key] = nil -- (the name bounced: the send was held back, not the outbox full; the others go on)
		else
			break
		end
	end
end

-- Q by whisper: a rider who can't hear the channel asks us. Recorded in fb.riders (unless noPush
-- for guild/group) and owed our beacon if we are driving, drained at the outbox's pace. turn (2.6.5): the fields of a table
-- question (the list build's hook in Net.Inbox): she is owed my table instead (turnAnswer), never held back by the 15 s quiet.
-- holds (2.9.15): they say that they hold a row of mine, and it is another one by now (Net.Vig asked).
local function heardWhisperPing(addr, key, noPush, turn, holds)
	local t = now()
	if not noPush then fb.riders[key] = { key = key, addr = addr, at = t } end
	if askerBooked(key, t) then owed[key] = nil end
end

-- (3.0.3) A rider was told "closed" (Net.Requests): I am closed, paused, or summon somewhere else than they think. They still list me as
-- I was, so my last word never reached them, and the refusal alone leaves that row in every Wuber before 3.0.3: my X or my D as it is
-- goes with it, from the queue of the notices below. And they are one of those who hear when I open again: a "closed" still waiting in
-- the outbox by then would be the last word they had of me.
function Mod.sayClosed(addr, key)
	local t = now()
	fb.riders[key] = { key = key, addr = addr, at = t }
	owed[key] = owed[key] or { key = key, addr = addr, at = t }
end

local function tickBeacon()
	if W.RINGS_ON then W.Mod("Net.RingList").tick() end -- rings
	if W.RINGS_ON then W.Mod("Net.RingRider").tick() end -- rings
	pruneRiders(now())
	drainOwed()
end

local function heardPing(viaComm, chanName, localID)
	-- (2.6.5, faction first) a Q heard on WuberNet is a 2.6.4 rider's: answered there by the bridge (Net.ChannelSlots), the
	-- old way, never on her LIVE
	local CS = not viaComm and W.Mod("Net.ChannelSlots")
	if CS and CS.bridgeAnswer and CS.bridgeAnswer(chanName, localID) then return end
	if viaComm then
		-- a Q over the community: answered there alone, with the same quiet time
		comm.lastQHeard = now()
		return
	end
	lastQHeard = now()
	return
end

BaseMod.onJoined = function()
	if fb.pingLost then lastPing, fb.pingLost = -1000, nil end -- (a refused join: the question before it was lost)
	channelPing() -- just arrived: ask the drivers where they are
	-- (2.6.5: a rider's channel Q is held; a rider who lists nobody sends her cold ask instead, Net.ChannelSlots)
	local slots = W.Mod("Net.ChannelSlots")
	if slots and slots.coldAsk then W.Safe("cold ask", slots.coldAsk, true) end
end

-- for the Net modules that load after this one (REFACTOR-MAP section 2)
Mod.qArgs = qArgs
Mod.chanFlag, Mod.driverTTL, Mod.heardBeacon, Mod.heardPing, Mod.heardWhisperPing = chanFlag, driverTTL, heardBeacon, heardPing, heardWhisperPing
Mod.tickBeacon, Mod.whisperBeacon = tickBeacon, whisperBeacon
-- 2.9.0 GLOW UP: the bars-to-tier sum for both sides (0..4); "X" or 10 = SUPERNOVA
function W.GlowTier(bars)
	if bars == "X" then return 4 end
	bars = tonumber(bars) or 0
	local tiers = W.GLOW and W.GLOW.TIERS or { 1, 3, 6, 10 }
	for i = #tiers, 1, -1 do
		if bars >= tiers[i] then return i end
	end
	return 0
end

