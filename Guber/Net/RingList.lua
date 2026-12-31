if select(2, ...).OFF then return end -- Module: Net.RingList
-- Purpose: The list message (kind M) and the extra fields at the end of the question (kind Q) of the rings build, driver
--   side: the codec (building, reading and cleaning them), the lighthouse (an open driver gives her ring's list to riders,
--   pushes changes, gives a second opinion) and the driver-to-driver pull (what she does with pulled rows).
--   Part of the rings build: all of it sits behind TWO switches in Core.Base (both off): W.RINGS_ON (the whole build) and
--   W.RINGS_LISTS_ON (the list message and the new Q fields; needs W.RINGS_ON). It does nothing at load but define
--   functions and its constants table. With either switch off an M is an unknown kind, as today.
-- API: Mod.on, Mod.ensure, Mod.code, Mod.codesOf, Mod.letter, Mod.encodeRow, Mod.decodeRow, Mod.buildM, Mod.parseM,
--   Mod.qFields, Mod.parseQ, Mod.K; Mod.subscribers, Mod.subscribed, Mod.provisional, Mod.stats, Mod.HeldPoolSize; for the hooks: Mod.tick,
--   Mod.asked, Mod.heard, Mod.checkFields, Mod.checkQ, Mod.provSlot; for the trust part: Mod.dropFrom; the packed list
--   (2.6.5): Mod.packRow, Mod.unpackRow, Mod.buildZ, Mod.parseZ, Mod.verFor, Mod.heardZ; the code list (2.6.5): Mod.packCode,
--   Mod.unpackCode, Mod.buildI, Mod.parseI, Mod.peekI, Mod.seqChar, Mod.codesOn, Mod.heardI
-- Internals: K (the constants table), S (the state), registered, stage, offerRows, ringRows, heldRows, lacking, lighthouse,
--   secondOpinion, driverCheck, owe, detect, pushOwed, pull, addProv, step, placeFlag, readHeader (also Mod.readHeader), noteNamed
-- Uses: Core.Base (looked up when called: Net.Base, Net.Beacons, Net.Discovery, Net.Rings, Net.RingBudget; optional: Net.RingGuard,
--   Net.RingTrust, Net.RingRider)
-- Later: Net.Inbox and Net.Beacons call in through one-line hooks (marked "-- rings"); Net.RingRider builds on the codec
-- Events: none at load; the kind M is registered (W.NetKind) the first time a call finds both switches on
-- Standalone: no
-- Test: tests/net/rings_list_test.lua
-- From: new in Wuber 2.6.4
-- The wire (Q fields, M, Z, I) and what a sent row means: docs/MODULE-GUIDE.md, the "Net.RingList:" sections (moved there
-- whole; this module was at its line cap). The codec below is the one place that knows it.

local _, W = ...
local Mod = W.Module("Net.RingList", { "Core.Base" })

-- The one table of tunable numbers of this module.
local K = {
	SUBS_MAX = 20,        -- riders one lighthouse serves
	FIRST_MESSAGES = 2,   -- messages of a first answer (up to 6 rows each, any places); what is left is owed and follows
	SUB_KEEP = 260,       -- a subscription ends this long after the last renewal (a rider renews every 200 s, 220 at most (2.6.4: 100), while her
	                      -- window is open: so a closed window costs at most this long of changes; a lost renewal costs a re-subscription,
	                      -- whose first list carries only the rows her codes lack)
	SECOND_GAP = 60,      -- one second opinion per sender in this time
	LIST_GAP = 10,        -- a list, renewal or second opinion answers one sender once in this time (a nearer question only refreshes)
	PENDING_RETRY = 30,   -- a push offer that may have been dropped is staged again after this long
	ASKED_KEEP = 150,     -- an M answering my own question is taken this long after I asked
	PROV_CHECK_AFTER = 45, -- a pulled (provisional) row is checked by me once it is this old
	PROV_MAX = 60,        -- provisional rows held
	PROV_PER_SENDER = 6,  -- ... from one informant
	PROV_LIFE = 360,      -- ... and how long one lives unchecked (2.6.5: was 180; a ring check comes about every 60 s now, and only every
	                      -- other one checks a pulled row, so 180 s let most of them lapse unchecked)
	NAMES_MAX = 3,        -- names in the K a full or other-place lighthouse gives
	MAX_ROWS = 6,         -- rows in one M
	MAX_BYTES = 250,      -- bytes of one M
	PLACE_MAX = 32,       -- bytes of a place
	PLACES_BYTES = 60,    -- bytes of f3 (the places of one message, joined by ";" (W.Encode strips "|" from a field, so the wire cannot carry it); the encoder keeps 60 bytes of a field)
	AGE_MAX = 999,        -- age in seconds on the wire
	CODES_SEND = 30,      -- codes put in a field (W.Encode keeps 60 bytes of a text field)
	CODES_RECV = 40,      -- codes read from a field
	PROV_TO_RIDERS = false, -- pulled (provisional) rows are not given to riders: a driver's check answer is hearsay to me, and a lying
	                      -- driver's invented names would reach the riders of honest lighthouses (they are still checked and used for my ring)
	PACKED_ON = true,     -- 2.6.5: the packed list (kind Z). false: no field 7 in my questions, no Z sent, a Z received is ignored
	PACKED_MIN_VER = "2.6.5", -- the first release that reads a Z: sent only to an asker whose question carries this version or a newer one
	PACKED_ROWS = 12,     -- rows in one Z (what a first answer of FIRST_MESSAGES M holds)
	CODES_ON = true,      -- 2.6.5: the code list (kind I). false: no field 8 in my questions, no I sent, an I received is ignored
	CODES_MIN_VER = "2.6.5", -- the first release that reads an I
	CODE_ITEMS = 40,      -- drivers in one I at most (full rows and code items together; the bytes decide first)
	SEQ_AHEAD = 50,       -- I messages built for one rider beyond the last number her renewal confirmed: past it she gets Z until she renews
	TAB_KEEP = 1800,      -- a rider's table is kept this long after her subscription ended
	TABS_MAX = 40,        -- ... for at most this many riders
	TAB_MAX = 120,        -- drivers in one table: past it the lighthouse empties hers, and the rider ends her token (so both start anew)
	HOLD_AFTER = 90,      -- a subscription this old is settled: only then do changes wait (a rider who has just opened her window gets every change at once, as before)
	PUSH_HOLD = 20,       -- changes for a settled rider who reads I wait this long for more changes ...
	PUSH_FULL = 8,        -- ... or until this many are owed
	GONE_HOLD = 20,       -- ... a driver who closed or left waits this long (as a change does)
	NEW_HOLD = 0,         -- ... and a driver she does not hold from me yet waits only this long: a newly open driver is told at once
	-- 2.6.5, ask in turn (the rider side is Net.RingRider): a rider asks one open driver at a time for her table
	TURN_ON = true,       -- false: a list question with a version is answered as a lighthouse, and a rider keeps one home (the tests of that design)
	TURN_MIN_VER = "2.6.5", -- a list question whose field 7 says this version or a newer one asks for my table
	TABLE_ROWS = 12,      -- rows in one table (one packed list; two M for an asker who reads no packed list)
	TABLE_LONG = "3.0.0", -- (3.0.0) an asker of this version or newer reads one packed list more: with forty drivers three had room for about 32
	TABLE_Z = 3,          -- packed lists in one table at most (14 Dec: 1 Z lost n=40 rows between 5-min "still here"s; riders read 3)
	X_KEEP = 700,         -- (2.6.5) a driver's own X is kept this long: a table's older word of her builds no row (3.0.3: 300 before; who
	                      -- missed the X tells of her while the row lives, 660 s)
	CLOSED_TELL = 300,    -- a driver I held first-hand who closed or left is told as gone in my tables this long
	HINT_GAP = 20,        -- the one name a table question may carry: I ask at most one such name in this many seconds ...
	HINT_SAME = 300,      -- ... and the same name at most once in this long (fifty riders naming one ghost cost one question)
	CHAN_PLACE_MAX = 400, -- (spec B12 v2) a table header's channel place is a whole number from 1 to this; anything else is no place
}
Mod.K = K

-- True when this build carries both switches and both are on. The one question every list hook asks.
function Mod.on()
	if not (W.RINGS_ON == true and W.RINGS_LISTS_ON == true) then return false end
	-- a faulty version in the field (three malformed lists in a minute) switches the lists off for the session (the trust part)
	local tr = W.Mod("Net.RingTrust")
	return not (tr and type(tr.listsOk) == "function" and tr.listsOk() == false)
end

local registered = false

-- Registers the kind M (whisper only) the first time both switches are on; false while they are not. Called from every
-- entry of this module, and once a second by the beacon clock, so an M that comes is known.
function Mod.ensure()
	if not Mod.on() then return false end
	if not registered then
		registered = true
		W.NetKind("M", {}, function(...) return Mod.heard(...) end)
		W.NetKind("Z", {}, function(...) return Mod.heardZ(...) end) -- 2.6.5: the packed list (an older Wuber drops the kind)
		W.NetKind("I", {}, function(...) return Mod.heardI(...) end) -- 2.6.5: the code list (the same)
	end
	return true
end

---------------------------------------------------------------------------
-- The codec (pure functions: no state, no clock)
---------------------------------------------------------------------------

local LETTER = { open = "o", busy = "b", paused = "p", gone = "g", closed = "g", o = "o", b = "b", p = "p", g = "g" }
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

-- The state letter (o b p g) of a driver's state word or of a letter; nil for anything else.
function Mod.letter(state)
	return type(state) == "string" and LETTER[state] or nil
end

local function wholeCopper(price)
	local n = tonumber(price)
	if not n or n ~= n then return 0 end
	n = math.floor(n)
	if n < 0 then return 0 end
	if n > 999999999 then return 999999999 end
	return n
end

-- The check code of a row: two characters 0-9a-z of a hash of key, state letter, price and the row's place (W.NormPlace of
-- the cleaned place, "" when none), so a driver who only moves is news too. Collisions are possible (1,296 values): it only
-- ever says "do I need to be sent this row".
function Mod.code(key, state, price, place) -- (2.7.0: the place as it travels, W.PlaceWireText: a new town hashes as its zone)
	local np = type(place) == "string" and W.NormPlace(W.CleanDest(W.PlaceWireText(place))) or ""
	local s = tostring(key or "") .. "|" .. (Mod.letter(state) or "?") .. "|" .. string.format("%d", wholeCopper(price)) .. "|" .. np
	local h = 5381
	for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end -- exact in a double
	h = (h + math.floor(h / 65536)) % 1296 -- the high bits are folded in: the low ones alone mix badly
	local a = math.floor(h / 36)
	return DIGITS:sub(a + 1, a + 1) .. DIGITS:sub(h - a * 36 + 1, h - a * 36 + 1)
end

-- Codes as the text of a field: a list of two-character codes (or a text of them) cut to CODES_SEND, bad ones left out.
local function codesText(codes)
	local out = {}
	if type(codes) == "string" then
		for c in codes:gmatch("%w%w") do out[#out + 1] = c end
	elseif type(codes) == "table" then
		for _, c in ipairs(codes) do out[#out + 1] = c end
	end
	local good = {}
	for _, c in ipairs(out) do
		if type(c) == "string" and c:match("^[0-9a-z][0-9a-z]$") then
			good[#good + 1] = c
			if #good >= K.CODES_SEND then break end
		end
	end
	return table.concat(good)
end

-- The codes of a field received, in order, at most CODES_RECV; a field that is not whole pairs of 0-9a-z gives none.
local function parseCodes(text)
	local list = {}
	if type(text) ~= "string" then return list end
	text = W.Clean(text, 200)
	if text == "" or #text % 2 ~= 0 or text:find("[^0-9a-z]") then return list end
	for i = 1, math.min(#text, K.CODES_RECV * 2), 2 do list[#list + 1] = text:sub(i, i + 1) end
	return list
end

local function goodName(name)
	local D = W.Mod("Net.Discovery")
	return D and D.goodName(name) or nil
end

local function cleanPlace(text)
	if type(text) ~= "string" then return "" end
	return (W.CleanDest(text):gsub("[|;]", ""))
end

-- One row field read: { name, key, state (a letter), price, age, mark (1 or 0), index (the place index, or nil) }, or nil,
-- why. Nothing is trusted: the name must pass the rule for a name to whisper, the price must be in range, the age is capped,
-- the index is a whole number from 1 to 99.
function Mod.decodeRow(text)
	if type(text) ~= "string" or #text > 100 then return nil, "row" end
	local n, s, p, a, m, ix = text:match("^([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*)$")
	if not n then
		n, s, p, a, m = text:match("^([^:]*):([^:]*):([^:]*):([^:]*):([^:]*)$")
		ix = nil
	end
	if not n then return nil, "row" end
	local name = goodName(n)
	if not name then return nil, "name" end
	if not (s == "o" or s == "b" or s == "p" or s == "g") then return nil, "state" end
	if not (p:match("^%d+$") and #p <= 9 and a:match("^%d+$") and #a <= 9) then return nil, "number" end
	if not (m == "0" or m == "1") then return nil, "mark" end
	local index
	if ix then
		if not (ix:match("^%d+$") and #ix <= 2) then return nil, "index" end
		index = tonumber(ix)
		if index < 1 then return nil, "index" end
	end
	local price = tonumber(p)
	if s == "g" then
		if price ~= 0 then return nil, "price" end
	elseif price < W.MIN_PRICE_HEARD or price > W.Mod("Net.Base").NETK.MAX_PRICE then
		return nil, "price"
	end
	local key = W.Key(name)
	if not key then return nil, "name" end
	return { name = name, key = key, state = s, price = price, age = math.min(tonumber(a), K.AGE_MAX), mark = tonumber(m), index = index }
end

-- (spec B12 v2) A header read: hears = a whole number of 1 or more; the place only from 1 to K.CHAN_PLACE_MAX, else nil.
local function readHeader(v)
	local n = type(v) == "string" and v:match("^[1-9]%d*$") and tonumber(v) or nil
	if not n then return false, nil end
	return true, (n <= K.CHAN_PLACE_MAX) and n or nil
end

-- The places of an f3, cleaned (";" on the wire; a hand-built message may use "|" too); an empty field is one empty place.
local function splitPlaces(text)
	local out, from = {}, 1
	while true do
		local s = text:find("[;|]", from)
		if not s then
			out[#out + 1] = cleanPlace(text:sub(from))
			return out
		end
		out[#out + 1] = cleanPlace(text:sub(from, s - 1))
		from = s + 1
	end
end

-- An M read (the fields W.Decode gave): { hears (bool), what, place (the first place), places = { every place of f3 },
-- unknown = { codes }, rows = { rows, each with its place }, bad = n (rows dropped) }, or nil, why for an unknown what, a
-- places field over K.PLACES_BYTES, or more than K.MAX_ROWS rows (the whole message is dropped). A row whose index points at
-- no place is bad.
function Mod.parseM(fields)
	if type(fields) ~= "table" then return nil, "fields" end
	local what = type(fields[2]) == "string" and W.Clean(fields[2], 4) or ""
	if not (what == "f" or what == "c" or what == "s" or what == "d") then return nil, "what" end
	if #fields - 4 > K.MAX_ROWS then return nil, "rows" end
	local raw = type(fields[3]) == "string" and fields[3] or ""
	if #raw > K.PLACES_BYTES then return nil, "places" end
	local places = splitPlaces(raw)
	local m = { hears = fields[1] == "1", what = what, place = places[1], places = places, rows = {}, bad = 0,
		unknown = what == "s" and parseCodes(fields[4]) or {} }
	local seen = {}
	for i = 5, #fields do
		local row = Mod.decodeRow(fields[i])
		local p = row and places[row.index or 1]
		if row and p and not seen[row.key] then
			seen[row.key] = true
			row.place = p
			m.rows[#m.rows + 1] = row
		else
			m.bad = m.bad + 1
		end
	end
	return m
end

-- The three extra fields of a Q (4, 5, 6): the place, what is asked ("l", "s", "d"), and the codes the asker holds (a list
-- of codes or a text of them). nil for anything else asked.
-- ver (2.6.5, optional): the asker's version as field 7 of a list or second-opinion question, which asks for the packed
-- list (Mod.verFor decides whether it is given); never on a driver's check.
-- sync (2.6.5, optional): field 8 of a list question, the asker's token and the number of the last code list she read (two
-- characters 0-9A-Za-z); only after a version, only on "l".
-- hint (2.6.5, optional): field 9 of a list question that carries a version, one open driver's name (the asker heard her
-- herself, and the asked driver's last table lacked her); field 8 is then empty when there is no sync.
-- held (2.6.5, optional): field 10 "1" of such a question: the asker holds the asked driver's own row (her D), so her table
-- may come without it (Net.Beacons turnAnswer); fields 8 and 9 are then empty when unused.
function Mod.qFields(place, ask, codes, ver, sync, hint, held)
	if not (ask == "l" or ask == "s" or ask == "d") then return nil end
	local out = { cleanPlace(W.PlaceMatch(place)), ask, codesText(codes) } -- (the travelling name: an older copy knows no other)
	if ask ~= "d" and type(ver) == "string" then
		ver = W.Clean(ver, 12)
		if ver ~= "" then out[4] = ver end
	end
	if out[4] and ask == "l" and type(sync) == "string" and sync:match("^%w%w$") then out[5] = sync end
	local h = out[4] and ask == "l" and type(hint) == "string" and goodName(hint) or nil
	if h then
		out[5] = out[5] or ""
		out[6] = h
	end
	if out[4] and ask == "l" and held then out[5], out[6], out[7] = out[5] or "", out[6] or "", "1" end
	return out
end

---------------------------------------------------------------------------
-- The packed list (kind Z, 2.6.5): the codec (pure functions; the wire is in the header)
---------------------------------------------------------------------------

local P = { DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz", STATE = { o = 0, b = 1, p = 2, g = 3 },
	LETTERS = { "o", "b", "p", "g" } }

-- A whole number 0 or more in base 62, shortest form, or filled with "0" to width.
function P.to(n, width)
	local s = ""
	repeat
		local d = n % 62
		s = P.DIGITS:sub(d + 1, d + 1) .. s
		n = (n - d) / 62
	until n == 0
	while width and #s < width do s = "0" .. s end
	return s
end

-- The number of base-62 digits, or nil for an empty text or any other character.
function P.from(s)
	if s == "" or s:find("[^0-9A-Za-z]") then return nil end
	local n = 0
	for i = 1, #s do
		local b = s:byte(i)
		n = n * 62 + (b <= 57 and b - 48 or (b <= 90 and b - 55 or b - 61))
	end
	return n
end

-- One packed row read: the table Mod.decodeRow gives ({ name, key, state, price, age, mark, index }), or nil, why. prev: the
-- price of the row before it. The third value is the price the next row may leave out: this row's price when its first
-- characters could be read (also when its name is bad), nil when they could not. Nothing is trusted, as in an M.
function Mod.unpackRow(text, prev)
	if type(text) ~= "string" or #text < 5 or #text > 60 then return nil, "row", nil end
	local head, index, age = P.from(text:sub(1, 1)), P.from(text:sub(2, 2)), P.from(text:sub(3, 4))
	if not (head and index and age) or head > 55 then return nil, "head", nil end
	local n, s, mark = math.floor(head / 8), P.LETTERS[math.floor(head % 8 / 2) + 1], head % 2
	local price, after = 0, prev
	if s == "g" then
		if n ~= 0 then return nil, "price", nil end
	else
		price = prev
		if n > 0 then
			local digits = text:sub(5, 4 + n)
			price = #digits == n and digits:sub(1, 1) ~= "0" and P.from(digits) or nil
		end
		if not price or price < W.MIN_PRICE_HEARD or price > W.Mod("Net.Base").NETK.MAX_PRICE then return nil, "price", nil end
		after = price
	end
	if index < 1 then return nil, "index", after end
	local name = goodName(text:sub(5 + n))
	local key = name and W.Key(name)
	if not key then return nil, "name", after end
	return { name = name, key = key, state = s, price = price, age = math.min(age, K.AGE_MAX), mark = mark, index = index }, nil, after
end

-- One place of f3 read: a code -> its name (false: a code not known here, never a place made up), else the text.
local function placeRead(seg)
	local code = seg:match("^#(%w%w)$")
	if not code then return cleanPlace(seg) end
	local i = P.from(code)
	local e = i and W.PLACES and W.PLACES[i]
	return type(e) == "table" and e.name or false
end
Mod.placeRead = placeRead

-- A Z read (the fields W.Decode gave): the table Mod.parseM gives for an M of the same rows, or nil, why for an unknown
-- what (a "d" too), a places field over K.PLACES_BYTES, or more than K.PACKED_ROWS rows (the whole message is dropped).
function Mod.parseZ(fields)
	if type(fields) ~= "table" then return nil, "fields" end
	local what = type(fields[2]) == "string" and W.Clean(fields[2], 4) or ""
	if not (what == "f" or what == "c" or what == "s") then return nil, "what" end
	if #fields - 4 > K.PACKED_ROWS then return nil, "rows" end
	local raw = type(fields[3]) == "string" and fields[3] or ""
	if #raw > K.PLACES_BYTES then return nil, "places" end
	local places, known = {}, {} -- (2.6.5: place codes read; a code this copy does not know makes that place's rows bad)
	for seg in (raw .. ";"):gmatch("([^;|]*)[;|]") do
		local p = placeRead(seg)
		places[#places + 1], known[#places + 1] = p or "", p ~= false
	end
	local hears, chanPlace = readHeader(fields[1])
	local m = { hears = hears, chanPlace = chanPlace, what = what, place = places[1], places = places, rows = {}, bad = 0,
		unknown = what == "s" and parseCodes(fields[4]) or {}, cold = what == "f" and type(fields[4]) == "string" and fields[4]:match("^@(%w%w%w%w)$") or nil }
	local seen, prev = {}, nil
	for i = 5, #fields do
		local row, _, after = Mod.unpackRow(fields[i], prev)
		prev = after
		local p = row and known[row.index] and places[row.index]
		if row and p and not seen[row.key] then
			seen[row.key] = true
			row.place = p
			if row.index == 1 then row.index = nil end -- (as an M row of the first place: no index)
			m.rows[#m.rows + 1] = row
		else
			m.bad = m.bad + 1
		end
	end
	return m
end

-- Field 7 of a list or second-opinion question to this driver: my own version, when it reads the packed list; nil when it
-- does not, and nil for a driver whose own D showed a version that does not send it (her question is then byte for byte
-- the 2.6.4 one). A driver I do not hold first-hand (her version is not known yet) gets the field: 2.6.4 does not read it.
function Mod.verFor(key)
	if K.PACKED_ON ~= true or type(W.VERSION) ~= "string" or not W.VerAtLeast(W.VERSION, K.PACKED_MIN_VER) then return nil end
	local d = type(key) == "string" and (W.drivers[key] or (W.hiddenDrivers and W.hiddenDrivers[key])) or nil
	if type(d) == "table" and not d.told and not (d.ver ~= nil and W.VerAtLeast(d.ver, K.PACKED_MIN_VER)) then return nil end
	return W.Clean(W.VERSION, 12)
end

---------------------------------------------------------------------------
-- The code list (kind I, 2.6.5): the codec (the wire and the rules are in the header)
---------------------------------------------------------------------------

local C = {} -- the helpers of the code list (one local for them all)

-- The character of a list number: "0" for none yet, then 1 to 61 and round again.
function C.seq(n)
	if type(n) ~= "number" or n <= 0 then return "0" end
	return P.to((n - 1) % 61 + 1)
end

-- The one driver of a table who has this code, or nil when none or several have it.
function C.owner(tab, code)
	local found
	for key, e in pairs(tab) do
		if e.code == code then
			if found then return nil end
			found = key
		end
	end
	return found
end

-- What a message said of a driver, noted in a table: her code, name, price and place as said. A driver who left stays in the
-- table under the code of a "gone" row at that place (price: the one she had, when the leaving came as a code item; 0 when
-- it came by name), so that her return goes by code too.
function C.note(tab, key, name, letter, price, place)
	tab[key] = { code = Mod.code(key, letter, letter == "g" and 0 or price, place), name = name, price = price, place = place }
end

function C.count(tab)
	local n = 0
	for _ in pairs(tab) do n = n + 1 end
	return n
end

-- Does this client speak the code list? (the switch, the packed list it rides on, and its own version)
function Mod.codesOn()
	return K.CODES_ON == true and K.PACKED_ON == true and type(W.VERSION) == "string" and W.VerAtLeast(W.VERSION, K.CODES_MIN_VER) == true
end

-- One code item read at byte at of a code field: { code, state, mark, index (0: the place she holds), age, price (nil: the
-- price she holds) } and its length in bytes; or nil, why. Nothing is trusted.
function Mod.unpackCode(text, at)
	if type(text) ~= "string" then return nil, "item" end
	at = at or 1
	local code = text:sub(at, at + 1)
	local head = #text >= at + 2 and P.from(text:sub(at + 2, at + 2)) or nil
	if not code:match("^[0-9a-z][0-9a-z]$") or not head or head > 55 then return nil, "head" end
	local n, s, mark = math.floor(head / 8), P.LETTERS[math.floor(head % 8 / 2) + 1], head % 2
	if s == "g" then
		if n ~= 0 then return nil, "price" end
		return { code = code, state = "g", mark = mark, index = 0, age = 0 }, 3
	end
	if #text < at + 5 + n then return nil, "short" end
	local index, age = P.from(text:sub(at + 3, at + 3)), P.from(text:sub(at + 4, at + 5))
	if not (index and age) then return nil, "head" end
	local price
	if n > 0 then
		local digits = text:sub(at + 6, at + 5 + n)
		price = digits:sub(1, 1) ~= "0" and P.from(digits) or nil
		if not price or price < W.MIN_PRICE_HEARD or price > W.Mod("Net.Base").NETK.MAX_PRICE then return nil, "price" end
	end
	return { code = code, state = s, mark = mark, index = index, age = math.min(age, K.AGE_MAX), price = price }, 6 + n
end

-- What an I is, her token and its number, from its second field; nil when that is not the three characters of an I.
function Mod.peekI(fields)
	local f2 = type(fields) == "table" and type(fields[2]) == "string" and fields[2] or ""
	return f2:match("^([fc])(%w)(%w)$")
end

-- An I read (the fields W.Decode gave): the table Mod.parseZ gives for a Z of the same rows, plus tok, seq (the two sync
-- characters) and unread (code items no single driver of the table has: they are in no row). tab: the rider's table for
-- this lighthouse, or nil when she may not read codes from this message (every item is then unread); it is CHANGED: every
-- row read is noted in it, in order. A row read from a code item carries code. nil, why for an unknown what, a places field
-- over K.PLACES_BYTES or more than K.CODE_ITEMS drivers (the whole message is dropped, the table untouched).
function Mod.parseI(fields, tab)
	if type(fields) ~= "table" then return nil, "fields" end
	local what, tok, seq = Mod.peekI(fields)
	if not what then return nil, "what" end
	local raw = type(fields[3]) == "string" and fields[3] or ""
	if #raw > K.PLACES_BYTES then return nil, "places" end
	local places = splitPlaces(raw)
	if type(tab) ~= "table" then tab = nil end
	-- first what every field says, in order, with no table
	local said, bad, prev = {}, 0, nil
	for i = 4, #fields do
		local f = fields[i]
		if type(f) == "string" and f:sub(1, 1) == "=" then
			local at = 2
			if #f < 4 then
				bad = bad + 1
			else
				while at <= #f do
					local item, len = Mod.unpackCode(f, at)
					if not item then bad = bad + 1 break end
					said[#said + 1] = item
					at = at + len
				end
			end
		else
			local row, _, after = Mod.unpackRow(f, prev)
			prev = after
			if row then said[#said + 1] = row else bad = bad + 1 end
		end
	end
	if #said > K.CODE_ITEMS then return nil, "rows" end
	local hears, chanPlace = readHeader(fields[1])
	local m = { hears = hears, chanPlace = chanPlace, what = what, tok = tok, seq = seq, place = places[1], places = places, rows = {}, bad = bad,
		unread = 0, unknown = {} }
	local seen = {}
	for _, s in ipairs(said) do
		if s.code then
			local key = tab and C.owner(tab, s.code) or nil
			local held = key and tab[key]
			local p = held and (s.index == 0 and held.place or places[s.index])
			local price = held and (s.state == "g" and 0 or s.price or held.price)
			if not held then
				m.unread = m.unread + 1
			elseif p == nil or seen[key] or (s.state ~= "g" and price < W.MIN_PRICE_HEARD) then -- (no price said, and none held: she left by name)
				m.bad = m.bad + 1
			else
				seen[key] = true
				m.rows[#m.rows + 1] = { name = held.name, key = key, state = s.state, price = price, age = s.age, mark = s.mark, place = p, code = s.code }
				C.note(tab, key, held.name, s.state, s.state == "g" and held.price or price, p)
			end
		else
			local p = places[s.index]
			if p and not seen[s.key] then
				seen[s.key] = true
				s.place = p
				if s.index == 1 then s.index = nil end
				m.rows[#m.rows + 1] = s
				if tab then C.note(tab, s.key, s.name, s.state, s.price, p) end
			else
				m.bad = m.bad + 1
			end
		end
	end
	return m
end

---------------------------------------------------------------------------
-- State (nothing is saved, nothing is shown)
---------------------------------------------------------------------------

local S = { xAt = {} }

local function B() return W.Mod("Net.Base") end
local function now() return B().now() end

local function trustCall(name, ...)
	local tr = W.Mod("Net.RingTrust")
	if tr and type(tr[name]) == "function" then return tr[name](...) end
	return nil
end

local function malformed(key)
	local g = W.Mod("Net.RingGuard")
	if g and type(g.malformed) == "function" then g.malformed(key, "M") end -- (the guard's own business: that one sender)
	local rr = W.Mod("Net.RingRider") -- (troll-proof: only an answer to my own question can pause my lists)
	if rr and type(rr.expects) == "function" and rr.expects(key, true) then trustCall("malformed", key) end
end

---------------------------------------------------------------------------
-- Rows I can give
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- The lighthouse (an open driver gives her ring's list)
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Ask in turn (2.6.5): my table to a rider who asks for it, and the one name her question may carry
---------------------------------------------------------------------------

-- Every driver I hold first-hand at place p ("" = all), the freshest first, then those who closed or left in the last
-- K.CLOSED_TELL seconds as gone rows; at most K.TABLE_ROWS, open rows first. Never a told row, never a pulled one.
-- (spec A4 v2) Past K.TABLE_ROWS - 1, the next of my shuffled deck S.deck (newcomers join it, a spent one is shuffled anew): never
-- "the freshest", alike in every driver on a live channel. Returns the rows and the deck once they went (kept by went()).

-- Hook (Net.Inbox, an X): she said she closed (2.6.5). answer (3.0.3, Net.Beacons answeredClosed): it was the answer to a request, which a
-- paused driver gives too: what others heard before counts no more, but my tables do not call her closed for it.
function Mod.saidX(key, answer)
	if type(key) ~= "string" then return end
	S.xAt[key] = now()
end

-- When she last said X to me (kept K.X_KEEP s): a table's word of her older than that builds no row (Net.RingRider).
function Mod.saidXAt(key)
	return S.xAt[key]
end

-- Hook (Net.Inbox, a whispered Q): true when it is a table question I answer (Net.Beacons then owes her turnTable).

-- A table question (Net.Beacons turnAnswer calls this when her answer's turn comes, on the footing of a plain answer): my
-- table as one packed list (two M for an asker who reads no packed list), my own row first (from my beacon b: her row of me
-- is refreshed by it, never built from it), even when I hold nobody else, so she knows I answered. Returns the messages
-- ({ kind, fields... }), how many rows of other drivers they hold, and went(), which the sender calls once the table has really
-- left: only then does the K.LIST_GAP start and the table count, so one discarded under load or refused costs her nothing. nil
-- when no table is owed (she is on a ride with me, or a table went to her in the last K.LIST_GAP s). No subscription and
-- nothing pushed later: she asks another driver next time.

-- The one name a table question carried: an open driver the rider heard herself that my last table to her lacked. A name I
-- hold first-hand already costs nothing; otherwise I ask her once with a plain question, so her own D makes her mine and the
-- ring keeps us fresh from then on. At most one such question in K.HINT_GAP s and one per name in K.HINT_SAME s (fifty
-- riders naming one ghost cost one question); never a name whose whisper bounced lately, never one asked in the last
-- NETK.Q_GAP; through the outbox budget like a ring check (it waits behind answers).

-- Hook (Net.Inbox, a whispered Q after today's handling): a Q with field 5 asks for a list, a second opinion or a check.

-- A row of my ring changed first-hand: each subscriber of its place is owed it (the latest state per driver wins).

-- The owed keys of one subscriber go in one offer: when it is handed over the rows are built from what I hold then, in the
-- order noted; a driver gone since (and not told as gone), or whose row she has already, is left out. What does not fit
-- (6 rows, 250 bytes) stays owed for her next turn.

---------------------------------------------------------------------------
-- The driver-to-driver pull (what I do with the rows another driver gave me)
---------------------------------------------------------------------------

-- The handler of the kind M: addr, name, key, fields, chan, viaComm, proto (Net.Inbox, whisper only).
function Mod.heard(addr, name, key, fields, chan)
	if not Mod.on() or chan ~= "WHISPER" then return end
	local ok, err = pcall(function()
		local m = Mod.parseM(fields)
		if not m or m.bad > 0 then malformed(key) end
		if not m then return end
		if m.what == "d" then
				return
		else
			-- f, c and s are for riders: the rider side takes them (when it is there and asked for them)
			m.form = "M" -- (2.6.5: the form it came in; a table question answered with an M came from a 2.6.4 driver)
			local rr = W.Mod("Net.RingRider")
			if rr and type(rr.heardM) == "function" then rr.heardM(addr, name, key, m)
			end
		end
	end)
end

-- (spec B12 v2) Her own table header named her place: one voice of hers for Net.ChannelSlots.noteNamed, when that module is in.
local SLOTS = "Net.ChannelSlots" -- (a name, not a literal W.Mod: the module comes with the channel walk's branch)
local function noteNamed(key, place)
	local cs = place and W.modules[SLOTS] and W.Mod(SLOTS)
	if cs and type(cs.noteNamed) == "function" then pcall(cs.noteNamed, key, place) end
end

-- The handler of the kind Z, the packed list (2.6.5; Net.Inbox, whisper only): read into the table an M gives and handed to
-- the rider side like an M. A driver's check is never answered with a Z, so there is no "d" here.
function Mod.heardZ(addr, name, key, fields, chan)
	if not Mod.on() or K.PACKED_ON ~= true or chan ~= "WHISPER" then return end
	local ok, err = pcall(function()
		local m = Mod.parseZ(fields)
		if not m or m.bad > 0 then malformed(key) end
		if not m then return end
		m.form = "Z"
		local rr = W.Mod("Net.RingRider")
		-- (her header's place is a voice only once the table is taken as an answer: a late or unasked one names nothing)
		if rr and type(rr.heardM) == "function" then
			if rr.heardM(addr, name, key, m) == true then noteNamed(key, m.chanPlace) end
		end
	end)
end

-- The handler of the kind I, the code list (2.6.5; Net.Inbox, whisper only): read with her table (Net.RingRider.syncTab) and handed on
-- like an M. Codes or a row that could not be read end her token (syncNote); only a row that cannot be read at all is malformed.
function Mod.heardI(addr, name, key, fields, chan)
	if not Mod.on() or K.CODES_ON ~= true or K.PACKED_ON ~= true or chan ~= "WHISPER" then return end
	local rr, tok, tab
	local ok, err = pcall(function()
		rr = W.Mod("Net.RingRider")
		local what, t2, seq = Mod.peekI(fields)
		tok = t2
		-- (2.6.5: one that overtook the number before it waits for it: Net.RingRider.syncHold)
		if what and rr and type(rr.syncHold) == "function"
			and rr.syncHold(key, t2, seq, function() Mod.heardI(addr, name, key, fields, chan) end) then return end
		tab = what and rr and type(rr.syncTab) == "function" and rr.syncTab(key, t2, seq) or nil
		local m = Mod.parseI(fields, tab)
		if rr and type(rr.syncNote) == "function" then
			local read = 0
			for _, row in ipairs(m and m.rows or {}) do
				if row.code then read = read + 1 end
			end
			if m then rr.syncNote(key, m.tok, m.unread, m.bad, read) elseif tok then rr.syncNote(key, tok, 0, 1, 0) end
		end
		tab = nil -- (her table is settled: read whole, or her token ended)
		if not m or m.bad > 0 then malformed(key) end
		if not m then return end
		m.form = "I"
		if rr and type(rr.heardM) == "function" then
			if rr.heardM(addr, name, key, m) == true then noteNamed(key, m.chanPlace) end
		end
		if rr and type(rr.syncNext) == "function" then rr.syncNext(key) end
	end)
	if not ok then
		-- an error while her table was being read: it may hold half a message, so the token ends
		if tab and rr and type(rr.syncNote) == "function" then pcall(rr.syncNote, key, tok, 0, 1, 0) end
	end
end

-- The three extra fields of the ring check's Q: my ring's place, "d" and the codes of the rows I hold of my ring (the
-- freshest first); nil while the lists are off or I am not an open driver.

-- The fields of the ring check's Q (called by Net.Rings when it sends the check to key): today's fields (args), and the
-- three above after them when the lists are on.

-- The ring check's slot (called by Net.Rings before it picks a member): the oldest provisional row that is old enough is
-- asked by a plain Q of my own. True when the slot was used.

---------------------------------------------------------------------------
-- The clock and the API
---------------------------------------------------------------------------

local function step(b)
	local t = now()
	for key, at in pairs(S.xAt) do
		if t - at >= K.X_KEEP then S.xAt[key] = nil end
	end
end

-- The beacon clock (hook in Net.Beacons tickBeacon, once a second): registers the kind M, then the upkeep of the
-- subscriptions and of the provisional rows. Nothing while a switch is off.
function Mod.tick(b)
	if not Mod.ensure() then return end
	local ok, err = pcall(step, b)
	trustCall("tick") -- the trust part's one-second clock (its checks of "she is gone" reports)
end

-- Plain numbers: lists sent by kind, rows sent, subscribers and provisional rows now, malformed seen.
