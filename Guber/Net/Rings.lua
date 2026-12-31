if select(2, ...).OFF then return end -- Module: Net.Rings
-- Purpose: Ring upkeep with today's messages. Open drivers at one place keep each other's state first-hand: each driver
--   tells her ring herself (her own D when she opens or changes, her own X when she closes, by whisper), asks ONE
--   ring member a plain Q every 20 seconds, and drops a member only on her own X, on her own whisper bouncing, or after
--   a whole check cycle of silence. Also the names in a K (first-hand only). Part of the rings build: all of it sits
--   behind W.RINGS_ON (Core.Base, off) and does nothing at load but define functions and its constants table.
-- API: Mod.on, Mod.tick, Mod.ttl, Mod.expire, Mod.bounced, Mod.hasRide, Mod.names, Mod.members, Mod.isMember, Mod.place, Mod.size,
--   Mod.firstHand, Mod.stats, Mod.K
-- Internals: K (the constants table), S (the state), order, rows, compute, step, send, qArgs, dArgs, doCheck, closeAll
-- Uses: Core.Base (looked up when called: Net.Base, Net.Beacons, Net.Discovery, Net.Transport, Net.RingBudget)
-- Later: Net.RingList (Mod.members, Mod.place, Mod.firstHand: the rows of a list), Net.RingRider
-- Events: none (the 1 s tick of Net.Beacons drives it; no timer of its own)
-- Standalone: no
-- Test: tests/net/rings_upkeep_test.lua, tests/net/rings_names_test.lua
-- From: new in Wuber 2.6.4
--
-- The hook rule (the one way an existing file may reach this build): a hook is exactly ONE line,
--     if W.RINGS_ON then <one call or statement> end -- rings
--   Nothing else in an existing file changes. The hooks of this part, and why each is where it is:
--   1. Net.Beacons tickBeacon, after the beacon of this second is known:  Mod.tick(b, signature, beaconArgs).
--      One hook is the whole upkeep: it says whether this client is an open driver (b, or nil), hands over the
--      two local helpers Rings must not copy (signature: the notion of "my beacon changed" that tickPush uses;
--      beaconArgs: the fields of a D), and gives the module its once-a-second clock, so it needs no timer of its own.
--   2. Net.Beacons W.ExpireDrivers, first line:  return Mod.expire(). The expiry rule is written inline twice in that
--      function, so no one-line hook can change it from outside; the whole pass is handed over instead. Mod.expire asks
--      Mod.ttl(d) first (a number: that row lives that many seconds since it was last heard; nil: today's rule, which the
--      module carries as a copy that a test pins to the addon's own).
--   3. Net.Rides, the "No player named" handler (the one that marks a player offline):  Mod.bounced(key, mine). My own
--      whisper to her bounced: she is gone, seen with my own eyes. The row itself is dropped by the existing code.
--   4. Net.Discovery gossipNames, first line:  return Mod.names(except). The names of a K come from first-hand word only.
--   No hook is needed in Net.Inbox: a D or an X from the driver herself is handled by the existing code, and the
--   module reads the result (W.drivers) at its next tick. The Q of the check carries the fields every whispered Q carries
--   (2.6.5: one builder for all of them, Net.Beacons qArgs, which qArgs here calls; a test pins that a check is byte for
--   byte an ordinary whispered Q).
--
-- The rules as built (the rings design, with today's messages only: D, X, Q, K):
--   1. Who is in my ring: only while I have a beacon. The candidates are the drivers I hold first-hand (a row of
--      W.drivers or of the hidden ones: only a driver's own D makes a row), and a member is a candidate whose version is
--      at least K.MIN_VER. Fewer than K.RING_MAX members known: the ring is all of them ("everybody"). Otherwise the
--      ring is the members at MY place (W.SamePlace on the dest, the rule the rest of the code uses), at most K.RING_MAX.
--      A place with more than K.RING_MAX keeps the ones that sort first by the pair hash (order): a hash of the two
--      names that both sides compute alike. The proper split of a big place into several rings is a later part.
--      A driver of an older version is never a member, but she is told too when she is at my place (every version takes a D
--      and an X by whisper from the driver herself); she counts inside the same K.RING_MAX targets, members first.
--   2. I tell my targets myself: my D when I open, when the signature of my beacon changes, and once to a target who joins
--      later; my X when I close. Through Net.RingBudget.offer (classes push and close). At most one round per
--      NETK.BEACON_GAP. The first minute's allowance is asked for with RingBudget.opened() when I open.
--   3. Every K.CHECK_EVERY seconds (K.CHECK_FAST above K.FAST_ABOVE members), each interval stretched or shrunk by up
--      to K.JITTER, ONE Q to ONE member, the one with the oldest word or check (the longest not heard first-hand, in turns). It books itself like an
--      ordinary whispered Q (fb.qAt, fb.qSent and the per-minute cap), so neither the check nor the ordinary round asks
--      the same driver again inside today's gap (NETK.Q_GAP).
--   4. A member leaves my ring and my list when she says X, when my whisper to her bounced, or when nothing first-hand came
--      from her for K.SILENT_CYCLES (2) worst-case check cycles: the longer of K.SILENT_MIN and
--      K.SILENT_CYCLES x size x interval x (1 + K.JITTER). One worst cycle is the longest a live member can wait for her
--      next check (every interval is stretched by up to a fifth); the second is the margin for one check that was lost.
--      Nobody else's word changes a row. A member who moves or changes version falls back to today's rules.
--   5. Who hears first: today's push tells every rider in fb.riders (a Q within NETK.RIDER_KEEP) my D of a change and my X of a
--      close, newest first at the outbox's own pace (the 30-a-minute budget), so with many riders it can take minutes. A ring
--      member must hear a change first, because everybody else learns it from her. So the ring tells every target at once (a change
--      in the same tick, ahead of today's push) and takes her off fb.riders while the offer is on its way: today's push then has nobody
--      to tell twice. The row goes back (with its own time) a tick after the offer left, at once if she stops being a target or
--      leaves my record of her, and if the offer is lost (the budget tells each offer's maker what became of it: refused by the
--      outbox, cancelled, dropped) it goes back and the ring offers again; a refused offer leaves her on the list from the start.
--      A bounce of mine drops her taken row (she is not put back). A rider with a ride is held back by today's push and is
--      held back here (Mod.hasRide, a copy of that test; a
--      member of my group is NOT held back there, so not here). A target who joins later and was answered or pushed with this
--      signature (fb.replyAt, kept in S.told) is not told again.
--   6. The names of a K: an open driver passes on her ring members at her place heard first-hand inside the window, freshest first; any
--      other client passes the drivers it heard first-hand in the last K.NAMES_FRESH seconds. Never hearsay, never the
--      "seen in the last 24 hours" tail.
-- A line that is not here on purpose: nothing is printed, shown or saved.

local _, W = ...
local Mod = W.Module("Net.Rings", { "Core.Base" })

-- The one table of tunable numbers of this module.
local K = {
	MIN_VER = "2.6.4",   -- the first release that turns the switch on (the maintainer's number to set)
	RING_MAX = 64,       -- the most targets of one round, and the most members of a ring (2.6.5: 64, was 40; measured at 30, 48 and 60 drivers)
	CHECK_EVERY = 60,    -- seconds between two checks (one Q to one member; 2.6.5: was 20, each check costs her an answer)
	CHECK_FAST = 30,     -- ... in a ring of more than FAST_ABOVE members (2.6.5: was 10)
	FAST_ABOVE = 30,
	JITTER = 0.2,        -- each interval is stretched or shrunk by up to this fraction
	SILENT_MIN = 150,    -- a member silent for the longer of this and SILENT_CYCLES worst-case check cycles is gone
	SILENT_CYCLES = 2,   -- one cycle is the longest wait for her next check (size x interval x (1 + JITTER)), one for a lost check
	TAKEN_MAX = 600,     -- a row taken off today's push list whose offer was never answered by the budget goes back after this long
	TABLES_VER = "2.6.5", -- (2.9.18) from this version on players read tables (Mod.namesKnown)
	NAMES_FRESH = 150,   -- a rider's K names only drivers heard first-hand this recently
}
Mod.K = K

-- True only when this build carries the rings switch and it is on. The one question every ring hook asks.
function Mod.on()
	return W.RINGS_ON == true
end

local function base() return W.Mod("Net.Base") end

---------------------------------------------------------------------------
-- Who is in my ring
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Sending (through the outbox budget; direct only while the budget is not there)
---------------------------------------------------------------------------

-- The fields of a whispered Q: the one builder every question of the addon uses (Net.Beacons qArgs: fields 1 to 3, 4 to 6
-- empty, 7 the version), so a check stays byte for byte an ordinary question.
local function qArgs()
	return W.Mod("Net.Beacons").qArgs()
end
Mod.qArgs = qArgs

---------------------------------------------------------------------------
-- The upkeep
---------------------------------------------------------------------------

-- Today's push tells every rider in fb.riders my D of a change (and my X) at its own pace, newest first. A ring member must hear
-- it first, so the ring tells her at once and takes her off that list: the push then has nobody to tell twice. A rider whom
-- today's push holds back (a ride with me) is held back here too. Returns whether the ring may tell her.

-- Her row goes back on today's push list (with its own time), unless she has asked again meanwhile, it has aged out, or her
-- whisper bounced (the list is for people who can be reached).

-- The offer of my D or X to a target. If she is on today's push list, she is taken off it while my offer is on its way (the
-- push then has nobody to tell twice) and put back by restoreTaken; if the offer is refused she stays on it.

-- Every tick: the rows taken off today's push list go back once my offer has left (today's push of that change has run by
-- then, so it will not tell her twice, and her later news is today's push's again), or at once when she is no longer in what
-- I told (she left my targets, or my record of her), or when the offer was lost: the budget said "refused", "cancelled" or
-- "dropped" for exactly this offer. A lost D is offered again by the round.

-- One Q to the member longest without a word or a check, who has not been asked inside today's gap. True when it went.

-- I closed: my X to everybody who holds my D.

-- fb.replyAt (when today's push or answer last told her) is forgotten after a minute; what it says about my targets is kept here.

-- Hook 1 (Net.Beacons tickBeacon, every second): b is my beacon or nil; signature and beaconArgs are Net.Beacons' own.

-- (2.9.18, Net.Discovery maybeGossip) Whether names (K) would tell key nothing: a player of 2.6.5 or newer reads the drivers on
-- the channel and in tables. That is an open driver whose own last D says that they hear others on the channel (field 14), and,
-- while I am an open driver myself, whoever asks me and says so (field 1).
function Mod.namesKnown(key, kind, f)
	local B, ver, hears = W.Mod("Net.Beacons"), nil, nil
	if kind == "Q" then
		return false
	else
		local d, last = W.drivers[key], base().fb.lastBeacon[key]
		if not d or d.told or not last then return false end
		ver, hears = d.ver, last.hears
	end
	return hears == "1" and type(ver) == "string" and W.VerAtLeast(W.Clean(ver, 12), K.TABLES_VER) == true
end

-- Hook 2 (Net.Beacons W.ExpireDrivers, first line): the whole expiry pass is done here, so the ring's say over a member's row
-- comes first and today's rule decides for everybody else. The rule below is a COPY of the two inline conditions of
-- W.ExpireDrivers (the listed drivers and the kept-aside ones); a test pins it to the addon's own on a grid of rows.
local function lives(d, t, NETK)
	local ttl = nil
	if ttl == nil then ttl = W.Mod("Net.RingRider").ttl(d) end -- (a told row's life is the rider's: 0 when nobody tracks it)
	if ttl then return t - (d.heard or 0) <= ttl end
	local scale = W.Mod("Net.ChannelScale") -- (2.6.5: a row last heard on a name of the walk lives 11 minutes)
	if scale.lives and scale.lives(d, t) then return true end
	return not (t - (d.heard or 0) > NETK.DRIVER_TTL and (d.whisperAt == nil or t - d.whisperAt > NETK.DRIVER_TTL_WHISPER))
end

-- (2.9.20, Net.Discovery keepAlive) Whether this row is gone at time t when nothing more is heard of the driver until then.
function Mod.lapsed(d, t) return not lives(d, t, base().NETK) end

function Mod.expire()
	local B = base()
	local t, NETK, gone = B.now(), B.NETK, false
	local keepFar = W.Mod("Net.RingTurn").keepFar -- (2.9.20)
	for key, d in pairs(W.drivers) do
		if not lives(d, t, NETK) and not (keepFar and keepFar(d, t)) then
			W.drivers[key] = nil
			gone = true
		end
	end
	for key, d in pairs(W.hiddenDrivers) do
		if not lives(d, t, NETK) then W.hiddenDrivers[key] = nil end
	end
	if gone then W.Fire("DRIVERS") end
	return gone
end

-- Hook 3 (Net.Rides, "No player named"): the game said our whisper to her bounced. The existing code drops her row.
function Mod.bounced(key, mine) end

---------------------------------------------------------------------------
-- What others may ask
---------------------------------------------------------------------------

-- The rows of my ring members: { key, name, addr, place, state, price, at (her last first-hand word), ver }.

-- My ring's place, or nil when the ring is "everybody" (or I am not an open driver).

-- Hook 4 (Net.Discovery gossipNames): the names of a K, first-hand only, freshest first, as many as the K allows.
function Mod.names(except)
	local B, D = base(), W.Mod("Net.Discovery")
	local t, me, rs = B.now(), B.myKey(), type(W.RulesetSure) == "function" and W.RulesetSure() or nil -- (never a guess)
	if rs == "" then rs = nil end
	local NETK = B.NETK
	local list = {}
	local function add(key, name, at, drs)
		if key ~= except and key ~= me and not W.IsHidden(key) and D.goodName(name)
			and not (rs and drs and drs ~= "" and drs ~= rs) then
			list[#list + 1] = { key = key, name = D.goodName(name), at = at }
		end
	end
	for key, e in pairs(B.fb.direct) do -- the list must not grow all session (the hook skips the prune in gossipNames)
		if t - e.at > NETK.GOSSIP_FRESH then B.fb.direct[key] = nil end
	end
	for key, e in pairs(B.fb.direct) do
			if t - e.at <= K.NAMES_FRESH then add(key, e.name, e.at, e.ruleset) end
		end
	table.sort(list, function(a, c)
		if a.at ~= c.at then return a.at > c.at end
		return a.key < c.key
	end)
	local names, size = {}, #W.Encode("K")
	for _, e in ipairs(list) do
		if #names >= NETK.GOSSIP_NAMES or size + 1 + #e.name > NETK.MAX_BYTES then break end
		names[#names + 1] = e.name
		size = size + 1 + #e.name
	end
	return names
end
