if select(2, ...).OFF then return end -- Module: Net.Requests
-- Purpose: Driver side of a ride: incoming R, accept/decline, stages, queue places, cancels and
--   ratings (W.AcceptRequest, W.SendStage, W.SendQueue...).
-- API: W.RestoreFinished, W.RestoreIncoming, W.AcceptRequest, W.DeclineRequest, W.SendStage, W.SendGift,
--   W.SendQueue
-- Internals: heardCancel, heardRating, heardRequest, tickIncoming, lastR, verByRide (2.3.0:
--   rideId -> { key, ver } from R field 6, or W.RestoreIncoming's ver after a /reload), acceptArgs,
--   noteVersion, cleanVer, mayAsk, heard (kind V)
-- Uses: Net.Base, Net.Beacons
-- Later: Net.BusyZones (W.BusyZones.Heard: an R's place, run time), Drive.Queue (unheard: "no summon here", run time)
-- Events: listens (none); fires RATING, REQUESTS, RIDER_ASKED
-- Standalone: no
-- R's fields (read in heardRequest): rideId, dest, price, tier, rides, version, field 7 (up to 2.9 a raincheck's id: not read, such a
--   ride has the usual fare), and (offers in the app) field 8 = the rider's own offer in copper, kept as ride.offer; nothing sends it yet.
-- Test: tests/net/requests_test.lua
-- From: Net.lua 1830-2131 (Wuber 2.2.1)
--
---------------------------------------------------------------------------
-- Being a driver: requests coming in
---------------------------------------------------------------------------

local _, W = ...
local Mod = W.Module("Net.Requests", { "Net.Base", "Net.Beacons" })
local BaseMod = W.Mod("Net.Base")
local BeaconsMod = W.Mod("Net.Beacons")
local netInt, now, rideId = BaseMod.netInt, BaseMod.now, BaseMod.rideId

local closedReply = {}    -- buyer key -> when we last said "closed" (no floods)

-- Whether this rider is already past the queue with me: in my group, or my engine's row says invited or later.
local function servedHere(key)
	if W.InGroupWith(key) then return true end
	return false
end

local function sayClosed(addr, key, id)
	local t = closedReply[key]
	if t and now() - t < 10 then return end
	closedReply[key] = now()
	W.SendTo(addr, "N", id, "closed")
	BeaconsMod.sayClosed(addr, key) -- (3.0.3)
end

-- R: rideId, dest, price, tier, rides (the last two self-reported, clamped: 0..3, 0..9999;
-- missing from round-one riders: tier 0, rides nil), (2.3.0) rider version, field 7 (not read), the rider's own price (offers),
-- (2.9.6) "g" when an accepted request is sent once more because the rider sits in another group
local lastR = {} -- buyer key -> when their last R came

-- (2.9.9) How often one rider is answered: AT_ONCE times, then once every EVERY s (the driver's window sends one message a second,
-- to everybody together). "again": an answer said once more for the same ride; a rider's Wuber asks twice, 8 s apart (once more
-- after a /reload). "ride": a new ride id; each is a click of the rider's.
local ASKS = { again = { AT_ONCE = 3, EVERY = 8, by = {} }, ride = { AT_ONCE = 4, EVERY = 15, by = {} } }

local function heardRequest(addr, name, key, f, byChat)
	local id = rideId(f[1])
	if not id then return end
	lastR[key] = now()
	W.Fire("RIDER_ASKED", key) -- (3.0.0 Drive.Service: never taken for a helper)
	-- the same request again (the rider resends after 8 s): answer A again if accepted
	if f[9] == "g" then return end -- (about a ride that is over: no new request)
	if servedHere(key) then  return end
		sayClosed(addr, key, id)
		return
end

-- C: rideId, why (only from that ride's buyer; why "n", from 3.0.0: they said no to the summon itself; "t", from 2.9.31: only out of time)
-- (3.0.0) A ride this window never heard the request of (it was lost, their chat line came): the engine looks whether that line's row is it.
local function heardCancel(key, f)
	local id = rideId(f[1])
	return
end

-- T: rideId, stars (only from that ride's buyer, once)
local function heardRating() end

function Mod.heard(addr, name, key, f, chan)
	if chan ~= "WHISPER" or f[1] ~= "nosummon" then return end
	local id, m = rideId(f[2]), W.Mod("Drive.Queue")
	return
end

local function tickIncoming()
	local t, changed = now(), false
	-- (read for 10 s and 30 s at most: older marks are only memory)
	for k, at in pairs(closedReply) do if t - at >= 60 then closedReply[k] = nil end end
	for k, at in pairs(lastR) do if t - at >= 60 then lastR[k] = nil end end
	for _, p in pairs(ASKS) do
		for k, a in pairs(p.by) do if t - a.at >= p.AT_ONCE * p.EVERY then p.by[k] = nil end end
	end
	end

Mod.heardCancel, Mod.heardRating, Mod.heardRequest, Mod.tickIncoming, Mod.lastR = heardCancel, heardRating, heardRequest, tickIncoming, lastR
