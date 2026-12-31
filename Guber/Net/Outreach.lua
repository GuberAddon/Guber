if select(2, ...).OFF then return end -- Module: Net.Outreach
-- Purpose: Adverts in public chat ([Wuber] lines, W.AdvertPlan, W.HeardChatLine, [Book] chat link); no community
--   invites (forbidden in this client since round 12: CX.tickInvites is a no-op).
-- API: W.ADVERT_TAG, W.ADVERT_GAP, W.ADVERT_CHANNELS, W.net.advertsHeard, W.net.advertsPosted,
--   W.AdvertText, W.ChannelBase, W.AdvertChannel, W.AdvertWait, W.AdvertWords,
--   W.AdvertOwnText, W.AdvertPlan, W.AdvertPosted, W.HeardChatLine, W.BookChatFilter, W.BookLinkClick, W.NetStatus,
--   W.NetStatusLines, CX.tickInvites, NETK.{ADVERT_MAX}
-- Internals: (none)
-- Uses: Net.Base, Net.Community, Net.Favourites, Net.Discovery
-- Later: (none)
-- Events: listens On CHAT_MSG_CHANNEL, On CHAT_MSG_SAY, On CHAT_MSG_YELL; fires ADVERT
-- Standalone: no
-- Test: tests/net/outreach_test.lua
-- From: Net.lua 3852-4225 (Wuber 2.2.1)
--
---------------------------------------------------------------------------
-- Adverts in public chat
---------------------------------------------------------------------------
-- A driver may post ONE public line when he goes online (Settings "Post an advert when I go
-- online") or with the Drive tab's Advertise pill - only by his own click on a secure macro
-- button (UI.lua), never in combat, at most once per 15 min:
--   "[Wuber] Selling summons to Undercity, 50s. Pay after you land. /w me or get the Wuber addon. Warlocks: it sells for you too."
-- In: a line with the tag "[Wuber]" (any case) in a public channel, /say or /yell makes its
-- sender a name to ask (an unconfirmed name, or a known driver asked again soon): we whisper
-- a Q within the usual caps and list him only when he answers with his own D. The line
-- itself is never shown. Lines without the tag (other summoners, mage portals) are ignored:
-- only Wuber drivers appear in Wuber. Chat channels are faction-bound already.
-- A line with the word "wuber" in any form but no tag ("Wuber", "wuber's", "wuberaddon") is only a
-- MENTION: its sender (never a name inside the text) gets ONE hidden addon-whisper Q, so a driver
-- on another Forever layer who answers with his own D is listed (addon whispers cross layers). A
-- mention never counts as an advert (no unconfirmed name, no ADVERT event, no invite), is kept in
-- session memory only and is held back by NETK.MENTION_* (one Q per name per hour, 12 an hour, one
-- per 10 s, 5 waiting, none in the first minute, in combat, in a raid, in an instance or on a ride).

local _, W = ...
local Mod = W.Module("Net.Outreach", { "Net.Base", "Net.Community", "Net.Favourites", "Net.Discovery" })
local BaseMod = W.Mod("Net.Base")
local CommunityMod = W.Mod("Net.Community")
local DiscoveryMod = W.Mod("Net.Discovery")
local NETK, address, call, fb, isOurChannel = BaseMod.NETK, BaseMod.address, BaseMod.call, BaseMod.fb, BaseMod.isOurChannel
local localInt, myKey, now, seenList = BaseMod.localInt, BaseMod.myKey, BaseMod.now, BaseMod.seenList
local CX, comm = CommunityMod.CX, CommunityMod.comm
local goodName, round, sendMentionQ = DiscoveryMod.goodName, DiscoveryMod.round, DiscoveryMod.sendMentionQ
local amFounder = W.AmFounder
local plain, str, num = W.Plain, W.Str, W.Num

do
W.net.advertsHeard = 0  -- tagged lines heard this session
W.net.advertsPosted = 0

local DEFAULT_TAIL = ". Pay after you land. /w me or get the Wuber addon. Warlocks: it sells for you too."
local OLD_TAIL = ". Pay after you land. /w me or use my Wuber addon (on curse), you can also set it up and become a driver"
local DEFAULT_TAIL_PATTERNS = { DEFAULT_TAIL:gsub("%p", "%%%0"), OLD_TAIL:gsub("%p", "%%%0") }

-- The game names its own channels in the client's language: "Allgemein - Dalaran" on a German
-- client is "General - Dalaran" on an English one. Each base below lists those names (the
-- part before " - <zone>", as the game spells it); the English names are read by the rule in
-- channelBase. (A name missing here falls back to its first word, as before.)
-- deDE, frFR, esES/esMX, ptBR, itIT, ruRU, koKR, zhCN, zhTW. These names are only matched against the game's own channel
-- names, never drawn by Wuber: the lines say so, and the font test (tests/d3/d3_a_font_test.lua) skips them.
local LOCAL_CHANNELS = {
	general = { "Allgemein", "G\195\169n\195\169ral", "Generale", "Geral", "\208\158\208\177\209\137\208\184\208\185", "\208\190\208\177\209\137\208\184\208\185", "\236\157\188\235\176\152", "\231\187\188\229\144\136", "\231\182\156\229\144\136" }, -- (matched, never drawn)
	trade = { "Handel", "Commerce", "Comercio", "Com\195\169rcio", "Commercio", "\208\162\208\190\209\128\208\179\208\190\208\178\208\187\209\143", "\209\130\208\190\209\128\208\179\208\190\208\178\208\187\209\143", "\234\177\176\235\158\152", "\228\186\164\230\152\147" }, -- (matched, never drawn)
	services = { "Handel (Dienstleistungen)", "Commerce (Services)", "Comercio (Servicios)", "Com\195\169rcio (Servi\195\167os)", "Commercio (Servizi)", "\208\162\208\190\209\128\208\179\208\190\208\178\208\187\209\143 (\209\131\209\129\208\187\209\131\208\179\208\184)", "\209\130\208\190\209\128\208\179\208\190\208\178\208\187\209\143 (\209\131\209\129\208\187\209\131\208\179\208\184)", "\234\177\176\235\158\152 (\236\132\156\235\185\132\236\138\164)", "\228\186\164\230\152\147 (\230\156\141\229\138\161)", "\228\186\164\230\152\147 (\230\156\141\229\139\153)" }, -- (matched, never drawn)
	lookingforgroup = { "SucheNachGruppe", "RechercheDeGroupe", "BuscarGrupo", "ProcurandoGrupo", "CercaGruppo", "\208\159\208\190\208\184\209\129\208\186\208\161\208\191\209\131\209\130\208\189\208\184\208\186\208\190\208\178", "\237\140\140\237\139\176\236\176\190\234\184\176", "\229\175\187\230\177\130\231\187\132\233\152\159", "\229\176\139\230\177\130\231\181\132\233\154\138" }, -- (matched, never drawn)
	localdefense = { "LokaleVerteidigung", "D\195\169fenseLocale", "DefensaLocal", "DefesaLocal", "DifesaLocale" },
	worlddefense = { "WeltVerteidigung", "D\195\169fenseUniverselle", "DefensaGeneral", "DefesaGeral", "DifesaMondiale" },
}
-- "2. Handel - Stadt" -> "handel"; "Recherche de groupe" -> "recherchedegroupe".
local function squash(n)
	n = n:lower():gsub("^%d+%.%s*", "")
	n = n:gsub("%s+%-%s+.*$", "")
	return (n:gsub("%s+", ""))
end
local LOCAL_BASE = {}
for b, names in pairs(LOCAL_CHANNELS) do
	for _, nm in ipairs(names) do LOCAL_BASE[squash(nm)] = b end
end

-- "2. Trade - City" / "Trade - City" / "Trade" -> "trade"; "Trade (Services) - City" -> "services";
-- a local name ("2. Handel - Stadt") -> its English base ("trade").
local function channelBase(name)
	local n = str(name)
	if not n then return nil end
	local loc = LOCAL_BASE[squash(n)]
	if loc then return loc end
	n = n:lower():gsub("^%d+%.%s*", "")
	if n:find("^trade %(services%)") then return "services" end
	return n:match("^(%a+)")
end
W.ChannelBase = channelBase

-- The mention path (see the header): session memory only, nothing saved.
local mentionAt, mentionSent, mentionPending, mentionDue = {}, {}, 0, 0

local function mentionStamps(create)
	if type(W.db) ~= "table" then return nil end
	if type(W.db.mentioned) ~= "table" then
		if not create then return nil end
		W.db.mentioned = {}
	end
	return W.db.mentioned
end

local function wall() return num(type(time) == "function" and time() or 0) or 0 end

local function mentionedRecently(key)
	local s = mentionStamps(false)
	local at = s and num(s[key])
	return at ~= nil and math.abs(wall() - at) < NETK.MENTION_GAP
end

local function mentionStamp(key)
	local s = mentionStamps(true)
	if not s then return end
	local w, n = wall(), 0
	for k, v in pairs(s) do
		if math.abs(w - (num(v) or 0)) >= NETK.MENTION_GAP then s[k] = nil else n = n + 1 end
	end
	if n < 200 then s[key] = w end
end

-- Everything that must hold for a mention Q, at queue time and again at send time.
local function mentionBlocked(key, t)
	if W.net.cantSend or W.InCombat() or W.InInstance() then return true end
	if type(IsInRaid) == "function" and plain(IsInRaid()) == true then return true end
	if W.RideActive and W.RideActive() then return true end
	if W.IsHidden(key) or W.drivers[key] then return true end
	if mentionedRecently(key) then return true end
	local off = fb.offlineUntil[key]
	if off and t < off then return true end
	return false
end

local function mentionHeard(sender, chanName, chanBase)
	if isOurChannel(chanName) or isOurChannel(chanBase) then return end
	local name = goodName(W.CleanName(address(sender)))
	local key = name and W.Key(name)
	if not key or key == myKey() or key == "?" then return end
	if W.CREATOR[key] and not W.OnFounderRuleset() then return end
	local t = now()
	if not round.loginAt or t - round.loginAt < NETK.MENTION_QUIET then return end
	if mentionAt[key] and t - mentionAt[key] < NETK.MENTION_GAP then return end
	if mentionPending >= NETK.MENTION_QUEUE or mentionBlocked(key, t) then return end
	for i = #mentionSent, 1, -1 do
		if t - mentionSent[i] >= 3600 then table.remove(mentionSent, i) end
	end
	if #mentionSent + mentionPending >= NETK.MENTION_CAP then return end
	for k, at in pairs(mentionAt) do
		if t - at >= NETK.MENTION_GAP then mentionAt[k] = nil end
	end
	mentionAt[key] = t
	mentionPending = mentionPending + 1
	mentionDue = math.max(t + 3 + math.random() * 12, mentionDue + NETK.MENTION_STEP)
	W.After(mentionDue - t, function()
		mentionPending = mentionPending - 1
		local t2 = now()
		for i = #mentionSent, 1, -1 do
			if t2 - mentionSent[i] >= 3600 then table.remove(mentionSent, i) end
		end
		if #mentionSent >= NETK.MENTION_CAP or mentionBlocked(key, t2) then mentionAt[key] = nil return end
		if sendMentionQ(key, name) then
			mentionSent[#mentionSent + 1] = t2
			mentionStamp(key)
		else
			mentionAt[key] = nil
		end
	end)
end

-- A public chat line (CHAT_MSG_CHANNEL, _SAY, _YELL). Returns the sender's key when it
-- carried the tag and was taken.
local function heardChatLine(text, sender, chanName, chanBase)
	text = str(text)
	if not text then return nil end
	local low = text:lower()
	-- a line about Wuber (an advert, an Eats line, a mention): its sender is on, whatever "No player named" said before
	if low:find("wuber", 1, true) then
		local who = goodName(W.CleanName(address(sender)))
		if who then BaseMod.backOnline(W.Key(who)) end
	end
	-- (Wuber Eats, 2.6.0) a Mage's food line ("[Wuber Eats] ..."): never a driver advert and no hidden mention Q
	if low:find("[wuber eats]", 1, true) then return nil end
	if not low:find("[wuber]", 1, true) then
		if low:find("wuber", 1, true) then mentionHeard(sender, chanName, chanBase) end
		return nil
	end
	if isOurChannel(chanName) or isOurChannel(chanBase) then return nil end
	local name = goodName(W.CleanName(address(sender)))
	local key = name and W.Key(name)
	if not key or key == myKey() or key == "?" then return nil end
	if W.CREATOR[key] and not W.OnFounderRuleset() then return nil end
	local t = now()
	W.net.advertsHeard = W.net.advertsHeard + 1
	local where = str(chanBase) or str(chanName) or "chat"
	local prev = fb.advertHeard[key]
	fb.advertHeard[key] = { name = name, at = t, channel = where, confirmed = prev and prev.confirmed or nil }
	if not prev or t - prev.at >= 60 then W.Fire("ADVERT", "heard", name, where, text) end
	if W.RINGS_ON and W.Mod("Net.RingRider").isTold(W.drivers[key]) then W.Mod("Net.RingRider").heardAdvert(key) end -- rings
	if W.drivers[key] or W.IsHidden(key) then return key end
	local rej = fb.rejected[key]
	if rej and t - rej < NETK.GOSSIP_FRESH then return key end
	if not W.CREATOR[key] and not W.IsKeptKnown(key) and not fb.unconfirmed[key] then
		local n = 0
		for _ in pairs(fb.unconfirmed) do n = n + 1 end
		if n < (amFounder() and NETK.UNCONFIRMED_FOUNDER or NETK.UNCONFIRMED_MAX) then
			fb.unconfirmed[key] = { key = key, name = name, at = t, from = "chat", tries = 0 }
		end
	end
	if not round.confirmAt then round.confirmAt = t + 1 + math.random() end
	return key
end

W.On("CHAT_MSG_CHANNEL", function(text, sender, _, chanName, _, _, _, _, chanBase)
	heardChatLine(text, sender, chanName, chanBase)
end)
W.On("CHAT_MSG_SAY", function(text, sender) heardChatLine(text, sender, nil, "say") end)
W.On("CHAT_MSG_YELL", function(text, sender) heardChatLine(text, sender, nil, "yell") end)

end -- adverts

---------------------------------------------------------------------------
-- The founder's community invites: gone (round 12)
---------------------------------------------------------------------------
-- This client forbids C_Club.SendCharacterInvitation to addons (the "only available to the
-- Blizzard UI" popup), so Wuber sends no community invites at all; the founder's team invites
-- from Guild & Communities (J) by hand. Saved W.db.community.invited/times are left as they are.
-- CX.tickInvites stays (Net.Inbox calls it every second): it does nothing.
function CX.tickInvites() return false end
