-- Guber: summoners who are listed in the game's own Looking For Group window, under "Custom".
-- The game gives an addon a listing's note as something to show, not to read: no town and no price can be taken from it. So a listing
-- is taken for a summoner's when its leader is a Warlock, and the place is the zone that Warlock stands in. The game searches only on
-- a real click (Lfg.Check); what the player finds in the game's own window is taken along too.

local _, own = ...
local Lfg = { list = {} } -- list: { name, area, note }; at: when it was read; fresh: a check of ours has just been answered
own.Lfg = Lfg

local WAIT, SAY = 10, 5 -- seconds: for the game's answer, and how long a line about it stays
local asked, words, till

-- (in a dungeon or raid the game may hide every field: such a value must not even be compared)
local function readable(v)
	if type(canaccessvalue) == "function" and not canaccessvalue(v) then return nil end
	return v
end
local function text(v)
	v = readable(v)
	return type(v) == "string" and v ~= "" and v or nil
end
-- one of the game's own calls: its first two answers, or nil
local function call(name, ...)
	local fn = type(C_LFGList) == "table" and C_LFGList[name]
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, ...)
	if ok then return a, b end
end

local function say(s, long) words, till = s, GetTime() + (long or SAY) end
-- the line about the last check, while there is one
function Lfg.Status()
	if asked and GetTime() - asked >= WAIT then
		asked = nil
		say("LFG didn't answer")
	end
	return words and GetTime() < till and words or nil
end

local function customCategory()
	local list = call("GetAvailableCategories")
	for _, id in ipairs(type(list) == "table" and list or {}) do
		local info = call("GetLfgCategoryInfo", id)
		local name = type(info) == "table" and text(info.name)
		if name and (name == CUSTOM or name:lower() == "custom") then return id end
	end
	return nil
end

-- Only from a button's click: the game refuses it from anywhere else.
function Lfg.Check()
	if asked and GetTime() - asked < WAIT then return end
	local id = customCategory()
	if not id then
		call("RequestAvailableActivities")
		return say("LFG isn't ready. Try again")
	end
	asked = GetTime()
	say("Checking LFG...", WAIT)
	if not pcall(C_LFGList.Search, id, 0, 0, nil, false, nil, call("GetAvailableActivities", id)) then
		asked = nil
		say("LFG didn't answer")
	end
end

-- one listing: a Warlock's as an entry (else nil), whether it is a "Custom" one, whether the game hides it
local function read(result, custom)
	local info = readable(call("GetSearchResultInfo", result))
	if type(info) ~= "table" then return nil, false, true end
	local acts = readable(info.activityIDs)
	local act = type(acts) == "table" and readable(acts[1]) or nil
	act = act and call("GetActivityInfoTable", act)
	if custom == nil or type(act) ~= "table" or readable(act.categoryID) ~= custom then return nil, false, false end
	local name = text(info.leaderName)
	if not name then return nil, true, true end
	if readable(info.isDelisted) == true then return nil, true, false end
	local leader = readable(call("GetSearchResultLeaderInfo", result))
	leader = type(leader) == "table" and leader or {}
	local class, area = text(leader.classFilename), text(leader.areaName)
	local n = readable(info.numMembers)
	for i = 1, math.min(5, type(n) == "number" and n or 1) do
		local m = readable(call("GetSearchResultPlayerInfo", result, i))
		if type(m) == "table" and (text(m.name) == name or readable(m.isLeader) == true or n == 1) then
			class, area = class or text(m.classFilename), area or text(m.areaName)
		end
	end
	if class ~= "WARLOCK" then return nil, true, false end
	return { name = name, area = area, note = text(info.comment) }, true, false
end

local function answered()
	local a, b = call("GetSearchResults")
	local ids = type(a) == "table" and a or b
	local custom, list, any, hidden = customCategory(), {}, false, false
	for _, id in ipairs(type(ids) == "table" and ids or {}) do
		local e, is, hid = read(id, custom)
		any, hidden = any or is, hidden or hid
		if e then list[#list + 1] = e end
	end
	local mine = asked ~= nil
	asked = nil
	if not mine and not any then return end -- (the player looked for something else in the game's window)
	Lfg.list, Lfg.at = list, GetTime()
	if mine then
		Lfg.fresh = #list > 0
		if #list > 0 then words = nil else say(hidden and "LFG is hidden in here" or "No warlocks in LFG now") end
	end
	if Guber and Guber.Soon then Guber.Soon(true) end
end

local events = CreateFrame("Frame")
for _, name in ipairs({ "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_FAILED" }) do pcall(events.RegisterEvent, events, name) end
events:SetScript("OnEvent", function(_, event)
	if event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then return answered() end
	if not asked then return end
	asked = nil
	say("LFG didn't answer")
	if Guber and Guber.Soon then Guber.Soon(true) end
end)
