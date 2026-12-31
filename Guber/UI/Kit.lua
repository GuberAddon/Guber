if select(2, ...).OFF then return end -- Module: UI.Kit
-- Purpose: Rider app shared kit: window constants, the ui state table (UI.state), small helpers, driver and
--   ride views (UI.Drivers, UI.Driver, UI.Ride, UI.Prominence), flight-cost lines, UI.HabitLine,
--   group/network checks.
-- API: W.UI, UI.DEFAULT_SCALE, UI.PHONE, UI.LIST_PAD, UI.state, UI.Duration, UI.SummonWait, UI.Ordinal,
--   UI.Prominence, UI.Drivers, UI.Driver, UI.Ride, UI.HabitLine, UI.MayOpen, UI.PlaceCardTop, UI.LiftCardOverToasts, UI.CardCoveredByBig,
--   UI.Gate, UI.Act, UI.Block, UI.BlockArg, UI.BlockPart, UI.BlockParts, UI.HomeView, UI.RiderPlaces, UI.Float,
--   UI.ItemAt, UI.CutAfter (a list of data filled again by id), UI.Still (no click on a row that has just moved),
--   UI.NeedsRestart (the files every page stands on are not loaded),
--   UI.ListenWords (3.0.0: the Ride page's line where Wuber can only listen)
--   MayOpen(what): the one "may I open now?" answer for everything that opens by itself. what: "bird", "inflight",
--   "tip", "coach" or "milestone". Returns true, or false and the first common rule that says no: "combat",
--   "cinematic" (a cinematic or movie plays), "login" (the first 2 s after login), "other" (with the name of the
--   self-opening thing already up that it waits for). Read-only. Each thing keeps its own extra rules.
-- Internals: BEZEL, BODY_H, CARD_GAP, CARD_H, ENDED, HOME_H, INNER, ISLAND_H, ISLAND_W, LIST_TOP, MAP_H, N,
--   Calm, PAD, PHONE_H, PHONE_W, REFRESH_GAP, REQUEST_TIMEOUT, RIDE_RANK, S, SEARCH_H, CHIP_ROW_H, CHIP_H, SHEET_HIDDEN, SHEET_TOP, STATUS_H, TOP_H, WIN_H,
--   WIN_W, call, cancellable, clamp, driverView, duration, inCombat, inGroup, inGroupWith, macroSafe,
--   money, myKey, now, onNetwork, ordinal, prominence, rideActive, rideView, safeScript, setShown, ui,
--   WIDE_W, inRaid, threeSlice (the Fold's 3-slice backgrounds: UI.Phone, UI.Settings.Panel), WinH, BodyH, PhoneH, SetWinH;
--   ReadPrice (the price a button may ask for: UI.Secure, UI.Eats.Shop);
--   the self-appearing cards: DOCK_TOP_Y, CARD_SHIFT, aboveStrata, strataRank, lowerStrata, rectOf, hits, bigPieces, coveredByBig,
--   liftOverToasts, placeTop, inRaidOrInstance, summonWaiting, raidSummonActive, drivingNow
-- Uses: (none: Core via W)
-- Later: UI.Bird (Card: is the Skip the bird card up, for UI.MayOpen), UI.Toasts (UI.ToastFrames, UI.ChatBox, UI.HudBoxes,
--   UI.ClearOfHud), UI.Rider.Home (UI.RaidHere), Theme.Stack (T.Column, for UI.Float), UI.Secure (UI.Cover, UI.SlotButtons),
--   UI.Driver.Mini (UI.DriveSlot), UI.Rider.ListBar (Order: the rider's sort) and Net.DriverList (W.DriverList.Sorted), for UI.Drivers
-- Events: listens login (the moment UI.MayOpen counts from), PAGE, WINDOW_DRAG (UI.Float); fires MAYOPEN_CLOSED, RESIZE
-- Standalone: yes
-- Test: tests/ui/kit_test.lua
-- From: UI.lua 1-421 (Wuber 2.2.1)
--
-- Wuber: the rider's app window (Home, Confirm, Finding, Driver found, Done, Sorry), its
-- tabs (Ride; Trips from UI_Trips.lua; Drive from Driver.lua), Settings (UI_Settings.lua,
-- the cog), the splash, toasts (one at a time), the milestone / level-up pop card, the
-- first-open coach marks and the minimap button. Round two: prominence (W.Prominence: the
-- cheaper the open driver, the stronger the glow; the founder's card brightest, with a
-- gold-violet edge, crown, shimmer and Founder chip), favourites, "Your usual", the watch
-- bell, time saved, queue place + countdown, the "book" screen (UI.Show("book", place),
-- UI.SetSearch), the route on the map strips, how to pay and combat requests.
-- Reads the network only through W.drivers / W.DriversSorted(), W.ride and Net's
-- functions, each guarded, so a missing piece never raises an error.
--
-- The Request and Cancel chat whispers need a hardware click on a secure macro button.
-- Those buttons (WuberRequestButton, WuberCancelButton) are parented to UIParent and laid
-- over the visible pill out of combat, never parented or anchored to the window: a
-- protected child would lock the window in combat.

local _, W = ...
local Mod = W.Module("UI.Kit", {})

local UI = {}
W.UI = UI

local ui = {
	screen = nil, manual = "home", confirmKey = nil, dismissed = {}, toasted = {},
	tabs = {}, pendingTabs = {}, dirty = true, lastRefresh = 0, animUntil = 0,
	cards = {}, cardPool = {}, filter = nil, scroll = 0, scrollTarget = 0,
}
UI.state = ui -- for tests and /dump

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

local function S(v) return W.Str(v) end
local function N(v) return W.Num(v) end

local function ret(ok, ...)
	if not ok then
		W.Error("UI", (...))
		return nil
	end
	return ...
end

-- Calls another file's function if it is there; errors are reported, never raised.
local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	return ret(pcall(fn, ...))
end

local function now() return N(call(GetTime)) or 0 end
local function inCombat()
	if type(W.InCombat) == "function" then return call(W.InCombat) == true end
	return type(InCombatLockdown) == "function" and W.Plain(call(InCombatLockdown)) == true
end

local function safeScript(frame, script, fn)
	frame:SetScript(script, function(...)
		local ok, err = pcall(fn, ...)
		if not ok then W.Error(script, err) end
	end)
end

-- Calm(gap, fn) -> ask: something that comes many times a second (a driver heard, a rider asking) is looked at once in gap seconds. The
-- first ask runs fn at once, those of the next gap seconds run it together, once, when the gap is over.
local function Calm(gap, fn)
	local last, due = nil, false
	local function run()
		due, last = false, now()
		fn()
	end
	return function()
		if due then return end
		local t = now()
		if not last or t < last or t - last >= gap then return run() end
		due = true
		W.After(gap - (t - last), run)
	end
end

local function clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function money(c) return W.MoneyShown(c or 0) end

---------------------------------------------------------------------------
-- (3.0.0) A /reload after an update from a Wuber older than 2.6.0: the game loads a new file only when it starts, so Theme/Flow.lua
-- and Theme/Stack.lua, which every page stands on, are not there yet. Then the window does not open and says so instead, and no
-- card comes by itself. What stands outside the window (that message, the big button's console, the marks on the map) goes on, and
-- is measured in the plain way below until the game has been restarted.
---------------------------------------------------------------------------

-- One line for a macro: no line breaks or pipes, at most `max` bytes.
local function macroSafe(text, max)
	text = S(text)
	if not text then return nil end
	text = text:gsub("[\r\n|]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	if text == "" then return nil end
	return W.Clean(text, max or 200)
end

local function setShown(region, shown)
	if shown then region:Show() else region:Hide() end
end

---------------------------------------------------------------------------
-- Reading the network's data (plain values only)
---------------------------------------------------------------------------

local STATE_ORDER = { open = 1, busy = 2, paused = 3 }

local function driverView(d)
	if type(d) ~= "table" then return nil end
	local name = S(d.name)
	local key = S(d.key) or (name and W.Key(name))
	if not (name and key) then return nil end
	local x, y = N(d.x), N(d.y)
	if x and x > 1 then x = x / 1000 end
	if y and y > 1 then y = y / 1000 end
	local state = S(d.state)
	if not STATE_ORDER[state or ""] then state = "paused" end
	-- (3.0.0) a row passed on by others says what its driver said themselves earlier. To look at only
	local rank, team, badge, titled = N(d.rank), N(d.team), S(d.badge), S(d.service)
	local facts
	if W.RINGS_ON and d.told == true then facts = W.Mod("Net.RingRider").facts end -- rings
	if facts then
		local r, c, b, s = call(facts, d)
		rank, team, badge, titled = rank or N(r), team or N(c), badge or S(b), S(s) or titled
	end
	-- (team nil: unknown, no helpers line either way)
	if team then team = clamp(math.floor(team), 1, 3) end
	local service, searched = W.ShowService(titled, name) -- (searched: only where it is not the service that is drawn)
	local queue = N(d.queue)
	if queue then queue = clamp(math.floor(queue), 0, 40) end
	local creator = type(W.IsCreator) == "function" and call(W.IsCreator, key) == true
	local vig = type(W.IsVig) == "function" and call(W.IsVig, key) == true
	-- 2.4: the driver's verified summons (D field 22), 1..99999 or nil
	if rank and (rank < 1 or rank > 99999) then rank = nil end
	return {
		key = key, name = name, short = W.ShowName(name, "driver"), who = W.ShowName(name, "driver", "as"), dest = S(d.dest) or "Unknown",
		price = math.max(0, N(d.price) or 0), service = service, searched = searched, state = state,
		team = team, seats = N(d.seats), heard = N(d.heard), mapID = N(d.mapID), x = x, y = y,
		ahead = N(d.ahead), -- (3.0.0) riders before you with an open driver, 1 or 2 (D field 28)
		badge = badge, queue = queue, creator = creator, vig = vig, raw = d,
		rank = rank and math.floor(rank) or nil,
		onCall = W.Plain(d.onCall) == true or nil,
		wuberHour = W.Plain(d.wuberHour) == true or nil,
		-- the Warlock who casts, when the one riders talk to isn't one
		summoner = (S(d.summoner) and W.Key(S(d.summoner)) ~= key) and W.ShowName(S(d.summoner), "driver") or nil,
	}
end

local function sortDrivers(list)
	-- (2.9.15) d.letDown also: known from others alone and not asked yet whether a whisper gets there
	for _, d in ipairs(list) do d.letDown, d.orderPrice = W.LetDown(d.key) or d.raw.told == true and W.Unchecked(d.key), W.OrderPrice(d) end
	table.sort(list, function(a, b)
		-- (2.9.6) known only from others' tables: below every open driver heard first-hand
		if (a.raw.told == true) ~= (b.raw.told == true) then return W.RowStanding(a) < W.RowStanding(b) end
		local oa, ob = STATE_ORDER[a.state] or 3, STATE_ORDER[b.state] or 3
		if oa ~= ob then return oa < ob end
		-- (2.9.6) who let this player down (no answer, a refusal) after the others in the same state
		if a.letDown ~= b.letDown then return b.letDown == true end
		if (a.wuberHour == true) ~= (b.wuberHour == true) then return a.wuberHour == true end
		if a.orderPrice ~= b.orderPrice then return a.orderPrice < b.orderPrice end -- (2.9.6: a lowered price settles first)
		-- the creator first among drivers of the same price
		if a.creator ~= b.creator then return a.creator == true end
		local ta, tb = W.TieRank(a.key), W.TieRank(b.key)
		if ta ~= tb then return ta < tb end
		return a.key < b.key
	end)
	return list
end

-- Every driver heard, in the order the rider has for the driver list (UI.Rider.ListBar), or the one asked for. "list" (3.0.0, the
-- usual one) is W.DriverList's: who can summon now first, then the price, and a very low fare behind everybody who is as
-- ready, so it leads no page. "best" is W.DriverList's too: whom Wuber picks by itself. Any
-- other: open first, then busy, then paused; within each the cheapest first, and there a very low fare stands where it
-- belongs. "any": all of them in no order that means something, for a count or a yes or no (sorting forty drivers is most of what
-- this costs).
-- "rows" (3.0.3): the engine's own rows, read only, no view made of any: for what is asked again and again and draws no name (the
-- minimap button's lights: the views of 120 drivers are 170 KB of garbage).
-- UI.Drivers(1): just the first one that has a view, in no order (what "is anyone heard" needs: the signal bars ask it at
-- every redraw, and a view of all forty is a lot to make for a yes or a no); the list is empty exactly when the full list is.
function UI.Drivers(atMost, order)
	local src
	if not (order or atMost) then
		order = nil
		if order == "best" then order = "list" end -- (the player's "best" is the list to look through)
	end
	local engine = type(W.DriversSorted) == "function"
	local best = (order == "list" or order == "best") and engine and not atMost and type(W.DriverList) == "table" and call(W.DriverList.Sorted, order)
	if type(best) == "table" then
		src = best
	elseif engine then
		local list = call(W.DriversSorted)
		if type(list) == "table" then src = list end
	end
	if not src then
		src = {}
		if type(W.drivers) == "table" then
			for _, d in pairs(W.drivers) do src[#src + 1] = d end
		end
	end
	if order == "rows" then return src end
	local out, seen = {}, {}
	for _, d in ipairs(src) do
		local v = driverView(d)
		if v and not seen[v.key] then
			seen[v.key] = true
			out[#out + 1] = v
			if atMost and #out >= atMost then return out end
		end
	end
	return (src == best or order == "any") and out or sortDrivers(out)
end

function UI.Driver(key)
	if not key or type(W.drivers) ~= "table" then return nil end
	local d = W.drivers[key]
	if not d and W.Key then d = W.drivers[W.Key(key) or ""] end
	return driverView(d)
end

local RIDE_RANK = { requesting = 1, accepted = 2, invited = 3, ingroup = 4, summoning = 5, portal = 6, arrived = 7, paying = 8, done = 9 }
local ENDED = { done = true, declined = true, cancelled = true, timeout = true, failed = true }

local function rideView()
	local r = W.ride
	if type(r) ~= "table" then return nil end
	local v = {
		id = S(r.id) or tostring(r), driver = S(r.driver) or W.L["your driver"], driverKey = S(r.driverKey),
		dest = S(r.dest) or W.L["your destination"], price = N(r.price), state = S(r.state) or "requesting",
		wuberHour = W.Plain(r.wuberHour) == true or nil,
		at = N(r.at), eta = N(r.eta), etaAt = N(r.etaAt), stage = S(r.stage), reason = S(r.reason), unreached = W.Plain(r.unreached) == true,
		service = S(r.service) and W.ShowService(S(r.service), S(r.driver)) or nil, summonUp = W.Plain(r.summonUp) == true,
		finishing = W.Plain(r.finishing) == true,
		unheard = r.toldNoSummon ~= nil and r.toldNoSummon == r.stage, summonFailed = W.Plain(r.summonFailed) == true, grouped = W.Plain(r.grouped) == true,
		stars = N(r.stars), rated = W.Plain(r.rated) == true, raw = r,
		position = N(W.RidePlace(r)), saved = N(r.saved),
		-- who to pay: the summoner who cast you; who casts, when not the driver
		-- (2.7.1 W.ShowName: a name drawn is shown by it; the payee, not the short word saved with it, so one player is one number)
		payto = (S(r.payto) or S(r.payee)) and (S(r.payee) and W.ShowName(S(r.payee), "driver") or W.ShowName(S(r.payto), "driver")) or nil,
		summoner = S(r.summoner),
	}
	v.short = S(r.driver) and W.ShowName(S(r.driver), "driver") or W.Short(v.driver)
	v.who = S(r.driver) and W.ShowName(S(r.driver), "driver", "as") or v.driver -- the driver's whole name as drawn
	if v.summoner and W.Key(v.summoner) == (v.driverKey or W.Key(v.driver)) then v.summoner = nil end
	if v.summoner then v.summoner = W.ShowName(v.summoner, "driver") end
	v.rank = RIDE_RANK[v.state] or 0
	-- the summon is up and waiting to be accepted
	v.portalUp = v.state == "portal" or (v.state == "summoning" and v.summonUp)
	return v
end
UI.Ride = rideView

local function rideActive(rv)
	rv = rv or rideView()
	return rv ~= nil and not ENDED[rv.state]
end

-- What flying costs, against the summon (the author, 18 Nov: "money saved vs flight paths"):
-- "Flying here costs 23s · this summon really costs 27s" (really = fare + tip - cost).
-- A's W.FlightCost(from, to) -> copper, exact (1 = what a flight master showed on this account;
-- anything else is never shown; from nil = where the player stands); the ride carries
-- flightCost / flightExact from request time; W.Stats().flightSaved is the lifetime. No number
-- we can't back: no cost, no line. (W.db.uiFlight* only stand in while the engine has none.)

local function myKey() return W.myKey or (W.Key and W.Key(call(W.UnitName, "player"))) end

local function inGroup() return call(W.InGroup) == true end
local function inGroupWith(key)
	if type(W.InGroupWith) ~= "function" then return false end
	return call(W.InGroupWith, key) == true
end

-- On the network (2.6.5) = this client can whisper: in the channel, or logged in with the whisper path open (the whisper
-- rounds' own test, Net.Discovery W.WhisperRound: saved data loaded and the account not "can't send"). Not the channel
-- state: a channel being joined, refused and repaired, given up, or tried again after a wait (Net.Base) is still the
-- network, because whispers carry it. Offline only before login or when no addon message can be sent.
-- (W.OnNetwork keeps its exact meaning, in the channel, for the Net code and the diagnostics.)
local function onNetwork()
	if type(W.OnNetwork) ~= "function" then return true end
	if call(W.OnNetwork) ~= false then return true end
	return W.loggedIn == true and W.db ~= nil and not (type(W.net) == "table" and W.net.cantSend)
end

local function cancellable(rv)
	return rv and not ENDED[rv.state] and rv.rank < RIDE_RANK.arrived
end

---------------------------------------------------------------------------
-- UI.Act: a click on a screen becomes a named action (Mod.Acts) of the file that owns the screen
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- A list of data that is filled again at each redraw: UI.ItemAt, UI.CutAfter
---------------------------------------------------------------------------

-- UI.Still(mod) -> still: for a list whose rows go or move while the mouse stays where it is. After that no row of it takes a click for
-- half a second, so the second half of a double click never does the same to the next player. (The slots and the toasts have their own.)
--   still                      stands in for mod: T.ItemRow(host, { mod = still }), b:Offer(offer, still), UI.Act(still, name, arg).
--                              An act that comes too soon does nothing and answers false, "soon"
--   still:Drawn(list, ...)     at each redraw, the lists of items ({ id =, offer = }) the page shows, from the top down: a row that went,
--                              moved, came in between, or whose button says something else is one nobody can have read yet
--   still:Moved()              anything else that puts other buttons under the mouse: the page opened
--   UI.Still(mod2, still)      another file's acts on the same page: the two wait together
do
end

---------------------------------------------------------------------------
-- UI.Block: one file puts a block on another file's page without touching it
---------------------------------------------------------------------------
-- The file that draws it:   UI.Block("home", "eats", { Data = fn(arg, out) -> out or nil, Build = fn(parent) -> part,
--                               Paint = fn(part, data, foot), Foot = fn(parent) -> part })
-- The page, at each redraw: UI.BlockArg("home", { place =, text = })   what the page shows now, handed to every Data
--                           column:Blocks("home", { "search", "eats", ... })   (T.Column asks UI.BlockParts), or
--                           UI.BlockPart("home", "chip", parent)   for a block that stands beside something.
-- Data gives nil: the block is hidden and takes no room. Foot (optional) is a part for the page's own pinned foot; only the
-- first block in the page's order that shows and has one gets it, and only then does Paint get it as foot.
-- Part and foot are on screen before Paint gets them, so it can lay a slot on its button; what Paint hides stays hidden till
-- the next redraw, and a foot it hid (a button without an offer) leaves the page's foot to the next block.
-- A block is built when it is first shown. An error in one hides that block alone, and is reported.
do

end

---------------------------------------------------------------------------
-- UI.HomeView: which half of Ride home shows
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- What the rider is looking at (for ring discovery): one answer, so the engine never reads a screen
---------------------------------------------------------------------------

local places = {}

-- The "Where to?" view as it stands on the page (nil when it is not up). A page that drew its places but whose view or
-- places can't be found any more (it was rebuilt or renamed) is said out loud: riders would otherwise just find fewer drivers.
local function whereUp()
	if ui.filter or ui.homeList or W.Advanced() then return false end
	local home = type(ui.screens) == "table" and rawget(ui.screens, "home") or nil -- (rawget: asking never builds the page)
	local view = type(home) == "table" and home.where or nil
	local drawn = type(ui.whereTiles) == "table"
	if type(view) ~= "table" or type(view.IsVisible) ~= "function" then
		if drawn then W.Error("UI.RiderPlaces", "\"Where to?\" showed its places, but its view is not where this looks for it") end
		return false
	end
	if W.Plain(view:IsVisible()) ~= true then return false end
	if W.RINGS_ON and not drawn then W.Error("UI.RiderPlaces", "\"Where to?\" is up, but it never said which places it shows") end -- rings
	return drawn
end

-- UI.RiderPlaces() -> { picked =, tiles = { { place =, served = } }, open = }: the places the rider is looking at now.
-- picked: the place her driver list is narrowed to; nil when she looks at every place. A tile chosen on "Where to?" is NOT
-- picked (all its tiles are looked at together) but chosen, as is a place that was typed (3.0.0). tiles: up to three places of "Where to?" (served: an open driver she heard
-- herself goes there within her limit), open: how many such drivers it counted; both nil when "Where to?" is not up.
-- Never nil and never an error; what is wrong is reported through W.Error. Read only: it is one table, filled again by the
-- next call, and tiles is the page's own list.
function UI.RiderPlaces()
	local f = ui.filter
	places.picked = type(f) == "table" and S(f.place) or nil
	places.chosen = S(ui.wherePlace)
	local up = whereUp()
	places.tiles = up and ui.whereTiles or nil
	places.open = up and (N(ui.whereOpen) or 0) or nil
	return places
end

---------------------------------------------------------------------------
-- The Fold: unfolded, the window is two panes of WIN_W side by side (the primary pane
-- on the left keeps every folded page and every secure pill; the side pane opens to its right)
---------------------------------------------------------------------------

Mod.ENDED = ENDED
Mod.N = N

-- (the map in front) A frame that has to be drawn over the game's open world map: given the strata and level it wants, the
-- strata and level that also beat the map where the map is shown (a map raised to the top of FULLSCREEN_DIALOG, say, by the
-- game opening it after the frame was placed), plus a key for the layout signature so a place is redone when the map's layer
-- changes. Levels stop at 10000. Layer changes of a secure frame are the caller's, out of combat only.
local STRATA_RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local STRATA_BY_RANK = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
function Mod.StrataRank(strata)
	return STRATA_RANK[strata] or 0
end
function Mod.OverMap(strata, level, needKey)
	local map = type(WorldMapFrame) == "table" and WorldMapFrame or nil
	if not (map and type(map.IsShown) == "function" and type(map.GetFrameStrata) == "function" and type(map.GetFrameLevel) == "function") then
		if needKey == false then return strata, level end
		return strata, level, ""
	end
	local okS, shown = pcall(map.IsShown, map)
	if not okS or W.Plain(shown) ~= true then
		if needKey == false then return strata, level end
		return strata, level, ""
	end
	local okA, ms = pcall(map.GetFrameStrata, map)
	local okL, ml = pcall(map.GetFrameLevel, map)
	ms, ml = okA and W.Plain(ms) or nil, okL and N(ml) or nil
	local mr, sr = STRATA_RANK[ms or ""], STRATA_RANK[strata] or 0
	if not (mr and ml) then
		if needKey == false then return strata, level end
		return strata, level, ""
	end
	if mr > sr then strata, sr = ms, mr end
	if mr == sr and level <= ml then
		level = math.min(10000, ml + 100)
		if level <= ml and sr < #STRATA_BY_RANK then
			sr = sr + 1
			strata = STRATA_BY_RANK[sr]
		end
	end
	if needKey == false then return strata, level end
	return strata, level, ("M%s:%d"):format(tostring(ms), ml)
end
-- (2.9.1) Where UIParent's bottom-left corner is on the screen, in screen units (its GetLeft/GetBottom times its effective
-- scale). The game puts it at 0,0, but a UI addon may move or shrink UIParent (the middle screen of three, a 16:9 frame on an
-- ultrawide screen): a frame laid over another by that one's GetLeft/GetBottom from UIParent's BOTTOMLEFT then lands that far to
-- the side. Callers take it off their offsets (UI.Secure's overlays, the Drive button's dock).
function Mod.ScreenOrigin()
	local up = UIParent
	if not up then return 0, 0 end
	local ue = N(up:GetEffectiveScale())
	if not (ue and ue > 0) then return 0, 0 end
	local l, bt
	if type(up.GetRect) == "function" then
		l, bt = up:GetRect()
	else
		l, bt = up:GetLeft(), up:GetBottom()
	end
	return (N(l) or 0) * ue, (N(bt) or 0) * ue
end
---------------------------------------------------------------------------
-- UI.MayOpen: one rule for everything that opens by itself (what is left of it in 3.0: Skip the bird beside the open flight map, a crew
-- invitation, the pay window, toasts), and for the tip and the guide the player asks for. The common rules are answered
-- here once; each thing adds its own (a ride, a flight, room).
---------------------------------------------------------------------------

-- the order they give way in: a thing waits for anything already up that stands before it (or beside it: the tip
-- and the guide wait for each other). Skip the bird comes first (the player's own journey).
-- A name not listed waits for all of them.
local GATE = {
	LOGIN = 2, -- seconds after login before anything opens by itself (a thing with a longer delay keeps its own)
	order = { "bird", "splash", "bug", "wrapped", "tip", "coach", "crew", "rank", "toast" },
	-- (bug and wrapped never open by themselves; they only must not be covered, so every self-opening thing but the journey waits for them.
	-- milestone: nobody waits for it; GLOW UP asks by that name whether it may play)
	rank = { bird = 1, splash = 3, bug = 3, wrapped = 3, pay = 3, tip = 4, coach = 4, rank = 4, crew = 5, milestone = 6, toast = 8 },
	-- the rules a thing does not ask: Skip the bird lives on the flight map; the
	-- pay window asks only for combat, a cinematic and the map (money is owed); a toast has no login wait; a ride toast ("toastnow", the
	-- player must act at once) waits for a cinematic only
	skip = {
		bird = { map = true },
		alertAsk = { map = true, other = true }, -- (2.9.9) the alert character's question (Drive.Bell), a popup of the game's own: that window is often left alone with a card or the map open
		mini = { login = true, map = true, other = true, npc = true }, -- the console's Main window pill (a real click): refused in a fight or a cinematic only
		pay = { login = true, other = true, npc = true }, toast = { login = true }, toastnow = { combat = true, login = true, map = true, other = true, npc = true },
	},
	loginAt = nil,
	-- what asks the quiet rules too (W.QuietWhy: a loading screen, a dungeon, away): news and celebrations
	calm = { toast = true, milestone = true },
	-- what the player's switch "No pop-ups" keeps away (UI.OnlyWhenOpened). Never a ride, a payment, the crew, a warning, or a card inside
	-- the window the player opened
	offers = { bird = true },
	-- lets[name][what] = true: what does not wait for name although name stands before it (it never covers what). A crew offer waits for no
	-- card that stands there until the player closes it: their captain is waiting
	lets = { tip = { crew = true }, coach = { crew = true } },
	cinematicAt = nil, -- set by CINEMATIC_START, cleared by CINEMATIC_STOP (a stop that never came ends by itself; a movie is read from MovieFrame)
	CINEMATIC_MAX = 600,
}

local function frameUp(f)
	return type(f) == "table" and type(f.IsShown) == "function" and W.Plain(call(f.IsShown, f)) == true
end
local function namedUp(name) return frameUp(rawget(_G, name)) end
local function visibleUp(f)
	if type(f) ~= "table" then return false end
	if type(f.IsVisible) == "function" then return W.Plain(call(f.IsVisible, f)) == true end
	return frameUp(f)
end

-- is that thing on screen now (the frames by their names: asking a module for its card could build it)
GATE.up = {
	bird = function()
		return false
	end,
	splash = function() return ui.splashing and true or false end,
	tip = function() return namedUp("WuberTipCard") end,
	coach = function() return ui.coaching and true or false end,
	-- (frames asked by name or by what a module says it shows: asking a module for its card could build it; IsVisible, because the
	-- report sits inside the window)
	rank = function() return visibleUp(ui.rankCard) end,
	crew = function() return visibleUp(rawget(_G, "WuberCrewOffer")) end,
	bug = function() return visibleUp(rawget(_G, "WuberBug")) or visibleUp(rawget(_G, "WuberFeedback")) or visibleUp(rawget(_G, "WuberClaim")) end,
	wrapped = function()
		return false
	end,
}

-- a cinematic or a movie plays (the game hides the whole interface for it)
local function inCinematic()
	local at = GATE.cinematicAt
	if at and now() - at < GATE.CINEMATIC_MAX then return true end
	if namedUp("CinematicFrame") or namedUp("MovieFrame") then return true end
	for _, name in ipairs({ "InCinematic", "IsInCinematicScene" }) do
		local fn = rawget(_G, name)
		if type(fn) == "function" and W.Plain(call(fn)) == true then return true end
	end
	return false
end

-- the player has the world map open (read only: never shown, hidden, moved or given another map from here)
local function mapUp()
	local m = rawget(_G, "WorldMapFrame")
	return frameUp(m)
end

function UI.InCinematic() return inCinematic() end

-- (2.9.5) the Dialogue UI addon's window for talking to an NPC is open: it hides the game's interface, and with it every card of
-- ours. UI.MayOpen holds what opens by itself until it closes ("other", "npc"). Never held: ride and driver notes the player must
-- act on ("toastnow": a paying rider, a summon), the pay window and the player's own click. False without that addon.
function UI.NpcWindowUp()
	local f = rawget(_G, "DUIQuestFrame")
	if type(f) ~= "table" or type(f.IsShown) ~= "function" then return false end
	local fine, shown = pcall(f.IsShown, f) -- (plain pcall: another addon's error is not written down as ours)
	return fine and W.Plain(shown) == true
end

-- (2.9.5) UI.OnlyWhenOpened() -> true while the player's switch "No pop-ups" is on ("Only when I open it" until 3.0)
function UI.OnlyWhenOpened() return type(W.db) == "table" and W.db.onlyWhenOpened == true end

-- UI.MayOpen(what) -> true | false, reason, who. reason: "quiet" (No pop-ups) | "combat" | "cinematic" | "loading" | "instance" | "away" | "login" | "map" | "restart" (UI.NeedsRestart) | "other" (who: the thing it waits for).
-- Read only: it asks, it never shows or hides anything, so it is safe in a fight and around secure frames.
function UI.MayOpen(what)
	local skip = GATE.skip[what] or {}
	if GATE.offers[what] and UI.OnlyWhenOpened() then return false, "quiet" end
	if not skip.combat and inCombat() then return false, "combat" end
	if inCinematic() then return false, "cinematic" end
	if not skip.npc and UI.NpcWindowUp() then return false, "other", "npc" end
	local quiet = GATE.calm[what] and W.QuietWhy()
	if quiet then return false, quiet end
	if not skip.login and (not GATE.loginAt or now() - GATE.loginAt < GATE.LOGIN) then return false, "login" end
	if not skip.map and mapUp() then return false, "map" end
	if skip.other then return true end
	-- news never pushes a toast that is not news off the screen ("Accept the summon"): it waits until that one has gone
	if what == "toast" and UI.ToastMatters and UI.ToastMatters() then return false, "other", "toast" end
	local mine = GATE.rank[what] or (#GATE.order + 1)
	for _, name in ipairs(GATE.order) do
		local up = GATE.up[name] -- (2.6.0) a name with no "is it up" answer (the toast) is skipped
		local lets = GATE.lets[name]
		if name ~= what and GATE.rank[name] <= mine and not (lets and lets[what]) and up and up() then return false, "other", name end
	end
	return true
end
W.OnLogin(function() GATE.loginAt = now() end)

-- UI.Gate(what, { rank =, up = fn, skip =, calm =, offer = }) -> true | false: a new name for UI.MayOpen, told by the file that
-- draws the thing. rank: it waits for every name of its own or a smaller rank that is up (none given: last in line). up() -> is
-- it on screen now; an error in it is reported and counts as no. skip: { combat =, login =, map =, npc =, other = }, the rules it
-- does not ask. calm: it asks the quiet rules too. offer: "No pop-ups" keeps it away.
-- A name that is already there keeps its place and its rules for good: only how to ask for it (up) can be told anew.
do
end

-- UI.WhenMayOpen(what, fn, opts): calls fn() as soon as UI.MayOpen(what) says yes (at once when it already does), looking again every
-- opts.every seconds (1). opts.max: give up after that many seconds (nil: never). opts.key: a newer call with the same key (default: what)
-- replaces the older one, so two timers never race. opts.override(reason, waited): true to go ahead anyway (the pay window after 20 s
-- of an open map). Returns a token table; token.cancelled = true stops it.
local waits = {}
function UI.WhenMayOpen(what, fn, opts)
	opts = type(opts) == "table" and opts or {}
	local key = opts.key or what
	local w = { since = now(), what = what, held = waits[key] and waits[key].held } -- (a newer one in its place: that one has been held back so far)
	waits[key] = w
	local function step()
		if waits[key] ~= w then return end
		if w.cancelled then
			waits[key] = nil
			return
		end
		local okNow, why, who = UI.MayOpen(what)
		if who == "npc" then w.since = w.since + (opts.every or 1) end -- (a long talk with an NPC does not use up the wait)
		local waited = now() - w.since
		local go = okNow
		if not go and type(opts.override) == "function" then go = call(opts.override, why, waited) == true end
		if go then
			waits[key] = nil
			fn()
			return
		end
		w.held = who or why or "?"
		if opts.max and waited >= opts.max then
			waits[key] = nil
			return
		end
		W.After(opts.every or 1, step)
	end
	step()
	return w
end

-- what the game does that puts a self-opening thing away without the player: a fight, a cinematic, a movie. Each thing that opens by
-- itself listens to W.Listen("MAYOPEN_CLOSED", fn(reason)) and puts itself away NOT SEEN, then asks again through UI.WhenMayOpen.
function UI.GameClosed(reason) W.Fire("MAYOPEN_CLOSED", reason) end
W.On("PLAYER_REGEN_DISABLED", function() UI.GameClosed("combat") end)
for _, ev in ipairs({ "CINEMATIC_START" }) do
	W.On(ev, function()
		GATE.cinematicAt = now()
		UI.GameClosed("cinematic")
	end)
end
for _, ev in ipairs({ "CINEMATIC_STOP" }) do
	W.On(ev, function() GATE.cinematicAt = nil end)
end

---------------------------------------------------------------------------
-- Cards outside the window: where they stand, and the four
-- questions they ask before they come (in a raid or instance, a summon waiting, a raid summon, driving)
---------------------------------------------------------------------------
do

end

---------------------------------------------------------------------------
-- UI.Float: a card outside the window (tips, news, the flight card, offers): one frame, one place finder, one way to close
---------------------------------------------------------------------------
-- UI.Float(frameName, opts) -> card, the frame of that name (made once, hidden). opts:
--   what      its name for UI.MayOpen; none: only a click of the player opens it
--   near      "window": beside Wuber's window and moving with it (at the top middle while it is shut); "top": the top middle of
--             the screen; or a function that gives the frame to stand beside, never over (the flight map)
--   at        fn(card) -> left, bottom: the place the player dragged it to (from UIParent's lower left corner, in its units);
--             used as it is while the whole card is on the screen there
--   width     320 when none is given
--   title     its words; card:SetTitle(text) changes them
--   never     an offer: the "Don't show again" link under everything; mod: the module whose Acts it runs (needed with it). The
--             card closes after it, unless the act answers false
--   closeTip  what the x does, for its tooltip
--   layer     the lowest layer it is drawn on ("FULLSCREEN_DIALOG"); without it as low as "HIGH"
--   solid     true: nothing shows through (over a page with words)
--   edge      a colour: a line of that colour all round, as strong at the foot as at the top
--   room      a number, or fn(card): the height it looks for a place for, when its tallest page is taller than this one. Its upper left
--             corner then stays where it is while the pages change
--   drag      true, or fn(left, top) told where the player left it: it can be dragged, out of a fight. card.put = { left, top } is that
--             place (set it before Open for one that was saved): used before any other, whole on the screen, its top kept whatever is in it
--   follow    true: a place from `at` belongs to the window: the card goes along while the window is dragged
--   onClose   fn(byPlayer), once each time it goes away: true for the x and the link
-- card.column (a T.Column) takes the content. The card is as tall as that; a column that changes its height moves the card.
-- card:Open(asked) -> true | false, why, who: asks UI.MayOpen first, but not for the player's own click (asked = true); why "room":
--   there is no place beside its frame. card:Close(byPlayer) fades it out. card:Why() -> what holds it back now (nil: nothing).
--   Never card:Show(): it is taken for Open(true), and reported.
-- Its place: clear of every button that asks, spends or casts and of the big button, in a fight too; as far as there is room also
-- of the small console, the window, toasts, the minimap, other cards, the chat and the bars. What it can't stand clear of, the open world
-- map too, it is drawn over, and UI.Cover is told: on from its opening until it is off the screen, the fade included. It looks again once a
-- second and when the window moves. While the mouse is on it only its size may change. A fight or a cinematic doesn't close it:
-- a card that must go then listens to MAYOPEN_CLOSED.

-- (2.9.9) The most a click on a button with a price agrees to. A list changes under the player's hand, and a dearer price that
-- was drawn a moment ago has not been read yet: it counts once it has stood on the button for READ_TIME. A lower one counts
-- at once, and so does the first price of a page or a choice the player has just opened. ReadPrice(same) is one button's
-- memory (same(a, b): do two names mean one place or Mage; default: equal):
--   Say(what, copper)   the button is drawn with this price for this place or Mage; copper nil: it says no price now
--   Pick(most, till)    the player opened the page or picked another choice: that one's price counts at once. The one the
--                       button already had keeps its memory, and a rise still too new starts to count from now. most: what the
--                       player has read of it where it was picked (a tile); a price above that is one that has only just risen.
--                       till (3.0.0): when the page went off the screen, if it did: nobody read anything after that.
--   Read(what)          the most a click agrees to; nil: this one was never drawn with a price
--   Forget()            the player has just been told that the price is another one: the next one drawn counts at once
-- Opening the window is a Pick. What was not drawn for READ_KEEP is forgotten.
local READ_TIME, READ_KEEP = 2, 300
function Mod.ReadPrice(same)
	local P, r, picked, opens, upTo = {}, nil, true, ui.opens, nil -- upTo: Pick's most; r = { what, copper, high, since, at }: high since `since` waits to count
	local function settle(t)
		if r and r.since and t - r.since >= READ_TIME then r.copper, r.since = r.high, nil end
	end
	local function known(what) return r ~= nil and what ~= nil and (r.what == what or (same ~= nil and same(r.what, what) == true)) end
	function P.Pick(most, till)
		settle(till or now())
		picked, upTo, opens = true, N(most), ui.opens -- (3.0.0: the pick that opened the window is no older than the window)
		if r then r.since = nil end
	end
	function P.Say(what, copper)
		local t = now()
		if opens ~= ui.opens then opens = ui.opens P.Pick() end
		copper = N(copper)
		if not (what and copper) then
			if r then settle(t) r.since = nil end
			return
		end
		if r and t - r.at > READ_KEEP then r = nil end
		if not r or (picked and not known(what)) then
			if picked and upTo and copper > upTo then
				r = { what = what, copper = upTo, high = copper, since = t }
			else
				r = { what = what, copper = copper }
			end
		elseif not known(what) then -- (the button went on to another one by itself: nothing of it has been read)
			r = { what = what, copper = -1, high = copper, since = t }
		else
			settle(t)
			if picked and upTo and r.copper > upTo then r.copper, r.since = upTo, nil end -- (read since then: the lower price of the tile)
			if copper <= r.copper then
				r.copper, r.since = copper, nil
			elseif not r.since or copper > r.high then
				r.high, r.since = copper, t
			else
				r.high = copper
			end
		end
		r.at, picked, upTo = t, false, nil
	end
	function P.Read(what)
		if not known(what) then return nil end
		settle(now())
		return r.copper
	end
	function P.Forget() r, picked, upTo = nil, true, nil end
	return P
end

Mod.RIDE_RANK = RIDE_RANK
Mod.S = S

Mod.call = call
Mod.cancellable = cancellable
Mod.Calm = Calm
Mod.driverView = driverView
Mod.inCombat = inCombat
Mod.inGroup = inGroup
Mod.inGroupWith = inGroupWith
Mod.macroSafe = macroSafe
Mod.money = money
Mod.myKey = myKey
Mod.now = now
Mod.onNetwork = onNetwork
Mod.rideActive = rideActive
Mod.rideView = rideView
Mod.safeScript = safeScript
Mod.setShown = setShown
Mod.ui = ui
