if select(2, ...).OFF then return end -- Module: UI.Notes
-- Guber: the small notes at the top of the screen and the minimap button, drawn in the look of Guber's window (Board.lua).
-- When a note may come, and what the button's tip says, follow Wuber's UI/Toasts.lua and UI/Minimap.lua,
-- (c) 2026 Anita Lift. GPL-3.0-only.
local _, W = ...
local Mod = W.Module("UI.Notes", { "UI.Kit" })
local Kit, UI = W.Mod("UI.Kit"), W.UI
local ui, call, N, S, now = Kit.ui, Kit.call, Kit.N, Kit.S, Kit.now
local rideView, rideActive, safeScript, setShown = Kit.rideView, Kit.rideActive, Kit.safeScript, Kit.setShown

local latin = not ({ koKR = true, zhCN = true, zhTW = true, ruRU = true })[GetLocale and GetLocale() or "enUS"]
local FONT = latin and "Fonts\\ARIALN.TTF" or STANDARD_TEXT_FONT
local PANEL, EDGE, TEXT, GOLD = { 0.090, 0.078, 0.067 }, { 0.42, 0.337, 0.188 }, { 0.925, 0.898, 0.839 }, { 1, 0.82, 0 }
local RED, GREEN, BUTTON = { 1, 0.42, 0.34 }, { 0.45, 0.85, 0.45 }, { 0.137, 0.118, 0.094 }

local function fill(parent, c, layer)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND")
	t:SetColorTexture(c[1], c[2], c[3], 1)
	return t
end
local function box(f, c, edge)
	local rim = fill(f, edge, "BACKGROUND")
	rim:SetAllPoints(f)
	local face = fill(f, c, "BORDER")
	face:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
	face:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
end
local function words(parent, size, c, justify)
	local s = parent:CreateFontString(nil, "OVERLAY")
	s:SetFont(FONT, size, "")
	s:SetTextColor(c[1], c[2], c[3])
	s:SetJustifyH(justify or "LEFT")
	return s
end

---------------------------------------------------------------------------
-- Notes: one at a time, at the top of the screen
---------------------------------------------------------------------------

local WIDTH, PAD = 320, 14
-- bar: the colour at its left; sound; stay: seconds (4); news: waits for a quiet moment
local KINDS = {
	info = { bar = GOLD }, yes = { bar = GREEN }, paid = { bar = GOLD },
	found = { bar = GREEN, sound = "found" }, summon = { bar = GOLD, sound = "ready" },
	warn = { bar = RED, sound = "wrong", stay = 6 }, error = { bar = RED, sound = "wrong" },
	watch = { bar = GREEN, sound = "found", stay = 8, news = true },
	favonline = { bar = GREEN, stay = 10, news = true },
}
local note -- the frame
local held = {} -- news that waits: { text, kind, onClick, button, still }

local function up() return note ~= nil and note:IsShown() end
-- a note that is no news is up: news waits for it to go
function UI.ToastMatters() return up() and not note.news end

local function hide()
	if not up() then return end
	note:Hide()
	UI.Cover(note, false)
end
-- the note with these words goes: what it asked for is done
function UI.ToastGone(text)
	if up() and note.message == text then hide() end
end

local function build()
	note = CreateFrame("Button", nil, UIParent)
	note:SetFrameStrata("FULLSCREEN_DIALOG")
	note:SetClampedToScreen(true)
	note:Hide()
	box(note, PANEL, EDGE)
	note.bar = fill(note, GOLD, "ARTWORK")
	note.bar:SetWidth(3)
	note.bar:SetPoint("TOPLEFT", note, "TOPLEFT", 1, -1)
	note.bar:SetPoint("BOTTOMLEFT", note, "BOTTOMLEFT", 1, 1)
	note.words = words(note, 14, TEXT)
	note.words:SetPoint("TOPLEFT", note, "TOPLEFT", PAD, -11)
	note.words:SetWidth(WIDTH - 2 * PAD)
	safeScript(note, "OnClick", function()
		local fn = note.onClick
		hide()
		if fn then fn() else UI.Toggle(true) end
	end)
	local b = CreateFrame("Button", nil, note)
	note.button = b
	box(b, BUTTON, EDGE)
	b.words = words(b, 13, GOLD, "CENTER")
	b.words:SetPoint("CENTER", b, "CENTER", 0, 0)
	b:SetPoint("BOTTOMLEFT", note, "BOTTOMLEFT", PAD, 10)
	safeScript(b, "OnClick", function()
		local fn = note.act
		hide()
		if fn then fn() end
	end)
end

-- at the top middle; with Guber's window there, above or below it, so that it covers no button of it
local function place()
	note:ClearAllPoints()
	local win = rawget(_G, "GuberFrame")
	if win and win:IsShown() then
		local e, ue = N(win:GetEffectiveScale()), N(UIParent:GetEffectiveScale())
		local l, r, top, bottom = N(win:GetLeft()), N(win:GetRight()), N(win:GetTop()), N(win:GetBottom())
		local sw, sh, high = N(UIParent:GetWidth()), N(UIParent:GetHeight()), N(note:GetHeight())
		if e and ue and ue > 0 and l and r and top and bottom and sw and sh and high then
			local k = e / ue
			l, r, top, bottom = l * k, r * k, top * k, bottom * k
			if l < (sw + WIDTH) / 2 and r > (sw - WIDTH) / 2 and top > sh - 60 - high then
				if sh - top >= high + 8 then return note:SetPoint("BOTTOM", win, "TOP", 0, 6) end
				if bottom >= high + 8 then return note:SetPoint("TOP", win, "BOTTOM", 0, -6) end
				if r + 8 + WIDTH <= sw then return note:SetPoint("TOPLEFT", win, "TOPRIGHT", 8, -8) end
				return note:SetPoint("TOPRIGHT", win, "TOPLEFT", -8, -8)
			end
		end
	end
	note:SetPoint("TOP", UIParent, "TOP", 0, -60)
end

local function show(text, kind, onClick, button, silent)
	local spec = KINDS[kind or "info"] or KINDS.info
	if up() and note.message == text and now() - note.at < 2 then return end -- no repeats
	if not note then build() end
	hide()
	note.message, note.at, note.onClick, note.news = text, now(), onClick, spec.news
	note.words:SetText(text)
	note.bar:SetColorTexture(spec.bar[1], spec.bar[2], spec.bar[3], 1)
	local high = math.ceil(N(note.words:GetStringHeight()) or 16) + 22
	note.act = button and button.fn or nil
	setShown(note.button, button ~= nil)
	if button then
		note.button.words:SetText(button.label)
		note.button:SetSize(math.ceil(N(note.button.words:GetStringWidth()) or 80) + 24, 24)
		high = high + 32
	end
	note:SetSize(WIDTH, high)
	place()
	note:Show()
	UI.Cover(note, true)
	if spec.sound and not silent then W.Sound(spec.sound) end
	local token = (note.token or 0) + 1
	note.token = token
	W.After(spec.stay or 4, function() if note.token == token then hide() end end)
end

-- with "No pop-ups" a favourite who comes online is not announced; an alert the player asked for is
local function unasked(kind) return kind == "favonline" and UI.OnlyWhenOpened() end

local waitForNews
local function showHeld()
	if up() then W.After(1, waitForNews) return end
	local fresh = {}
	for _, h in ipairs(held) do
		if not unasked(h.kind) and (h.still == nil or h.still() ~= false) then fresh[#fresh + 1] = h end
	end
	while #fresh > 2 do table.remove(fresh, 1) end -- (after a long fight: the newest two, not a pile)
	held = fresh
	local h = table.remove(held, 1)
	if not h then return end
	show(h.text, h.kind, h.onClick, h.button, h.silent)
	for _, later in ipairs(held) do later.silent = true end
	waitForNews()
end
function waitForNews()
	if #held > 0 then UI.WhenMayOpen("toast", showHeld, { key = "toast:news", every = 1 }) end
end

-- UI.Toast(text, kind, onClick, button, still): onClick: what a click does (else it opens the window); button: { label, fn };
-- still: for news that had to wait, false when it is no longer true
function UI.Toast(text, kind, onClick, button, still)
	text = S(text)
	if not text then return end
	local news = KINDS[kind or ""] and KINDS[kind].news
	if news and unasked(kind) then return end
	if UI.MayOpen(news and "toast" or "toastnow") then return show(text, kind, onClick, button) end
	if not news then
		UI.WhenMayOpen("toastnow", function() show(text, kind, onClick, button) end, { key = "toast:" .. text, every = 1, max = 600 })
		return
	end
	for i = #held, 1, -1 do if held[i].text == text then table.remove(held, i) end end
	held[#held + 1] = { text = text, kind = kind, onClick = onClick, button = button, still = still }
	if #held > 20 then table.remove(held, 1) end
	waitForNews()
end

---------------------------------------------------------------------------
-- The minimap button
---------------------------------------------------------------------------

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
	local deg = math.rad(N(W.db and W.db.minimapAngle) or 215)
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
	if not (mx and my and x and y and scale and scale > 0 and W.db) then return end
	W.db.minimapAngle = math.floor(math.deg(math.atan2(y / scale - my, x / scale - mx)) + 0.5)
	put(b)
end

-- The button calls the player: the summon is up and the window is shut.
function UI.FlashMinimap(on)
	local b = ui.minimap
	if not b then return end
	b.calling = on and true or false
	setShown(b.call, b.calling)
end

-- the light: somebody drives. The number: open drivers to the player's usual place, or to one they set an alert for
local function lights()
	local b = ui.minimap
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
	UI.FlashMinimap(rv and rv.portalUp and not UI.IsShown())
end
local soon = Kit.Calm(1, function() W.Safe("minimap", lights) end)

W.Listen("DRIVERS", function() soon() end)
W.Listen("SETTINGS", function()
	local b = ui.minimap
	if b and W.db then
		setShown(b, not W.db.minimapHidden)
		put(b)
		soon()
	end
end)

W.OnLogin(function()
	if ui.minimap or type(Minimap) ~= "table" then return end
	local b = CreateFrame("Button", "WuberMinimapButton", Minimap) -- (the name it always had: button collectors know it)
	ui.minimap = b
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
	b.count = words(b.many, 11, PANEL, "CENTER")
	b.count:SetPoint("CENTER", b.many, "CENTER", 0, 0)
	safeScript(b, "OnClick", function(_, which)
		if which == "RightButton" then UI.Show("settings") else UI.Toggle() end
	end)
	safeScript(b, "OnDragStart", function(self) self:SetScript("OnUpdate", function(me) W.Safe("minimap", drag, me) end) end)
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
	if W.db and W.db.minimapHidden then b:Hide() end
	W.Every(10, function() W.Safe("minimap", lights) end)
end)
