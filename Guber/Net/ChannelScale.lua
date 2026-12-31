if select(2, ...).OFF then return end -- Module: Net.ChannelScale
-- Purpose: What a driver's D says and does on the LIVE channel, every name of the walk (2.6.5, the network spec of
--   13 Dec 2026: B3, B4, B6's row life, B7, B12). Every member hears every message, so the traffic of a world stays bounded
--   whatever the number of drivers:
--   * B3: "still here" (her unchanged D) every K.EVERY s, moved by up to K.JITTER; a change goes at once (changes close
--     together go as one: the beacon's own NETK.BEACON_GAP); her X (closed) is never held.
--   * B7, the governor: she counts the drivers' rows (D and X, K.PER_SENDER of one player at most, so no one account can
--     hold the others' rows off the name) she heard on LIVE in the last K.RATE_WINDOW s (her own echo too) and the
--     drivers she heard on our channels in the last K.DRIVERS_WINDOW s. Her first D after opening or joining is never
--     held. From K.T a minute her "still here" waits
--     K.STILL_WAIT..2 x K.STILL_WAIT s and a change K.DEFER_MIN..K.DEFER_MAX s, then is looked at again; only the newest
--     D ever goes (the beacon's own wait). Below K.T a D goes with the chance (K.T - rate) x K.SHARE / drivers heard (1
--     while that is 1 or more, so a small world is never held): every driver hears the same count at the same moment, and
--     without it hundreds of waiting drivers would all go in the second the count dips under K.T. Each wait in a row
--     doubles, up to K.WAIT_MAX (the drivers that wait are not heard, so their number is not known: the doubling keeps
--     the ones looking again in any second few). Nothing about it goes on the wire.
--   * B4: faction first, her LIVE is never WuberNet; on WuberNet, where the bridge (Net.ChannelSlots) holds it, none of
--     this applies: she speaks there as 2.6.4 did (a D every NETK.BEACON_EVERY s, a channel question answered the old
--     way), because old clients drop a driver 150 s after her last D.
--   * B12: her D carries the place of her LIVE name in the walk (field 27, a number; empty when she is on no channel or
--     paused). A D heard by whisper names that place for Net.ChannelSlots (a D heard on a channel names that channel).
--   * B7 v4, the floor: a driver whose last D on LIVE went her own figure ago or more (K.FLOOR_MIN..K.FLOOR_MAX s, drawn
--     once a shift) sends her "still here" at a next look, as long as she hears under K.FLOOR_HARD a minute there; past
--     her figure she looks again every K.FLOOR_LOOK s (moved by half), her chance doubling every K.FLOOR_DOUBLE s, so the
--     ones longest past it go first and a busy world's waiting drivers never all go in one second.
--   * B7 v3, a lone change (no other change of hers in K.LONE_GAP s, after her first D on LIVE): goes within K.LONE_MAX s
--     while she hears under K.LONE_HARD a minute: she looks every K.LONE_LOOK s (moved by half) with the chance K.LONE_P,
--     doubling every K.LONE_DOUBLE s, divided by (1 + changes heard on LIVE in the last K.CHG_WINDOW s) squared, so 300
--     drivers changing in the same seconds spread out (the listener tells a change from a "still here" by the D's own
--     fields, nothing on the wire). After K.LONE_MAX s, or a further change, as built.
--   * B6: a row last heard on a name of the walk lives K.TTL s (Mod.lives); on WuberNet today's 150 s rule; v2: once
--     this client has left that name, K.AFTER_LEAVE s more at most. An X, a bounce of a whisper to her (the existing code
--     drops the row) or her own newer word end it at once.
--   * Both names (2.9.11). One name does not carry everybody: some clients hear nothing on the first name, whatever the reason,
--     and drivers and riders of the same world end up on two. A driver who speaks on the lower one holds the next one too
--     (Net.ChannelSlots NEXT) and hears both, so that driver joins them, with no channel, and so no seat, more than before:
--     - says it on both: while a driver lives on the second name (heard speaking there in the last K.THERE_KEEP s, for
--       K.THERE_SURE s at least) or a rider does (asked there in the last K.ASKED_KEEP s and not on the first name in the
--       K.ASKED_LIVE s before, as one who looks everywhere), my D goes there as well, just before the one on LIVE when the one
--       before that has come back to me, else once this one has (a driver in trouble there sends nothing more than before),
--       and my X.
--       In a world on one name nobody does, and nothing is sent. The second name's own drivers come first: a copy goes only
--       while they would still send at once after it, by their own rule above ((K.T - rate) x K.SHARE / drivers heard there is
--       over 1; over K.THERE_STILL for a "still here"). In a crowd few of us speak there, and pass the others on (below). A
--       copy that waited goes alone; my next D on LIVE is due after it while a 2.9.9 or 2.9.10 driver is there, who takes the
--       name they heard me on last for the one I speak on (BeaconsMod.dSoon; under the rules above, as any "still here").
--     - passes it on: D field 35 names up to K.PASS_ROWS drivers I hear on my one name and nobody hears on the other, as far
--       as the 250 bytes reach: news first (a driver opened, closed, or changed price, place or state), then whoever was named
--       there longest ago. News brings my next D forward: each driver waits a time of their own, longer the more drivers are
--       about (K.PASS_MIN, K.PASS_EACH), and whoever hears it passed on meanwhile says nothing. Only what I heard from the
--       driver myself, never what was passed on to me. What a rider makes of it is the ring layer's (its passed).
-- API: none
-- Internals: K, Mod.second, Mod.passField, Mod.passRead, Mod.hasNews, Mod.heardOn, Mod.noteThere, Mod.shift, Mod.decide and
--   Mod.hold (pure, for the scale test), Mod.rate, Mod.changes, Mod.drivers, Mod.noteHeard, Mod.noteChange, Mod.active,
--   Mod.lives, Mod.echoed, Mod.heardThere (UI.Driver.Reach), Mod.status, Mod.reset; hook slots on Net.Beacons: scaleHold, scaleEvery, scaleWire, scaleHeard, scaleNews,
--   scaleThere, scaleClosed, scalePass, scaleRead
-- Uses: Core.Base, Net.Base, Net.Beacons, Net.ChannelSlots
-- Later: the ring layer's expiry pass (lives), its packed row and its passed, Net.ChannelSlots (noteHeard, noteThere, echoed),
--   Net.Channels (copyTo, echoedSince), Net.Transport (W.SendChannelOn)
-- Events: none
-- Standalone: no
-- Test: tests/net/channel_scale_265_test.lua, tests/net/both_names_2911_test.lua
-- From: new (2.6.5 channel power)
--
local _, W = ...
local Mod = W.Module("Net.ChannelScale", { "Core.Base", "Net.Base", "Net.Beacons", "Net.ChannelSlots" })

local K = {
	T = 20,              -- messages a minute heard on LIVE from which "still here" and changes wait
	EVERY = 300,         -- s between two "still here" (the walk's names)
	JITTER = 0.1,        -- ... moved by up to a tenth
	DEFER_MIN = 2,       -- s a held change waits ...
	DEFER_MAX = 15,      -- ... up to this
	STILL_WAIT = 30,     -- s a held "still here" waits at least (plus up to the same again)
	RATE_WINDOW = 60,    -- s of LIVE traffic counted
	PER_SENDER = 2,      -- messages of one player counted in that window at most
	DRIVERS_WINDOW = 1800, -- s a driver heard on our channels counts
	SHARE = 3,           -- below K.T: the go chance is (K.T - rate) x SHARE / drivers heard
	WAIT_MAX = 900,      -- s: each wait in a row doubles up to this
	TTL = 660,           -- s a row last heard on a channel lives (the walk's names)
	AFTER_LEAVE = 150,   -- s it lives at most once this client has left the name it was heard on
	FLOOR_MIN = 480,     -- s: her floor (drawn once a shift between these two): after her last D on LIVE this long ...
	FLOOR_MAX = 540,     -- (v4: 560 and 24 left the 200 + 20 test 5 s of room)
	FLOOR_HARD = 27,     -- ... her "still here" goes while she hears under this many a minute there
	FLOOR_LOOK = 4,      -- s (moved by half either way) between two looks of a driver past her floor
	FLOOR_DOUBLE = 10,   -- s past the floor in which her go chance doubles
	LONE_GAP = 120,      -- s: a change with no other change of hers this long before it is a lone change ...
	LONE_HARD = 28,      -- ... it goes while she hears under this many a minute (the spec's 30 less 2 in flight) ...
	LONE_MAX = 15,       -- ... within this many seconds of the change
	LONE_P = 0.15,       -- the lone change's go chance at a look, ...
	LONE_DOUBLE = 3,     -- ... doubling every this many seconds after the first 2 ...
	LONE_LOOK = 1,       -- s (moved by half either way) between its looks
	CHG_WINDOW = 30,     -- s: changes heard on LIVE this recently divide the lone chance (squared; v4: 30, not 10: with
	                     -- 10, 300 drivers' changes held at 27 a minute all went in one second once the window emptied)
	-- Both names (2.9.11)
	THERE_KEEP = 660,    -- s after the last D of a driver who speaks on my second name in which mine goes there too (a row's life, K.TTL)
	THERE_SURE = 60,     -- ... if they still speak there this many s later: one lost echo takes a driver there for half a minute (Net.Channels)
	TIDY = 60,           -- s between two looks through the riders who asked on my first name
	ASKED_KEEP = 330,    -- ... and s after a rider's question there ...
	ASKED_LIVE = 660,    -- ... who has not asked on LIVE in the s before (a rider asks on their own name first, then on others)
	THERE_SAME = 20,     -- s a driver's D on one name may lag behind the one on the other and still say the same
	THERE_STILL = 2,     -- the copy of a "still here" leaves this much room there: (K.T - rate) x K.SHARE / drivers there
	THERE_MAX = 60,      -- s: a copy's waits double up to this
	THERE_FIRST = 20,    -- s in which the first copies are spread, when a second name comes into use
	PASS_ROWS = 5,       -- drivers named in one D at most
	PASS_FRESH = 330,    -- s since a driver was heard on my one name in which they are passed on (they speak every K.EVERY s)
	PASS_AGAIN = 45,     -- s before a driver with no news is named again on the same name, by anybody (a rider keeps a row 150 s)
	PASS_MIN = 3,        -- s news waits at least before my D is brought forward for it ...
	PASS_EACH = 1.2,     -- ... and up to this many s more for every driver who could pass it on ...
	PASS_MOST = 45,      -- ... up to this
	PASS_T = 8,          -- messages a minute on LIVE from which no D of mine is brought forward: the news rides on one that goes anyway
	PASS_GAP = 30,       -- s between two D of mine that go for others' news alone
	NEWS_KEEP = 90,      -- s news is news
}
Mod.K = K

local BaseMod = W.Mod("Net.Base")
local BeaconsMod = W.Mod("Net.Beacons")
local SlotsMod = W.Mod("Net.ChannelSlots")

-- heard: times of LIVE messages; from: key -> the times of hers counted there; drivers: key -> last heard; sigs: key -> her last D's fields that make a change;
-- changes: times of changes heard on LIVE; floorFig: this shift's floor; change: { at, lone } her change waiting to go;
-- changeAt: when her last change began

---------------------------------------------------------------------------
-- The pure rule (the scale test plays thousands of drivers with it)
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- What this client heard
---------------------------------------------------------------------------

-- The fields of a D that make a change (Net.Beacons' own signature: place, map, price, service, state, team, seats, badge,
-- queue, unlisted, summoner, danger, pass, note, on call; never her position, number or place in the walk).

---------------------------------------------------------------------------
-- The hooks in Net.Beacons
---------------------------------------------------------------------------

-- heardBeacon: a D heard on a channel keeps when and where (its row's life); a D heard by whisper names its place.
BeaconsMod.scaleHeard = function(d, f, via)
	-- (a D over the Wuber community is no walk channel's: Net.Inbox never tells the slots of it, so lastChan would be the
	-- name heard before; it names its place as a whisper does)
	if via == "CHANNEL" and not d.viaComm then
		local l = SlotsMod.lastChan and SlotsMod.lastChan()
		local i = l and SlotsMod.placeOf and SlotsMod.placeOf(l)
		d.chanAt, d.chanPlace, d.chanName = d.heard, i, l
		-- (2.9.9, Net.Beacons RidesHere: each name with when, and whether that D told of a ride on the way)
		if l then
			d.chanOn = d.chanOn or {}
			d.chanOn[l] = { at = d.heard, rides = BeaconsMod.Riding(d) }
		end
		-- (2.9.11: the place they name themselves: a D on their second name is a copy, they speak on the other one)
		local own = (f[27] or ""):match("^%d%d?%d?$")
		if i then d.speaksOn = own and tonumber(own) or i end
		if l and i then W.Safe("both names", Mod.bothHeard, d, f, l) end
		return
	end
	local i = (f[27] or ""):match("^%d+$") and tonumber(f[27]) or nil
	if SlotsMod.on and SlotsMod.on() then d.speaksOn = i or false end -- (2.9.9: false: on none, their own words do not come back)
	-- (a whispered D names a place only from a driver this client asked this session: a stranger's unasked D, three of
	-- them saying the same empty name, must not outvote her own drivers)
	-- (the community's D comes here too and is not held to that)
	local fb = BaseMod.fb
	if via == "WHISPER" and (type(fb) ~= "table" or type(fb.qAt) ~= "table" or not fb.qAt[d.key]) then return end
	if i and SlotsMod.noteNamed then SlotsMod.noteNamed(d.key, i) end
end

-- The ring layer's expiry pass: a row last heard on a name of the walk lives K.TTL s since then (false: today's rule).
function Mod.lives(d, t)
	if type(d) ~= "table" or not d.chanAt or not d.chanPlace then return false end -- (WuberNet: no place, today's rule)
	if not (SlotsMod.on and SlotsMod.on()) then return false end
	if t - d.chanAt > K.TTL then return false end
	-- (v2: once this client has left the name the row was heard on, K.AFTER_LEAVE s more at most; 2.9.11: a driver heard on
	-- two names of mine goes by the one I am still in)
	local gone
	for n, e in pairs(d.chanOn or (d.chanName and { [d.chanName] = { at = d.chanAt } }) or {}) do
		local left = t - e.at <= K.TTL and SlotsMod.leftAt and SlotsMod.leftAt(n)
		if left and left >= e.at then gone = math.max(gone or left, left) elseif t - e.at <= K.TTL then return true end
	end
	if gone then return t - gone <= K.AFTER_LEAVE end
	return true
end

---------------------------------------------------------------------------
-- Both names (2.9.11; the rules are in the header)
---------------------------------------------------------------------------

-- O.asked: [lower name] = when a rider who lives there last asked there;
-- O.askedLive: [rider key] = when they last asked on LIVE;
-- O.heard: [lower name] = { times of D, X and my own copies there }; O.who: [name] = { driver key -> when last heard there };
-- O.saidAt: when my last copy was handed over, on O.saidOn;
-- O.owed: a change of mine that is not on the second name yet; O.tries: waits in a row; O.told: [name] = { driver key -> when
-- anybody, I too, last named that driver there }; O.news: [name] = { driver key -> { at, gone } }: not said there yet;
-- O.had: [name] = { driver key -> what that driver last said there }; O.since: when I began to listen;
-- O.read: the driver whose D on LIVE passes somebody on, until that driver is on my list (a rider's);
-- O.lives: [name] = { driver key -> since when I know that they speak there }
-- (a shift's; the counts copies, passed and early are the session's)
local O = {}

local function lower(s) return type(s) == "string" and s:lower() or nil end
local function LIVE() return lower(W.CHANNEL) or "" end

-- D field 35 read: rows as the packed row gives them ({ name, key, state, price, age, mark, place }); nothing in it is trusted.
function Mod.passRead(text)
	local RL, out = nil, {}
	if W.RINGS_ON then RL = W.Mod("Net.RingList") end -- rings
	if not (RL and RL.unpackRow and RL.placeRead) or type(text) ~= "string" or #text > 200 then return out end
	for seg in text:gmatch("[^;]+") do
		if #out >= K.PASS_ROWS then break end
		local packed, place = seg:match("^([^@]+)@(.*)$")
		local row = packed and RL.unpackRow(packed)
		place = row and RL.placeRead(place)
		if row and place then row.place, row.index = place, nil out[#out + 1] = row end
	end
	return out
end

-- A D heard on a channel (scaleHeard): what it says is news on my other name, and whom it names has been named there.
local function bothHeard(d, f, l)
	O.read = f[35] and f[35] ~= "" and l == LIVE() and d.key or nil
end
Mod.bothHeard = bothHeard

-- (hook, Net.Beacons heardBeacon: the D's driver is on the list now) A rider reads whom that driver passes on.
BeaconsMod.scaleRead = function(d, f)
	local mine, passed = O.read == d.key, nil
	O.read = nil
	if W.RINGS_ON then passed = W.Mod("Net.RingTurn").passed end -- rings
	if mine and passed then passed(d.key, Mod.passRead(f[35])) end
end

