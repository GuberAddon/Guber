if select(2, ...).OFF then return end -- Module: UI.Window
-- Guber: stands where Wuber's own window was. The network and the secure buttons ask for "the window": they get
-- Guber's (Board.lua). Also here: the short notes of a ride, the alert, and the look at the gold in a trade.
-- Parts are from Wuber's UI/Window.lua, UI/Moments.lua and UI/Overpay.lua, (c) 2026 Anita Lift. GPL-3.0-only.
local _, W = ...
local Mod = W.Module("UI.Window", { "UI.Kit" })
local Kit, UI = W.Mod("UI.Kit"), W.UI
local ui, call, N, S = Kit.ui, Kit.call, Kit.N, Kit.S
local rideView, rideActive, money = Kit.rideView, Kit.rideActive, Kit.money

local function board() return rawget(_G, "Guber") end

---------------------------------------------------------------------------
-- The window, as the other files ask for it
---------------------------------------------------------------------------

local function open()
	local b = board()
	return b ~= nil and b.IsShown() == true
end
-- (the network asks this: a short look while the window is shut counts too, Board.lua)
function UI.IsShown() return open() or board() ~= nil and board().Looking() end
function UI.Refresh(soon)
	local b = board()
	if b then b.Soon(soon) end
end
function UI.RefreshNow()
	local b = board()
	if b then b.Redraw() end
end
-- true opens, false closes, nil flips
function UI.Toggle(show)
	local b = board()
	if not b then return end
	if show == nil then show = not b.IsShown() end
	if show then b.Show() else b.Hide() end
end
-- a page by its old name: a driver ("confirm", key), a place ("book" or "place", its name), "trips", "settings"; else the drivers
function UI.Show(screen, arg)
	local b = board()
	if not b then return false end
	screen = (S(screen) or ""):lower()
	if screen == "settings" or screen == "options" or screen == "help" then return b.Settings() end
	b.Show()
	if screen == "trips" then b.Trips()
	elseif screen == "confirm" and S(arg) then b.Pick(W.drivers and W.drivers[arg] and arg or W.Key(arg))
	elseif screen == "book" or screen == "place" then
		local place = type(arg) == "table" and S(arg.name) or S(arg)
		b.Search(place and (W.PlaceLabel(place) or place) or "")
	end
	return true
end
function UI.LeaveGroup()
	local ok = call(W.LeaveGroup)
	UI.Toast(ok and W.L["You left your group"] or W.L["Leave your group from your portrait menu"], ok and "info" or "warn")
	W.After(0.5, function() UI.Refresh(true) end)
end
function UI.Dismiss(quiet)
	local rv = rideView()
	if rv then
		ui.dismissed[rv.id] = true
		if Kit.ENDED[rv.state] then call(W.ClearRide) end
	end
	if not quiet then UI.Refresh(true) end
end

---------------------------------------------------------------------------
-- A ride moves on: a sound, and a short note while the window is shut (open, it says the same itself)
---------------------------------------------------------------------------

local SOUND = { summon = "ready", found = "found", warn = "wrong", error = "wrong" }
local function giver(r) return W.ShowName(r.driver or "", "driver") end

local function note(rv, due)
	local who, dest = rv.short, W.PlaceLabel(rv.dest)
	if rv.portalUp then return W.Lf("Accept the summon to %s!", dest), "summon" end
	if rv.state == "accepted" then return W.Lf("%s accepted - %s to %s", who, money(rv.price), dest), "yes" end
	if rv.state == "invited" then
		if W.Plain(rv.raw.autoAccepted) == true then return W.Lf("Joining %s's group", who), "info" end
		if W.InGroup() then return nil end
		return W.Lf("%s invited you. Accept the invite.", who), "info"
	end
	if rv.state == "arrived" then
		if due > 0 then return nil end -- (the window opens and says what to pay)
		return W.Lf("You've arrived in %s", dest), "found"
	end
	if rv.state == "paying" then
		if due == 0 then return nil end
		return W.Lf("Trade %s %s", rv.payto or who, money(due)), "info"
	end
	if rv.state == "declined" then
		if rv.reason == "left" or rv.reason == "disbanded" or rv.reason == "removed" then return nil end
		return W.Lf("%s can't take this ride", who), "warn"
	end
	if rv.state == "timeout" then return W.Lf("No answer from %s", who), "warn" end
	if rv.state == "failed" then return W.L["The ride didn't work out"], "error" end
	return nil
end

local asking, asked -- the ride asked for until its driver says yes; the note that still asks for something
local function onRide()
	local rv = rideView()
	if not rv then return end
	local grouped = rideActive(rv) and rv.raw.otherGroup and rv.rank < Kit.RIDE_RANK.ingroup
	if grouped and not rv.raw.groupLineTold then UI.Toast(W.Lf("You're in a group. Leave it so %s can invite you.", rv.short), "warn") end
	rv.raw.groupLineTold = grouped and true or nil
	local mark = rv.state .. (rv.portalUp and "+portal" or "")
	if ui.toasted[rv.id] == mark then return end
	ui.toasted[rv.id] = mark
	if rv.state == "requesting" then asking = rv.id
	elseif asking ~= nil then
		if asking == rv.id and rideActive(rv) then W.Sound("yes") end
		asking = nil
	end
	W.Safe("ride note", function()
		local due = UI.PayTotal and (rv.state == "paying" or rv.state == "arrived") and UI.PayTotal(rv) or 0
		local text, kind = note(rv, due)
		if asked and asked ~= text then UI.ToastGone(asked) end
		asked = (rv.portalUp or rv.state == "paying") and text or nil
		if not text then return end
		if open() then
			if SOUND[kind] then W.Sound(SOUND[kind]) end
		else
			UI.Toast(text, kind)
		end
	end)
	if rv.state == "arrived" and not rv.portalUp and UI.OpenForPay then UI.OpenForPay("arrived") end
	UI.FlashMinimap(rv.portalUp and not open())
end
W.Listen("RIDE", function()
	W.Safe("ride note", onRide)
	UI.Refresh(true)
end)

W.Listen("GIFTED", function(r)
	local text = type(r) == "table" and r.guildRide and W.Lf("%s's guild ride: on the house", giver(r)) or W.Lf("%s gifted you this ride!", giver(r))
	W.Print(text)
	UI.Toast(text, "paid")
end)
W.Listen("GIFT_NOPAY", function(r) UI.Toast(W.Lf("No need to pay: %s gifted this ride", giver(r)), "warn") end)

---------------------------------------------------------------------------
-- "Tell me when one opens", and a favourite who starts to drive
---------------------------------------------------------------------------

local function online(kind, driver, count)
	local d = Kit.driverView(driver)
	if not d then return end
	count = N(count) or 1
	local place, price, text = W.PlaceLabel(d.dest), money(d.price), nil
	if kind == "favonline" then text = W.Lf("%s is online · %s to %s", d.short, price, place)
	elseif count > 1 then text = W.Lf("%s drivers to %s are online · from %s", count, place, price)
	else text = W.Lf("A driver to %s is online · %s %s", place, d.short, price) end
	local function open() UI.Show("confirm", d.key) end
	local function still() -- (held back by a fight: said later only if they still drive)
		local v = Kit.driverView(type(W.drivers) == "table" and W.drivers[d.key] or nil)
		return v ~= nil and v.state == "open"
	end
	local rang = kind == "watch" and (W.IsWatched(d.dest) and d.dest or W.IsWatched(W.WATCH_ANY) and W.WATCH_ANY) or nil
	UI.Toast(text, kind, open, rang and { label = W.L["Turn alert off"], fn = function() W.ToggleWatch(rang) end } or nil, still)
end
W.Listen("WATCH_HIT", function(driver, count) online("watch", driver, count) end)
W.Listen("FAV_ONLINE", function(driver, count) online("favonline", driver, count) end)

-- Far too much gold went with the trade: said once, and it stays in the chat. (Before the trade: UI/Rider/Pay.lua.)
W.Listen("RIDE_GOLD", function(r, gold, to)
	if type(r) ~= "table" or r.paid then return end
	local rv = { price = N(r.price) or 0, raw = r }
	local due, gave = N(UI.PayTotal(rv)) or 0, N(gold) or 0
	if due <= 0 or gave < due * 10 or gave - due < 50000 then return end
	local text = W.Lf("You paid %s %s, not %s.", W.ShowName(S(to) or S(r.payee) or S(r.driver) or "?", "driver", "as"), W.Money(gave), W.Money(due))
	W.Print(text .. " You can whisper them and ask for the rest back.")
	UI.Toast(text, "warn")
end)

---------------------------------------------------------------------------
-- Start-up
---------------------------------------------------------------------------

W.On("PLAYER_REGEN_DISABLED", function()
	W.Mod("UI.Secure").hideOverlays() -- (the last moment these buttons may still be changed)
	UI.Refresh(true)
end)
W.On("PLAYER_REGEN_ENABLED", function() UI.Refresh(true) end)
W.On("GROUP_ROSTER_UPDATE", function() UI.Refresh() end)
W.Listen("SETTINGS", function() UI.Refresh(true) end)
W.OnLogin(function() W.Mod("UI.Secure").buildSecure() end)
