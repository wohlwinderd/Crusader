-- Crusader: Modules/Vigil.lua - the Aura strip
-- Since v0.3.0 this is a section of the one Crusader window (built by
-- Modules/Blessings.lua), not a frame of its own. It scans your Aura and
-- Righteous Fury, models what the strip shows (V.Model), and paints its
-- secure slot buttons into the window (V.ApplyStrip). A slim row with up to
-- two slots: your Paladin Aura, and (optional, off by default) Righteous
-- Fury for tanking. "Show Aura strip" (showAuras) turns the whole strip off.
--
-- Aura slot: shows the Aura you have active (gold rim). With no Aura it
-- shows your preferred Aura dimmed under a coral "No Aura" rim. Left-click
-- casts the preferred Aura; right-click (out of combat) cycles through the
-- Auras you know and saves the choice per character (preferredAura).
-- Righteous Fury slot: gold rim and minutes left while it is up; coral
-- "RF Off" when it is missing. Left-click casts it.
--
-- Forever 1.60.1 (Lorekeeper): Auras are stance-bar toggles (one active, no
-- mana). Righteous Fury is a 30-minute self-buff, not a toggle. Seals are
-- deliberately not here: they are cast from the action bars.
--
-- Which Aura is MINE: the stance bar (GetShapeshiftFormInfo) says so
-- exactly. Only when it cannot be read do we look at buffs, and then only
-- buffs we cast ourselves, because another Paladin's Aura also lands on you.
--
-- Secret safety: nothing is scanned while C.Restricted() (combat, or
-- C_Secrets.ShouldAurasBeSecret()). The strip keeps its last known state and
-- rescans on PLAYER_REGEN_ENABLED and ADDON_RESTRICTION_STATE_CHANGED.
-- When nothing can be read, your own casts (UNIT_SPELLCAST_SUCCEEDED) are
-- tracked: the last Aura you cast, and a 1800 s timer for Righteous Fury.
-- With neither, the slot says "Hidden" rather than guessing.
local _, ns = ...
local C = ns.Compat
local S = ns.Spells
local UI = ns.UI
local V = {}
ns.Vigil = V

V.frozen = false
V.state = { auraMode = "unknown", aura = nil, rf = nil }   -- last scan
V.castAura = nil      -- session only: last Aura you cast
V.castRF = nil        -- session only: absolute expiry of your last Righteous Fury cast
V.buttons = {}

local SLOT_H, GAP = 32, 4

local function fmtTime(rem)
	if rem >= 60 then return math.floor(rem / 60) .. "m" end
	return math.floor(rem) .. "s"
end

------------------------------------------------------------------------
-- Preferred Aura
------------------------------------------------------------------------
-- The Aura the left-click casts: your saved choice when you still know it,
-- else the first Aura you know. nil when you know none.
function V.Preferred()
	local known = S.KnownAuraKeys()
	local want = ns.chardb and ns.chardb.preferredAura
	for _, k in ipairs(known) do if k == want then return k end end
	return known[1]
end

-- Cycles to the next known Aura (out of combat only). Returns the key or nil.
function V.CycleAura()
	if C.InCombat() then return nil end
	local known = S.KnownAuraKeys()
	if #known == 0 then return nil end
	local cur, nextKey = V.Preferred(), known[1]
	for i, k in ipairs(known) do if k == cur then nextKey = known[i % #known + 1] end end
	ns.Data.CharSet("preferredAura", nextKey)
	V.Render()
	return nextKey
end

------------------------------------------------------------------------
-- Reading state
------------------------------------------------------------------------
-- Rebuilds V.state. Returns false (state untouched) while restricted.
function V.Scan()
	if not ns.ready then return false end
	if C.Restricted() then
		V.frozen = true
		return false
	end
	V.frozen = false
	local now = C.Now()
	local auras, readable = C.Auras("player", "HELPFUL")
	local forms, formsOK = C.ShapeshiftForms()
	local st = { auraMode = "unknown" }
	-- Aura: the stance bar is exact; own buffs are the fallback.
	if formsOK then
		for _, f in ipairs(forms) do
			local k = f.active and S.IdentifyAura(f.name)
			if k then st.aura = k end
		end
		st.auraMode = st.aura and "active" or "none"
	elseif readable then
		for _, a in ipairs(auras) do
			local k = S.IdentifyAura(a.name)
			if k and (a.source == nil or a.source == "player") then st.aura = k; break end
		end
		st.auraMode = st.aura and "active" or "none"
	elseif V.castAura then
		st.aura, st.auraMode = V.castAura, "tracked"
	end
	if st.auraMode == "active" or st.auraMode == "none" then V.castAura = nil end
	-- Righteous Fury: a 1800 s buff.
	if readable then
		st.rf = { mode = "none" }
		for _, a in ipairs(auras) do
			if S.IsRF(a.name) and (a.source == nil or a.source == "player") then
				local exp = C.Num(a.expires)
				st.rf = { mode = "aura", expires = (exp and exp > 0) and exp or (now + S.RF_DURATION) }
				break
			end
		end
		V.castRF = nil
	elseif V.castRF then
		st.rf = { mode = "timer", expires = V.castRF }
	end
	V.state = st
	V.Render()
	return true
end

V.RequestScan = function() V.Scan() end -- replaced by a coalesced version on enable

-- Seconds of Righteous Fury left: number (0 = off) or nil (cannot tell).
function V.RFRemaining()
	local rf = V.state.rf
	if not rf then return nil end
	if rf.mode == "none" then return 0 end
	return math.max(0, (rf.expires or 0) - C.Now())
end

------------------------------------------------------------------------
-- Model: what the strip shows (pure, no frames), so it can be tested.
------------------------------------------------------------------------
local COLORS = {
	active  = { UI.GOLD, 1.0 },
	missing = { UI.CORAL, 1.0 },
	idle    = { UI.GOLD_DARK, 0.6 },
}

------------------------------------------------------------------------
-- Your own spec (v0.3.3), for the Righteous Fury slot.
--
-- Forever 1.60.1 (the "camelot" game type) does NOT expose classic talent
-- tabs. Its Blizzard UI reads talents through the trait system:
--   Blizzard_PlayerSpells/Camelot/ClassTalents/Blizzard_ClassTalentsFrame.lua
--     RefreshTreeHeaders (l.82-109): treeID -> C_Traits.GetGroupDisplayInfoByTreeID
--       (one group per talent tree, .displayName) and
--       C_Traits.GetGroupCurrencyInfo(configID, groupIDs) -> .currencyInfos[1].spent
--     GetFallbackConfigID (l.119-121): C_SpecializationInfo.GetCombatConfigIDForSpecGroup(group)
--   ClassTalents/Blizzard_ClassTalentsFrame.lua (shared) l.893: C_ClassTalents.GetActiveConfigID()
--   Blizzard_SharedTalentFrame.lua l.1310-1325: C_Traits.GetConfigInfo(id).treeIDs[1]
-- C_SpecializationInfo.GetSpecializationInfo(1) is the CLASS-level entry
-- (specId 1486, name "Paladin", 0 points): that is what v0.3.2 read.
-- Blizzard_DeprecatedSpecialization (GetTalentTabInfo and friends) loads
-- for game types classic/standard only, so it is a last-resort source.
--
-- Trees are matched by NAME. The Protection tree must clearly lead for the
-- slot to stay; Retribution/Holy ahead (or tied) hides it; nothing spent
-- anywhere means unspecced (slot shown). Unreadable means hidden.
-- Everything is pcall-guarded and secret-checked.
------------------------------------------------------------------------
local SPEC_NAMES = { "holy", "protection", "retribution" }

local function clean(v)
	if v == nil or C.IsSecret(v) then return nil end
	return v
end

local function specOfName(name)
	if type(name) ~= "string" then return nil end
	local l = name:lower()
	for _, s in ipairs(SPEC_NAMES) do
		if l == s or l:find(s, 1, true) then return s end
	end
	return nil
end

-- pcall a global-ish function; returns ok, then a packed table of returns.
local function try(f, ...)
	if type(f) ~= "function" then return false end
	local r = { pcall(f, ...) }
	if not r[1] then return false end
	table.remove(r, 1)
	return true, r
end

local function field(t, k)
	if type(t) ~= "table" or C.IsSecret(t) then return nil end
	return clean(t[k])
end

-- Source A: the trait system, as the Forever talent frame does it.
local function readTraits()
	return ns.Specs.TreesFromConfig(nil)
end

-- Source B: classic talent tabs (only if the client provides them).
local function readTabs()
	local nf = _G.GetNumTalentTabs
	local g = _G.GetTalentTabInfo
	if type(g) ~= "function" then return nil, "GetTalentTabInfo missing" end
	local n = 3
	local ok, r = try(nf)
	if ok and C.Num(clean(r[1])) then n = C.Num(clean(r[1])) end
	if n < 1 or n > 4 then n = 3 end
	local trees = {}
	for i = 1, n do
		local ok2, t = try(g, i)
		if ok2 then
			local name, pts
			if type(clean(t[1])) == "string" then name, pts = clean(t[1]), C.Num(clean(t[3]))
			else name, pts = clean(t[2]), C.Num(clean(t[5])) end
			if type(name) == "string" and pts then trees[#trees + 1] = { name = name, points = pts } end
		end
	end
	if #trees == 0 then return nil, "no tabs" end
	return trees, "GetTalentTabInfo"
end

-- Source C: spec info entries, only useful if one is named like a tree.
local function readSpecInfo()
	local CSI = _G.C_SpecializationInfo
	if type(CSI) ~= "table" or type(CSI.GetSpecializationInfo) ~= "function" then return nil, "GetSpecializationInfo missing" end
	local trees = {}
	for i = 1, 3 do
		local ok, t = try(CSI.GetSpecializationInfo, i)
		if ok then
			local name, pts = clean(t[2]), C.Num(clean(t[7]))
			if type(name) == "string" and pts then trees[#trees + 1] = { name = name, points = pts } end
		end
	end
	if #trees == 0 then return nil, "no entries" end
	return trees, "GetSpecializationInfo"
end

local SOURCES = { readTraits, readTabs, readSpecInfo }

-- spec ("holy" | "protection" | "retribution" | nil), detail table.
-- d.state: "spec" | "unspecced" | "tie" | "unknown"
function V.PlayerSpec()
	local d = { trees = {}, state = "unknown", how = "no readable talent source" }
	local notes = {}
	for _, read in ipairs(SOURCES) do
		local ok, trees, src = pcall(read)
		if ok and trees then
			local recognized = false
			for _, t in ipairs(trees) do if specOfName(t.name) then recognized = true end end
			if recognized then
				d.trees, d.source = trees, src
				break
			end
			notes[#notes + 1] = src .. ": no tree named Holy/Protection/Retribution"
		elseif ok then
			notes[#notes + 1] = tostring(src)
		end
	end
	if not d.source then
		d.how = #notes > 0 and table.concat(notes, "; ") or d.how
		return nil, d
	end
	local total, best, bestIdx, tie = 0, -1, nil, false
	for i, t in ipairs(d.trees) do
		total = total + t.points
		if t.points > best then best, bestIdx, tie = t.points, i, false
		elseif t.points == best then tie = true end
	end
	d.total = total
	if total == 0 then
		d.state, d.how = "unspecced", "no talent points spent (" .. d.source .. ")"
		return nil, d
	end
	if tie then
		d.state, d.how = "tie", "top trees tied at " .. best .. " (" .. d.source .. ")"
		return nil, d
	end
	local spec = specOfName(d.trees[bestIdx].name)
	if not spec then
		d.state, d.how = "unknown", "leading tree not recognised (" .. d.source .. ")"
		return nil, d
	end
	d.state, d.how, d.leader = "spec", "most points (" .. d.source .. ")", d.trees[bestIdx].name
	return spec, d
end

-- Should the Righteous Fury slot be in the strip (ignoring unlock preview)?
-- watchRF off or not learned: never. Learned: only Protection clearly ahead,
-- or nothing spent anywhere. Retribution/Holy ahead, a tie, or an
-- unreadable spec: hidden.
function V.RFWanted()
	local ch = ns.chardb or {}
	if ch.watchRF == false then return false, "watch off" end
	if not S.RFKnown() then return false, "not learned" end
	local spec, d = V.PlayerSpec()
	if spec == "protection" then return true, "protection" end
	if d.state == "unspecced" then return true, "unspecced" end
	return false, spec or d.state
end

------------------------------------------------------------------------
-- /cru spec: raw returns of every candidate API, short lines.
------------------------------------------------------------------------
local function show(v)
	if v == nil then return "nil" end
	if C.IsSecret(v) then return "secret" end
	local t = type(v)
	if t == "string" then return '"' .. v:sub(1, 24) .. '"' end
	if t == "table" then return "table" end
	return tostring(v)
end

local function packed(...) return { n = select("#", ...), ... } end

local function rawLine(label, f, ...)
	if type(f) ~= "function" then return label .. ": absent" end
	local r = packed(pcall(f, ...))
	if not r[1] then return label .. ": error" end
	local n = math.min(r.n - 1, 10)
	if n == 0 then return label .. ": (nothing)" end
	local out = {}
	for i = 1, n do out[i] = show(r[i + 1]) end
	return label .. ": " .. table.concat(out, ", ")
end

function V.SpecReport()
	local L = {}
	local CSI, CT, TR = _G.C_SpecializationInfo or {}, _G.C_ClassTalents or {}, _G.C_Traits or {}
	local okc, _, _, classID = pcall(UnitClass, "player")
	if not okc then classID = nil end
	local group
	do
		local ok, r = try(CSI.GetActiveSpecGroup)
		group = ok and C.Num(clean(r[1])) or nil
	end
	-- trait system (what Forever's talent frame uses)
	L[#L + 1] = rawLine("ActiveConfigID", CT.GetActiveConfigID)
	L[#L + 1] = rawLine("GetActiveSpecGroup", CSI.GetActiveSpecGroup)
	if group then L[#L + 1] = rawLine("CombatConfigID(" .. group .. ")", CSI.GetCombatConfigIDForSpecGroup, group) end
	L[#L + 1] = rawLine("GetNumSpecGroups", _G.GetNumSpecGroups)
	L[#L + 1] = rawLine("IsSpecSelectionEnabled(" .. show(classID) .. ")", CSI.IsSpecSelectionEnabled, classID)
	local trees, why = readTraits()
	if trees then
		for i, t in ipairs(trees) do L[#L + 1] = "C_Traits group " .. i .. ": " .. show(t.name) .. ", spent " .. show(t.points) end
	else
		L[#L + 1] = "C_Traits: " .. tostring(why)
	end
	-- spec index/info
	L[#L + 1] = rawLine("GetSpecialization", CSI.GetSpecialization)
	for i = 1, 3 do L[#L + 1] = rawLine("GetSpecializationInfo(" .. i .. ")", CSI.GetSpecializationInfo, i) end
	-- classic tabs
	L[#L + 1] = rawLine("GetNumTalentTabs", _G.GetNumTalentTabs)
	L[#L + 1] = rawLine("GetActiveTalentGroup", _G.GetActiveTalentGroup)
	for i = 1, 3 do
		L[#L + 1] = rawLine("GetTalentTabInfo(" .. i .. ")", _G.GetTalentTabInfo, i)
		L[#L + 1] = rawLine("GetTalentTabInfo(" .. i .. ",g)", _G.GetTalentTabInfo, i, false, false, group or 1)
	end
	if type(_G.GetTalentInfo) == "function" and type(_G.GetNumTalents) == "function" then
		for tab = 1, 3 do
			local ok, r = try(_G.GetNumTalents, tab)
			local n = ok and C.Num(clean(r[1])) or nil
			if n then
				local sum = 0
				for j = 1, math.min(n, 80) do
					local ok2, t = try(_G.GetTalentInfo, tab, j)
					if ok2 then sum = sum + (C.Num(clean(t[5])) or 0) end
				end
				L[#L + 1] = "GetTalentInfo tab " .. tab .. ": " .. n .. " talents, ranks " .. sum
			else
				L[#L + 1] = "GetNumTalents(" .. tab .. "): unreadable"
			end
		end
	else
		L[#L + 1] = "GetTalentInfo/GetNumTalents: absent"
	end
	-- verdict
	local spec, d = V.PlayerSpec()
	L[#L + 1] = "Decision: " .. tostring(spec or d.state) .. " - " .. tostring(d.how)
	local want, wy = V.RFWanted()
	L[#L + 1] = "Righteous Fury: " .. (S.RFKnown() and "learned" or "not learned") .. ", watch " .. ((ns.chardb or {}).watchRF ~= false and "on" or "off") .. ", slot " .. (want and "shown" or "hidden") .. " (" .. tostring(wy) .. ")"
	return L
end

-- { slots, actionable }. actionable: the Aura is missing, or a watched
-- Righteous Fury is off: reason enough to show an unpinned window.
function V.Model()
	local ch = ns.chardb or {}
	if ch.showAuras == false then return { slots = {}, actionable = false } end
	local unlocked = not UI.IsLocked()
	local slots = {}
	local pref = V.Preferred()
	local st = V.state
	-- Aura slot
	local a = { id = "aura" }
	if unlocked then
		local key = pref or "devotion"
		a.sample, a.key, a.icon, a.name, a.status, a.look = true, key, S.AuraIcon(key), S.AuraShort(key), "Sample", "idle"
	elseif not pref then
		a.key, a.icon, a.name, a.status, a.look, a.dim = nil, S.AuraIcon("devotion"), "Aura", "None learned", "idle", true
	else
		a.spell = S.AuraCastName(pref)
		if st.aura and (st.auraMode == "active" or st.auraMode == "tracked") then
			a.key, a.icon, a.name, a.status, a.look = st.aura, S.AuraIcon(st.aura), S.AuraShort(st.aura), "Active", "active"
		elseif st.auraMode == "none" then
			a.key, a.icon, a.name, a.status, a.look, a.dim = pref, S.AuraIcon(pref), S.AuraShort(pref), "No Aura", "missing", true
		else
			a.key, a.icon, a.name, a.status, a.look, a.dim = pref, S.AuraIcon(pref), S.AuraShort(pref), "Hidden", "idle", true
		end
	end
	slots[#slots + 1] = a
	-- Righteous Fury slot (watched, learned, and not Retribution/Holy)
	local rfWanted = V.RFWanted()
	if unlocked and ch.watchRF ~= false then
		-- preview while unlocked, unless a Retribution/Holy spec hides the slot
		local spec = V.PlayerSpec()
		rfWanted = not (spec == "retribution" or spec == "holy")
	end
	if rfWanted then
		local r = { id = "rf", key = "rf", icon = S.RFIcon(), name = S.RIGHTEOUS_FURY.short }
		if unlocked then
			r.sample, r.status, r.look = true, "Sample", "idle"
		else
			r.spell = S.RFCastName()
			local rem = V.RFRemaining()
			if rem == nil then r.status, r.look, r.dim = "Hidden", "idle", true
			elseif rem <= 0 then r.status, r.look, r.dim = "RF Off", "missing", true
			else r.status, r.look, r.rem = fmtTime(rem), "active", rem end
		end
		slots[#slots + 1] = r
	end
	local actionable = false
	for _, m in ipairs(slots) do if m.look == "missing" and not m.sample then actionable = true end end
	return { slots = slots, actionable = actionable }
end

-- Tooltip lines for a slot model (also used by the tests).
function V.SlotTooltip(m)
	if not m then return {} end
	if m.sample then return { "Sample slot. Lock the window to see your live state." } end
	local gold = "|cff" .. UI.Hex(UI.GOLD)
	local lines = {}
	if m.id == "aura" then
		if m.look == "active" then lines[#lines + 1] = "|cff" .. UI.Hex(UI.GOLD_SOFT) .. S.auraByKey[m.key].name .. " is active|r"
		elseif m.look == "missing" then lines[#lines + 1] = "|cffff7866No Aura active|r"
		elseif m.status == "None learned" then lines[#lines + 1] = "You have not learned an Aura yet."
		else lines[#lines + 1] = "Aura state hidden right now." end
		if m.spell then lines[#lines + 1] = gold .. "Left-click:|r Cast " .. m.spell end
		if not C.InCombat() and #S.KnownAuraKeys() > 1 then lines[#lines + 1] = gold .. "Right-click:|r Cycle Aura" end
	else
		if m.look == "active" then lines[#lines + 1] = "|cff" .. UI.Hex(UI.GOLD_SOFT) .. "Righteous Fury: " .. m.status .. " left|r"
		elseif m.look == "missing" then lines[#lines + 1] = "|cffff7866Righteous Fury is off|r"
		else lines[#lines + 1] = "Righteous Fury state hidden right now." end
		if m.spell then lines[#lines + 1] = gold .. "Left-click:|r Cast " .. m.spell end
	end
	return lines
end

------------------------------------------------------------------------
-- The strip (secure buttons living in the Crusader window)
------------------------------------------------------------------------
local function setEdges(list, col, a)
	for _, t in ipairs(list or {}) do t:SetColorTexture(col[1], col[2], col[3], a) end
end

local function onPostClick(self, btn, down)
	if btn ~= "RightButton" or down == true or self.id ~= "aura" or not self.model or self.model.sample then return end
	if C.InCombat() then return end
	V.CycleAura()
end

-- Secure slot buttons are created out of combat only.
local function ensureButton(i, id, parent)
	if V.buttons[i] then return V.buttons[i] end
	local b = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
	b.id = id
	b:SetSize(100, SLOT_H)
	b:RegisterForClicks("AnyUp", "AnyDown")
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints(b)
	b.bg:SetColorTexture(UI.CARD[1], UI.CARD[2], UI.CARD[3], 0.95)
	b.rim = UI.Border(b, UI.GOLD_DARK, 0.6, 0)
	b.rimGlow = UI.Border(b, UI.GOLD_DARK, 0.2, 1)
	b.slot = UI.IconSlot(b, SLOT_H - 8)
	b.slot:SetPoint("LEFT", b, "LEFT", 4, 0)
	b.icon = b.slot.icon
	-- Two stacked lines: name (small, 10 pt) on top, status (normal, 12 pt)
	-- below. v0.3.5: anchored to the SLOT BUTTON, not the icon, so they stack
	-- cleanly whatever the slot height (see placeTexts).
	b.name = UI.Text(b, "small")
	b.status = UI.Text(b, "normal")
	V.PlaceTexts(b, SLOT_H)
	b:SetScript("PostClick", onPostClick)
	UI.Hover(b, function(self)
		UI.ShowTooltip(self, self.id == "rf" and "Righteous Fury" or "Aura", V.SlotTooltip(self.model))
	end, UI.HideTooltip)
	V.buttons[i] = b
	return b
end

-- Font sizes of the two lines (UI.Text "small" and "normal").
V.NAME_FONT, V.STATUS_FONT = 10, 12

-- Places the name and status lines inside a slot of height h: the pair is
-- centred vertically with a 1 px gap between the lines. In the roomy 32 px
-- slot this gives the old look (name top 4 px down, status bottom 5 px up);
-- in the compact 26 px slot it gives 1 px above, 1 px between and 2 px below,
-- where anchoring to the 18 px icon made the lines overlap by about 4 px.
function V.PlaceTexts(b, h)
	local total = V.NAME_FONT + 1 + V.STATUS_FONT
	local top = math.floor((h - total) / 2)
	local bottom = h - total - top
	local iconPx = (b.slot.GetWidth and C.Num((b.slot:GetWidth()))) or (h - 8)
	local x = 4 + iconPx + 5
	b.name:ClearAllPoints()
	b.name:SetPoint("TOPLEFT", b, "TOPLEFT", x, -top)
	b.name:SetPoint("RIGHT", b, "RIGHT", -4, 0)
	b.status:ClearAllPoints()
	b.status:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", x, bottom)
	b.status:SetPoint("RIGHT", b, "RIGHT", -4, 0)
	-- vertical extents from the slot top (for tests)
	b.textBox = { nameTop = top, nameBottom = top + V.NAME_FONT,
		statusTop = h - bottom - V.STATUS_FONT, statusBottom = h - bottom, slotH = h }
end

local function paint(b, m, n)
	b.model = m
	b.state = m.look
	b.dimmed = m.dim and true or false
	b.slot:SetIcon(m.icon or S.AURA_ICONS.devotion)
	if b.icon.SetDesaturated then b.icon:SetDesaturated(m.dim and true or false) end
	if b.icon.SetAlpha then b.icon:SetAlpha(m.dim and 0.5 or 1) end
	local c = COLORS[m.look] or COLORS.idle
	setEdges(b.rim, c[1], c[2])
	setEdges(b.rimGlow, c[1], m.look == "active" and 0.45 or (m.look == "missing" and 0.35 or 0.15))
	-- label room: slot minus icon, gaps; ~6 px per character
	local px = (b.GetWidth and C.Num((b:GetWidth()))) or 100
	b.name:SetText(UI.Truncate(m.name or "", math.max(3, math.floor((px - 4 - ((b.slotH or SLOT_H) - 8) - 5 - 4) / 6))))
	b.name:SetTextColor(0.85, 0.80, 0.72)
	b.status:SetText(m.status or "")
	local tc = m.look == "missing" and UI.CORAL or (m.look == "active" and UI.GOLD_SOFT or { 0.70, 0.67, 0.64 })
	b.status:SetTextColor(tc[1], tc[2], tc[3])
end

-- Lays the slots out in one row inside win, top edge at y, across width.
-- Called from B.Render, always out of combat. Returns the slot count (0 =
-- the strip is collapsed and takes no room).
function V.ApplyStrip(win, slots, x, y, width)
	local n = #slots
	local M = ns.Blessings.Metrics()
	local SLOT_H, GAP = M.strip, M.stripGap
	local w = n > 0 and math.floor((width - 2 * x - (n - 1) * GAP) / n) or 0
	for i, m in ipairs(slots) do
		local b = ensureButton(i, m.id, win)
		b.id = m.id
		b:SetSize(w, SLOT_H)
		if b.slot.SetSize then b.slot:SetSize(SLOT_H - 8, SLOT_H - 8) end
		b.slotH = SLOT_H
		V.PlaceTexts(b, SLOT_H)
		b:ClearAllPoints()
		b.gap = GAP
		b:SetPoint("TOPLEFT", win, "TOPLEFT", x + (i - 1) * (w + GAP), -y)
		if m.sample or not m.spell then
			b:SetAttribute("type1", nil)
			b:SetAttribute("spell", nil)
		else
			b:SetAttribute("type1", "spell")
			b:SetAttribute("spell", m.spell)
		end
		paint(b, m, n)
		b:Show()
	end
	for i = n + 1, #V.buttons do
		local b = V.buttons[i]
		b.model = nil
		b:SetAttribute("type1", nil)
		b:SetAttribute("spell", nil)
		if b.glow then b.glow:Hide() end
		b:Hide()
	end
	return n
end

-- The strip has no frame of its own: redrawing it redraws the window.
function V.Render() ns.Blessings.Render() end

------------------------------------------------------------------------
-- Switches
------------------------------------------------------------------------
local function refreshUI() ns.Blessings.RefreshUI() end

function V.SetShowAuras(on)
	on = on and true or false
	ns.Data.CharSet("showAuras", on)
	V.Render()
	refreshUI()
	return ns.chardb.showAuras
end

function V.SetWatchRF(on)
	on = on and true or false
	ns.Data.CharSet("watchRF", on)
	V.Scan()
	V.Render()
	refreshUI()
	return ns.chardb.watchRF
end

------------------------------------------------------------------------
-- Cast tracking (fallback when auras cannot be read)
------------------------------------------------------------------------
local function onSucceeded(_, unit, castGUID, spellID)
	local id = C.Num(spellID)
	if not id then return end
	local name = C.SpellName(id)
	local rf = S.IsRF(name) or id == S.RIGHTEOUS_FURY.spellID
	local aura = not rf and S.IdentifyAura(name)
	if not rf and not aura then return end
	if rf then V.castRF = C.Now() + S.RF_DURATION else V.castAura = aura end
	if V.Scan() then return end
	-- Restricted: auras cannot be read, so show what your own cast just did.
	if rf then V.state.rf = { mode = "timer", expires = V.castRF }
	else V.state.aura, V.state.auraMode = aura, "tracked" end
	V.Render()
end

------------------------------------------------------------------------
-- Module
------------------------------------------------------------------------
ns.RegisterModule({
	id = "vigil", name = "Aura strip",
	OnEnable = function()
		V.RequestScan = ns.Coalesce(V.Scan, 0.3)
		local scan = function() V.RequestScan() end
		ns.On("PLAYER_ENTERING_WORLD", "vigil", scan)
		ns.On("UNIT_AURA", "vigil", function(_, u) if u == "player" then V.RequestScan() end end)
		ns.On("UPDATE_SHAPESHIFT_FORM", "vigil", scan)
		ns.On("UPDATE_SHAPESHIFT_FORMS", "vigil", scan)
		ns.On("PLAYER_REGEN_DISABLED", "vigil", function() V.frozen = true end)
		ns.On("PLAYER_REGEN_ENABLED", "vigil", function() ns.FlushQueue(); V.Scan() end)
		ns.On("ADDON_RESTRICTION_STATE_CHANGED", "vigil", function() V.Scan() end)
		ns.On("CRUSADER_SPELLS_CHANGED", "vigil", scan)
		-- Spec changes, talents, level up: re-evaluate the RF slot. The render
		-- is deferred in combat by ns.OutOfCombat; the next render after combat
		-- reads the spec again. RegisterEvent is pcall-guarded in the bus.
		local respec = function() V.Render() end
		ns.On("PLAYER_TALENT_UPDATE", "vigil", respec)
		ns.On("ACTIVE_TALENT_GROUP_CHANGED", "vigil", respec)
		ns.On("PLAYER_SPECIALIZATION_CHANGED", "vigil", function(_, unit) if unit == nil or unit == "player" then V.Render() end end)
		ns.On("CHARACTER_POINTS_CHANGED", "vigil", respec)
		ns.On("TRAIT_CONFIG_UPDATED", "vigil", respec)
		ns.On("PLAYER_LEVEL_UP", "vigil", respec)
		ns.On("SPELLS_CHANGED", "vigil", respec)
		ns.On("UNIT_SPELLCAST_SUCCEEDED", "vigil", onSucceeded)
		-- Righteous Fury minutes tick down with no event: the window's own
		-- 10 s ticker (Blessings.lua) redraws, resting and lock changes too.
		V.Scan()
		V.Render()
	end,
})
