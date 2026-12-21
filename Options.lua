-- Crusader: Options.lua
-- Esc > Options > AddOns > Crusader, with Changelog and Commands pages.
-- Modern Settings canvas API first, InterfaceOptions_AddCategory as the
-- fallback. Opening is queued until combat ends (the Settings panel is
-- protected in combat).
local _, ns = ...
local C = ns.Compat
local UI = ns.UI
local Options = {}
ns.Options = Options

local main, mainCat
local sub = {}
Options.controls = {}

local function register(frame, name, parentCat)
	frame.name = name
	if parentCat then frame.parent = ns.NAME end
	local S = _G.Settings
	if type(S) == "table" and type(S.RegisterCanvasLayoutCategory) == "function" then
		if parentCat and type(S.RegisterCanvasLayoutSubcategory) == "function" then
			local ok, cat = pcall(S.RegisterCanvasLayoutSubcategory, parentCat, frame, name)
			if ok and cat then return cat end
		elseif not parentCat then
			local ok, cat = pcall(S.RegisterCanvasLayoutCategory, frame, name)
			if ok and cat then
				if type(S.RegisterAddOnCategory) == "function" then pcall(S.RegisterAddOnCategory, cat) end
				return cat
			end
		end
	end
	local legacy = C.Fn("InterfaceOptions_AddCategory")
	if legacy then pcall(legacy, frame) end
	return nil
end

local function header(p, title, subtitle)
	local strip = p:CreateTexture(nil, "BACKGROUND")
	strip:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -8)
	strip:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -8)
	strip:SetHeight(62)
	UI.Gradient(strip, UI.PINK, UI.PINK, 0.18, 0.02)
	local accent = p:CreateTexture(nil, "ARTWORK")
	accent:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -8)
	accent:SetSize(2, 62)
	accent:SetColorTexture(UI.PINK[1], UI.PINK[2], UI.PINK[3], 0.9)
	local t = UI.Text(p, "title")
	t:SetPoint("TOPLEFT", 18, -16)
	t:SetText(title)
	t:SetTextColor(UI.PINK[1], UI.PINK[2], UI.PINK[3])
	local credit = UI.Text(p, "small")
	credit:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -2)
	ns.Changelog.ApplyCredit(credit)
	p.credit = credit
	local s = UI.Text(p, "small")
	s:SetPoint("TOPLEFT", credit, "BOTTOMLEFT", 0, -2)
	s:SetText(subtitle or "")
	local rule = p:CreateTexture(nil, "ARTWORK")
	UI.Gradient(rule, UI.GOLD, UI.GOLD, 0.95, 0.15, "HORIZONTAL")
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -6)
	rule:SetPoint("RIGHT", p, "RIGHT", -16, 0)
end

local function textPanel(key, name, title, subtitle, getText)
	local p = CreateFrame("Frame", nil, UIParent)
	p:Hide()
	header(p, title, subtitle)
	local scroll = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 16, -76)
	scroll:SetPoint("BOTTOMRIGHT", -32, 16)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(560, 100)
	scroll:SetScrollChild(content)
	local body = UI.Text(content, "normal")
	body:SetPoint("TOPLEFT")
	body:SetWidth(550)
	body:SetWordWrap(true)
	body:SetJustifyV("TOP")
	p:SetScript("OnShow", function()
		body:SetText(getText() or "")
		content:SetHeight(math.max(100, (C.Num((body:GetStringHeight())) or 0) + 8))
	end)
	p.body, p.getText = body, getText
	sub[key] = { panel = p, category = register(p, name, mainCat) }
	return p
end

local function refreshControls()
	for _, c in ipairs(Options.controls) do if c.Refresh then c:Refresh() end end
end
Options.Refresh = refreshControls

local function buildMain()
	main = CreateFrame("Frame", nil, UIParent)
	main:Hide()
	header(main, "Crusader v" .. ns.VERSION, "One window for Blessings and Auras on WoW: Forever. /cru help lists commands.")
	local y = -80
	local function place(ctrl, x, h) ctrl:SetPoint("TOPLEFT", main, "TOPLEFT", x or 16, y); y = y - (h or 22); Options.controls[#Options.controls + 1] = ctrl; return ctrl end
	local B = ns.Blessings
	place(UI.Check(main, "Show Crusader window", function() return ns.chardb.windowEnabled == true end, function(v) B.SetWindowEnabled(v) end,
		"One window: the Aura strip on top, then only the people who need a Blessing. When off, it never appears."))
	place(UI.Check(main, "Always show window", function() return ns.db.alwaysShow == true end, function(v) B.SetAlwaysShow(v) end,
		"Off (default): the window shows only while you, a group member or a friendly target needs a Blessing, and hides when nobody does. On: the window stays visible, with an 'All blessed' card when nobody needs a Blessing."))
	place(UI.Check(main, "Compact layout", function() return ns.db.compact ~= false end, function(v) B.SetCompact(v) end,
		"Smaller Blessing rows, header, Aura strip and padding, so the window takes less room. Text size is unchanged. Untick for the roomier layout."))
	place(UI.Check(main, "Show whole group", function() return ns.db.showGroup == true end, function(v) B.SetShowGroup(v) end,
		"Off (default): the window lists only people who need a Blessing. On: it lists everyone in your group (just you when solo) with their Blessing and time, and stays up while grouped. Casts are single Blessings."))
	place(UI.Check(main, "Fade when not hovered", function() return ns.db.fade ~= false end, function(v) B.SetFade(v) end,
		"The window fades to a faint ghost while the mouse is elsewhere and returns to full on hover. Never fades while unlocked."))
	place(UI.Check(main, "Show Aura strip", function() return ns.chardb.showAuras ~= false end, function(v) ns.Vigil.SetShowAuras(v) end,
		"Your Paladin Aura at the top of the window, with a coral alert when none is active. Left-click casts it, right-click cycles Auras."))
	place(UI.Check(main, "Watch Righteous Fury (Protection)", function() return ns.chardb.watchRF == true end, function(v) ns.Vigil.SetWatchRF(v) end,
		"Shows the Righteous Fury slot in the Aura strip once you know it: while no spec is chosen, and for Protection. Never for Retribution or Holy. Untick to hide it entirely."))
	place(UI.Check(main, "Show friendly target", function() return ns.db.blessTarget == true end, function(v) B.SetBlessTarget(v) end,
		"Target a friendly player outside your group and the window suggests a Blessing for their class and spec. Always a single Blessing, never Greater."))
	place(UI.Check(main, "Inspect group members for specs", function() return ns.db.inspectSpecs ~= false end, function(v) ns.Data.Set("inspectSpecs", v); ns.Specs.Pump() end,
		"Per-spec Blessings need to know each player's spec. Crusader asks nearby group members for their talents, one at a time and only out of combat. Untick to use role guesses only."))
	place(UI.Check(main, "Lock frames", function() return UI.IsLocked() end, function(v) UI.SetLocked(v) end,
		"Unlocked, the window stays visible with sample content: drag it, mouse wheel to scale."))
	place(UI.Check(main, "Hide in cities", function() return ns.db.hideInCities ~= false end, function(v) ns.Data.Set("hideInCities", v); B.Render() end,
		"While resting in a city or inn, the window stays hidden unless a friendly target needs a Blessing (or 'Always show window' is on)."))
	place(UI.Check(main, "Minimap button", function() return ns.db.minimapButton ~= false end, function(v) ns.Data.Set("minimapButton", v); ns.MinimapButton.Refresh() end))
	place(UI.Check(main, "Quiet mode", function() return ns.db.quiet ~= false end, function(v) ns.Data.Set("quiet", v) end,
		"No chat lines unless you type a command."))
	local modeBtn = UI.Button(main, "", 200, 22, function(self) B.SetMode(nil); self:Refresh() end)
	function modeBtn:Refresh() self:SetLabel("Mode: " .. ns.db.mode .. " (using " .. B.EffectiveMode() .. ")") end
	modeBtn:Refresh()
	place(modeBtn, 16, 26)
	-- v0.4.0: group lock (same as the header pill and /cru assign)
	local lockBtn = UI.Button(main, "", 200, 22, function(self) B.SetMyBlessing(nil); self:Refresh() end)
	function lockBtn:Refresh()
		local v = B.MyBlessing()
		self:SetLabel("My Blessing: " .. (v == "auto" and "Auto" or B.BlessShort(v)))
	end
	lockBtn:Refresh()
	place(lockBtn, 16, 26)
	place(UI.Slider(main, "Refresh when under (seconds)", 60, 1200, 30, function() return ns.db.threshold end,
		function(v) ns.Data.Set("threshold", v); B.RequestScan() end), 16, 46)
	place(UI.Slider(main, "Window scale", UI.SCALE_MIN, UI.SCALE_MAX, 0.05, function() return UI.GetScale("window") end,
		function(v) UI.SetScale("window", v) end, "%.2f"), 16, 46)
	place(UI.Slider(main, "Low Symbol of Kings warning below", 0, 100, 5, function() return ns.db.reagentLow end,
		function(v) ns.Data.Set("reagentLow", v); B.Render() end), 16, 46)
	-- v0.4.2: faded opacity slider (replaces the v0.4.1 stepper)
	local fadeSlider = UI.Slider(main, "Fade opacity when not hovered", 0, 100, 5, function() return B.FadePercent() end,
		function(v) B.SetFadeLevel(v / 100) end, "%d%%")
	place(fadeSlider, 16, 46)
	Options.fadeSlider = fadeSlider
	-- Blessings by class and spec (right column, v0.3.6). Click a class name to
	-- open its specs; click a Blessing to change it. A class row's Blessing sets
	-- every spec of the class at once (Mixed = its specs differ). Shift-click a
	-- Blessing to go back to the default.
	local CARD_X, ROW_H = 308, 22
	local card = CreateFrame("Frame", nil, main)
	card:SetPoint("TOPLEFT", main, "TOPLEFT", CARD_X, -72)
	card:SetSize(226, 292)
	UI.Skin(card, 0.55)
	local lbl = UI.Text(main, "header")
	lbl:SetPoint("TOPLEFT", main, "TOPLEFT", 320, -80)
	lbl:SetTextColor(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3])
	lbl:SetText("Blessings by class and spec")
	local hint = UI.Text(main, "small")
	hint:SetWidth(200)
	hint:SetWordWrap(true)
	hint:SetJustifyH("LEFT")
	hint:SetText("Click a class to open its specs. Shift-click a Blessing to reset it.")
	Options.classButtons, Options.specButtons, Options.classHeads, Options.expanded = {}, {}, {}, nil
	local rowsByClass = {}
	local function shiftDown() return C.Call(C.Fn("IsShiftKeyDown")) == true end
	local function valueText(key, starred)
		if key == "mixed" then return "Mixed" end
		local b = key and ns.Spells.byKey[key]
		return (b and b.short or "none known") .. (starred and " *" or "")
	end
	local layout
	for _, token in ipairs(B.CLASS_ORDER) do
		local row = { specs = {} }
		rowsByClass[token] = row
		row.head = UI.Button(main, "", 104, 20, function()
			Options.expanded = (Options.expanded ~= token) and token or nil
			layout()
			refreshControls()
		end)
		function row.head:Refresh()
			self:SetLabel((Options.expanded == token and "- " or "+ ") .. B.CLASS_NAMES[token])
		end
		row.val = UI.Button(main, "", 92, 20, function(self)
			if shiftDown() then B.ResetClass(token) else B.CycleClass(token) end
			refreshControls()
		end)
		function row.val:Refresh()
			local key, per = B.ClassValue(token)
			local starred = false
			for spec in pairs(per) do
				local _, custom = B.SettingFor(token, spec)
				if custom then starred = true end
			end
			self:SetLabel(valueText(key, starred))
		end
		Options.controls[#Options.controls + 1] = row.head
		Options.controls[#Options.controls + 1] = row.val
		Options.classHeads[token] = row.head
		Options.classButtons[token] = row.val
		Options.specButtons[token] = {}
		for _, s in ipairs(ns.Data.SPECS[token].specs) do
			local sr = { key = s.key }
			sr.text = UI.Text(main, "small")
			sr.text:SetText(s.name)
			sr.text:SetTextColor(0.82, 0.78, 0.68)
			sr.val = UI.Button(main, "", 92, 18, function(self)
				if shiftDown() then B.ResetClass(token, s.key) else B.CycleSpec(token, s.key) end
				refreshControls()
			end)
			function sr.val:Refresh()
				local key, custom = B.SettingFor(token, s.key)
				self:SetLabel(valueText(key, custom))
			end
			Options.controls[#Options.controls + 1] = sr.val
			Options.specButtons[token][s.key] = sr.val
			row.specs[#row.specs + 1] = sr
		end
	end
	local clear = UI.Button(main, "Clear player overrides", 200, 22, function()
		if B.ClearAllOverrides() then ns.Print("Player overrides cleared.") end
	end)
	local reset = UI.Button(main, "Reset window position", 200, 22, function() UI.ResetAll(); refreshControls() end)
	-- Positions and the card height follow the open class (frame layout waits for combat to end).
	function layout()
		ns.OutOfCombat("options:layout", function()
			local ty = -102
			hint:ClearAllPoints()
			hint:SetPoint("TOPLEFT", main, "TOPLEFT", 320, ty)
			ty = ty - 30
			for _, token in ipairs(B.CLASS_ORDER) do
				local row = rowsByClass[token]
				row.head:ClearAllPoints()
				row.head:SetPoint("TOPLEFT", main, "TOPLEFT", 320, ty)
				row.val:ClearAllPoints()
				row.val:SetPoint("TOPLEFT", main, "TOPLEFT", 428, ty)
				ty = ty - ROW_H
				local open = Options.expanded == token
				for _, sr in ipairs(row.specs) do
					if open then
						sr.text:ClearAllPoints()
						sr.text:SetPoint("TOPLEFT", main, "TOPLEFT", 336, ty - 3)
						sr.val:ClearAllPoints()
						sr.val:SetPoint("TOPLEFT", main, "TOPLEFT", 428, ty)
						sr.text:Show()
						sr.val:Show()
						ty = ty - ROW_H
					else
						sr.text:Hide()
						sr.val:Hide()
					end
				end
			end
			clear:ClearAllPoints()
			clear:SetPoint("TOPLEFT", main, "TOPLEFT", 320, ty - 6)
			reset:ClearAllPoints()
			reset:SetPoint("TOPLEFT", main, "TOPLEFT", 320, ty - 32)
			Options.cardHeight = -(ty - 32) + 22 + 10 - 72
			card:SetHeight(Options.cardHeight)
		end)
	end
	Options.Layout = layout
	layout()
	refreshControls()
	main:SetScript("OnShow", refreshControls)
	mainCat = register(main, ns.NAME)
end

function Options.Init()
	if main then return end
	buildMain()
	textPanel("changelog", "Changelog", "Crusader Changelog", "What changed in each version.", function() return ns.Changelog.Text() end)
	textPanel("commands", "Commands", "Crusader Commands", "Type these in chat: /crusader or /cru.", function()
		return table.concat(ns.Commands.HelpLines(), "\n")
	end)
	ns.On("CRUSADER_SETTING_CHANGED", "options", function() if main and main:IsShown() then refreshControls() end end)
end

function Options.Panel(key) if key then return sub[key] and sub[key].panel end; return main end

local function openNow(key)
	local entry = key and sub[key]
	local cat = entry and entry.category or mainCat
	local frame = entry and entry.panel or main
	local S = _G.Settings
	if cat and type(S) == "table" and type(S.OpenToCategory) == "function" then
		local id = type(cat.GetID) == "function" and cat:GetID() or cat.ID
		if pcall(S.OpenToCategory, id) then return true end
	end
	local legacy = C.Fn("InterfaceOptionsFrame_OpenToCategory")
	if legacy and frame then
		pcall(legacy, frame)
		pcall(legacy, frame) -- the legacy panel needs a second call the first time
		return true
	end
	return false
end

function Options.Open(key)
	if not main then return false end
	if C.InCombat() then
		ns.OutOfCombat("options:open", function() openNow(key) end)
		ns.Print("Options will open when combat ends.")
		return false
	end
	return openNow(key)
end
