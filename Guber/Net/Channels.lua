if select(2, ...).OFF then return end -- Module: Net.Channels
-- Purpose: The small hidden channel's name walk (2.6.5; the network spec of 13 Dec 2026, v4: rules B2, B5, B8, B9, B14,
--   B15, A12). Every world (region and realm type, or the realm name when the ruleset is not known, and faction) has its
--   own walk, learned live by every client; nothing found in one world is used in another. Faction first (the maintainer's
--   question of 13 Dec 2026, Claude's pick): every name of the walk is the faction's own, place 1 too; WuberNet (where
--   2.6.4 and older clients sit) is no place of a 2.6.5 walk. An open driver who heard a 2.6.4 client in the last 30
--   minutes holds it beside LIVE as the bridge (Net.ChannelSlots), in NEXT's slot; it is skipped by the ladder when it
--   refuses her or stays silent, never tested, dead or a strike. Unknown faction: no name at all. No central list:
--   Mod.Name(i, faction) is computed. Only an open driver tests her name and writes anything down (a rider never writes a
--   dead name, a strike, a skip or a pause). There is no saved place. LIVE is the name she speaks on: picked at a start
--   (a login, a new shift, channels back on) as the lowest usable name (neither dead nor skipped); after that it stays
--   where her own echo last put it until that name gives a sign, a look down moves it, or she starts again. No driver
--   ever goes anywhere on another driver's word (v4: no fast-forward by voices).
--   Skips (memory only, counted by kind): a name that failed her itself: a lock (a notice that a player did it: a
--   password, a ban, a kick, by the client's notice types in CHK.LOCK_NOTICES; the game's password dialog for a
--   name of ours; being put out of a name twice in CHK.OUT_TWICE s), a refused join, a silent name (it lets her in and
--   nothing comes back). The ladder: a name skipped again in the same session is skipped longer (CHK.SKIP: 30 min, 2 h,
--   8 h; the walk's first name always 30 min). More than CHK.SKIP_MAX names stepped over in one go (since her last own echo): no channel for CHK.SKIP[1] s.
--   Dead signs: a join that did not take with room in the list (counted) and no limit line in the last CHK.LIMIT_LINE s;
--   a send the game refuses; no echo of her own message within CHK.ECHO_WAIT s of a send the game took; finding herself
--   outside a name she did not leave. No sign counts within CHK.LOAD_QUIET s of a loading screen. Never read: the game's
--   disabled flag, the "not permitted in this channel" line. A sign never makes her leave: the name is in doubt; with a
--   free slot the control runs at once and steps on by itself: NEXT, then the names after it; a name that refuses the
--   join or gives a lock notice is skipped at once and the next one joined (CHK.JOIN_GAP s apart, nothing sent there); a
--   name that takes the join and gives no echo is left (at most CHK.SILENT_RUN in a row; skipped as silent only when a
--   later name echoes). She speaks on the first name her own message comes back on. The doubted name is tested in place
--   after 20, 40 and 80 s; one echo there ends the doubt. The verdict after the third failed test: no name echoed: an
--   outage (nothing dead or skipped, her channel D rests CHK.REST s and up to half as long again; after it the control asks
--   the names she heard others on again, then NEXT where she sits (retryNames; 2.9.6), and only then goes on from the name
--   after the last one it tried). The control passed: the last look (never within CHK.LOAD_QUIET s of a
--   loading screen): (3.0.0) while she hears others on the name (CHK.HEARS s) she is in it: one more D there, where she is, and no
--   leaving, which could cost her the place in a full name. Else she leaves the name and, once the game no
--   longer lists it (CHK.LEAVE_WAIT s at most), joins it again, and one test D goes on the name she speaks on; the look is
--   judged when that D comes back: the rejoin did not take (room, no lock told): refused: skipped; dead (a strike when
--   alive for her) only when the game's own refusal notice came for that join and CHK.DEAD_ON is set; it took: one more D, an echo ends the doubt, none: silent (skipped). The look down:
--   an open driver who speaks above a name usable for her tests one such (CHK.LOOK_BACK, then every CHK.LOOK_DOWN s; of
--   several the one tested longest ago, the lowest first; a silent one too, whatever is left of its skip) in NEXT's slot,
--   without leaving LIVE, and moves down only on her own echo there. One free
--   slot: the tests first, then the control on the next name alone. Dead names (CHK.DEAD_ON) are saved per world with the
--   server's time of death and never joined again (CHK.DEAD_LIFE, nil: for good; set: an older one is tried by a look down
--   only, never as a start). The walk has CHK.PLACES names. The pause: CHK.KILLS_MAX strikes in one world within
--   24 h: no Wuber channel in that world for CHK.PAUSE s from the third strike (server time), then channels resume by
--   themselves (whispers carry everything meanwhile). Own budget: at most CHK.PER_MIN channel messages in a rolling
--   minute on all her names; her X always goes, past the budget and a hold; B8's test sends have their own allowance
--   (CHK.TEST_MAX in CHK.TEST_WINDOW s), outside the minute's budget, still stopped by a hold (a test that could not be
--   sent is never a failed test, and the doubt's clocks wait); after a throttle every other channel send is held CHK.HOLD
--   s, doubling up to CHK.HOLD_MAX. A dropped D marks her row dirty (Net.Beacons sends her newest D once room comes);
--   closing clears the mark. Nothing is ever said in chat.
--   Turned away (2.9.17): a name the game refuses at the join (its own notice, Net.Base joinAnswered) is left at once by drivers
--   and riders alike, with no doubt, control or test: the next name is joined CHK.AWAY_NEXT s later, from the third refusal in a
--   row CHK.JOIN_GAP s. Once another name works the refusal is written down for this world (CHK.REFUSED_KEEP, server time): a
--   login, a /reload and a new shift start past it. It ends when the game lets her in there: a driver looks CHK.START_LOOK s after
--   the start and by the steps above, a rider tries again after CHK.SKIP[1]. A refused driver says the D once more (sayAgain).
-- API: W.ChannelStatus, W.ChannelStatusLine (diagnostics), W.CHANNEL_CYCLE_ON (the switch, on)
-- Internals: CHK (the constants), Mod.Name, Mod.Names, Mod.isName, Mod.world, Mod.current, Mod.nextAfter, Mod.off,
--   Mod.holds, Mod.waiting, Mod.lockedSince, Mod.lockWait, Mod.passwordAsked, Mod.lookDown, Mod.mayLeaveAgain,
--   Mod.leaveSent, Mod.forgetLeave,
--   Mod.mayJoin, Mod.atLimit, Mod.limit, Mod.sync, Mod.tester, Mod.sign, Mod.lock, Mod.notice, Mod.kill, Mod.heard,
--   Mod.echoed, Mod.aliveFor, Mod.usable, Mod.skipped, Mod.joinFailed, Mod.sent, Mod.room, Mod.mayTransmit, Mod.dirty,
--   Mod.dirtySent, Mod.throttled, Mod.resting, Mod.status, Mod.refuses, Mod.lookDue, Mod.letIn, Mod.provenIn,
--   Mod.startLook (2.9.17), Mod.reset (tests); hook slot Mod.proofFirst (set by Net.Vig, 2.9.19: until when the minute's last
--   place is kept for a driver's VIG proof)
-- Uses: Core.Base, Net.Base (now, fb, resetJoinTry, joinAsked, joinAnswered, answered, turnedAway, joinedAt, slowUntil)
-- Later: Net.FindLog (W.FindLog.Channel: find log lines "suspect", "well", "control", "outage", "skipped", "locked",
--   "killed", "silent", "paused", "noroom", "none"), Net.Beacons (W.BeaconFor: who is an open driver, read at run time;
--   W.ChannelTestD), Net.Transport (W.SendChannelOn), Net.Inbox (notice: the lock notices), Net.ChannelSlots (liveFrom:
--   where a rider starts; signGate; only when that module is in the build)
-- Events: listens PLAYER_LOGIN (picks the name before the first join), PLAYER_ENTERING_WORLD (the loading-screen quiet),
--   CHAT_MSG_SYSTEM (the game's own "you can only be in N channels" line, by the client's own format string),
--   CHK.PASSWORD.event (the game asks for a channel's password: closed for a name of ours)
-- Standalone: no
-- Test: tests/net/channel_cycle_265_test.lua, tests/net/channel_refused_2917_test.lua
-- From: new (2.6.5 channel cycling; design: the hybrid study's rules with a walk per world)
--
local _, W = ...
local Mod = W.Module("Net.Channels", { "Core.Base", "Net.Base" })

if W.CHANNEL_CYCLE_ON == nil then W.CHANNEL_CYCLE_ON = true end

local CHK = {
	OLD = "WuberNet",     -- 2.6.4 and older clients only know it: no place in the walk, only the bridge's name (Net.ChannelSlots)
	PREFIX = "Wuber",     -- every name says openly whose it is
	-- The words of the walk, place 1 on. Name(i, f) = PREFIX .. WORDS[k] .. faction letter (.. a round number after
	-- the first round). Past the words the list goes on with numbers, so it never ends.
	WORDS = { "Ride", "Lift", "Road", "Trip", "Fare", "Route", "Wheel", "Lane", "Mile", "Path", "Hop", "Way" },
	KILLS_MAX = 3,        -- strikes in one world within KILL_WINDOW that pause channels in that world
	KILL_WINDOW = 86400,  -- s (24 h, server time)
	PAUSE = 86400,        -- s the pause lasts from the third strike (server time); then channels resume by themselves
	ALIVE = 600,          -- s: a name on which her own message came back this recently was alive for this client
	-- s a dead name stays dead (B9 v3, the maintainer's open question 1): nil = for good, as approved. A dead name's saved
	-- value is the server time of its death, so a number here later also covers names that are already dead.
	DEAD_LIFE = nil,
	-- (B8 v4) a name whose rejoin the game refuses at the last look is dead (saved, maybe a strike) only while this is
	-- true; false: it is skipped like any other name, nothing saved, no strike. OFF, by the in-game check of 13 Dec 2026
	-- (two accounts, three Auto check runs): a kicked or banned player's client gets NO notice and no event of any kind
	-- (only the owner sees PLAYER_KICKED / PLAYER_BANNED), so no game notice can ever tell a ban or a kick from anything
	-- else and "dead only on the game's word" gains nothing from them. Dead is never written; the code it alone reaches
	-- (Mod.kill from refusedName, the strikes, the pause) stays, parked behind this switch.
	DEAD_ON = false,
	JOIN_GAP = 4,         -- s a join is given to take; and between the names a control tries further
	-- (2.9.17) A name the game refuses her (its own notice for her own join): she goes on to the next name at once.
	AWAY_AGAIN = 9,       -- s (to 12) after a refusal an open driver says her D once more (sayAgain)
	AWAY_FAST = 2,        -- refused names in a row she goes on from at once; from then on JOIN_GAP s later
	AWAY_NEXT = 0.5,      -- s from such a refusal to the next name's join
	-- A name that refused her is passed over for this many s of server time, over a /reload and a login too, once another name
	-- works for her. Refusals were met in the busy hours only (noon to 11 in the evening; none of 18 joins from 23:00 to 06:00,
	-- 4 to 12 Dec 2026), and the same player was let in again within minutes to hours: so, one evening. Every new shift looks at
	-- the name again anyway (START_LOOK).
	REFUSED_KEEP = 21600,
	START_LOOK = 3,       -- s after the start of a shift that passed over such a name: the look at it, beside the one she speaks on
	SILENT_RUN = 3,       -- names in a row the control may find silent (joined, no echo) before it gives up: an outage
	HEARD_MAX = 2,        -- (2.9.6) names she heard others on that a later control asks again, before any new name...
	HEARD_KEEP = 2400,    -- ...heard in the last this many s (the longest rest, REST_MAX, and the tests around it)
	CURSOR_MAX = 30,      -- names the control tries over its runs before it starts from NEXT again
	LOOK_DOWN = 300,      -- s between two looks down (B8 e), from when she took her present name... (2.9.17: 1800 before; a refused look sends nothing)
	LOOK_JITTER = 0.1,    -- ...moved by up to this part of it (her own draw)
	LOOK_TICK = 15,       -- s between two looks at whether a look down is due
	-- s until the walk's first name is looked at again after it went silent for her, or after a shift that opened above it:
	-- the first look back, the second... then every LOOK_DOWN s. Her own echo there is the only thing that moves her (B11).
	LOOK_BACK = { 90, 180 },
	BACK_KEEP = 1800,     -- s she has to have spoken on the first name again before the steps above start over
	PLACES = 400,         -- names in a walk: nothing past this is ever used (with nothing usable above, the walk wraps)
	-- The game's own password request for a channel and its dialog (B8 v4): for a name of this faction's walk it is a
	-- lock, and the dialog for that name is closed. Measured in game 13 Dec 2026: a join of a passworded channel (by
	-- JoinTemporaryChannel and JoinChannelByName alike) gives CHANNEL_PASSWORD_REQUEST(name) and the notice
	-- WRONG_PASSWORD, the id stays 0 and StaticPopup "CHAT_CHANNEL_PASSWORD" opens; StaticPopup_Hide of it at once closed
	-- it (0 s shown). dialog = nil switches the closing off; the lock stays.
	PASSWORD = { event = "CHANNEL_PASSWORD_REQUEST", dialog = "CHAT_CHANNEL_PASSWORD" },
	RETRIES = { 20, 40, 80 }, -- s from the sign to the first test in place, then between the tests (B8)
	LOAD_QUIET = 30,      -- s after a loading screen in which no dead sign counts
	REST = 120,            -- s an outage rests her channel D... (3.0.0: 300 before, and up to 1800: a driver whom every name failed stood unseen for half an hour)
	REST_MAX = 120,       -- ...and never longer
	REST_JITTER = 0.5,    -- ...each longer by up to this part of it (her own draw): drivers who failed together do not all try again together (2.9.6)
	-- s a skipped name (a lock, a refused join, a silent name) is left alone, by the ladder: the first skip of a name in a
	-- session, the second, the third and later (memory only, gone with a /reload)
	SKIP = { 1800, 7200, 28800 },
	SKIP_MAX = 30,        -- names stepped over in one go (since her last own echo) past which there is no channel for SKIP[1] s
	OUT_TWICE = 600,      -- s: put out of a name twice in this long is a lock
	-- (in game, 13 Dec 2026) a kicked or banned client keeps the name listed and its leave can do nothing for minutes
	-- (a quiet client got out 31-68 s after a kick; one that tried every 10 s stayed in 4.5 minutes). A name of ours that
	-- Wuber no longer holds (skipped, dead, off, out of the plan) is left again at most once, this many s after the last
	-- leave, then not again in its skip time (at least SKIP[1]); it keeps its slot in the list meanwhile.
	STUCK_RETRY = 120,
	LIMIT_LINE = 5,       -- s after the game's limit line in which a failed join is no sign
	-- s a sign waits at most for an older doubt's name it gave up to leave the game's list (the game's leave is
	-- asynchronous, and waits out a fight), before it counts the free slots for its control
	-- (3.0.0) and s a rejoin waits at most for the name to leave the list: a join sent while it is listed does nothing
	LEAVE_WAIT = 10,
	HEARS = 30,           -- (3.0.0) s: another player heard on a name this lately: she is in it, whatever her own message does
	COPY_MAX = 4,         -- her D a second time, on the name she holds beside her LIVE (Net.ChannelScale): at most this many ...
	COPY_WINDOW = 60,     -- ... in this many s, an allowance of its own: they never take room from her D on LIVE
	TEST_MAX = 12,        -- B8's test sends (the control, the tests in place, the last look, the look down)...
	TEST_WINDOW = 300,    -- ...in any this many s at most: their own allowance, outside PER_MIN
	TEST_LOOK = 1,        -- s between two looks for a test's echo
	ECHO_WAIT = 10,       -- s our own channel message has to come back in
	LIMIT_SPARE = 18,     -- joined channels at which Wuber joins nothing more (the game's limit is 20, measured on EU only)
	-- The game's own "you can only be in N channels" line: its GlobalStrings name(s); the client's format string is
	-- matched (any language), never English words. When seen, N - 2 replaces LIMIT_SPARE.
	LIMIT_GLOBALS = { "ERR_TOO_MANY_CHAT_CHANNELS" },
	-- Notices that a player did it (B8 v3, locks): the client's own notice types, never their words. notice: a
	-- CHAT_MSG_CHANNEL_NOTICE kind about this client; user: a CHAT_MSG_CHANNEL_NOTICE_USER kind, a lock only when the
	-- player it names is this character. In game (13 Dec 2026): a password gives WRONG_PASSWORD to the joiner; a kick and a
	-- ban give the victim NOTHING (PLAYER_KICKED / PLAYER_BANNED reach the owner only: kept, they cost nothing), so the
	-- missing echo of her own sends is the only sign of either (B8's own test). This client has no ChannelMute at all:
	-- no mute kind is read.
	LOCK_NOTICES = {
		notice = { WRONG_PASSWORD = "password", BANNED = "banned" },
		user = { PLAYER_KICKED = "kicked", PLAYER_BANNED = "banned" },
		-- (B8 v4) a CHAT_MSG_CHANNEL_NOTICE_USER kind that is a lock whoever it names, on a name she is in, unless she did
		-- it herself (a password set while she is inside)
		userAny = { PASSWORD_CHANGED = "password" },
	},
	PER_MIN = 6,          -- channel messages in any rolling minute at most (tests not counted)
	HOLD = 60,            -- s every channel send is held after the game throttled one...
	HOLD_MAX = 900,       -- ...doubling up to this
	HOLD_RESET = 900,     -- s without a throttle that start the hold at HOLD again
}
Mod.CHK = CHK

local BaseMod = W.Mod("Net.Base")
local now = BaseMod.now -- (Net.Base loads first)

-- The server's time (B9 v3: deaths, strikes and the pause): GetServerTime, time() only when the client lacks it. A PC
-- clock put forward or back changes nothing.
local function clock()
	for _, fn in ipairs({ "GetServerTime", "time" }) do
		local get = rawget(_G, fn)
		if type(get) == "function" then
			local ok, t = pcall(get)
			if ok and tonumber(t) then return tonumber(t) end
		end
	end
	return 0
end
Mod.clock = clock

local function lower(s)
	if type(s) ~= "string" or W.Plain(s) == nil then return nil end -- (a string the client keeps secret: nothing)
	return (s:lower():gsub("^%d+%.%s*", ""))
end

local function factionLetter(f)
	if f == "H" or f == "A" then return f end
	return "X"
end

-- The realm's name, lower case without spaces, dashes or quotes (nil when the game gives none).
local function realmKey()
	for _, fn in ipairs({ "GetNormalizedRealmName", "GetRealmName" }) do
		local get = _G[fn]
		if type(get) == "function" then
			local ok, r = pcall(get)
			if ok and type(r) == "string" and r ~= "" then
				local k = r:lower():gsub("[%s%-']", "")
				if k ~= "" then return k end
			end
		end
	end
	return nil
end

-- This client's world: "ruleset|faction" (the ruleset names the region and realm type); when the ruleset is not known,
-- the realm's own name stands in ("realm:<name>|faction"), so unknown realms never share one walk.
function Mod.world()
	local rs = type(W.Ruleset) == "function" and W.Ruleset() or nil
	local f = type(W.Faction) == "function" and W.Faction() or ""
	if not rs then
		local r = realmKey()
		rs = r and ("realm:" .. r) or "realm:?"
	end
	return tostring(rs) .. "|" .. factionLetter(f)
end

local function myFaction()
	return factionLetter(type(W.Faction) == "function" and W.Faction() or "")
end

-- The i-th name of a faction's walk (1-based): the faction's own names from place 1 on (faction first: WuberNet is no
-- place of the walk). Every client computes it.
function Mod.Name(i, f)
	i = tonumber(i)
	if not i or i < 1 or i ~= math.floor(i) then return nil end
	local k = i - 1
	local n = #CHK.WORDS
	local round = math.floor(k / n)
	return CHK.PREFIX .. CHK.WORDS[k % n + 1] .. factionLetter(f or myFaction()) .. (round > 0 and tostring(round + 1) or "")
end

-- Whether s is one of Wuber's channel names (WuberNet, or a name of either faction's walk).
local WORD = {}
for _, w in ipairs(CHK.WORDS) do WORD[w:lower()] = true end
function Mod.isName(s)
	s = lower(s)
	if not s then return false end
	if s == CHK.OLD:lower() then return true end
	local word, rest = s:match("^" .. CHK.PREFIX:lower() .. "(%a-)([hax]%d*)$")
	return word ~= nil and WORD[word] == true and rest ~= nil
end

-- The saved state of one world (account-wide): dead = { [lower name] = server time of its death }, kills = { server
-- time, ... } (strikes), heard = { [lower name] = when anybody's message was last heard on it }, echoed = { [lower name] =
-- when her own came back there }, live = the last name her own message came back on (a note for the Helper and the
-- netreport only: nothing starts from it), pausedUntil = server time the pause ends, refused = { [lower name] = when it last
-- refused her } (CHK.REFUSED_KEEP).
local function state(world)
	local db = W.db or (W.InitDB and W.InitDB())
	if type(db) ~= "table" then return { dead = {}, heard = {}, echoed = {}, refused = {} } end
	local all = db.chanCycle
	if type(all) ~= "table" then all = {}; db.chanCycle = all end
	if type(all.worlds) ~= "table" then all.worlds = {} end
	world = world or Mod.world()
	local s = all.worlds[world]
	if type(s) ~= "table" then s = {}; all.worlds[world] = s end
	if type(s.dead) ~= "table" then s.dead = {} end
	if type(s.heard) ~= "table" then s.heard = {} end
	if type(s.echoed) ~= "table" then s.echoed = {} end
	if type(s.refused) ~= "table" then s.refused = {} end
	s.breaker = nil -- (an earlier 2.6.5 build switched a world off "until the next version": never any more)
	return s
end
Mod.state = state

local function pausedNow(s)
	local u = tonumber(s.pausedUntil)
	if not u then return false end
	if clock() < u then return true end
	s.pausedUntil = nil -- (over: channels resume by themselves)
	return false
end

-- Whether a name is dead for this world now: written dead, and (with CHK.DEAD_LIFE) not older than that. A value that
-- is no time (an earlier build wrote true) is dead for good.
-- look: for a look down, which alone may try a dead name older than CHK.DEAD_LIFE (never as a start).
local function deadNow(s, n, look)
	local v = s.dead[n]
	if not v then return false end
	if CHK.DEAD_LIFE and type(v) == "number" and clock() - v >= CHK.DEAD_LIFE then return not look end
	return true
end

-- The skip set (B8 v4): [lower name] = { untilT (session time), kind = "lock" | "refused" | "silent", look }. Memory only,
-- never saved, never a strike; a skip runs out by itself. look (2.9.11, a silent name, as one lost message is enough for that):
-- from then on a look down may test it while everything else, a new shift above all, still passes it over.
local skip = {}
local skipLevel = {} -- [lower name] = times it was skipped this session (the ladder)
local function skipped(n)
	local e = n and skip[n]
	if not e then return false end
	-- (2.9.20) a refusal of another session says nothing about the first name now: it is full for a while, and lets a rider in again
	-- minutes later. She asks it anew (a no takes a third of a second); a driver goes by the note, and looks again (Mod.startLook).
	if e.noted and n == lower(Mod.Name(1)) then return false end
	if now() < e.untilT then return true end
	skip[n] = nil
	return false
end
local function mayLook(n) return skip[n] ~= nil and skip[n].look ~= nil and now() >= skip[n].look end
-- Seconds a name stays skipped (0: not skipped); for the tests and the netreport.
Mod.skipLeft = function(name)
	local n = lower(name)
	return (n and skipped(n)) and (skip[n].untilT - now()) or 0
end

-- (ChatGPT's review, item 11) A name of the walk built while this client's faction is not known yet ("X" for both
-- factions: they would meet there) is never usable: such a client waits for its faction (faction first: it has no name
-- at all until then).
local function xName(n)
	return n ~= CHK.OLD:lower() and Mod.isName(n) and n:match("x%d*$") ~= nil
end
Mod.xName = function(name) return type(name) == "string" and xName(name:lower()) end

local function usable(n, s, look)
	n = n:lower()
	if xName(n) then return false end
	return not (deadNow(s or state(), n, look) or skipped(n) and not (look and mayLook(n)))
end
Mod.usable = function(name) return type(name) == "string" and usable(name) end

-- (2.9.17) Whether the game refused her this name, and it is still passed over for that; whether it may be looked at again.
function Mod.refuses(name)
	local n = lower(name)
	return n ~= nil and skipped(n) and skip[n].kind == "refused"
end
function Mod.lookDue(name) return Mod.refuses(name) and mayLook(lower(name)) end

-- The ladder's wait for the level-th skip of a name. The first name of the walk never waits longer than the first step (2.9.9):
-- everybody comes back to it once it works again, whoever met it locked how often (one look down, CHK.LOOK_DOWN, finds it).
local function ladder(n, level)
	if n == (Mod.Name(1) or ""):lower() then level = 1 end
	return CHK.SKIP[math.min(level, #CHK.SKIP)]
end

-- s to the next look at the first name (CHK.LOOK_BACK, then CHK.LOOK_DOWN), before her own draw
local function lookWait() return CHK.LOOK_BACK[1] or CHK.LOOK_DOWN end
-- Skips a name by the ladder (kind: "lock", "refused", "silent"): CHK.SKIP[1] s the first time this session, then
-- the next step each time. Returns whether it was newly skipped.
local function skipName(n, kind)
	if skipped(n) and not mayLook(n) then return false end
	local level = (skipLevel[n] or 0) + 1
	skipLevel[n] = level
	-- (a silent or refused name's next look back does not wait for the ladder; a lock keeps the ladder's time)
	local at = kind ~= "lock" and n ~= CHK.OLD:lower() and now() + lookWait() * (1 - CHK.LOOK_JITTER) or nil
	local e = { untilT = now() + ladder(n, level), kind = kind, look = at, at = clock() }
	if kind == "refused" and (state().refused[n] or skip[n] and skip[n].keep) then e.keep = true end -- (keepRefused writes the newer time down)
	skip[n] = e
	if n ~= CHK.OLD:lower() then Mod.lastBad = now() end -- (2.9.9, Net.ChannelSpread: a name of the walk did not work for me)
	return true
end

-- (2.9.17) The names that refused her, kept over a /reload and a login (CHK.REFUSED_KEEP). A skipped name is written down when
-- her own message comes back on a later one (m): then it is that name, not her, and she has a name that works.
local recalled
local function keepRefused(m)
	local s, i
	for n, e in pairs(skip) do
		if e.keep and n ~= m then
			i = i or Mod.indexOf(m)
			local k = Mod.indexOf(n)
			if i and k and k < i then
				s = s or state()
				s.refused[n], e.keep, e.kept = e.at, nil, true
			end
		end
	end
end
-- (2.9.20, Net.ChannelSlots) The game refused a rider the name she asked for from her second seat: it is passed over from now on as one
-- that refused her on her first (turnAway), so no voice takes her there; it is asked again at Net.ChannelSlots' own times.
function Mod.refusedSecond(name)
	local n = lower(name)
	if not Mod.indexOf(n) or n == lower(W.CHANNEL) or not BaseMod.turnedAway(n) or skipped(n) then return end
	if skipName(n, "refused") then skip[n].keep = true end
end
-- (Net.Base) The game let her in: the name refuses her no longer, so her next login starts there again.
function Mod.letIn(n)
	if recalled then state().refused[n] = nil end
end
-- Read once a world: she starts past the names written down, for one step of the ladder at most: then a rider tries them again
-- (a driver looks at them sooner, Mod.startLook), or she would stay beside a name that lets everybody in by now.
local function recall()
	local w = Mod.world()
	if recalled == w or myFaction() == "X" then return end
	recalled = w
	local s, t = state(), clock()
	for n, at in pairs(s.refused) do
		local left = type(at) == "number" and at - t + CHK.REFUSED_KEEP or 0
		if left <= 0 or left > CHK.REFUSED_KEEP + 60 or not Mod.indexOf(n) then
			s.refused[n] = nil
		elseif not skipped(n) then
			skip[n] = { untilT = now() + math.min(left, CHK.SKIP[1]), kind = "refused", look = now(), at = at, kept = true, noted = true }
		end
	end
end

-- (faction first, Net.ChannelSlots) The bridge's WuberNet gave her nothing (kind "silent"): skipped by the ladder, like a
-- name of the walk, never a sign, a death or a strike. Returns whether it was newly skipped.
Mod.skipBridge = function(kind) return skipName(CHK.OLD:lower(), kind or "silent") end

-- The lowest usable name of this world and its place (look: as a look down sees it).
local function lowest(s, look)
	for i = 1, CHK.PLACES do
		local n = Mod.Name(i)
		if usable(n, s, look) then return n, i end
	end
	return nil
end

-- LIVE (B8 v4): the name she speaks on, set at a start and moved only by her own echo (the control, a look down) or a
-- sign; nil: not picked yet (a rider, or before a start). The look down is due lookWait() s (her own draw) after she
-- took it; a start above the first name never puts a look off that was due sooner.

-- Net.ChannelSlots, when it is in this build (the channel power branch), or nil. (The name is held in a variable:
-- tools/check.lua rightly refuses a W.Mod of a module a build's TOC lacks; this one is read only once W.modules has it.)
local SLOTS = "Net.ChannelSlots"
local function slotsMod()
	if type(W.modules) ~= "table" or not W.modules[SLOTS] then return nil end
	return W.Mod(SLOTS)
end

-- Her LIVE in this world and its place: the name she speaks on while it is usable, else the lowest usable name. A rider
-- (never a tester) listens where her drivers speak (Net.ChannelSlots.liveFrom, B13): the first usable name from there.
function Mod.current()
	local s = state()
	local CS = slotsMod() or nil
	if CS and type(CS.liveFrom) == "function" then
		local ok, from = pcall(CS.liveFrom)
		from = (ok and tonumber(from)) and math.max(1, math.floor(from)) or 1
		if from > 1 then
			for j = from, CHK.PLACES do
				local n = Mod.Name(j)
				if usable(n, s) then return n, j end
			end
		end
	end
	return lowest(s)
end

local noneUntil = -1e9 -- more than CHK.SKIP_MAX names stepped over in one go: no channel until then (session time)

-- Whether channels are off in this world now: paused (three strikes in 24 h; for 24 h), or more than CHK.SKIP_MAX names
-- stepped over in one go (for CHK.SKIP[1] s). Off means whispers only.
function Mod.off()
	if not W.CHANNEL_CYCLE_ON then return false end
	if now() < noneUntil then return true end
	return pausedNow(state())
end

-- Skips a name she steps over (a lock, a refused join, a silent name) and counts it: more than CHK.SKIP_MAX names
-- stepped over since her last own echo: no channel for CHK.SKIP[1] s (one timer; nothing saved). Returns true then.
local stepped = 0
local OLD_L = CHK.OLD:lower()
local function stepOver(n, kind)
	-- (faction first: the bridge's WuberNet is no name of her walk: skipped by the ladder, never counted as stepped over)
	if n == OLD_L then skipName(n, kind) return false end
	if not skipName(n, kind) then return false end
	stepped = stepped + 1
	if stepped > CHK.SKIP_MAX and now() >= noneUntil then
		noneUntil = now() + CHK.SKIP[1]
		stepped = 0
		return true
	end
	return false
end

-- The game's channel list: { [lower name] = true }, and how many channels are joined.
local function listed()
	local out, n = {}, 0
	if type(GetChannelList) ~= "function" then return out, 0 end
	local res = { pcall(GetChannelList) }
	if not res[1] then return out, 0 end
	for i = 2, table.maxn(res), 3 do
		local name = res[i + 1]
		if type(name) == "string" then out[lower(name)] = true; n = n + 1 end
	end
	return out, n
end

local limitSeen        -- N - 2 once the game's own "you can only be in N channels" line was seen this session
local limitLineAt = -1e9 -- when that line last came

-- How many channels Wuber lets this character be in before it joins nothing more.
function Mod.limit() return limitSeen or CHK.LIMIT_SPARE end

-- Whether this character is at Wuber's own limit of joined channels (counted: no join is tried then, and a failed join
-- is no sign).
-- (counted straight from the game's answer: the driver's Reach row asks every 5 seconds)
local function countNames(ok, ...)
	local n = 0
	if ok then
		for i = 2, select("#", ...), 3 do
			if type((select(i, ...))) == "string" then n = n + 1 end
		end
	end
	return n
end
function Mod.atLimit()
	if type(GetChannelList) ~= "function" then return 0 >= Mod.limit() end
	return countNames(pcall(GetChannelList)) >= Mod.limit()
end

local sentAt, holdUntil, hold, lastThrottle = {}, 0, CHK.HOLD, -1e9
local testsAt = {}       -- session times of B8's test sends (their own allowance)
local leaving = {}
local leftAt = {}        -- [lower name] = session time this client last left it (its own leave: not a put-out)
local lockAt = {}        -- [lower name] = session time a lock notice last named it
-- A name in doubt (B8): { name, step = tests failed so far, firstAt (session time), firstReal (server time: the strike
-- looks at the 10 minutes before it), why, control = the name her control echoed on (false: it failed), seq = one free
-- slot (the control after the tests), cursor = the last name the control tried (tried: how many over its runs),
-- refused = the last test's join was refused, testAt, wake = the scheduled test's number }
local echoS = {}         -- [lower name] = session time her own message last came back there
local othersAt = {}      -- [lower name] = session time another player's message was last heard there
local riderLocks = {}    -- [lower name] = locks told to this client this session (Mod.lockWait, the ladder)
local owned = {}         -- [lower name] = true: the game named this character that name's owner (OWNER_CHANGED) this session

-- (for the log: why a name is left, by the word the walk has for it)
local LEFT = { silent = "my-messages-did-not-come-back", refused = "the-game-does-not-let-me-in", nojoin = "the-game-does-not-let-me-in",
	lost = "the-game-took-no-message-there", lock = "somebody-locked-it" }
local function leave(name, after, why)
	local n = lower(name)
	if n then leftAt[n] = now() end
	if type(LeaveChannelByName) ~= "function" then if after then after() end return end
	local was, waited = n ~= nil and n == lower(W.CHANNEL), false
	local function go()
		if type(W.InCombat) == "function" and W.InCombat() or BaseMod.leaveShut() then
			waited = true
			W.After(5, go)
			return
		end
		-- (a leave that waited out a fight looks again: the name she speaks on now, which it was not then, stays)
		if waited and not was and n and n == lower(W.CHANNEL) then
			if after then after() end
			return
		end
		if n then leftAt[n] = now() end
		Mod.leaveSent(n)
		BaseMod.leaveOurs(name, why) -- (2.7.3: never a name of the game's or the player's)
		local CS = slotsMod() -- (the row life after leaving counts from her own leaves too: Net.ChannelSlots.leftAt)
		if CS and type(CS.noteLeft) == "function" then CS.noteLeft(name) end
		if after then after() end
	end
	go()
end

-- (CHK.STUCK_RETRY) Whether a name of ours that Wuber no longer holds may be left now: a kicked or banned client keeps
-- it listed and the leave does nothing for minutes, and leaving it again and again kept it stuck in game. The first
-- leave goes (a leave of it in the last CHK.STUCK_RETRY s counts as that one), one more CHK.STUCK_RETRY s after the last,
-- then none until its skip runs out (at least CHK.SKIP[1] s). Forgotten once the name is out of the list, joined again
-- or echoes. Net.ChannelSlots asks it too.
local unheld = {} -- [lower name] = { tries, last, untilT }
function Mod.mayLeaveAgain(name)
	local n = lower(name)
	if not n then return true end
	local t = now()
	local e = unheld[n]
	if e and t >= e.untilT then e = nil end
	if not e then
		local recent = leftAt[n] ~= nil and t - leftAt[n] < CHK.STUCK_RETRY
		e = { tries = recent and 1 or 0, last = recent and leftAt[n] or -1e9,
			untilT = t + math.max(CHK.SKIP[1], Mod.skipLeft(n)) }
		unheld[n] = e
	end
	if e.tries >= 2 or t - e.last < CHK.STUCK_RETRY then return false end
	e.tries, e.last = e.tries + 1, t
	return true
end
-- A leave of name has gone out (one can wait out a fight): the retry's CHK.STUCK_RETRY s count from now.
function Mod.leaveSent(name)
	local n = lower(name)
	-- (Net.ChannelSlots left it: Wuber's own leave, so its loss from the list is nobody putting her out)
	if n then leftAt[n] = now() end
	local e = unheld[n or ""]
	if e then e.last = now() end
end
-- anew (3.0.0): the name was gone from her list since that leave and is back, so the leave did work.
function Mod.forgetLeave(name, anew)
	local n = lower(name)
	if n then unheld[n] = nil end
	-- (2.9.20: WuberNet, joined for a second question soon after the first, Net.ChannelSlots oldVisit: she is in it anew, and leaves
	-- it when that one is over, not CHK.STUCK_RETRY s after the leave before)
	if n and (anew or n == CHK.OLD:lower()) then leftAt[n] = nil end
end

local function rejoinLater(secs)
	W.After(secs, function()
		W.CheckChannel(false)
		if not Mod.off() then
			if BaseMod.resetJoinTry then BaseMod.resetJoinTry() end
			W.CheckChannel(true)
		end
	end)
end

-- Whether W.CheckChannel may join now: not at the channel limit (counted). (Paused or off: Mod.off.) A rider's one name may
-- take any free slot of the game's limit (Mod.limit() + 2), as 2.6.4's did (Net.ChannelSlots.plan: the never-worse grid,
-- a new rider with one or two slots free never joined); a driver keeps the two spare for NEXT and her tests.
function Mod.mayJoin()
	if W.CHANNEL_SLOTS_ON ~= true then return not Mod.atLimit() end
	local _, n = listed()
	return n < Mod.limit() + 2
end

-- Keeps W.CHANNEL on the name she speaks on (her LIVE, or the control's name) and the game's list clean: a dead or
-- skipped name of this world still listed (the game rejoins a character's channels at login) is left; while off, every
-- name of ours is left. Changes W.CHANNEL only while this client is not in it, so a skip that runs out never moves her in
-- mid-shift. Notices a name of ours she was in and did not leave that is gone (put out). Called before every look at the
-- channel (W.CheckChannel) and at login.
local retoldAt = -1e9
function Mod.sync()
	if not W.CHANNEL_CYCLE_ON then return end
	-- (2.9.17) still on a name the game refused her, and nobody sees to it: told again. Nothing is sent there any more, so no
	-- message coming back would tell it.
	local c = lower(W.CHANNEL)
	if BaseMod.turnedAway(c) and not leaving[c] and now() - retoldAt >= CHK.JOIN_GAP then
		retoldAt = now()
		W.After(0.1, function() if BaseMod.turnedAway(c) and c == lower(W.CHANNEL) then Mod.sign(W.CHANNEL, "refused") end end)
	end
	recall()
	local s = state()
	local list = listed()
	local off = Mod.off()
	local CS = slotsMod()
	for n in pairs(unheld) do if not list[n] then unheld[n] = nil end end -- (out of the list: the leave worked)
	for name in pairs(list) do
		if Mod.isName(name) and (deadNow(s, name) or skipped(name) or off) and not leaving[name]
			and not (not off and CS and CS.lookingAt and CS.lookingAt(name)) and Mod.mayLeaveAgain(name) then
			leaving[name] = true
			leave(name, function() leaving[name] = nil end, off and "all-names-rest-now" or "passed-over-before")
		end
	end
	local cur = Mod.current()
	local here = lower(W.CHANNEL) or ""
	-- (a rider's old name the game keeps listed after a kick, which Wuber has let go (mayLeaveAgain was asked): not
	-- hers any more, W.CHANNEL moves on as if it were gone)
	local stale = list[here] and unheld[here] ~= nil
	-- (2.7.3, the maintainer's window, 17 Dec 2026) a W.CHANNEL that is no name of her faction's walk is never where she
	-- speaks, listed or not: after a /reload Core starts it as WuberNet, the 2.6.4 name, and the game keeps the bridge's
	-- WuberNet in the list (Net.ChannelSlots), so it stayed on WuberNet beside a joined WuberRideH
	if cur and W.CHANNEL ~= cur and (not list[here] or stale or not Mod.indexOf(here)) then W.CHANNEL = cur end
end

-- Net.Inbox: a message (anybody's, or our own echo) heard on one of our names.
function Mod.heard(name)
	if not W.CHANNEL_CYCLE_ON then return end
	local n = lower(name)
	if not n or not Mod.isName(n) then return end
	state().heard[n] = clock()
	othersAt[n] = now()
	BaseMod.joinAnswered(n) -- (2.9.17: she hears others there: she is in it)
end

-- Net.Inbox: her own message came back on one of our names: the name is alive for her (B14: what a strike looks at).
-- `live` is written as a note only (the Helper, the netreport): nothing starts from it (B9 v3).
function Mod.echoed(name, kind)
	if not W.CHANNEL_CYCLE_ON then return end
	local n = lower(name)
	if not n or not Mod.isName(n) then return end
	local s = state()
	s.heard[n], s.echoed[n] = clock(), clock()
	if n ~= OLD_L then s.live, s.liveAt = n, clock() end -- (the bridge's WuberNet is no place of her walk)
	echoS[n], Mod.lastEcho = now(), now()
	BaseMod.joinAnswered(n)
	unheld[n] = nil
	if s.refused[n] or skip[n] and skip[n].kind == "refused" then s.refused[n], skip[n] = nil, nil end -- (it lets her in again)
	if next(skip) then keepRefused(n) end
	stepped = 0 -- (the cap counts the names stepped over since her last own echo)
end

-- Whether a name was alive for this client at server time t (default now): her own message came back on it within
-- CHK.ALIVE s before t. Anybody else's message never counts (B14).
function Mod.aliveFor(name, t)
	local n = lower(name)
	local at = n and tonumber(state().echoed[n])
	if not at then return false end
	t = t or clock()
	return at <= t and t - at <= CHK.ALIVE
end

-- Whether a test send may go now: no hold, and room in the tests' own allowance (B5 v3).
local function testRoom()
	local t = now()
	if t < holdUntil then return false, holdUntil - t end
	local keep = {}
	for _, at in ipairs(testsAt) do if t - at < CHK.TEST_WINDOW then keep[#keep + 1] = at end end
	testsAt = keep
	if #keep >= CHK.TEST_MAX then return false, CHK.TEST_WINDOW - (t - keep[1]) end
	return true
end

-- Whether a lock notice named n since session time t.
local function lockedSince(n, t) return (lockAt[n] or -1e9) >= t end

-- She leaves name n (lower case) as the name she speaks on (B8 v4): LIVE moves to the name her control echoed on, else
-- to the next usable name; W.CHANNEL follows.
local function moveOff(n)
	if lower(W.CHANNEL) == n then W.CHANNEL = Mod.current() or W.CHANNEL end
end

local LOCK_WHY = { banned = true, password = true, kicked = true, out = false }

-- (2.9.17) Whether her own message came back on that name, or others were heard there, since she joined it (Net.Base joinAnswered).
function Mod.provenIn(n) return math.max(echoS[n] or -1e9, othersAt[n] or -1e9) > (BaseMod.joinedAt(n) or -1e9) end

-- (2.9.17) The game does not let her into the name she was to be in: its own notice for our own join says so, and nothing else
-- does. A message that came back does not: a slow or busy chat returns messages on a name that works. Nothing can come of a refused
-- name now, so she goes on to the next usable one at once, driver and rider alike, also just after a login or a /reload. (With
-- CHK.DEAD_ON a refused name is tested first, as before: Mod.kill needs those tests.) Returns whether she went on.
-- (2.9.17) Whoever is refused at login is on the next name seconds before the drivers of the refused one, who take it as their
-- second name a few seconds after their first: they have missed the D that was said there, and the next one is minutes away.
-- So a refused driver's next D is brought forward, once; one timer, whatever the number of refusals.
local function turnAway(n, name)
	if CHK.DEAD_ON or n == OLD_L or n ~= lower(W.CHANNEL) or deadNow(state(), n) or skipped(n) then return false end
	if not BaseMod.turnedAway(n) then return false end
	stepOver(n, "refused")
	if skip[n] then skip[n].keep = true end
	if BaseMod.fb then BaseMod.fb.pingLost = true end -- (the question she had for it was lost)
	moveOff(n)
	leave(name, nil, LEFT.refused)
	local wait = stepped > CHK.AWAY_FAST and CHK.JOIN_GAP or CHK.AWAY_NEXT
	if stepped > CHK.AWAY_FAST then BaseMod.slowUntil = now() + wait - 0.05 end -- (W.CheckChannel and Net.ChannelSlots join nothing before)
	rejoinLater(wait)
	return true
end

-- A dead sign for a name of ours (open drivers only). why: "refused" (the game refused a join), "nojoin" (a join that
-- did not take with room), "lost" (a send the game refused), "noecho", "out" (put out of it); "banned", "password",
-- "kicked" are locks (Mod.lock). A sign within CHK.LOAD_QUIET s of a loading screen is not counted (her name is
-- looked at again once the quiet ends: lookAfterQuiet). A sign never
-- makes her leave (B8 v3): the name goes in doubt; with a free slot the control runs at once (she speaks where it
-- echoes), and the name is tested in place after 20, 40 and 80 s. After the third failed test the verdict.
function Mod.sign(name, why)
	local n = lower(name)
	if not n or not Mod.isName(n) then return false end
	-- (Net.ChannelSlots, when in the build: counts the signs for the netreport; a rider's failed or refused join waits
	-- there, B13: she never tests)
	local CS = slotsMod()
	if CS and type(CS.signGate) == "function" then CS.signGate(name, why) end
	-- (a lock is written down for every role, a rider's too: Net.ChannelSlots' lock wait reads it; Mod.lock does nothing
	-- more for her)
	if LOCK_WHY[why] then return Mod.lock(name, why) end
	if W.CHANNEL_CYCLE_ON and why == "refused" and turnAway(n, name) then return true end
	if why == "refused" and Mod.lookDue(n) then skipName(n, "refused") end -- (a rider's look: refused again)
	return false
end

-- A lock (B8 v3): anything a player can do to a name (a password, a ban, a kick, or being put out twice in 10
-- minutes; the game's password dialog for a name of ours). Skipped by the ladder at once: left, nothing saved, no test,
-- no strike. She goes to the next usable name, nothing else (B8 v4). Open drivers only (a rider's lock: Mod.lockWait).
function Mod.lock(name, why)
	local n = lower(name)
	if not n or not Mod.isName(n) then return false end
	lockAt[n] = now()
	if n ~= OLD_L then Mod.lastBad = now() end
	return false
end

local function isMe(who)
	return type(who) == "string" and who ~= "" and type(W.Key) == "function" and type(W.Me) == "function"
		and W.Key(who) == W.Key(W.Me())
end

-- Net.Inbox: a channel notice of ours (B8 v3, locks). kind: the client's notice type; user: true for a
-- CHAT_MSG_CHANNEL_NOTICE_USER notice, which is a lock only when target is this character (or, for a kind in
-- CHK.LOCK_NOTICES.userAny, a password set on a name she is in by anybody but herself; on WuberNet she owns, Net.Base
-- clears it instead, as released). Matches kinds, never words.
function Mod.notice(kind, name, user, target, who)
	if not W.CHANNEL_CYCLE_ON or type(kind) ~= "string" then return false end
	if user and kind == "OWNER_CHANGED" then -- (who owns a name of ours: the game's own notice, the new owner named)
		local n = lower(name)
		if n and Mod.isName(n) then
			local named = (type(target) == "string" and target ~= "") and target or who
			owned[n] = isMe(named) or nil
		end
		return false
	end
	local any = user and CHK.LOCK_NOTICES.userAny[kind]
	if any then
		local n = lower(name)
		if not n or not Mod.isName(n) or not listed()[n] or isMe(who) then return false end
		-- (on WuberNet she owns, Net.Base clears it, as released: owner by the game's OWNER_CHANGED for that name, and
		-- able to clear (IsDisplayChannelOwner alone speaks of the channel shown in the channel pane, any channel))
		-- (faction first: only where WuberNet is still the name she speaks on, the old path; the bridge's WuberNet is a
		-- lock like any name of ours, so it is skipped and NEXT held again)
		if n == CHK.OLD:lower() and lower(W.CHANNEL) == n and owned[n] and type(IsDisplayChannelOwner) == "function"
			and select(2, pcall(IsDisplayChannelOwner)) == true then
			return false
		end
		return Mod.lock(name, any)
	end
	local why = (user and CHK.LOCK_NOTICES.user or CHK.LOCK_NOTICES.notice)[kind]
	if not why then return false end
	if user then
		if type(target) ~= "string" or target == "" or type(W.Key) ~= "function" or type(W.Me) ~= "function" then return false end
		if W.Key(target) ~= W.Key(W.Me()) then return false end
	end
	return Mod.lock(name, why)
end

-- (B8 v4 c, for Net.ChannelSlots' riderFailed) Whether the game told this client of a lock on name since session time t
-- (a password asked or refused, a ban or a kick naming her), and the wait the ladder gives a rider for it:
-- CHK.SKIP[1], [2], [3] for the first, second and third such lock of that name this session (memory only).
function Mod.lockedSince(name, t)
	local n = lower(name)
	return n ~= nil and lockedSince(n, t or -1e9)
end
function Mod.lockWait(name)
	local n = lower(name) or "?"
	riderLocks[n] = (riderLocks[n] or 0) + 1
	return ladder(n, riderLocks[n])
end

-- (B8 v4 a) The game asks for the password of a name of ours (CHK.PASSWORD.event), or answered a join of one with a wrong
-- password: a lock (for an open driver; a rider's is remembered for Mod.lockWait), and the game's password dialog for
-- THAT name is closed at once and again at the next frame (never another channel's dialog, never the player's own /join
-- of something else, never a Wuber-like name outside this faction's walk). Returns whether the name was ours.
local SPREAD = "Net.ChannelSpread"
function Mod.passwordAsked(name)
	local n = lower(name)
	local spread = W.modules[SPREAD] and W.Mod(SPREAD) or nil
	local stop = spread ~= nil and spread.isName(n) -- (2.9.9: a stop of Net.ChannelSpread; its box is closed the same way)
	if not W.CHANNEL_CYCLE_ON or not n or not (Mod.indexOf(n) or n == OLD_L or stop) then return false end
	local function close()
		if not CHK.PASSWORD.dialog or type(StaticPopup_Hide) ~= "function" then return end
		-- (never in a fight: the dialog is closed once it is over)
		if type(W.InCombat) == "function" and W.InCombat() then
			if type(W.AfterCombat) == "function" then W.AfterCombat(close) end
			return
		end
		pcall(StaticPopup_Hide, CHK.PASSWORD.dialog, name)
	end
	close()
	W.After(0, close)
	if stop then spread.locked(n) return true end
	lockAt[n] = now()
	Mod.lock(name, "password")
	return true
end

-- The place of a name of this faction's walk (nil: not one of ours).
function Mod.indexOf(name)
	local n = lower(name)
	if not n then return nil end
	for i = 1, CHK.PLACES do
		local m = Mod.Name(i)
		if m:lower() == n then return i end
	end
	return nil
end

-- Net.Base: a join of ours did not take CHK.JOIN_GAP-ish s after it was sent. With room in the list (counted) and no
-- limit line from the game in the last CHK.LIMIT_LINE s it is a dead sign at once (B8 v3: the control decides, so a
-- false one costs nothing); at the limit nothing is marked and nothing more is tried.
function Mod.joinFailed(name)
	if not W.CHANNEL_CYCLE_ON then return end
	if Mod.atLimit() or now() - limitLineAt < CHK.LIMIT_LINE then
		return
	end
	Mod.sign(name, "nojoin")
end

local function prune(t)
	local keep = {}
	for _, at in ipairs(sentAt) do
		if t - at < 60 then keep[#keep + 1] = at end
	end
	sentAt = keep
	return #keep
end

-- (2.9.19) A driver who changes state at every summon fills the minute with her D alone, and her VIG proof for the channel was
-- dropped every time. While one waits (Mod.proofFirst, a time set by Net.Vig, a few seconds at most) a D leaves the minute's
-- last place to it: the D goes when the next place is free, as it does whenever the minute is full.
local function proofPlace(t)
	return (type(Mod.proofFirst) == "number" and t < Mod.proofFirst) and 1 or 0
end

-- Whether a D would pass now (Net.Beacons' dirty flag): no hold, no outage rest, room in the minute. proof: the same for a
-- VIG proof (Net.Vig).
function Mod.room(proof)
	if not W.CHANNEL_CYCLE_ON then return true end
	local t = now()
	return t >= holdUntil and prune(t) < CHK.PER_MIN - (proof and 0 or proofPlace(t))
end

-- Net.Transport, before every channel send: false = over Wuber's own channel budget, inside a hold or an outage's rest:
-- drop it (whispers never wait for it, and it costs the outbox nothing). kind: the message's kind; an X (closed) always
-- goes, past the budget and past a hold. test: one of B8's tests (name: where it goes): outside the minute's budget, in
-- the tests' own allowance (CHK.TEST_MAX in CHK.TEST_WINDOW s), past an outage's rest, never past a hold (B5 v3). Mod.copyTo
-- (Net.ChannelScale): the lower name her D's copies go to; a send there while no test runs is a copy. A D
-- dropped here marks her row dirty.
function Mod.mayTransmit(kind, test, name)
	if not W.CHANNEL_CYCLE_ON then return true end
	local t = now()
	if kind == "X" then
		prune(t)
		sentAt[#sentAt + 1] = t
		return true
	end
	-- (faction first: the bridge's sends on WuberNet are no tests: B4, inside the one minute's budget)
	if test and lower(name) == OLD_L then test = false end
	-- (2.9.11) her D's copy on the name she holds beside her LIVE: no test (none runs there), its own allowance, no part of
	-- the minute's budget; dropped in a hold or a rest, and never sent again for its own sake
	if test then
		if not testRoom() then
			return false
		end
		testsAt[#testsAt + 1] = t
		return true
	end
	if t < holdUntil or prune(t) >= CHK.PER_MIN - (kind == "D" and proofPlace(t) or 0) then return false end
	sentAt[#sentAt + 1] = t
	return true
end

-- Net.Transport: the game throttled a channel message (it was dropped): hold every channel send CHK.HOLD s, doubling.
function Mod.throttled()
	local t = now()
	if t - lastThrottle > CHK.HOLD_RESET then hold = CHK.HOLD end
	holdUntil = t + hold
	hold = math.min(hold * 2, CHK.HOLD_MAX)
	lastThrottle = t
end

-- For diagnostics and the netreport (B15 v3): the world, its LIVE and place, the dead names (and the age of the oldest
-- in days), strikes in 24 h, the pause, the budget, and the counters of the test of LIVE. No names of players.
-- brief: only live, inDoubt, resting, restLeft, lookIn, paused and pausedUntil, in one kept table (the driver's Reach row asks every 5 seconds).

-- The game's "you can only be in N channels" line, read through the client's own format string (any language): N - 2
-- is Wuber's limit from then on, and a join that fails just after it is no sign. Nothing else in a system line is read.
local function limitPattern(fmt)
	if type(fmt) ~= "string" or not fmt:find("%%d") then return nil end
	local p = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
	p = p:gsub("%%d", "(%%d+)"):gsub("%%s", ".-")
	return "^" .. p .. "$"
end
W.On("CHAT_MSG_SYSTEM", function(text)
	text = W.Str(text) -- (a line the client keeps secret is no limit line)
	if not W.CHANNEL_CYCLE_ON or not text then return end
	for _, g in ipairs(CHK.LIMIT_GLOBALS) do
		local pat = limitPattern(_G[g])
		local n = pat and tonumber(text:match(pat))
		if n and n > 2 then
			limitSeen, limitLineAt = n - 2, now()
			return
		end
	end
end)
W.On("PLAYER_LOGIN", function()
	W.Safe("channel name", Mod.sync)
end)
W.On(CHK.PASSWORD.event, function(name)
	name = W.Str(name)
	if W.CHANNEL_CYCLE_ON and name then Mod.passwordAsked(name) end
end)
