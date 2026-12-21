-- Crusader: Modules/Blessings.lua - the Crusader window and its Blessing section
-- Effortless Blessing management for WoW: Forever 1.60.1.
--
-- v0.3.0: ONE window (CrusaderWindow) holds everything. Top to bottom: the
-- header (title, Single/Greater pill, Symbols badge), the Aura strip (built
-- by Modules/Vigil.lua through V.Model / V.ApplyStrip), a gold hairline, then
-- the Blessing rows or the "All blessed" status card. This file owns the
-- frame and the one layout pass (B.Render); no second frame is ever created.
--
-- Who gets what: a per-player override (right-click a row) beats the class
-- assignment (Options), which beats the smart class default. Every choice
-- falls back to a Blessing you actually know, in the class's preference
-- order, so a level 12 Paladin without Kings still gets a sensible bar.
--
-- What shows: only people (Single mode) or classes (Greater mode) whose
-- assigned Blessing is missing or has less than "threshold" seconds left.
-- v0.3.4: by default the window shows only while someone needs a Blessing
-- (you, a group member, or a friendly target) and hides as soon as nobody
-- does. A missing Aura or Righteous Fury alone never brings it up; the Aura
-- strip rides along whenever the window is visible. "Always show window"
-- (alwaysShow) restores the old pinned behaviour with the status card.
-- While you rest in a city (hide in cities on) only a friendly target row
-- shows, unless "Always show window" is on. Unlocked, it shows sample
-- content so you can place it.
--
-- Friendly target: click a friendly player who is not in your group and the
-- bar adds a row for them (unit "target", always a single Blessing, never
-- Greater) with a class- and spec-aware suggestion. Spec comes only from
-- instant clues (forms, Righteous Fury, power type, assigned role); Crusader
-- never inspects. The row vanishes when they are blessed or deselected.
--
-- Secret safety: aura scans stop while C_Secrets.ShouldAurasBeSecret() is
-- true or you are in combat. The bar then keeps its last known state (it is
-- made of secure buttons, which cannot change in combat anyway) and rescans
-- on PLAYER_REGEN_ENABLED and ADDON_RESTRICTION_STATE_CHANGED. When an aura
-- is unreadable, a timer from your own cast (UNIT_SPELLCAST_SUCCEEDED) is
-- used; with neither, the unit is left out rather than guessed.
local _, ns = ...
local C = ns.Compat
local S = ns.Spells
local UI = ns.UI
local B = {}
ns.Blessings = B

-- Smart defaults live in Data.SPECS (Data.lua): per class and per spec, which
-- Blessings are allowed and which is the default. B.CLASS_DEFAULTS is the
-- class-level preference list (used when a member's spec is unknown).
B.CLASS_DEFAULTS = {}
for class, c in pairs(ns.Data.SPECS) do B.CLASS_DEFAULTS[class] = c.prefs end
B.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
B.CLASS_NAMES = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
	SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
B.MODES = { "auto", "single", "greater" }

B.rows = {}          -- what the bar shows (last scan; frozen during combat / restrictions)
B.frozen = false
B.unknown = 0        -- units whose state could not be read (left out, not guessed)
B.timers = { single = {}, class = {} }   -- session only: [name] / [CLASS] = { key, expires }
B.buttons = {}
local win
local sent, pending = {}, nil

------------------------------------------------------------------------
-- Assignments
------------------------------------------------------------------------
local function firstKnown(list)
	for _, k in ipairs(list or {}) do if S.Known(k) then return k end end
	return nil
end

-- Spec clues. Aura names are matched case-insensitively, as plain
-- substrings, against the unit's readable buffs. Seal of Command is the one
-- Retribution tell; Righteous Fury the Protection one.
local function hasAura(auras, pattern)
	if type(auras) ~= "table" then return false end
	for _, a in ipairs(auras) do
		local n = type(a) == "table" and a.name
		if type(n) == "string" and n:lower():find(pattern, 1, true) then return true end
	end
	return false
end

-- A guessed spec key ("feral", "protection"...) or nil, from the group role,
-- power type and readable auras. This is only the fallback when the unit has
-- not been inspected (Specs.lua). auras must be a readable aura list or nil:
-- unreadable auras are never guessed at.
function B.DetectSpec(unit, token, auras)
	local power, role = C.UnitPowerType(unit), C.UnitRole(unit)
	if token == "DRUID" then
		if hasAura(auras, "cat form") or hasAura(auras, "bear form") or power == 1 or power == 3 then return "feral" end
		if hasAura(auras, "moonkin form") then return "balance" end
		if role == "TANK" then return "feral" end
		if role == "HEALER" then return "restoration" end
	elseif token == "PALADIN" then
		if hasAura(auras, "righteous fury") or role == "TANK" then return "protection" end
		if hasAura(auras, "seal of command") then return "retribution" end -- spec-clue
		if role == "HEALER" then return "holy" end
	elseif token == "PRIEST" then
		if hasAura(auras, "shadowform") then return "shadow" end
	elseif token == "SHAMAN" then
		if role == "HEALER" then return "restoration" end
	elseif token == "WARRIOR" then
		if role == "TANK" then return "protection" end
	end
	return nil
end

-- key, source, reason for a player (name may be nil: settings only; spec is a
-- spec key or nil when unknown; role is "TANK" | "HEALER" | "DAMAGER" | nil).
-- Order (v0.3.7): player override > spec/class assignment the user changed >
-- role > detected spec default > class default.
--   TANK   -> Kings if learned and allowed, else Might if allowed, else the spec/class default
--   HEALER -> Wisdom if learned and allowed, else the spec/class default
--   DAMAGER / no role -> the detected spec's default (class default if the spec is unknown)
-- A saved value the class/spec may not have (Wisdom for a Warrior...) is
-- skipped. Assignments equal to a default that were never changed by the user
-- (see Data.MigrateCustom) do not count. A default that is not learned falls
-- to the next allowed one (a tank spec without Kings gets Might).
local function customMark(t, a, b)
	local m = ns.Data.Lookup(t, a)
	if b == nil then return m == true end
	return type(m) == "table" and m[b] == true
end

function B.Assigned(name, token, spec, role)
	local D = ns.Data
	local ch = ns.chardb or {}
	local known = D.SPECS[token] ~= nil
	local function ok(v) return v and S.Known(v) and (not known or D.Allowed(token, spec, v)) end
	if name then
		local o = D.Lookup(ch.overrides, name)
		if ok(o) then return o, "player", "your choice" end
	end
	if token and spec and customMark(ch.specCustom, token, spec) then
		local sa = D.Lookup(ch.specAssign, token)
		local v = type(sa) == "table" and sa[spec] or nil
		if ok(v) then return v, "spec", "your choice" end
	end
	if token and customMark(ch.classCustom, token) then
		local ca = D.Lookup(ch.classAssign, token)
		if ok(ca) then return ca, "class", "your choice" end
	end
	if role == "TANK" then
		if ok("kings") then return "kings", "role", "Tank role" end
		if ok("might") then return "might", "role", "Tank role" end
	elseif role == "HEALER" then
		if ok("wisdom") then return "wisdom", "role", "Healer role" end
	end
	for _, k in ipairs(D.Prefs(token, spec)) do
		if S.Known(k) then
			local sn = spec and D.SpecName(token, spec)
			return k, "default", sn and (sn .. " spec") or "class default"
		end
	end
	if not known then
		local k = firstKnown({ "kings", "might", "wisdom" })
		if k then return k, "fallback", "class default" end
	end
	return nil, nil
end

-- The group role of a unit, or nil when unknown (NONE, secret, missing API).
function B.Role(unit)
	if type(unit) ~= "string" then return nil end
	return C.UnitRole(unit)
end

-- True when the answer for this player depends on their spec (so asking for
-- it is worth an inspect). The role is taken into account: a tank who gets
-- Kings whatever the spec needs no inspect.
function B.SpecMatters(name, token, role)
	local c = ns.Data.SPECS[token]
	if not c then return false end
	local first
	for _, s in ipairs(c.specs) do
		local k = B.Assigned(name, token, s.key, role)
		if first and k ~= first then return true end
		first = first or k
	end
	return false
end

-- Next known buff key after cur among the allowed list (wraps). Cycles in
-- Might, Wisdom, Kings order. allowed may be nil (any known).
function B.NextKey(cur, allowed)
	local known = {}
	for _, k in ipairs(S.KnownBuffKeys()) do
		local fine = allowed == nil
		for _, a in ipairs(allowed or {}) do if a == k then fine = true end end
		if fine then known[#known + 1] = k end
	end
	if #known == 0 then return nil end
	for i, k in ipairs(known) do if k == cur then return known[i % #known + 1] end end
	return known[1]
end

function B.CyclePlayer(name, token, spec)
	if not name or C.InCombat() then return nil end
	local cur = B.Assigned(name, token, spec)
	local nextKey = B.NextKey(cur, ns.Data.SPECS[token] and ns.Data.Prefs(token, spec) or nil)
	if not nextKey then return nil end
	ns.chardb.overrides[name] = nextKey
	B.RequestScan()
	return nextKey
end
function B.ClearPlayer(name)
	if not name or C.InCombat() then return end
	ns.chardb.overrides[name] = nil
	B.RequestScan()
end
function B.ClearAllOverrides()
	if C.InCombat() then return false end
	ns.chardb.overrides = {}
	B.RequestScan()
	return true
end

-- Options: the Blessing a spec/class row shows, without any role. key, customized.
function B.SettingFor(token, spec)
	local D = ns.Data
	local ch = ns.chardb or {}
	local function ok(v) return v and S.Known(v) and D.Allowed(token, spec, v) end
	if spec and customMark(ch.specCustom, token, spec) then
		local sa = D.Lookup(ch.specAssign, token)
		local v = type(sa) == "table" and sa[spec] or nil
		if ok(v) then return v, true end
	end
	if customMark(ch.classCustom, token) then
		local ca = D.Lookup(ch.classAssign, token)
		if ok(ca) then return ca, true end
	end
	for _, k in ipairs(D.Prefs(token, spec)) do if S.Known(k) then return k, false end end
	return nil, false
end

-- Class row: the one Blessing every spec has, or "mixed". Also the per-spec map.
function B.ClassValue(token)
	local c = ns.Data.SPECS[token]
	if not c then return (B.Assigned(nil, token)), {} end
	local per, first, mixed = {}, nil, false
	for _, s in ipairs(c.specs) do
		local k = B.SettingFor(token, s.key)
		per[s.key] = k
		if first and k ~= first then mixed = true end
		first = first or k
	end
	if mixed then return "mixed", per end
	return first, per
end

-- Set every spec of a class at once. Offers only Blessings every spec of the
-- class may have (Data.CommonPrefs). From "Mixed" it starts at the first one.
function B.CycleClass(token)
	if not token or C.InCombat() then return nil end
	local common = {}
	for _, k in ipairs(ns.Data.CommonPrefs(token)) do if S.Known(k) then common[#common + 1] = k end end
	local cur = B.ClassValue(token)
	local nextKey = B.NextKey(cur ~= "mixed" and cur or nil, common)
	if not nextKey then return nil end
	ns.chardb.classAssign[token] = nextKey
	ns.chardb.classCustom[token] = true
	local per, marks = {}, {}
	for _, s in ipairs((ns.Data.SPECS[token] or { specs = {} }).specs) do per[s.key] = nextKey; marks[s.key] = true end
	ns.chardb.specAssign[token] = per
	ns.chardb.specCustom[token] = marks
	B.RequestScan()
	return nextKey
end

-- Set one spec.
function B.CycleSpec(token, spec)
	if not token or not spec or C.InCombat() or not ns.Data.SpecInfo(token, spec) then return nil end
	local cur = B.SettingFor(token, spec)
	local nextKey = B.NextKey(cur, ns.Data.Prefs(token, spec))
	if not nextKey then return nil end
	if type(ns.chardb.specAssign[token]) ~= "table" then ns.chardb.specAssign[token] = {} end
	ns.chardb.specAssign[token][spec] = nextKey
	if type(ns.chardb.specCustom[token]) ~= "table" then ns.chardb.specCustom[token] = {} end
	ns.chardb.specCustom[token][spec] = true
	B.RequestScan()
	return nextKey
end

-- Back to the defaults: one spec, or (spec nil) the whole class.
function B.ResetClass(token, spec)
	if not token or C.InCombat() then return false end
	if spec then
		local sa = ns.chardb.specAssign[token]
		if type(sa) == "table" then sa[spec] = nil end
		local sc = ns.chardb.specCustom[token]
		if type(sc) == "table" then sc[spec] = nil end
	else
		ns.chardb.classAssign[token] = nil
		ns.chardb.specAssign[token] = nil
		ns.chardb.classCustom[token] = nil
		ns.chardb.specCustom[token] = nil
	end
	B.RequestScan()
	return true
end

------------------------------------------------------------------------
-- Modes and group
------------------------------------------------------------------------
function B.GroupKind()
	if C.InRaid() then return "raid" end
	if C.InGroup() then return "party" end
	return "solo"
end

-- "single" or "greater": what the bar actually casts right now.
function B.EffectiveMode()
	local m = ns.db and ns.db.mode or "auto"
	if not S.AnyGreater() then return "single" end
	if m == "greater" then return "greater" end
	if m == "auto" and B.GroupKind() == "raid" then return "greater" end
	return "single"
end

-- Sets a mode, or cycles when m is nil. Returns the new mode, nil if invalid.
function B.SetMode(m)
	local cur = ns.db.mode
	if m == nil then
		for i, x in ipairs(B.MODES) do if x == cur then m = B.MODES[i % #B.MODES + 1] end end
		m = m or "auto"
	end
	local valid = false
	for _, x in ipairs(B.MODES) do if x == m then valid = true end end
	if not valid then return nil end
	ns.Data.Set("mode", m)
	B.RequestScan()
	return m
end

function B.Roster()
	local out = {}
	local function add(unit)
		if not C.UnitUsable(unit) then return end
		local name, token = C.UnitName(unit), C.UnitClassToken(unit)
		if name and token then out[#out + 1] = { unit = unit, name = name, class = token } end
	end
	local kind = B.GroupKind()
	if kind == "raid" then
		for i = 1, math.min(C.GroupSize(), 40) do add("raid" .. i) end
	else
		add("player")
		if kind == "party" then for i = 1, 4 do add("party" .. i) end end
	end
	return out
end

------------------------------------------------------------------------
-- Multiple Paladins (v0.4.0)
------------------------------------------------------------------------
-- Caster-aware Blessing reads, automatic gap-filling and the group lock.
-- All of it only applies while B.MultiActive() is true (2+ Paladins in the
-- group, or a lock set). Otherwise every path below is skipped and the
-- window behaves exactly as in v0.3.9.

-- Paladins in your group, you included (1 when solo).
function B.PaladinCount()
	local roster = B.Roster()
	local n = 0
	for _, m in ipairs(roster) do if m.class == "PALADIN" then n = n + 1 end end
	if #roster == 0 then n = 1 end
	return n
end

B.LOCKS = { "auto", "kings", "might", "wisdom" }

-- Group lock, saved per character: "auto" (default) | "kings" | "might" | "wisdom".
function B.MyBlessing()
	local v = ns.chardb and ns.chardb.myBlessing
	for _, x in ipairs(B.LOCKS) do if x == v then return v end end
	return "auto"
end

function B.MultiActive()
	return B.PaladinCount() >= 2 or B.MyBlessing() ~= "auto"
end

local function refreshUI()
	if ns.MinimapButton and ns.MinimapButton.RefreshMenu then ns.MinimapButton.RefreshMenu() end
	if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
end
B.RefreshUI = refreshUI

-- Sets the lock (nil or "" cycles Auto -> learned Blessings -> Auto; "reset"
-- = Auto). A Blessing you have not learned is refused. Returns the lock in
-- effect, or nil (and "unlearned" / "invalid").
function B.SetMyBlessing(v)
	local cur = B.MyBlessing()
	if v == nil or v == "" then
		local i = 1
		for j, x in ipairs(B.LOCKS) do if x == cur then i = j end end
		v = nil
		for step = 1, #B.LOCKS do
			local cand = B.LOCKS[(i - 1 + step) % #B.LOCKS + 1]
			if cand == "auto" or S.Known(cand) then v = cand; break end
		end
	elseif v == "reset" then
		v = "auto"
	end
	local valid = false
	for _, x in ipairs(B.LOCKS) do if x == v then valid = true end end
	if not valid then return nil, "invalid" end
	if v ~= "auto" and not S.Known(v) then return nil, "unlearned" end
	ns.Data.CharSet("myBlessing", v)
	B.Scan()
	refreshUI()
	return v
end

local function casterName(src)
	local n = C.UnitName(src)
	if not n and type(src) == "string" and src:find("target$") then n = C.UnitName((src:gsub("target$", ""))) end
	return n or "Another Paladin"
end

-- Splits the Blessings on a member by caster.
--   mine[key]  seconds left of YOUR Blessing of that key
--   others     { { key, rem, caster, source } } from other Paladins
--   readable   false when auras cannot be read and no cast timer exists
-- A missing or empty source counts as yours (solo, or a client that omits
-- sourceUnit). When auras are unreadable the cast-timer fallback (your own
-- casts) counts as yours and others stays empty.
function B.Casters(m, now)
	now = now or C.Now()
	local out = { mine = {}, others = {}, readable = false }
	local auras, readable = C.Auras(m.unit, "HELPFUL")
	if readable then
		out.readable = true
		for _, a in ipairs(auras) do
			local info = type(a) == "table" and S.Identify(a.name)
			if info and not info.utility then
				local exp = C.Num(a.expires)
				local rem = (not exp or exp <= 0) and S.BUFF_DURATION or math.max(0, exp - now)
				local src = C.Str(a.source)
				local other = src ~= nil and src ~= "" and src ~= "player" and not C.UnitIsUnit(src, "player")
				if other then
					if rem > 0 then out.others[#out.others + 1] = { key = info.key, rem = rem, caster = casterName(src), source = src } end
				elseif rem > (out.mine[info.key] or -1) then
					out.mine[info.key] = rem
				end
			end
		end
		table.sort(out.others, function(a, b)
			if a.key ~= b.key then return a.key < b.key end
			return a.rem > b.rem
		end)
		return out
	end
	local t = B.timers.single[m.name]
	local tc = B.timers.class[m.class]
	if tc and (not t or tc.expires > t.expires) then t = tc end
	if t then out.mine[t.key] = math.max(0, t.expires - now); out.readable = true end
	return out
end

-- Your Blessing with the most time left on the member: key, rem (or nil).
local function bestMine(cs)
	local bk, br
	for k, rem in pairs(cs.mine) do
		if rem > 0 and (not br or rem > br or (rem == br and k < bk)) then bk, br = k, rem end
	end
	return bk, br
end

-- Seconds left on key from another Paladin (longest), 0 if none.
local function otherRem(cs, key)
	local r = 0
	for _, o in ipairs(cs.others) do if o.key == key and o.rem > r then r = o.rem end end
	return r
end
B.OtherRem = otherRem

-- Ordered Blessing choices for a member, best first: the preset (B.Assigned:
-- override, custom spec/class, role, spec, class default), then the role /
-- spec priority (tank: Kings, Might; healer: Wisdom, Kings; physical DPS:
-- Might, Kings; caster: Wisdom, Kings), filtered to what the class/spec may
-- have (smart rules) and what you know.
function B.PriorityList(first, token, spec, role)
	local D = ns.Data
	local known = D.SPECS[token] ~= nil
	local allowed = D.Prefs(token, spec)
	local function ok(k)
		if not k or not S.Known(k) then return false end
		if known and not D.Allowed(token, spec, k) then return false end
		return true
	end
	local tail = {}
	if role == "TANK" then
		tail = { "kings", "might", "wisdom" }
	elseif role == "HEALER" then
		tail = { "wisdom", "kings" }
	else
		for _, k in ipairs(allowed) do tail[#tail + 1] = k end
	end
	local out, seen = {}, {}
	local function add(k) if ok(k) and not seen[k] then seen[k] = true; out[#out + 1] = k end end
	add(first)
	for _, k in ipairs(tail) do add(k) end
	if not known then for _, k in ipairs({ "kings", "might", "wisdom" }) do add(k) end end
	return out
end

local function shortList(list)
	local t = {}
	for _, k in ipairs(list) do t[#t + 1] = B.BlessShort(k) end
	return table.concat(t, ", ")
end

-- Chooses your Blessing for one member while multi-Paladin logic is active.
-- m carries name, class, spec, role. preset/why/reason come from B.Assigned
-- (after the on-the-fly pick). Returns key, rem, reason, covered:
--   key nil    nothing you can give this member (lock not allowed for them)
--   covered    every useful Blessing is already on from other Paladins
function B.MultiPick(m, cs, preset, why, reason, manual, thr)
	local lock = B.MyBlessing()
	local mineKey, mineRem = bestMine(cs)
	if manual or why == "player" then
		-- an on-the-fly pick or a saved per-player choice is kept as is
		return preset, cs.mine[preset] or 0, reason, false
	end
	if mineKey and mineRem >= thr then
		-- keep maintaining what you already gave them
		return mineKey, mineRem, (mineKey ~= preset) and "your Blessing on them" or reason, false
	end
	if lock ~= "auto" and S.Known(lock) then
		local allowed = ns.Data.SPECS[m.class] == nil or ns.Data.Allowed(m.class, m.spec, lock)
		if not allowed then return nil, nil, nil, false end
		local lr = cs.mine[lock] or 0
		local label = "Group lock: " .. B.BlessShort(lock)
		if lr <= 0 and otherRem(cs, lock) >= thr then return lock, 0, label, true end
		return lock, lr, label, false
	end
	local list = B.PriorityList(preset, m.class, m.spec, m.role)
	if mineKey and (mineRem or 0) > 0 and otherRem(cs, mineKey) < thr then
		-- yours is running low: refresh it unless another Paladin covers it
		return mineKey, mineRem, (mineKey ~= preset) and "your Blessing on them" or reason, false
	end
	local skipped = {}
	for _, k in ipairs(list) do
		if otherRem(cs, k) < thr then
			local r = reason
			if k ~= preset or #skipped > 0 then
				r = "gap fill" .. (#skipped > 0 and (" (" .. shortList(skipped) .. " covered)") or "")
			end
			return k, cs.mine[k] or 0, r, false
		end
		skipped[#skipped + 1] = k
	end
	if #list == 0 then return preset, cs.mine[preset] or 0, reason, false end
	return list[1], 0, "covered by other Paladins (" .. shortList(skipped) .. ")", true
end

------------------------------------------------------------------------
-- Reagents (Symbol of Kings, item 21177, verified 1.60.1)
------------------------------------------------------------------------
function B.Reagents() return C.ItemCount(S.SYMBOL_OF_KINGS) end
function B.ReagentLow()
	if B.EffectiveMode() ~= "greater" then return false end
	local n = B.Reagents()
	return n ~= nil and n < (C.Num(ns.db.reagentLow) or 10)
end

------------------------------------------------------------------------
-- Reading Blessing state
------------------------------------------------------------------------
-- Seconds left on key for a member: number, or nil when it cannot be told.
-- 0 means missing. An aura with no expiry counts as a full hour.
function B.Remaining(m, key, now)
	now = now or C.Now()
	local auras, readable = C.Auras(m.unit, "HELPFUL")
	if readable then
		for _, a in ipairs(auras) do
			local info = S.Identify(a.name)
			if info and info.key == key and not info.utility then
				local exp = C.Num(a.expires)
				if not exp or exp <= 0 then return S.BUFF_DURATION, "aura" end
				return math.max(0, exp - now), "aura"
			end
		end
		return 0, "aura"
	end
	local t = B.timers.single[m.name]
	local tc = B.timers.class[m.class]
	if tc and (not t or tc.expires > t.expires) then t = tc end
	if t and t.key == key then return math.max(0, t.expires - now), "timer" end
	return nil, nil
end

function B.Restricted() return C.Restricted() end

-- Any Blessing (not a utility Blessing) on a member: key and seconds left of
-- the longest one, or nil. Falls back to the cast timers when auras are hidden.
function B.OtherApplied(m, now)
	now = now or C.Now()
	local auras, readable = C.Auras(m.unit, "HELPFUL")
	if readable then
		local bk, br
		for _, a in ipairs(auras) do
			local info = S.Identify(a.name)
			if info and not info.utility then
				local exp = C.Num(a.expires)
				local rem = (not exp or exp <= 0) and S.BUFF_DURATION or math.max(0, exp - now)
				if rem > 0 and (not br or rem > br) then bk, br = info.key, rem end
			end
		end
		return bk, br
	end
	local t = B.timers.single[m.name]
	local tc = B.timers.class[m.class]
	if tc and (not t or tc.expires > t.expires) then t = tc end
	if t and t.expires > now then return t.key, t.expires - now end
	return nil
end

-- v0.3.8: a Blessing you gave on the fly (top buttons) beats the preset while
-- it is on the player, and for a few seconds while the cast lands. Session only.
B.manual = {}       -- [name] = { key, at }
B.selected = nil    -- name of the row picked with right-click; the top buttons cast on it
B.MANUAL_GRACE = 8
function B.ManualKey(m, key, now, ownOnly)
	local mn = B.manual[m.name]
	if not mn then return key, false end
	local rem = B.Remaining(m, mn.key, now)
	if ownOnly then
		local cs = B.Casters(m, now)
		if cs.readable then rem = cs.mine[mn.key] or 0 end
	end
	if (rem and rem > 0) or now - mn.at < B.MANUAL_GRACE then return mn.key, mn.key ~= key end
	B.manual[m.name] = nil
	return key, false
end

-- Options: "Show whole group" lists every member with Blessing and timer.
function B.ShowGroup() return ns.db ~= nil and ns.db.showGroup == true end

local multiRow -- v0.4.0, defined below
-- The friendly non-party player you are targeting, as a row (or nil). Called
-- from Scan, so it only runs when auras are readable. Always a single
-- Blessing: a stranger never gets a Greater one.
function B.TargetRow(roster, now, thr)
	if not (ns.db and ns.db.blessTarget) then return nil end
	local unit = "target"
	if not C.UnitUsable(unit) or not C.UnitIsPlayer(unit) or not C.UnitIsFriend(unit) then return nil end
	if C.UnitIsUnit(unit, "player") then return nil end
	local name, token = C.UnitName(unit), C.UnitClassToken(unit)
	if not name or not token then return nil end
	for _, m in ipairs(roster) do
		if m.name == name or C.UnitIsUnit(unit, m.unit) then return nil end
	end
	local auras, readable = C.Auras(unit, "HELPFUL")
	local spec, source = ns.Specs.Get(unit, token, readable and auras or nil)
	local role = B.Role(unit)
	local key, why, reason = B.Assigned(name, token, spec, role)
	if not key then return nil end
	local tm = { unit = unit, name = name, class = token }
	if B.MultiActive() then
		local manual = false
		local k2, changed = B.ManualKey(tm, key, now, true)
		if changed then key, reason, manual = k2, "your pick just now", true
		elseif B.manual[name] then manual = true end
		local row = multiRow(tm, key, spec, source, role, why, reason, manual, now, thr, false, true)
		if row and source ~= "inspect" and B.SpecMatters(name, token, role) then ns.Specs.Request(unit, token) end
		return row
	end
	local rem = B.Remaining(tm, key, now)
	if rem == nil or rem >= thr then return nil end
	if source ~= "inspect" and B.SpecMatters(name, token, role) then ns.Specs.Request(unit, token) end
	return { unit = unit, name = name, class = token, key = key, greater = false, rem = rem,
		isTarget = true, spec = spec, specSource = source, specLabel = ns.Data.SpecName(token, spec), role = role, why = why, reason = reason }
end

-- v0.4.0: one roster/target member while multi-Paladin logic is active.
-- Returns a per-player row, or nil when this member needs nothing from you.
multiRow = function(m, key, spec, source, role, why, reason, manual, now, thr, group, isTarget)
	local mm = { unit = m.unit, name = m.name, class = m.class, spec = spec, role = role }
	local cs = B.Casters(m, now)
	if not cs.readable then
		local row = { unit = m.unit, name = m.name, class = m.class, key = key, greater = false, unknownState = true,
			role = role, why = why, reason = reason, isTarget = isTarget }
		return group and not isTarget and row or nil, true
	end
	local k, rem, rsn, covered = B.MultiPick(mm, cs, key, why, reason, manual, thr)
	local row = { unit = m.unit, name = m.name, class = m.class, key = k or key, greater = false, rem = rem or 0,
		spec = spec, specSource = source, specLabel = ns.Data.SpecName(m.class, spec),
		role = role, why = why, reason = k and rsn or reason, isTarget = isTarget, multi = true, cast = cs }
	if #cs.others > 0 then row.others = cs.others end
	if not k then
		-- the lock does not suit this member: only listed with the whole group
		if not group or isTarget then return nil, false end
		row.skipped = true
		local mk, mr = bestMine(cs)
		if mk then row.key, row.rem = mk, mr end
		return row, false
	end
	if covered then
		if isTarget or not group then return nil, false end
		row.covered = true
		row.rem = 0
		local bk, br
		for _, o in ipairs(cs.others) do if not br or o.rem > br then bk, br = o.key, o.rem end end
		row.otherKey, row.otherRem = bk, br
		return row, false
	end
	if isTarget and rem >= thr then return nil, false end
	if rem < thr or group then
		if rem <= 0 and not row.others then
			local ok, orem = B.OtherApplied(m, now)
			if ok and ok ~= k then row.otherKey, row.otherRem = ok, orem end
		end
		return row, false
	end
	return nil, false
end

-- Turns the friendly-target row on or off (Options, minimap menu).
function B.SetBlessTarget(on)
	ns.Data.Set("blessTarget", on and true or false)
	B.RequestScan()
	if ns.MinimapButton and ns.MinimapButton.RefreshMenu then ns.MinimapButton.RefreshMenu() end
	return ns.db.blessTarget
end

-- Rebuilds B.rows. Returns false (rows untouched) while restricted.
function B.Scan()
	if not ns.ready then return false end
	if B.Restricted() then
		B.frozen = true
		return false
	end
	B.frozen = false
	local now, thr = C.Now(), C.Num(ns.db.threshold) or 300
	local rows, unknown = {}, 0
	local group = B.ShowGroup()
	local roster = B.Roster()
	local multi = B.MultiActive()
	-- v0.4.0: with several Paladins, rows are per player (single Blessings) so each gap is visible
	local greater = B.EffectiveMode() == "greater" and not group and not multi -- whole-group list is per player, single casts
	local byClass, classList = {}, {}
	for _, m in ipairs(roster) do
		local key, spec, source, role, why, reason
		local manual = false
		if greater then
			key = B.Assigned(nil, m.class)
		else
			spec, source = ns.Specs.Get(m.unit, m.class, nil)
			role = B.Role(m.unit)
			key, why, reason = B.Assigned(m.name, m.class, spec, role)
			if key then
				local k2, changed = B.ManualKey(m, key, now, multi)
				if changed then key, reason, manual = k2, "your pick just now", true
				elseif multi and B.manual[m.name] then manual = true end
			end
		end
		if key and multi and not greater then
			local row, unk = multiRow(m, key, spec, source, role, why, reason, manual, now, thr, group, false)
			if unk then unknown = unknown + 1 end
			if row then
				rows[#rows + 1] = row
				if not row.unknownState and (row.rem or 0) < thr and not row.covered and not row.skipped
					and source ~= "self" and source ~= "inspect" and B.SpecMatters(m.name, m.class, role) then
					ns.Specs.Request(m.unit, m.class)
				end
			end
		elseif key then
			local rem = B.Remaining(m, key, now)
			if rem == nil then
				unknown = unknown + 1
				if group then
					rows[#rows + 1] = { unit = m.unit, name = m.name, class = m.class, key = key, greater = false, unknownState = true,
						role = role, why = why, reason = reason }
				end
			elseif rem < thr or group then
				if greater and S.GreaterKnown(key) then
					local g = byClass[m.class]
					if not g then
						g = { class = m.class, key = key, greater = true, unit = m.unit, name = m.name, rem = rem, count = 0 }
						byClass[m.class] = g
						classList[#classList + 1] = g
					end
					g.count = g.count + 1
					if rem < g.rem then g.rem, g.unit, g.name = rem, m.unit, m.name end
				else
					local row = { unit = m.unit, name = m.name, class = m.class, key = key, greater = false, rem = rem,
						spec = spec, specSource = source, specLabel = ns.Data.SpecName(m.class, spec),
						role = role, why = why, reason = reason }
					if rem <= 0 then
						local ok, orem = B.OtherApplied(m, now)
						if ok and ok ~= key then row.otherKey, row.otherRem = ok, orem end
					end
					rows[#rows + 1] = row
					if rem < thr and source ~= "self" and source ~= "inspect" and B.SpecMatters(m.name, m.class, role) then
						ns.Specs.Request(m.unit, m.class)
					end
				end
			end
		end
	end
	for _, g in ipairs(classList) do rows[#rows + 1] = g end
	if not group then
		table.sort(rows, function(a, b)
			if a.rem ~= b.rem then return a.rem < b.rem end
			return tostring(a.name) < tostring(b.name)
		end)
	end
	local tr = B.TargetRow(roster, now, thr)
	if tr then table.insert(rows, 1, tr) end -- the player you just clicked comes first
	local cap = group and 40 or (C.Num(ns.db.maxRows) or 10)
	while #rows > cap do table.remove(rows) end
	for _, r in ipairs(rows) do r.spell = S.CastName(r.key, r.greater) end
	B.rows, B.unknown = rows, unknown
	B.Render()
	return true
end

B.RequestScan = function() B.Scan() end -- replaced by a coalesced version on enable

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
local WIDTH = 310   -- WIDTH is the default (v0.3.2: 310, where "Righteous Fury" fits); the grip resizes it (saved per character)
local MIN_WIDTH, MAX_WIDTH = 200, 420
B.WIDTH_DEFAULT, B.WIDTH_MIN, B.WIDTH_MAX = WIDTH, MIN_WIDTH, MAX_WIDTH

------------------------------------------------------------------------
-- Layout metrics (v0.3.4). "normal" is the v0.3.x look; "compact" (Options
-- "Compact layout", on by default) trims the header, Aura strip, rows,
-- padding and gaps. Text sizes are unchanged. Width is never affected.
--   header  header height          gap    space under the header
--   row     Blessing row pitch     btn    Blessing row button height
--   strip   Aura strip slot height pad    inner side / bottom padding
--   sepGap  space above / below the hairline (each)
--   bottom  space under the last row      pill   header pill height
------------------------------------------------------------------------
B.METRICS = {
	normal  = { header = 26, gap = 4, row = 27, btn = 24, strip = 32, pad = 6, sepGap = 3, bottom = 2, pill = 14, stripGap = 4, bar = 18 },
	compact = { header = 20, gap = 2, row = 22, btn = 20, strip = 26, pad = 4, sepGap = 2, bottom = 1, pill = 12, stripGap = 3, bar = 16 },
}
function B.Compact() return not ns.db or ns.db.compact ~= false end
function B.Metrics() return B.Compact() and B.METRICS.compact or B.METRICS.normal end
-- The metrics in effect, refreshed on every render (tests read it too).
B.LAYOUT = { width = WIDTH }
function B.SyncLayout()
	local m = B.Metrics()
	for k, v in pairs(m) do B.LAYOUT[k] = v end
	B.LAYOUT.width = WIDTH
	B.LAYOUT.compact = B.Compact()
	return m
end
B.SyncLayout()
local function fmtTime(rem)
	if rem <= 0 then return "missing" end
	if rem >= 60 then return math.floor(rem / 60) .. "m" end
	return math.floor(rem) .. "s"
end

-- "Might", "Wisdom", "Kings"; Greater ones get "Gr. ".
function B.BlessShort(key, greater)
	local b = S.byKey[key]
	local n = b and b.name or tostring(key)
	n = n:gsub("^Blessing of ", "")
	return (greater and "Gr. " or "") .. n
end

local function rowLabel(r)
	if r.greater then
		return (B.CLASS_NAMES[r.class] or r.class) .. (r.count and r.count > 1 and (" x" .. r.count) or "")
	end
	return UI.ShortName(r.name)
end

-- Right-click a row: the three top buttons now cast on that player (click again to clear).
-- Their secure attributes change in Render, which only runs out of combat.
function B.Select(name)
	if C.InCombat() then ns.Print("Pick a player after combat: the buttons cannot change during a fight."); return false end
	if B.selected == name then B.selected = nil else B.selected = name end
	B.Render()
	return true
end

local function onPreClick(self, btn)
	if btn ~= "RightButton" and self.row then
		pending = { name = self.row.name, class = self.row.class, key = self.row.key, greater = self.row.greater, at = C.Now() }
		if self.isBar and self.row.name and not self.row.greater then
			B.manual[self.row.name] = { key = self.row.key, at = C.Now() }
		end
	end
end

local function onPostClick(self, btn, down)
	if btn ~= "RightButton" or down == true or not self.row or self.row.sample or C.InCombat() then return end
	local r = self.row
	local shift = C.Call(C.Fn("IsShiftKeyDown")) == true
	local ctrl = C.Call(C.Fn("IsControlKeyDown")) == true
	if shift then
		if r.greater then B.ResetClass(r.class) else B.ClearPlayer(r.name) end
	elseif ctrl then
		-- the saved per-player / per-class Blessing (the old right-click)
		if r.greater then B.CycleClass(r.class) else B.CyclePlayer(r.name, r.class, r.spec) end
	else
		B.Select(r.name) -- v0.3.8: right-click picks the player the top buttons cast on
	end
end

-- Tooltip body for a row (also used by the tests).
local function specSourceNote(r)
	local s = r.specSource
	if s == "inspect" or s == "self" then return "" end
	if s == "stale" then return " (older inspect)" end
	if s == "heuristic" then return " (guessed)" end
	return ""
end

-- "Enhancement Shaman (older inspect) - Enhancement spec" etc.
function B.ReasonLine(r)
	if not r or r.greater or not r.reason then return nil end
	local cls = B.CLASS_NAMES[r.class] or r.class
	local head = r.specLabel and (r.specLabel .. " " .. tostring(cls)) or tostring(cls)
	return head .. specSourceNote(r) .. " - " .. r.reason
end

-- v0.4.0: every active Blessing on the player, with who cast it.
local ORDER = { might = 1, wisdom = 2, kings = 3 }
function B.CasterLines(r)
	local cs = r and r.cast
	if not cs then return {} end
	local items = {}
	for k, rem in pairs(cs.mine) do
		if rem > 0 then items[#items + 1] = { key = k, rem = rem, who = "you" } end
	end
	for _, o in ipairs(cs.others) do
		if o.rem > 0 then items[#items + 1] = { key = o.key, rem = o.rem, who = UI.ShortName(o.caster) } end
	end
	table.sort(items, function(a, b)
		if a.key ~= b.key then return (ORDER[a.key] or 9) < (ORDER[b.key] or 9) end
		return a.who == "you" and b.who ~= "you"
	end)
	local out = {}
	if #items == 0 then return out end
	out[1] = "|cff" .. UI.Hex(UI.GOLD_SOFT) .. "Blessings on " .. UI.ShortName(r.name) .. ":|r"
	for _, it in ipairs(items) do
		out[#out + 1] = "  " .. B.BlessShort(it.key) .. " (" .. it.who .. ", " .. fmtTime(it.rem) .. ")"
	end
	return out
end

function B.RowTooltip(r)
	if not r then return {} end
	if r.sample then return { "Sample row. Lock the window to see real Blessings." } end
	local b = S.byKey[r.key]
	local bname = r.greater and b.greater or b.name
	local who = r.greater and (B.CLASS_NAMES[r.class] or r.class) or UI.ShortName(r.name)
	local gold = "|cff" .. UI.Hex(UI.GOLD)
	local lines
	if r.isTarget then
		local cls = B.CLASS_NAMES[r.class] or r.class
		lines = {
			"Friendly target \194\183 " .. (B.ReasonLine(r) or ((r.specLabel and (r.specLabel .. " " .. cls) or cls) .. specSourceNote(r))),
			"Suggested: " .. bname,
			gold .. "Left-click:|r Cast " .. bname .. " on " .. tostring(who),
			(r.rem or 0) <= 0 and "|cffff7866Missing|r" or ("|cff" .. UI.Hex(UI.GOLD_SOFT) .. fmtTime(r.rem) .. " left|r"),
		}
		if not C.InCombat() then
			table.insert(lines, 4, gold .. "Right-click:|r Pick this player for the Wisdom / Might / Kings buttons")
			table.insert(lines, 5, gold .. "Ctrl-right-click:|r change the saved Blessing for this player")
		end
		for _, l in ipairs(B.CasterLines(r)) do lines[#lines + 1] = l end
		return lines
	end
	lines = {
		gold .. "Left-click:|r Cast " .. bname .. " on " .. tostring(who) .. (r.greater and " (uses 1 Symbol of Kings)" or ""),
		r.unknownState and "Blessing state hidden right now" or ((r.rem or 0) <= 0 and "|cffff7866Missing|r" or ("|cff" .. UI.Hex(UI.GOLD_SOFT) .. fmtTime(r.rem) .. " left|r")),
	}
	if r.otherKey and not r.cast then
		table.insert(lines, 3, "Has " .. B.BlessShort(r.otherKey) .. " (" .. fmtTime(r.otherRem or 0) .. " left); the preset is " .. B.BlessShort(r.key))
	end
	local rl = B.ReasonLine(r)
	if rl then lines[#lines + 1] = rl end
	for _, l in ipairs(B.CasterLines(r)) do lines[#lines + 1] = l end
	if not C.InCombat() then
		table.insert(lines, 2, gold .. "Right-click:|r Pick this " .. (r.greater and "class" or "player") .. " for the Wisdom / Might / Kings buttons")
		table.insert(lines, 3, gold .. "Ctrl-right-click:|r change the saved Blessing; |cffffffffShift:|r clear it")
	end
	return lines
end

local function rowTooltip(self) return B.RowTooltip(self.row) end

------------------------------------------------------------------------
-- Width (v0.3.1). A gold grip in the bottom-right corner, shown only while
-- unlocked, drags the WIDTH. Height always follows the content. The width is
-- saved per character in frames.window.width.
------------------------------------------------------------------------
local function clampWidth(w)
	w = C.Num(w) or WIDTH
	return math.max(MIN_WIDTH, math.min(MAX_WIDTH, math.floor(w + 0.5)))
end
B.ClampWidth = clampWidth

function B.Width()
	if not ns.chardb then return WIDTH end
	return clampWidth(ns.Data.FrameState("window").width or WIDTH)
end

-- Sets the width (clamped) and saves it. Returns the width in effect
-- (unchanged when refused in combat).
function B.SetWidth(w)
	if C.InCombat() then return B.Width() end
	local v = clampWidth(w)
	ns.Data.FrameState("window").width = v
	B.Render()
	return v
end

-- Approximate character budget for a label of px pixels (Friz ~6 px/char
-- at 12 pt). FontStrings also clip, so a rough figure is enough.
local function charsFor(px) return math.max(3, math.floor(px / 6)) end

local drag -- { startX, startW, native } while the grip is held

local function cursorX(frame)
	local cx = C.Num((C.Call(C.Fn("GetCursorPosition"))))
	local s = C.Num(frame.GetEffectiveScale and C.Call(frame.GetEffectiveScale, frame)) or 1
	if not cx or s <= 0 then return nil end
	return cx / s
end

-- Ends a grip drag: stops any native sizing, saves, restores content height.
function B.StopResize()
	if not drag then return end
	if drag.native and type(win.StopMovingOrSizing) == "function" then pcall(win.StopMovingOrSizing, win) end
	drag = nil
	if win and win.grip then win.grip:SetScript("OnUpdate", nil) end
	B.Render()
end
B.Resizing = function() return drag ~= nil end

-- One step of the drag: width = start width + cursor movement (frame units).
-- Runs every frame while the grip is held, whatever resize API the client has.
local function dragStep()
	if not drag or not win then return end
	if C.InCombat() then B.StopResize(); return end
	local x = cursorX(win)
	if not x then return end
	local w = clampWidth(drag.startW + (x - drag.startX))
	if w ~= B.Width() then ns.Data.FrameState("window").width = w end
	B.Render() -- also puts the content height back if native sizing stretched it
end

local function startResize()
	if not win or UI.IsLocked() or C.InCombat() then return end
	local x = cursorX(win)
	if not x then return end
	drag = { startX = x, startW = B.Width() }
	-- Native path when the client has it (clamped by the bounds set at build).
	if type(win.StartSizing) == "function" and type(win.SetResizable) == "function" then
		drag.native = pcall(win.StartSizing, win, "BOTTOMRIGHT") and true or false
	end
	win.grip:SetScript("OnUpdate", dragStep)
end

local function makeGrip()
	local g = CreateFrame("Button", nil, win)
	g:SetSize(14, 14)
	g:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -3, 3)
	if type(g.SetFrameLevel) == "function" then pcall(g.SetFrameLevel, g, (C.Num(win.GetFrameLevel and win:GetFrameLevel()) or 1) + 30) end
	-- three short gold diagonal strokes (drawn as thin bars; rotation optional)
	g.lines = {}
	for i, len in ipairs({ 4, 8, 12 }) do
		local t = g:CreateTexture(nil, "OVERLAY")
		t:SetSize(len, 1.5)
		t:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", -1 - (i - 1) * 0, 1 + (i - 1) * 3)
		if type(t.SetRotation) == "function" then pcall(t.SetRotation, t, math.rad(45)) end
		t:SetColorTexture(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 0.55 + i * 0.12)
		g.lines[i] = t
	end
	g:SetScript("OnMouseDown", function(_, btn) if btn == nil or btn == "LeftButton" then startResize() end end)
	g:SetScript("OnMouseUp", function() B.StopResize() end)
	g:SetScript("OnHide", function() B.StopResize() end)
	UI.Hover(g, function(self) UI.ShowTooltip(self, "Resize", { "Drag to change the width. The height follows the content." }) end, UI.HideTooltip)
	g:Hide()
	win.grip = g
end

-- The one Crusader window (nil until first Render).
function B.Window() return win end

-- Fade (v0.3.8): low alpha while the mouse is elsewhere. Not while unlocked,
-- resizing, or when the option is off.
B.FADE_ALPHA, B.FADE_SECONDS = 0.3, 0.25 -- FADE_ALPHA is the default opacity (v0.4.1: ns.db.fadeAlpha overrides it)
B.FADE_MIN, B.FADE_MAX = 0, 1

-- Opacity while not hovered: ns.db.fadeAlpha, clamped to 0..1 (0.30 default).
function B.FadeLevel()
	local v = C.Num(ns.db and ns.db.fadeAlpha)
	if not v then return B.FADE_ALPHA end
	return math.max(B.FADE_MIN, math.min(B.FADE_MAX, v))
end
function B.FadePercent() return math.floor(B.FadeLevel() * 100 + 0.5) end

-- Sets the faded opacity (0..1). Alpha changes are safe in combat; the
-- window moves to the new level at once when it is faded right now.
function B.SetFadeLevel(v)
	v = C.Num(v)
	if not v or not ns.db then return B.FadeLevel() end
	v = math.max(B.FADE_MIN, math.min(B.FADE_MAX, v))
	ns.Data.Set("fadeAlpha", v)
	if win and B.FadeOn() and UI.IsLocked() and not B.Resizing() and not B.Hovered() then
		win.fadeAlpha = v
		pcall(win.SetAlpha, win, v)
	end
	refreshUI()
	return v
end
function B.FadeOn() return ns.db ~= nil and ns.db.fade ~= false end
-- v0.4.0 fix: Forever 1.60.1 has no global MouseIsOver (not in the 1.60.1 API
-- docs, never used by Blizzard's UI); the hover test is the frame method
-- region:IsMouseOver(). v0.3.8/v0.3.9 called the missing global, got nil and
-- treated that as "hovered", so the window never faded. Now: the window's
-- own IsMouseOver (true over its child rows and buttons too), then the
-- global if a client has it, then "hovered" (full alpha) if neither exists.
function B.Hovered()
	if not win then return true end
	if type(win.IsMouseOver) == "function" then
		local ok, v = pcall(win.IsMouseOver, win)
		if ok and not C.IsSecret(v) and v ~= nil then return v and true or false end
	end
	local f = C.Fn("MouseIsOver")
	if f then
		local v = C.Call(f, win)
		if v ~= nil then return v and true or false end
	end
	return true
end
function B.FadeTarget()
	if not B.FadeOn() or not UI.IsLocked() or B.Resizing() then return 1 end
	return B.Hovered() and 1 or B.FadeLevel()
end
function B.FadeStep(cur, target, dt)
	local step = (dt or 0) * math.max(0.05, 1 - B.FadeLevel()) / B.FADE_SECONDS
	if cur < target then return math.min(target, cur + step) end
	if cur > target then return math.max(target, cur - step) end
	return cur
end

local function ensureWindow()
	if win then return win end
	win = CreateFrame("Frame", "CrusaderWindow", UIParent)
	win:SetSize(WIDTH, 32)
	win:SetFrameStrata("MEDIUM")
	UI.Skin(win, 0.96, true)
	UI.Ornate(win)
	-- Header: warm Light fading into a rose blush, a gilded divider under it,
	-- a small holy crest and the gilt title with a halo behind them.
	local oldLine
	win.headerBg, oldLine = UI.HeaderStrip(win, 26)
	UI.Gradient(win.headerBg, UI.HOLY, UI.PINK, 0.20, 0.05)
	oldLine:Hide()
	win.headerLine = UI.Divider(win, 0.95)
	win.crest = UI.IconSlot(win, 18)
	win.crest:SetIcon("Interface\\Icons\\Spell_Holy_HolyBolt")
	win.halo = UI.Halo(win, UI.HOLY, 0.24)
	win.halo:SetPoint("LEFT", win.crest, "LEFT", -4, 0)
	win.halo:SetSize(120, 18)
	win.title = UI.Text(win, "title")
	win.title:SetTextColor(UI.GOLD_PALE[1], UI.GOLD_PALE[2], UI.GOLD_PALE[3])
	win.title:SetShadowColor(0.35, 0.05, 0.18, 0.9)
	win.title:SetText("Crusader")
	win.modePill = UI.Pill(win)
	win.reagentPill = UI.Pill(win)
	win.reagent = win.reagentPill.text
	-- v0.4.0: group lock pill ("Auto" / "Kings" / "Might" / "Wisdom"), left of
	-- the Single/Greater pill. Not secure: it only changes a saved setting.
	local lp = CreateFrame("Button", nil, win)
	lp:SetHeight(14)
	lp:RegisterForClicks("AnyUp")
	lp.bg = lp:CreateTexture(nil, "BACKGROUND")
	lp.bg:SetAllPoints(lp)
	lp.bg:SetColorTexture(0.04, 0.03, 0.06, 0.85)
	lp.edges = UI.Border(lp, UI.GOLD_DARK, 0.95, 0)
	lp.text = UI.Text(lp, "small")
	lp.text:SetPoint("CENTER", 0, 0)
	lp.text:SetJustifyH("CENTER")
	function lp:SetLabel(text, col)
		text = tostring(text or "")
		self.text:SetText(text)
		if col then self.text:SetTextColor(col[1], col[2], col[3]) end
		local w = C.Num((self.text:GetStringWidth())) or (#text * 5.5)
		self:SetWidth(math.floor(w + 10))
	end
	lp:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then B.SetMyBlessing("reset") else B.SetMyBlessing(nil) end
	end)
	UI.Hover(lp, function(self) UI.ShowTooltip(self, "My Blessing", B.LockTooltip()) end, UI.HideTooltip)
	lp:Hide()
	win.lockPill = lp
	-- Gold hairline between the Aura strip and the Blessing section.
	win.sep = UI.Divider(win, 0.7)
	win.sep:Hide()
	-- Plain (non-secure) status card shown instead of rows when "Always show
	-- window" is on and nobody needs a Blessing.
	win.status = CreateFrame("Frame", nil, win)
	win.status:SetSize(WIDTH - 12, 24)
	local sbg = win.status:CreateTexture(nil, "BACKGROUND")
	sbg:SetAllPoints(win.status)
	UI.Gradient(sbg, UI.ROW_TOP, UI.ROW_BOT, 0.95, 0.95)
	UI.Border(win.status, UI.GOLD_DARK, 0.55, 0)
	-- a pool of Light in the middle of the card
	local glowL = UI.Halo(win.status, UI.HOLY, 0.14, "BORDER")
	glowL:SetPoint("TOPLEFT", win.status, "TOP", 0, -1)
	glowL:SetPoint("BOTTOMRIGHT", win.status, "BOTTOMRIGHT", -1, 1)
	local glowR = win.status:CreateTexture(nil, "BORDER")
	glowR:SetPoint("TOPLEFT", win.status, "TOPLEFT", 1, -1)
	glowR:SetPoint("BOTTOMRIGHT", win.status, "BOTTOM", 0, 1)
	UI.Gradient(glowR, UI.HOLY, UI.HOLY, 0, 0.14, "HORIZONTAL")
	UI.Additive(glowR)
	win.status.text = UI.Text(win.status, "normal")
	win.status.text:SetPoint("CENTER", 0, 0)
	win.status.text:SetJustifyH("CENTER")
	win.status:Hide()
	-- Resize support, only where the client has it. Width-only use: the
	-- height bounds are left wide and the content height is restored.
	if type(win.SetResizable) == "function" then
		pcall(win.SetResizable, win, true)
		if type(win.SetResizeBounds) == "function" then
			pcall(win.SetResizeBounds, win, MIN_WIDTH, 1, MAX_WIDTH, 2000)
		else
			if type(win.SetMinResize) == "function" then pcall(win.SetMinResize, win, MIN_WIDTH, 1) end
			if type(win.SetMaxResize) == "function" then pcall(win.SetMaxResize, win, MAX_WIDTH, 2000) end
		end
	end
	-- v0.3.8: Wisdom / Might / Kings, secure click-cast buttons under the header.
	-- Unit and spell are set in Render (out of combat only).
	win.bar = {}
	for i, key in ipairs({ "wisdom", "might", "kings" }) do
		local bb = CreateFrame("Button", nil, win, "SecureActionButtonTemplate")
		bb:SetSize(60, 16)
		bb:RegisterForClicks("AnyUp", "AnyDown")
		bb.key, bb.isBar = key, true
		bb.bg = bb:CreateTexture(nil, "BACKGROUND")
		bb.bg:SetAllPoints(bb)
		UI.Gradient(bb.bg, { 0.24, 0.19, 0.12 }, UI.ROW_BOT, 0.95, 0.95) -- gilded plate
		bb.edges = UI.Border(bb, UI.GOLD_DARK, 0.9, 0)
		bb.sheen = bb:CreateTexture(nil, "BORDER", nil, 2)
		bb.sheen:SetPoint("TOPLEFT", bb, "TOPLEFT", 1, -1)
		bb.sheen:SetPoint("TOPRIGHT", bb, "TOPRIGHT", -1, -1)
		bb.sheen:SetHeight(1)
		bb.sheen:SetColorTexture(UI.GOLD_PALE[1], UI.GOLD_PALE[2], UI.GOLD_PALE[3], 0.25)
		bb.label = UI.Text(bb, "small")
		bb.label:SetPoint("CENTER", bb, "CENTER", 6, 0)
		bb.label:SetJustifyH("CENTER")
		bb.icon = bb:CreateTexture(nil, "ARTWORK")
		bb.icon:SetSize(12, 12)
		bb.icon:SetPoint("RIGHT", bb.label, "LEFT", -3, 0)
		bb.icon:SetTexture(S.Icon(key, false) or S.FALLBACK_ICONS[key])
		UI.Trim(bb.icon)
		bb:SetScript("PreClick", onPreClick)
		UI.Hover(bb, function(self) UI.ShowTooltip(self, self.title or "Crusader", self.tip) end, UI.HideTooltip)
		win.bar[i] = bb
	end
	-- Fade (alpha only, never a protected attribute, so fine in combat).
	local acc = 0
	win:SetScript("OnUpdate", function(self, dt)
		acc = acc + (type(dt) == "number" and dt or 0)
		if acc < 0.05 then return end
		local d = acc
		acc = 0
		local cur = self.fadeAlpha or 1
		local nxt = B.FadeStep(cur, B.FadeTarget(), d)
		if nxt ~= cur then
			self.fadeAlpha = nxt
			pcall(self.SetAlpha, self, nxt)
		end
	end)
	makeGrip()
	win:Hide()
	UI.RegisterMovable(win, "window", { label = "Crusader", point = "TOPLEFT", relPoint = "CENTER", x = 180, y = 120,
		onApply = function() B.Render() end })
	return win
end

-- Secure row buttons are created out of combat only.
local function ensureButton(i)
	if B.buttons[i] then return B.buttons[i] end
	local b = CreateFrame("Button", nil, win, "SecureActionButtonTemplate")
	b:SetSize(WIDTH - 12, 24)
	b:RegisterForClicks("AnyUp", "AnyDown")
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints(b)
	b.edges = UI.Border(b, UI.GOLD_DARK, 0.30, 0)
	-- gilt sheen along the top edge of the card
	b.sheen = b:CreateTexture(nil, "BORDER", nil, 2)
	b.sheen:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
	b.sheen:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -1)
	b.sheen:SetHeight(1)
	UI.Gradient(b.sheen, UI.GOLD_PALE, UI.GOLD_PALE, 0.18, 0.02, "HORIZONTAL")
	-- Light around the picked row
	b.halo = UI.Halo(b, UI.HOLY, 0.20, "BORDER")
	b.halo:SetAllPoints(b)
	b.halo:Hide()
	b.urgent = b:CreateTexture(nil, "ARTWORK")
	b.urgent:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
	b.urgent:SetHeight(2)
	b.slot = UI.IconSlot(b, 18)
	b.slot:SetPoint("LEFT", b, "LEFT", 4, 0)
	b.icon = b.slot.icon
	b.time = UI.Text(b, "small")
	b.time:SetPoint("RIGHT", b, "RIGHT", -7, 0)
	b.time:SetWidth(30)
	b.time:SetJustifyH("RIGHT")
	b.name = UI.Text(b, "normal")
	b.name:SetPoint("LEFT", b.slot, "RIGHT", 6, 0)
	b.name:SetPoint("RIGHT", b.time, "LEFT", -4, 0)
	b:SetScript("PreClick", onPreClick)
	b:SetScript("PostClick", onPostClick)
	UI.Hover(b, function(self)
		UI.ShowTooltip(self, self.row and rowLabel(self.row) or "Crusader", rowTooltip(self))
	end, UI.HideTooltip)
	B.buttons[i] = b
	return b
end

B.SAMPLES = {
	{ sample = true, name = "Sample Warrior", class = "WARRIOR", key = "kings", rem = 0 },
	{ sample = true, name = "Sample Mage", class = "MAGE", key = "wisdom", rem = 0 },
	{ sample = true, name = "Sample Rogue", class = "ROGUE", key = "might", rem = 240 },
}

-- "Always show window": the old pinned behaviour (status card when nobody
-- needs a Blessing, visible in cities).
function B.AlwaysShow() return ns.db ~= nil and ns.db.alwaysShow == true end

-- What the window would show now: rows, visible, status. The Aura strip is
-- not consulted: a missing Aura or Righteous Fury never shows the window by
-- itself (v0.3.4).
-- Unlocked: sample content, always visible (so it can be moved and resized).
-- Switched off: hidden.
-- Always show: always visible; with nobody to bless, a status line.
-- Default (auto-hide): visible only while someone needs a Blessing. In a
-- city only a friendly target row counts (the old city rule).
function B.Wanted(strip)
	local ch = ns.chardb
	if not UI.IsLocked() then return B.SAMPLES, true, nil end
	if not ch or ch.windowEnabled ~= true then return {}, false, nil end
	local always = B.AlwaysShow()
	local city = ns.CityHidden()
	if B.ShowGroup() and #B.rows > 0 then return B.rows, true, nil end -- whole group: stays up, even in a city
	if #B.rows > 0 then
		if city and not always then
			-- Clicking a friendly player in town to buff them is classic Paladin: only the target row shows.
			local only = {}
			for _, r in ipairs(B.rows) do if r.isTarget then only[#only + 1] = r end end
			if #only == 0 then return {}, false, nil end
			return only, true, nil
		end
		return B.rows, true, nil
	end
	if not always then return {}, false, nil end -- nobody needs a Blessing: hidden
	local status
	if not S.AnyBuff() then status = "No Blessings learned yet"
	elseif B.unknown > 0 and B.frozen then status = "Aura data hidden"
	elseif city then status = "All blessed (city)"
	else status = "All blessed" end
	return {}, true, status
end

-- v0.4.0: tiny secondary icons for other Paladins' Blessings, just left of
-- the timer. Returns the width they take (0 when there are none), and moves
-- the name's right edge so nothing overlaps.
B.SEC_SIZE, B.SEC_GAP, B.SEC_MAX = 13, 2, 3
UI.SILVER = UI.SILVER or { 0.72, 0.75, 0.80 }
function B.PaintOthers(b, r, rowW)
	local list = (r and not r.sample and r.others) or {}
	local n = math.min(#list, B.SEC_MAX)
	b.sec = b.sec or {}
	local right = -7 - 30 - 3 -- left of the 30px timer column, 3px gap
	for i = 1, B.SEC_MAX do
		local o = i <= n and list[i] or nil
		local s = b.sec[i]
		if o and not s then
			s = UI.IconSlot(b, B.SEC_SIZE)
			b.sec[i] = s
		end
		if s then
			if o then
				s:ClearAllPoints()
				s:SetPoint("RIGHT", b, "RIGHT", right - (i - 1) * (B.SEC_SIZE + B.SEC_GAP), 0)
				s:SetSize(B.SEC_SIZE, B.SEC_SIZE)
				s:SetIcon(S.Icon(o.key, false) or S.FALLBACK_ICONS[o.key])
				if s.icon.SetAlpha then pcall(s.icon.SetAlpha, s.icon, 0.85) end
				for _, ed in ipairs(s.edges or {}) do ed:SetColorTexture(UI.SILVER[1], UI.SILVER[2], UI.SILVER[3], 0.9) end
				s:Show()
			else
				s:Hide()
			end
		end
	end
	b.secCount = n
	local w = n > 0 and (n * B.SEC_SIZE + (n - 1) * B.SEC_GAP + 3) or 0
	b.name:ClearAllPoints()
	b.name:SetPoint("LEFT", b.slot, "RIGHT", 6, 0)
	if n > 0 then
		b.name:SetPoint("RIGHT", b, "RIGHT", right - w + 3 - 4, 0)
	else
		b.name:SetPoint("RIGHT", b.time, "LEFT", -4, 0)
	end
	-- geometry for tests: left edge of the leftmost secondary icon, from the row's left
	b.secLeft = n > 0 and (rowW + right - n * B.SEC_SIZE - (n - 1) * B.SEC_GAP) or nil
	return w > 0 and (w + 4) or 0
end

-- Paints one row card (v0.3.9): fill, the Blessing's in-game icon, the
-- class-coloured name, the time (only while a Blessing is on), urgency bar.
-- Missing: the icon is greyed and dimmed, with a coral rim and a small coral x.
local function paintRow(b, i, r, thr)
	-- gradient card; odd rows a touch brighter, the friendly target rose-washed
	local lift = (i % 2 == 1) and 0.012 or 0
	local top = { UI.ROW_TOP[1] + lift, UI.ROW_TOP[2] + lift, UI.ROW_TOP[3] + lift }
	local bot = UI.ROW_BOT
	if r.isTarget then
		local function rose(c) return { c[1] * 0.80 + UI.PINK[1] * 0.20, c[2] * 0.80 + UI.PINK[2] * 0.20, c[3] * 0.80 + UI.PINK[3] * 0.20 } end
		top, bot = rose(top), rose(bot)
	end
	UI.Gradient(b.bg, top, bot, 0.95, 0.95)
	local picked = B.selected ~= nil and r.name == B.selected and not r.sample
	local ec, ea = picked and UI.GOLD or UI.GOLD_DARK, picked and 0.95 or 0.45
	for _, ed in ipairs(b.edges) do ed:SetColorTexture(ec[1], ec[2], ec[3], ea) end
	if b.halo then b.halo:SetShown(picked) end
	local showKey, showRem = r.key, r.rem
	if r.otherKey and (r.rem or 0) <= 0 then showKey, showRem = r.otherKey, r.otherRem end
	b.slot:SetIcon(S.Icon(showKey, r.greater) or S.FALLBACK_ICONS[showKey])
	local missing = not r.unknownState and (showRem or 0) <= 0
	if r.skipped then missing = false end -- lock does not suit them: no missing mark
	local timeText = (not r.unknownState and (showRem or 0) > 0) and fmtTime(showRem) or ""
	if b.icon.SetDesaturated then pcall(b.icon.SetDesaturated, b.icon, missing) end
	if b.icon.SetVertexColor then
		if missing then pcall(b.icon.SetVertexColor, b.icon, 0.55, 0.55, 0.55)
		elseif r.unknownState then pcall(b.icon.SetVertexColor, b.icon, 0.8, 0.8, 0.8)
		else pcall(b.icon.SetVertexColor, b.icon, 1, 1, 1) end
	end
	local rc = missing and UI.CORAL or UI.GOLD
	for _, ed in ipairs(b.slot.edges or {}) do ed:SetColorTexture(rc[1], rc[2], rc[3], missing and 1 or 0.95) end
	if not b.slot.miss then
		b.slot.miss = UI.Text(b.slot, "normal")
		b.slot.miss:SetPoint("CENTER", b.slot, "CENTER", 0, 0)
		b.slot.miss:SetText("|cff" .. UI.Hex(UI.CORAL) .. "x|r")
	end
	if missing then b.slot.miss:Show() else b.slot.miss:Hide() end
	b.missing = missing
	local rowW = b.rowWidth or (B.Width() - 2 * B.Metrics().pad)
	local iconPx = (b.slot.GetWidth and C.Num((b.slot:GetWidth()))) or 18
	local timeW = timeText ~= "" and 34 or 0
	local secW = B.PaintOthers(b, r, rowW)
	local namePx = rowW - 4 - iconPx - 6 - timeW - 7 - secW
	b.time:SetText(timeText)
	b.time:SetTextColor(UI.GOLD_SOFT[1], UI.GOLD_SOFT[2], UI.GOLD_SOFT[3])
	if r.isTarget then
		b.name:SetText("|cff" .. UI.Hex(UI.PINK) .. "[T]|r " .. UI.Truncate(rowLabel(r), charsFor(namePx) - 4))
	else
		b.name:SetText(UI.Truncate(rowLabel(r), charsFor(namePx)))
	end
	b.name:SetTextColor(C.ClassColor(r.class))
	local full = rowW - 2
	if r.unknownState or ((showRem or 0) > 0 and showRem >= thr) then
		b.urgent:Hide()
	elseif (showRem or 0) <= 0 then
		b.urgent:SetColorTexture(UI.CORAL[1], UI.CORAL[2], UI.CORAL[3], 0.55)
		b.urgent:SetWidth(full)
		b.urgent:Show()
	else
		b.urgent:SetColorTexture(UI.AMBER[1], UI.AMBER[2], UI.AMBER[3], 0.85)
		b.urgent:SetWidth(math.max(3, math.floor(full * math.min(1, showRem / math.max(1, thr)))))
		b.urgent:Show()
	end
end

function B.LockTooltip()
	local lock = B.MyBlessing()
	local lines = { "Paladins in your group: " .. B.PaladinCount() }
	if lock == "auto" then
		lines[#lines + 1] = "Auto: Crusader fills the gaps other Paladins leave, by each player's spec and role."
	else
		lines[#lines + 1] = "Locked to " .. B.BlessShort(lock) .. ": you cover " .. B.BlessShort(lock) .. " for players who can use it."
	end
	lines[#lines + 1] = "|cff" .. UI.Hex(UI.GOLD) .. "Click:|r next (Auto, Kings, Might, Wisdom)"
	lines[#lines + 1] = "|cff" .. UI.Hex(UI.GOLD) .. "Right-click:|r back to Auto"
	lines[#lines + 1] = "|cff" .. UI.Hex(UI.GOLD) .. "/cru assign|r auto | kings | might | wisdom"
	return lines
end

-- Shows the lock pill beside the Single/Greater pill when 2+ Paladins are
-- grouped or a lock is set; hides it otherwise. At narrow widths the label
-- is shortened so it never runs into the title.
function B.LockPillShown()
	return B.PaladinCount() >= 2 or B.MyBlessing() ~= "auto"
end
function B.PlaceLockPill(win, WIDTH, M)
	local lp = win.lockPill
	if not lp then return end
	if not B.LockPillShown() then lp:Hide(); win.lockShown = false; return end
	local lock = B.MyBlessing()
	local full = lock == "auto" and "Auto" or B.BlessShort(lock)
	lp:SetHeight(M.pill)
	lp:SetLabel(full, lock == "auto" and UI.PINK or UI.GOLD)
	local titleW = C.Num((win.title.GetStringWidth and win.title:GetStringWidth())) or 56
	local used = 7 + (C.Num(win.modePill:GetWidth()) or 44) + 4
	if win.reagentPill:IsShown() then used = used + (C.Num(win.reagentPill:GetWidth()) or 60) + 4 end
	local room = WIDTH - (win.titleIndent or 9) - titleW - 6 - used - 4
	if (C.Num(lp:GetWidth()) or 40) > room then
		lp:SetLabel(lock == "auto" and "A" or full:sub(1, 1), lock == "auto" and UI.PINK or UI.GOLD)
		if (C.Num(lp:GetWidth()) or 20) > room then lp:Hide(); win.lockShown = false; return end
	end
	lp:ClearAllPoints()
	lp:SetPoint("RIGHT", win.modePill, "LEFT", -4, 0)
	lp:Show()
	win.lockShown = true
end

function B.Render()
	if not ns.ready then return end
	ns.OutOfCombat("window:render", function()
		ensureWindow()
		local WIDTH = B.Width()
		local M = B.SyncLayout()
		local PAD, ROW_H, BTN_H, STRIP_H = M.pad, M.row, M.btn, M.strip
		win:SetWidth(WIDTH)
		-- header: slimmer in compact layout; title and pills centred in it
		win.headerBg:SetHeight(M.header - 3)
		win.headerLine:ClearAllPoints()
		win.headerLine:SetPoint("TOPLEFT", win, "TOPLEFT", 4, -M.header)
		win.headerLine:SetPoint("TOPRIGHT", win, "TOPRIGHT", -4, -M.header)
		local midY = -(3 + (M.header - 3) / 2)
		local crest = math.max(10, M.header - 8)
		win.crest:SetSize(crest, crest)
		win.crest:ClearAllPoints()
		win.crest:SetPoint("LEFT", win, "TOPLEFT", 8, midY)
		win.halo:SetHeight(M.header - 4)
		win.title:ClearAllPoints()
		win.title:SetPoint("LEFT", win.crest, "RIGHT", 5, 0)
		win.titleIndent = 8 + crest + 5
		win.modePill:SetHeight(M.pill)
		win.reagentPill:SetHeight(M.pill)
		local pillY = -math.floor(3 + (M.header - 3 - M.pill) / 2 + 0.5) -- pill top, centred in the header
		win.grip:SetShown(not UI.IsLocked())
		local V = ns.Vigil
		local strip = V and V.Model() or { slots = {}, actionable = false }
		local rows, visible, status = B.Wanted(strip)
		local mode = B.EffectiveMode()
		local thr = C.Num(ns.db.threshold) or 300
		win.modePill:SetLabel(mode == "greater" and "Greater" or "Single", mode == "greater" and UI.GOLD or UI.PINK)
		local n = B.Reagents()
		local badge = n ~= nil and (mode == "greater" or n > 0)
		win.reagentPill:ClearAllPoints()
		win.reagentPill:SetPoint("TOPRIGHT", win, "TOPRIGHT", -7, pillY)
		win.modePill:ClearAllPoints()
		if badge then
			win.reagentPill:SetLabel("Symbols " .. n, B.ReagentLow() and UI.CORAL or UI.GOLD)
			win.reagentPill:Show()
			win.modePill:SetPoint("RIGHT", win.reagentPill, "LEFT", -4, 0) -- same height: centred on it
		else
			win.reagent:SetText("")
			win.reagentPill:Hide()
			win.modePill:SetPoint("TOPRIGHT", win, "TOPRIGHT", -7, pillY)
		end
		B.PlaceLockPill(win, WIDTH, M)
		win.reagentLow = B.ReagentLow()
		-- Aura strip: sits right under the header; absent (no gap) when switched off.
		local cursor = M.header + M.gap
		local sample = rows[1] and rows[1].sample
		local sel
		if B.selected and not sample then
			for _, r in ipairs(rows) do if r.name == B.selected then sel = r end end
			if not sel then B.selected = nil end
		end
		if visible and #rows > 0 and not status then
			local gap = 2
			local bw = math.floor((WIDTH - 2 * PAD - 2 * gap) / 3)
			for i, bb in ipairs(win.bar) do
				bb:ClearAllPoints()
				bb:SetPoint("TOPLEFT", win, "TOPLEFT", PAD + (i - 1) * (bw + gap), -cursor)
				bb:SetSize(bw, M.bar)
				local key = bb.key
				local cast = (not sample) and S.Known(key) and S.CastName(key, false) or nil
				local bname = S.byKey[key] and S.byKey[key].name or key
				bb.label:SetText(B.BlessShort(key))
				bb.icon:SetTexture(S.Icon(key, false) or S.FALLBACK_ICONS[key])
				UI.Trim(bb.icon)
				bb.title = bname
				if cast then
					bb.row = { name = sel and sel.name or nil, class = sel and sel.class or nil, key = key, greater = false }
					bb:SetAttribute("type1", "spell")
					bb:SetAttribute("spell", cast)
					bb:SetAttribute("unit", sel and sel.unit or "target")
					bb.label:SetTextColor(UI.GOLD_PALE[1], UI.GOLD_PALE[2], UI.GOLD_PALE[3])
				if bb.icon.SetDesaturated then pcall(bb.icon.SetDesaturated, bb.icon, false) end
				bb.icon:SetAlpha(1)
					bb.tip = { sel and ("Cast on " .. UI.ShortName(sel.name) .. ", instead of the preset.") or "Casts on your target. Right-click a player row to pick someone else.",
						"One-off pick: it holds while the Blessing lasts." }
				else
					bb.row = nil
					bb:SetAttribute("type1", nil)
					bb:SetAttribute("spell", nil)
					bb:SetAttribute("unit", nil)
					bb.label:SetTextColor(0.45, 0.45, 0.45)
				if bb.icon.SetDesaturated then pcall(bb.icon.SetDesaturated, bb.icon, true) end
				bb.icon:SetAlpha(0.5)
					bb.tip = { sample and "Lock the window to use these." or "Not learned yet." }
				end
				bb:Show()
			end
			cursor = cursor + M.bar + M.gap
		else
			for _, bb in ipairs(win.bar) do
				bb.row = nil
				bb:SetAttribute("type1", nil)
				bb:SetAttribute("spell", nil)
				bb:SetAttribute("unit", nil)
				bb:Hide()
			end
		end
		local nStrip = V and V.ApplyStrip(win, strip.slots, PAD, cursor, WIDTH) or 0
		if nStrip > 0 then cursor = cursor + STRIP_H end
		local used = #rows > 0 and #rows or (status and 1 or 0)
		if used > 0 and nStrip > 0 then
			cursor = cursor + M.sepGap
			win.sep:ClearAllPoints()
			win.sep:SetPoint("TOPLEFT", win, "TOPLEFT", PAD + 2, -cursor)
			win.sep:SetPoint("TOPRIGHT", win, "TOPRIGHT", -(PAD + 2), -cursor)
			win.sep:Show()
			cursor = cursor + M.sepGap + 2
		else
			win.sep:Hide()
		end
		win.blessTop = cursor
		local shown = 0
		for i, r in ipairs(rows) do
			local b = ensureButton(i)
			b.row = r
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -(cursor + (i - 1) * ROW_H))
			b:SetWidth(WIDTH - 2 * PAD)
			b:SetHeight(BTN_H)
			if b.slot.SetSize then b.slot:SetSize(BTN_H - 6, BTN_H - 6) end
			b.rowWidth = WIDTH - 2 * PAD
			if r.sample then
				b:SetAttribute("type1", nil)
				b:SetAttribute("spell", nil)
				b:SetAttribute("unit", nil)
			else
				b:SetAttribute("type1", "spell")
				b:SetAttribute("spell", r.spell)
				b:SetAttribute("unit", r.unit)
			end
			paintRow(b, i, r, thr)
			b:Show()
			shown = i
		end
		for i = shown + 1, #B.buttons do
			local b = B.buttons[i]
			b.row = nil
			b:SetAttribute("type1", nil)
			b:SetAttribute("spell", nil)
			b:SetAttribute("unit", nil)
			if b.glow then b.glow:Hide() end
			b:Hide()
		end
		if status then
			win.status:ClearAllPoints()
			win.status:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -cursor)
			win.status:SetWidth(WIDTH - 2 * PAD)
			win.status:SetHeight(BTN_H)
			win.status.text:SetText(status)
			if status:find("^All blessed") then
				win.status.text:SetTextColor(UI.GOLD_SOFT[1], UI.GOLD_SOFT[2], UI.GOLD_SOFT[3])
			else
				win.status.text:SetTextColor(0.75, 0.72, 0.68)
			end
			win.status:Show()
		else
			win.status:Hide()
		end
		win.statusText = status
		if used > 0 then
			win:SetHeight(cursor + used * ROW_H + M.bottom)
		else
			win:SetHeight(cursor + (nStrip > 0 and PAD or M.gap))
		end
		win:SetShown(visible)
	end)
end

local function refreshUI()
	if ns.MinimapButton and ns.MinimapButton.RefreshMenu then ns.MinimapButton.RefreshMenu() end
	if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
end
B.RefreshUI = refreshUI

-- "Always show window" (Options): on = old pinned behaviour.
function B.SetAlwaysShow(on)
	ns.Data.Set("alwaysShow", on and true or false)
	B.Render()
	refreshUI()
	return ns.db.alwaysShow
end

-- "Show whole group" (Options, /cru group): every member with Blessing and time.
function B.SetShowGroup(on)
	ns.Data.Set("showGroup", on and true or false)
	B.Scan()
	B.Render()
	refreshUI()
	return ns.db.showGroup == true
end

-- "Fade when not hovered" (Options, /cru fade).
function B.SetFade(on)
	ns.Data.Set("fade", on and true or false)
	if not B.FadeOn() and win then
		win.fadeAlpha = 1
		pcall(win.SetAlpha, win, 1)
	end
	refreshUI()
	return B.FadeOn()
end

-- "Compact layout" (Options). Layout only changes out of combat: B.Render
-- runs inside ns.OutOfCombat.
function B.SetCompact(on)
	ns.Data.Set("compact", on and true or false)
	B.Render()
	refreshUI()
	return ns.db.compact ~= false
end

-- Chat suffix after switching the window on.
function B.OnHint()
	if not UI.IsLocked() then return "" end
	if B.AlwaysShow() then return " (always shown)" end
	return " (appears when someone needs a Blessing)"
end

function B.SetWindowEnabled(on)
	on = on and true or false
	ns.Data.CharSet("windowEnabled", on)
	B.Render()
	refreshUI()
	return ns.chardb.windowEnabled
end
-- Switches the window on or off (minimap left-click, /cru blessings). With
-- auto-hide, "on" means it appears by itself whenever someone needs a
-- Blessing; it may be hidden right now, so the toggle follows the saved
-- on/off state, not what is on screen (otherwise a click on a hidden window
-- could never switch it off).
function B.ToggleWindow()
	local on = B.SetWindowEnabled(ns.chardb.windowEnabled ~= true)
	if C.InCombat() then ns.Print("The Crusader window will " .. (on and "appear" or "hide") .. " when combat ends.") end
	return on
end

------------------------------------------------------------------------
-- Cast tracking (timer fallback when auras are secret or unreadable)
------------------------------------------------------------------------
local function classOf(name)
	for _, m in ipairs(B.Roster()) do if m.name == name then return m.class end end
	return nil
end

local function onSent(_, unit, target, castGUID)
	local g = C.Clean(castGUID)
	local t = C.Str(target)
	if g and t and t ~= "" then sent[g] = t end
end

local function onSucceeded(_, unit, castGUID, spellID)
	local id = C.Num(spellID)
	if not id then return end
	local info = S.Identify(C.SpellName(id))
	if not info then return end
	local g = C.Clean(castGUID)
	local target = g and sent[g]
	if g then sent[g] = nil end
	if not target and pending and C.Now() - pending.at < 10 then target = pending.name end
	pending = nil
	if not target then return end
	if info.utility then
		-- Protection / Freedom / Sacrifice replace the target's buff Blessing.
		B.timers.single[target] = nil
	elseif info.greater then
		local cls = classOf(target)
		if cls then B.timers.class[cls] = { key = info.key, expires = C.Now() + S.BUFF_DURATION } end
	else
		B.timers.single[target] = { key = info.key, expires = C.Now() + S.BUFF_DURATION }
	end
	B.RequestScan()
end

------------------------------------------------------------------------
-- Module
------------------------------------------------------------------------
local function groupUnit(u)
	if type(u) ~= "string" then return false end
	if u == "target" then return ns.db ~= nil and ns.db.blessTarget == true end
	return u == "player" or u:find("^party%d") ~= nil or u:find("^raid%d") ~= nil
end

ns.RegisterModule({
	id = "blessings", name = "Crusader window",
	OnEnable = function()
		B.RequestScan = ns.Coalesce(B.Scan, 0.3)
		local scan = function() B.RequestScan() end
		ns.On("GROUP_ROSTER_UPDATE", "blessings", scan)
		ns.On("PLAYER_ROLES_ASSIGNED", "blessings", scan)
		ns.On("PLAYER_ENTERING_WORLD", "blessings", scan)
		ns.On("PLAYER_TARGET_CHANGED", "blessings", scan)
		ns.On("PLAYER_UPDATE_RESTING", "blessings", function() B.Render() end)
		ns.On("ZONE_CHANGED_NEW_AREA", "blessings", scan)
		ns.On("CRUSADER_SPEC_UPDATED", "blessings", scan)
		ns.On("UNIT_AURA", "blessings", function(_, u) if groupUnit(u) then B.RequestScan() end end)
		ns.On("PLAYER_REGEN_DISABLED", "blessings", function() B.frozen = true; B.StopResize() end)
		ns.On("PLAYER_REGEN_ENABLED", "blessings", function() ns.FlushQueue(); B.Scan() end)
		ns.On("ADDON_RESTRICTION_STATE_CHANGED", "blessings", function() B.Scan() end)
		ns.On("BAG_UPDATE_DELAYED", "blessings", function() B.Render() end)
		ns.On("SPELLS_CHANGED", "blessings", function() S.Refresh(); B.RequestScan() end)
		ns.On("UNIT_SPELLCAST_SENT", "blessings", onSent)
		ns.On("UNIT_SPELLCAST_SUCCEEDED", "blessings", onSucceeded)
		ns.On("CRUSADER_LOCK_CHANGED", "blessings", function() B.Render() end)
		-- Expiry crossing the threshold produces no event: re-check every 10 s.
		local ticker = C.Fn("C_Timer", "NewTicker")
		if ticker then pcall(ticker, 10, function() if not B.Restricted() then B.Scan(); ns.Specs.Pump() end end) end
		ensureWindow()
		B.Scan()
		B.Render()
	end,
})
