if select(2, ...).OFF then return end -- Module: Net.Portal
-- Purpose: the live portal tracker's wire (kind G, driver -> rider), the two-word passphrase, and
--   the founder's genuine gold portal check (W.FounderSummon; W.ride.summonedBy at CONFIRM_SUMMON).
-- API: W.SendRitual, W.Passphrase, W.PASS_WORDS, W.FounderSummon, W.VigSummon, W.GoldSummon
-- Internals: ADJ, NOUN, PHASES, PK, out, heardCount, groupMember, foreignRealm, trustedCaster,
--   casterOf, sendNow, prune; hook slot heard (kind G, called by Net.Base's W.NetKind handler)
-- Uses: Net.Base, Net.Transport, Net.Requests
-- Later: (none)
-- Events: listens (none); fires RITUAL
-- Standalone: no
-- Test: tests/net/portal_test.lua
-- From: new in Wuber 2.3.0
--
-- Kind G (whisper, driver -> rider):
--   G~1~<rideId>~<phase q|t|c|h|s|f|w>~<tapped 0-9>~<need 0-9>~<caster <=24>~<danger 0-2>  (<= 45 bytes)
-- The network driver's window (Drive.Kitchen) calls W.SendRitual on each change. It goes only to
-- a rider whose R said 2.3.0 or later (field 6, kept by Net.Requests), on change only, at least
-- 1.5 s apart per ride (a newer one waits and replaces the older; "s" and "f" go at once), at
-- most 15 per ride, through the one outbox (a queued G for the same ride is replaced there too).
-- The rider believes a G only from its ride's driver, with its ride id, after the A; it is kept
-- in W.ride.ritual (session only) and fires RITUAL(ritual, ride).
--
--   W.SendRitual(rideId, buyer, phase, tapped, need, caster, danger) -> true when sent or waiting
--   W.Passphrase(rideId, riderKey) -> "Violet Otter" (nil without both)
--   W.FounderSummon(r, what) -> true only for a genuine founder's summon (any doubt: false = violet)

local _, W = ...
local Mod = W.Module("Net.Portal", { "Net.Base", "Net.Transport", "Net.Requests" })
local BaseMod = W.Mod("Net.Base")
local ENDED, address, clamp, localInt, myKey = BaseMod.ENDED, BaseMod.address, BaseMod.clamp, BaseMod.localInt, BaseMod.myKey
local netInt, now, rideId = BaseMod.netInt, BaseMod.now, BaseMod.rideId
local str = W.Str

-- (2.5.2) w: in the group, the summon held while the driver logs in a clicker (Drive.Kitchen); a rider of 2.5.1 or
-- earlier drops it as an unknown phase and keeps its q
local PHASES = { q = true, t = true, c = true, h = true, s = true, f = true, w = true }
local PK = { GAP = 1.5, MAX_SENT = 15, MAX_HEARD = 40, KEEP = 40, MIN_VER = "2.3.0" }

-- The G caster's key. Drive.Kitchen sends a short name (W.Short: "Anita"): a name without a
-- space stands for the ride's payee or driver only when it is that full name or its first word
-- (then that full name's key); a short name that is neither: false (doubt).
local function casterOf(r, rit)
	local name = str(rit.caster)
	if not name then return rit.casterKey end
	if name:find(" ", 1, true) then return W.Key(name) end
	local k = W.Key(name)
	for _, field in ipairs({ "payee", "driver" }) do
		local fk = str(r[field]) and W.Key(str(r[field]))
		if fk and k and (fk == k or fk:match("^%S+") == k) then return fk end
	end
	return false
end

---------------------------------------------------------------------------
-- Driver side: sending G
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Rider side: hearing G
---------------------------------------------------------------------------

local heardCount = {} -- rideId -> G heard (at most 40 believed per ride)

-- G: rideId, phase, tapped, need, caster, danger (Net.Inbox: by whisper only)
function Mod.heard(addr, name, key, f, chan)
	if chan ~= "WHISPER" then return end
	local r = W.ride
	local id = rideId(f[1])
	if not (r and id and r.id == id and r.driverKey == key and r.acceptedAt) or ENDED[r.state] then return end
	local phase = f[2]
	if not (phase and PHASES[phase]) then return end
	local n = (heardCount[id] or 0) + 1
	if n > PK.MAX_HEARD then return end
	heardCount[id] = n
	local caster = W.SaidName(f[5] or "")
	caster = caster and W.Key(caster) and caster or nil
	r.ritual = {
		phase = phase,
		tapped = netInt(f[3], 0, 9, 0),
		need = netInt(f[4], 0, 9, 0),
		caster = caster, -- (as sent: Drive.Kitchen's short name)
		casterKey = caster and casterOf(r, { caster = caster }) or nil, -- the full name's key; nil: doubt
		danger = netInt(f[6], 0, 2, 0),
		at = now(),
	}
	W.Fire("RITUAL", r.ritual, r)
end

---------------------------------------------------------------------------
-- The passphrase: two friendly words from the ride id and the rider; both sides
-- work it out alone, nothing is sent
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- The founder's gold portal: never on a name in a message alone
---------------------------------------------------------------------------

