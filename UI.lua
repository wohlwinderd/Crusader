-- Crusader: UI.lua
-- Paladin theme (class pink #F58CBA, beveled gold rims #D4AF37, dark slate
-- interior), text and tooltip helpers, the on-screen notice line, and
-- movable frames (drag overlay while unlocked, saved per-character position
-- and scale, mouse wheel or Options slider scales 0.5-2.0).
-- House rules: Escape never closes a Crusader window (no UISpecialFrames,
-- no EnableKeyboard). Frames holding secure buttons are only moved, shown or
-- hidden out of combat (ns.OutOfCombat).
local _, ns = ...
local C = ns.Compat
local UI = {}
ns.UI = UI

UI.PINK = { 0.961, 0.549, 0.729 }   -- #F58CBA
UI.GOLD = { 0.831, 0.686, 0.216 }   -- #D4AF37
UI.GOLD_DARK = { 0.45, 0.36, 0.10 }
UI.SLATE = { 0.09, 0.10, 0.13 }
UI.OBSIDIAN_TOP = { 0.125, 0.098, 0.149 }   -- plum-charcoal panel, top of the fade
UI.OBSIDIAN_BOT = { 0.047, 0.039, 0.063 }   -- and bottom
UI.CARD = { 0.110, 0.094, 0.133 }           -- #1C1822 row card
UI.CARD_ALT = { 0.141, 0.122, 0.169 }       -- alternate row card
UI.CORAL = { 1.00, 0.47, 0.40 }             -- missing
UI.AMBER = { 0.98, 0.78, 0.32 }             -- expiring accent bar
UI.GOLD_SOFT = { 0.95, 0.84, 0.50 }         -- expiring time text
UI.ICON_TRIM = { 0.08, 0.92, 0.08, 0.92 }   -- left, right, top, bottom
UI.SCALE_MIN, UI.SCALE_MAX = 0.5, 2.0

local FONT = _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local SIZES = { title = 14, header = 12, normal = 12, small = 10 }

function UI.Text(parent, kind, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	fs:SetFont(FONT, SIZES[kind or "normal"] or 12, "OUTLINE")
	fs:SetShadowOffset(1, -1)
	fs:SetShadowColor(0, 0, 0, 0.8)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	return fs
end

-- Panel chrome: obsidian gradient fill, bright gold rim over a dark-gold
-- inner line (the bevel). chrome = true adds the outer drop shadow and the
-- thin rose-pink highlight under the top edge. Safe to call twice.
function UI.Skin(f, alpha, chrome)
	if f.crusaderSkin then return end
	local a = alpha or 0.94
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	UI.Gradient(bg, UI.OBSIDIAN_TOP, UI.OBSIDIAN_BOT, a, a)
	local skin = { bg = bg }
	skin.edges = UI.Border(f, UI.GOLD, 1, 0)
	skin.inner = UI.Border(f, UI.GOLD_DARK, 0.9, 1)
	if chrome then
		skin.shadow = UI.Border(f, { 0, 0, 0 }, 0.55, -1, "BACKGROUND")
		skin.shadow2 = UI.Border(f, { 0, 0, 0 }, 0.25, -2, "BACKGROUND")
		local rose = f:CreateTexture(nil, "ARTWORK")
		rose:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
		rose:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
		rose:SetHeight(1)
		rose:SetColorTexture(UI.PINK[1], UI.PINK[2], UI.PINK[3], 0.9)
		skin.rose = rose
	end
	f.crusaderSkin = skin
end

-- Four 1px edge textures hugging f. A negative inset draws outside it.
function UI.Border(f, col, a, inset, layer)
	inset = inset or 0
	local out = {}
	local defs = {
		{ "TOPLEFT", inset, -inset, "TOPRIGHT", -inset, -inset, nil, 1 },
		{ "BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", -inset, inset, nil, 1 },
		{ "TOPLEFT", inset, -inset, "BOTTOMLEFT", inset, inset, 1, nil },
		{ "TOPRIGHT", -inset, -inset, "BOTTOMRIGHT", -inset, inset, 1, nil },
	}
	for _, d in ipairs(defs) do
		local t = f:CreateTexture(nil, layer or "BORDER")
		t:SetColorTexture(col[1], col[2], col[3], a)
		t:SetPoint(d[1], f, d[1], d[2], d[3])
		t:SetPoint(d[4], f, d[4], d[5], d[6])
		if d[7] then t:SetWidth(d[7]) end
		if d[8] then t:SetHeight(d[8]) end
		out[#out + 1] = t
	end
	return out
end

-- "#d4af37"-style hex (no hash) of a { r, g, b } colour, for |cff text codes.
function UI.Hex(c)
	local function h(v) return string.format("%02x", math.floor(math.max(0, math.min(1, v)) * 255 + 0.5)) end
	return h(c[1]) .. h(c[2]) .. h(c[3])
end

-- Cuts WoW's blurry default icon border. Never errors.
function UI.Trim(tex)
	if not tex or type(tex.SetTexCoord) ~= "function" then return false end
	local t = UI.ICON_TRIM
	return (pcall(tex.SetTexCoord, tex, t[1], t[2], t[3], t[4]))
end

-- Vertical (from = top, to = bottom) or HORIZONTAL (from = left, to = right)
-- fade. Uses SetGradient with CreateColor when the client has both, and a
-- solid mid-tone SetColorTexture otherwise. Returns true when a real
-- gradient was drawn.
function UI.Gradient(tex, from, to, aFrom, aTo, orientation)
	aFrom = aFrom or 1
	aTo = aTo or aFrom
	orientation = orientation or "VERTICAL"
	local make = C.Fn("CreateColor")
	if make and type(tex.SetGradient) == "function" then
		local ok = pcall(function()
			tex:SetColorTexture(1, 1, 1, 1)
			local lo, hi
			if orientation == "VERTICAL" then
				lo, hi = make(to[1], to[2], to[3], aTo), make(from[1], from[2], from[3], aFrom)
			else
				lo, hi = make(from[1], from[2], from[3], aFrom), make(to[1], to[2], to[3], aTo)
			end
			tex:SetGradient(orientation, lo, hi)
		end)
		if ok then return true end
	end
	tex:SetColorTexture((from[1] + to[1]) / 2, (from[2] + to[2]) / 2, (from[3] + to[3]) / 2, (aFrom + aTo) / 2)
	return false
end

-- Rose-tinted header strip across the top of f with a gold hairline under it.
function UI.HeaderStrip(f, h)
	local strip = f:CreateTexture(nil, "ARTWORK")
	strip:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -3)
	strip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -3)
	strip:SetHeight(h - 3)
	UI.Gradient(strip, UI.PINK, UI.PINK, 0.20, 0.04)
	local line = f:CreateTexture(nil, "ARTWORK")
	line:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -h)
	line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -h)
	line:SetHeight(1)
	line:SetColorTexture(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 0.6)
	return strip, line
end

------------------------------------------------------------------------
-- Holy / ornate trim (main window). Plain colour textures only, so it
-- works on every client; rotation and additive blending are optional
-- (pcall) and fall back to a flat square / normal blend.
------------------------------------------------------------------------
UI.GOLD_PALE = { 1.00, 0.93, 0.68 }        -- gilt highlight, title text
UI.HOLY = { 1.00, 0.86, 0.52 }             -- warm Light glow
UI.ROW_TOP = { 0.150, 0.124, 0.160 }       -- row card, top of the fade
UI.ROW_BOT = { 0.082, 0.068, 0.098 }       -- and bottom

local function additive(tex)
	if type(tex.SetBlendMode) == "function" then pcall(tex.SetBlendMode, tex, "ADD") end
end
UI.Additive = additive

-- A small gold diamond (rotated square) with a pale core. Returns the
-- outer texture; the core is outer.core.
function UI.Diamond(parent, size, layer)
	size = size or 6
	local d = parent:CreateTexture(nil, layer or "OVERLAY")
	d:SetSize(size, size)
	d:SetColorTexture(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 1)
	if type(d.SetRotation) == "function" then pcall(d.SetRotation, d, math.rad(45)) end
	local core = parent:CreateTexture(nil, layer or "OVERLAY", nil, 1)
	core:SetSize(math.max(1, size - 4), math.max(1, size - 4))
	core:SetPoint("CENTER", d, "CENTER", 0, 0)
	core:SetColorTexture(UI.GOLD_PALE[1], UI.GOLD_PALE[2], UI.GOLD_PALE[3], 1)
	if type(core.SetRotation) == "function" then pcall(core.SetRotation, core, math.rad(45)) end
	d.core = core
	return d
end

-- Gilded divider: a gold line that fades out toward both ends with a
-- diamond in the middle. Returns a 1px-high plain Frame, so callers can
-- anchor, show and hide it like the old hairline texture.
function UI.Divider(parent, alpha)
	local a = alpha or 0.85
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(1)
	local l = f:CreateTexture(nil, "ARTWORK")
	l:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
	l:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -5, 0)
	UI.Gradient(l, UI.GOLD, UI.GOLD, 0, a, "HORIZONTAL")
	local r = f:CreateTexture(nil, "ARTWORK")
	r:SetPoint("TOPLEFT", f, "TOP", 5, 0)
	r:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
	UI.Gradient(r, UI.GOLD, UI.GOLD, a, 0, "HORIZONTAL")
	f.left, f.right = l, r
	f.gem = UI.Diamond(f, 5)
	f.gem:SetPoint("CENTER", f, "CENTER", 0, 0)
	return f
end

-- Ornate chrome on top of UI.Skin: a bevelled gilt line inside the rim
-- (pale top/left, dark bottom/right), gold diamond studs on the corners and
-- a soft wash of Light falling from the top. Safe to call twice.
function UI.Ornate(f)
	if f.crusaderOrnate then return f.crusaderOrnate end
	local o = {}
	local function line(p1, x1, y1, p2, x2, y2, w, h, col, a)
		local t = f:CreateTexture(nil, "BORDER", nil, 2)
		t:SetColorTexture(col[1], col[2], col[3], a)
		t:SetPoint(p1, f, p1, x1, y1)
		t:SetPoint(p2, f, p2, x2, y2)
		if w then t:SetWidth(w) end
		if h then t:SetHeight(h) end
		return t
	end
	o.bevel = {
		line("TOPLEFT", 2, -2, "TOPRIGHT", -2, -2, nil, 1, UI.GOLD_PALE, 0.30),
		line("TOPLEFT", 2, -2, "BOTTOMLEFT", 2, 2, 1, nil, UI.GOLD_PALE, 0.16),
		line("BOTTOMLEFT", 2, 2, "BOTTOMRIGHT", -2, 2, nil, 1, { 0, 0, 0 }, 0.55),
		line("TOPRIGHT", -2, -2, "BOTTOMRIGHT", -2, 2, 1, nil, { 0, 0, 0 }, 0.45),
	}
	-- Light from above: additive gold, strongest at the top edge.
	local light = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	light:SetAllPoints(f)
	UI.Gradient(light, UI.HOLY, UI.HOLY, 0.07, 0)
	additive(light)
	o.light = light
	o.studs = {}
	for _, pt in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
		local d = UI.Diamond(f, 7)
		d:SetPoint("CENTER", f, pt, 0, 0)
		o.studs[#o.studs + 1] = d
	end
	f.crusaderOrnate = o
	return o
end

-- Soft additive halo, e.g. behind a title. Horizontal: bright at the left,
-- gone at the right.
function UI.Halo(parent, col, a, layer)
	local t = parent:CreateTexture(nil, layer or "ARTWORK")
	col = col or UI.HOLY
	UI.Gradient(t, col, col, a or 0.22, 0, "HORIZONTAL")
	additive(t)
	return t
end

-- Small bordered label. pill:SetLabel(text, colour) also sizes it to fit.
function UI.Pill(parent)
	local p = CreateFrame("Frame", nil, parent)
	p:SetHeight(14)
	local bg = p:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(p)
	bg:SetColorTexture(0.04, 0.03, 0.06, 0.85)
	p.edges = UI.Border(p, UI.GOLD_DARK, 0.95, 0)
	p.text = UI.Text(p, "small")
	p.text:SetPoint("CENTER", 0, 0)
	p.text:SetJustifyH("CENTER")
	function p:SetLabel(text, col)
		text = tostring(text or "")
		self.text:SetText(text)
		if col then self.text:SetTextColor(col[1], col[2], col[3]) end
		local w = C.Num((self.text:GetStringWidth())) or (#text * 5.5)
		self:SetWidth(math.floor(w + 10))
	end
	return p
end

-- Square icon slot: dark well, trimmed icon, crisp 1px gold border.
function UI.IconSlot(parent, size)
	local s = CreateFrame("Frame", nil, parent)
	s:SetSize(size, size)
	local well = s:CreateTexture(nil, "BACKGROUND")
	well:SetAllPoints(s)
	well:SetColorTexture(0, 0, 0, 0.9)
	s.icon = s:CreateTexture(nil, "ARTWORK")
	s.icon:SetPoint("TOPLEFT", s, "TOPLEFT", 1, -1)
	s.icon:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -1, 1)
	UI.Trim(s.icon)
	s.edges = UI.Border(s, UI.GOLD, 0.95, 0, "OVERLAY")
	function s:SetIcon(tex)
		self.icon:SetTexture(tex)
		UI.Trim(self.icon)
	end
	return s
end

-- Soft gold glow on mouse-over plus optional extra enter/leave handlers.
function UI.Hover(f, onEnter, onLeave)
	local glow = f:CreateTexture(nil, "BORDER")
	glow:SetAllPoints(f)
	UI.Gradient(glow, UI.GOLD, UI.GOLD, 0.26, 0.06, "HORIZONTAL")
	glow:Hide()
	f.glow = glow
	f:SetScript("OnEnter", function(self) glow:Show(); if onEnter then onEnter(self) end end)
	f:SetScript("OnLeave", function(self) glow:Hide(); if onLeave then onLeave(self) end end)
	return glow
end

-- Display-only name: drops the "-Realm" suffix. Keep the full name for
-- overrides and timers.
function UI.ShortName(name)
	if type(name) ~= "string" then return tostring(name or "") end
	return (name:gsub("%-.*$", ""))
end

-- Shortens text to max characters with "..." so long names never overflow.
function UI.Truncate(text, max)
	text = tostring(text or "")
	if #text <= max then return text end
	return text:sub(1, math.max(1, max - 3)) .. "..."
end

------------------------------------------------------------------------
-- Tooltips
------------------------------------------------------------------------
function UI.ShowTooltip(owner, title, lines)
	local tt = _G.GameTooltip
	if not tt or not owner then return end
	pcall(tt.SetOwner, tt, owner, "ANCHOR_RIGHT")
	pcall(tt.SetText, tt, tostring(title or ""), UI.PINK[1], UI.PINK[2], UI.PINK[3])
	for _, l in ipairs(lines or {}) do pcall(tt.AddLine, tt, tostring(l), 1, 1, 1, true) end
	pcall(tt.Show, tt)
end
function UI.HideTooltip()
	local tt = _G.GameTooltip
	if tt and tt.Hide then pcall(tt.Hide, tt) end
end
function UI.AttachTooltip(frame, title, lines)
	frame:SetScript("OnEnter", function(self)
		local l = type(lines) == "function" and lines(self) or lines
		UI.ShowTooltip(self, type(title) == "function" and title(self) or title, l)
	end)
	frame:SetScript("OnLeave", UI.HideTooltip)
end

------------------------------------------------------------------------
-- On-screen notice line (top centre, fades after a few seconds).
------------------------------------------------------------------------
local notice
function UI.Notice(text, seconds)
	if not ns.isPaladin then return end
	if not notice then
		notice = CreateFrame("Frame", nil, UIParent)
		notice:SetSize(500, 24)
		notice:SetPoint("TOP", UIParent, "TOP", 0, -140)
		notice:SetFrameStrata("HIGH")
		notice.text = UI.Text(notice, "title")
		notice.text:SetPoint("CENTER")
		notice.text:SetJustifyH("CENTER")
	end
	notice.text:SetText(tostring(text))
	notice.text:SetTextColor(UI.PINK[1], UI.PINK[2], UI.PINK[3])
	notice.lastText = tostring(text)
	notice:Show()
	local token = {}
	notice.token = token
	C.After(seconds or 3, function() if notice.token == token then notice:Hide() end end)
end
function UI.NoticeText() return notice and notice:IsShown() and notice.lastText or nil end

------------------------------------------------------------------------
-- Movable frames
------------------------------------------------------------------------
UI.movables, UI.movableOrder = {}, {}

local function clampScale(n)
	n = C.Num(n) or 1
	return math.max(UI.SCALE_MIN, math.min(UI.SCALE_MAX, math.floor(n * 20 + 0.5) / 20))
end
UI.ClampScale = clampScale

local function apply(m)
	ns.OutOfCombat("move:" .. m.id, function()
		local st = ns.Data.FrameState(m.id)
		local f = m.frame
		f:ClearAllPoints()
		if type(st.x) == "number" and type(st.y) == "number" then
			f:SetPoint(st.point or m.point, UIParent, st.relPoint or m.relPoint, st.x, st.y)
		else
			f:SetPoint(m.point, UIParent, m.relPoint, m.x, m.y)
		end
		f:SetScale(clampScale(st.scale or 1))
		local unlocked = ns.db and ns.db.locked == false
		if m.overlay then m.overlay:SetShown(unlocked) end
		if m.onApply then pcall(m.onApply, unlocked) end
	end)
end

-- Saves the frame's top-left corner, so the top edge stays pinned and the
-- list grows downward whatever its row count.
local function save(m)
	local f, st = m.frame, ns.Data.FrameState(m.id)
	local left, top = C.Num((f.GetLeft and f:GetLeft())), C.Num((f.GetTop and f:GetTop()))
	if left and top then
		st.point, st.relPoint, st.x, st.y = "TOPLEFT", "BOTTOMLEFT", left, top
	else
		local p, _, rp, x, y = f:GetPoint()
		st.point, st.relPoint, st.x, st.y = C.Str(p) or m.point, C.Str(rp) or m.relPoint, C.Num(x) or 0, C.Num(y) or 0
	end
end

function UI.RegisterMovable(frame, id, opts)
	if not frame or type(id) ~= "string" or UI.movables[id] then return nil end
	opts = opts or {}
	local m = { frame = frame, id = id, label = opts.label or id, point = opts.point or "TOPLEFT",
		relPoint = opts.relPoint or "CENTER", x = opts.x or 0, y = opts.y or 0, onApply = opts.onApply }
	UI.movables[id] = m
	UI.movableOrder[#UI.movableOrder + 1] = id
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	local ov = CreateFrame("Frame", nil, frame)
	ov:SetAllPoints(frame)
	ov:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
	local tex = ov:CreateTexture(nil, "OVERLAY")
	tex:SetAllPoints(ov)
	tex:SetColorTexture(UI.PINK[1], UI.PINK[2], UI.PINK[3], 0.14)
	UI.Border(ov, UI.PINK, 0.9, 0, "OVERLAY")
	-- Hint tab sitting just above the frame, same width.
	local hint = CreateFrame("Frame", nil, ov)
	hint:SetHeight(18)
	hint:SetPoint("BOTTOMLEFT", ov, "TOPLEFT", 0, 4)
	hint:SetPoint("BOTTOMRIGHT", ov, "TOPRIGHT", 0, 4)
	UI.Skin(hint, 0.97, true)
	local lbl = UI.Text(hint, "small")
	lbl:SetPoint("CENTER", hint, "CENTER", 0, 0)
	lbl:SetJustifyH("CENTER")
	lbl:SetTextColor(UI.PINK[1], UI.PINK[2], UI.PINK[3])
	lbl:SetText(m.label .. ": drag to move, wheel to scale")
	m.hint = hint
	ov:EnableMouse(true)
	ov:EnableMouseWheel(true)
	ov:RegisterForDrag("LeftButton")
	ov:SetScript("OnDragStart", function()
		if C.InCombat() then return end
		frame:StartMoving()
	end)
	ov:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		save(m)
		apply(m)
	end)
	ov:SetScript("OnMouseWheel", function(_, delta)
		UI.SetScale(id, (ns.Data.FrameState(id).scale or 1) + (delta > 0 and 0.05 or -0.05))
	end)
	ov:Hide()
	m.overlay = ov
	if ns.ready then apply(m) end
	return m
end

function UI.SetScale(id, n)
	local m = UI.movables[id]
	if not m then return nil end
	local s = clampScale(n)
	ns.Data.FrameState(id).scale = s
	apply(m)
	return s
end
function UI.GetScale(id) return clampScale(ns.Data.FrameState(id).scale or 1) end

function UI.ApplyAll()
	for _, id in ipairs(UI.movableOrder) do apply(UI.movables[id]) end
end

function UI.SetLocked(locked)
	ns.Data.Set("locked", locked and true or false)
	UI.ApplyAll()
	ns.Fire("CRUSADER_LOCK_CHANGED", locked and true or false)
end
function UI.IsLocked() return not ns.db or ns.db.locked ~= false end

function UI.ResetAll()
	if ns.chardb and type(ns.chardb.frames) == "table" then
		for _, id in ipairs(UI.movableOrder) do ns.chardb.frames[id] = nil end
	end
	UI.ApplyAll()
end

------------------------------------------------------------------------
-- Small hand-made controls (no UIDropDownMenu, no OptionsSliderTemplate).
------------------------------------------------------------------------
function UI.Button(parent, text, w, h, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w or 120, h or 22)
	UI.Skin(b, 0.95)
	b.label = UI.Text(b, "normal")
	b.label:SetPoint("CENTER")
	b.label:SetJustifyH("CENTER")
	b.label:SetText(text or "")
	b.label:SetTextColor(0.96, 0.90, 0.78)
	UI.Hover(b)
	b:SetScript("OnClick", function(self, btn) if onClick then onClick(self, btn) end end)
	function b:SetLabel(t) self.label:SetText(t) end
	return b
end

function UI.Check(parent, text, get, set, tip)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(260, 20)
	local box = CreateFrame("Frame", nil, b)
	box:SetSize(16, 16)
	box:SetPoint("LEFT")
	UI.Skin(box, 0.95)
	local tick = box:CreateTexture(nil, "OVERLAY")
	tick:SetPoint("TOPLEFT", 4, -4)
	tick:SetPoint("BOTTOMRIGHT", -4, 4)
	tick:SetColorTexture(UI.PINK[1], UI.PINK[2], UI.PINK[3], 1)
	local lbl = UI.Text(b, "normal")
	lbl:SetPoint("LEFT", box, "RIGHT", 6, 0)
	lbl:SetText(text)
	function b:Refresh()
		local v = get() and true or false
		self.checked = v
		tick:SetShown(v)
	end
	b:SetScript("OnClick", function(self) set(not self.checked); self:Refresh() end)
	UI.Hover(b, tip and function(self) UI.ShowTooltip(self, text, { tip }) end or nil, tip and UI.HideTooltip or nil)
	b:Refresh()
	return b
end

function UI.Slider(parent, text, minV, maxV, step, get, set, fmt)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(260, 40)
	local lbl = UI.Text(f, "normal")
	lbl:SetPoint("TOPLEFT")
	local s = CreateFrame("Slider", nil, f)
	s:SetOrientation("HORIZONTAL")
	s:SetSize(240, 14)
	s:SetPoint("TOPLEFT", 0, -18)
	local track = s:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints(s)
	track:SetColorTexture(0.04, 0.03, 0.06, 0.9)
	UI.Border(s, UI.GOLD_DARK, 0.9, 0)
	local thumb = s:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(10, 14)
	thumb:SetColorTexture(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 1)
	s:SetThumbTexture(thumb)
	s:SetMinMaxValues(minV, maxV)
	s:SetValueStep(step)
	if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
	local function label(v) lbl:SetText(text .. ": " .. string.format(fmt or "%s", v)) end
	s:SetScript("OnValueChanged", function(_, v)
		v = C.Num(v)
		if not v then return end
		v = math.floor(v / step + 0.5) * step
		label(v)
		if not f.refreshing then set(v) end
	end)
	function f:Refresh()
		local v = get()
		f.refreshing = true
		s:SetValue(v)
		f.refreshing = false
		label(v)
	end
	f.slider = s
	f:Refresh()
	return f
end
