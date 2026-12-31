-- Guber: the minimap button, drawn in the look of Guber's window (Board.lua). What its tip says follows Wuber's UI/Minimap.lua,
-- (c) 2026 Anita Lift. GPL-3.0-only.
-- It is there beside an installed Wuber too: then it counts Wuber's drivers, and Wuber's own button stays as it is.
local _, own = ...
local W, Board = Wuber, Guber
local ALONE = W == own
local UI = type(W) == "table" and W.UI
local Kit = UI and type(W.Mod) == "function" and W.Mod("UI.Kit")
-- (a Wuber update may move things: then there is no button, and /guber says what is missing)
if type(Kit) ~= "table" then return end
for _, name in ipairs({ "call", "N", "S", "now", "rideView", "rideActive", "safeScript", "setShown", "Calm" }) do
	if type(Kit[name]) ~= "function" then return end
end
for _, name in ipairs({ "OnLogin", "Listen", "Every", "Safe", "Usual", "PlaceKey", "PlaceLabel", "IsWatched", "AnyBellRings", "LowerFare", "Money", "Plural", "Lf" }) do
	if type(W[name]) ~= "function" then return end
end
if type(UI.Drivers) ~= "function" or type(UI.IsShown) ~= "function" then return end
local call, N, S, now = Kit.call, Kit.N, Kit.S, Kit.now
local rideView, rideActive, safeScript, setShown = Kit.rideView, Kit.rideActive, Kit.safeScript, Kit.setShown
local PANEL, TEXT, GOLD, GREEN = { 0.090, 0.078, 0.067 }, { 0.925, 0.898, 0.839 }, { 1, 0.82, 0 }, { 0.45, 0.85, 0.45 }
local latin = not ({ koKR = true, zhCN = true, zhTW = true, ruRU = true })[GetLocale and GetLocale() or "enUS"]
local made -- the button

local MEDIA = "Interface\\AddOns\\Guber\\Media\\"
local function disc(parent, size, c, layer, sub)
	local t = parent:CreateTexture(nil, layer, nil, sub or 0)
	t:SetTexture(MEDIA .. "circle")
	t:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
	t:SetSize(size, size)
	return t
end

local function usualPlace()
	local u = call(W.Usual, true)
	return type(u) == "table" and S(u.dest) and W.PlaceKey(u.dest) or nil
end
local function mine(d, usual) return W.PlaceKey(d.dest) == usual or call(W.IsWatched, d.dest) == true end

-- the two best places that are open now, the player's own first, each with its lowest price
local function bestPlaces(list, usual)
	local best, first, rest = {}, {}, {}
	for _, d in ipairs(list) do
		if d.state == "open" and S(d.dest) then
			local key = W.PlaceKey(d.dest)
			if not best[key] then
				local own = mine(d, usual)
				local to = own and first or rest
				to[#to + 1] = key
				best[key] = d
			elseif N(d.price) and W.LowerFare(d, best[key]) then best[key] = d end
		end
	end
	local out = {}
	for _, group in ipairs({ first, rest }) do
		for _, key in ipairs(group) do
			if #out < 2 then out[#out + 1] = W.PlaceLabel(best[key].dest) .. " " .. W.Money(best[key].price) end
		end
	end
	return #out > 0 and table.concat(out, " · ") or nil
end

local function tip(b)
	local list, open = UI.Drivers(), 0
	for _, d in ipairs(list) do if d.state == "open" then open = open + 1 end end
	GameTooltip:SetOwner(b, "ANCHOR_LEFT")
	GameTooltip:SetText("Guber", GOLD[1], GOLD[2], GOLD[3])
	local function line(text, c) GameTooltip:AddLine(text, c[1], c[2], c[3], true) end
	line(W.Plural(open, "%d driver open now", "%d drivers open now"), TEXT)
	local places = bestPlaces(list, usualPlace())
	if places then line(places, TEXT) end
	local rv = rideView()
	if rideActive(rv) then line(W.Lf("Your ride: %s to %s", rv.short, W.PlaceLabel(rv.dest)), GREEN) end
	line("Left-click: open or close. Right-click: settings. Drag: move.", { 0.722, 0.678, 0.596 })
	GameTooltip:Show()
end

local function put(b)
	-- (another addon may have taken the button into a frame of its own: it stays there)
	if b:GetParent() ~= Minimap then return end
	local _, rel = b:GetPoint(1)
	if rel and rel ~= Minimap then return end
	local deg = math.rad(N(Board.ButtonStore().minimapAngle) or 215)
	local r = (N(Minimap:GetWidth()) or 140) / 2 + 10
	local x, y = math.cos(deg), math.sin(deg)
	if call(rawget(_G, "GetMinimapShape")) == "SQUARE" then
		x, y = math.max(-1, math.min(1, x * 1.29)), math.max(-1, math.min(1, y * 1.29))
	end
	b:ClearAllPoints()
	b:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
end

local function drag(b)
	local mx, my = Minimap:GetCenter()
	local x, y = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	mx, my, x, y, scale = N(mx), N(my), N(x), N(y), N(scale)
	if not (mx and my and x and y and scale and scale > 0) then return end
	Board.ButtonStore().minimapAngle = math.floor(math.deg(math.atan2(y / scale - my, x / scale - mx)) + 0.5)
	put(b)
end

-- The button calls the player: the summon is up and the window is shut.
local function flash(on)
	local b = made
	if not b then return end
	b.calling = on and true or false
	setShown(b.call, b.calling)
end

-- the light: somebody drives. The number: open drivers to the player's usual place, or to one they set an alert for
local function lights()
	local b = made
	if not b then return end
	local open, count, usual, any = false, 0, usualPlace(), call(W.IsWatched, W.WATCH_ANY) == true
	for _, d in ipairs(UI.Drivers(nil, "rows")) do
		if d.state == "open" then
			open = true
			if mine(d, usual) or any and call(W.AnyBellRings, d) == true then count = count + 1 end
		end
	end
	setShown(b.light, open)
	setShown(b.many, count > 0)
	if count > 0 then b.count:SetText(tostring(count)) end
	local rv = rideView()
	flash(rv and rv.portalUp and not Board.IsShown() and not UI.IsShown())
end
local soon = Kit.Calm(1, function() W.Safe("Guber button", lights) end)

if ALONE then
	UI.FlashMinimap = flash
else
	W.Listen("RIDE", function() soon() end)
end
W.Listen("DRIVERS", function() soon() end)
W.Listen("SETTINGS", function()
	local b = made
	if b then
		setShown(b, not Board.ButtonStore().minimapHidden)
		put(b)
		soon()
	end
end)

W.OnLogin(function()
	if made or type(Minimap) ~= "table" then return end
	local kept = Board.ButtonStore()
	-- (beside Wuber: next to Wuber's button at first, not on top of it)
	if not ALONE and not N(kept.minimapAngle) then kept.minimapAngle = ((N(W.db and W.db.minimapAngle) or 215) + 30) % 360 end
	-- (alone it has the name it always had, which button collectors know; beside Wuber that one is Wuber's)
	local b = CreateFrame("Button", ALONE and "WuberMinimapButton" or "GuberMinimapButton", Minimap)
	made = b
	b:SetSize(32, 32)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	disc(b, 38, { 0, 0, 0, 0.5 }, "BACKGROUND"):SetPoint("CENTER", b, "CENTER", 0, -1)
	b.call = disc(b, 42, GOLD, "BACKGROUND", 1)
	b.call:SetPoint("CENTER", b, "CENTER")
	b.call:Hide()
	local face = b:CreateTexture(nil, "ARTWORK")
	face:SetTexture(MEDIA .. "icon")
	face:SetSize(32, 32)
	face:SetPoint("CENTER", b, "CENTER")
	b.light = disc(b, 9, GOLD, "OVERLAY", 1)
	b.light:SetPoint("TOPRIGHT", b, "TOPRIGHT", 1, 1)
	b.many = CreateFrame("Frame", nil, b)
	b.many:SetSize(15, 15)
	b.many:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 3, -1)
	disc(b.many, 15, GOLD, "ARTWORK"):SetAllPoints(b.many)
	b.count = b.many:CreateFontString(nil, "OVERLAY")
	b.count:SetFont(latin and "Fonts\\ARIALN.TTF" or STANDARD_TEXT_FONT, 11, "")
	b.count:SetTextColor(PANEL[1], PANEL[2], PANEL[3])
	b.count:SetPoint("CENTER", b.many, "CENTER", 0, 0)
	safeScript(b, "OnClick", function(_, which)
		if which == "RightButton" then Board.Settings() else Board.Toggle() end
	end)
	safeScript(b, "OnDragStart", function(self) self:SetScript("OnUpdate", function(me) W.Safe("Guber button", drag, me) end) end)
	safeScript(b, "OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	safeScript(b, "OnEnter", tip)
	safeScript(b, "OnLeave", function() GameTooltip:Hide() end)
	-- it swells and fades while it calls; hidden, this costs nothing
	local pulse = CreateFrame("Frame", nil, b)
	pulse:SetAllPoints(b)
	safeScript(pulse, "OnUpdate", function()
		if not b.calling then return end
		local k = (now() % 1.2) / 1.2
		b.call:SetSize(36 + 28 * k, 36 + 28 * k)
		b.call:SetAlpha(0.9 * (1 - k))
	end)
	put(b)
	lights()
	if kept.minimapHidden then b:Hide() end
	W.Every(10, function() W.Safe("Guber button", lights) end)
end)
