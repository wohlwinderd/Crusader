-- Crusader: Data.lua
-- SavedVariables. CrusaderDB = account-wide settings; CrusaderCharDB = per
-- character (frame positions, minimap angle, Blessing assignments).
-- Rules: defaults fill only nil keys; numbered migrations only add or
-- rename; secret values are never written; keys may come back from disk as
-- strings, so lookups try both the number and string form.
local _, ns = ...
local C = ns.Compat
local Data = {}
ns.Data = Data

Data.DB_VERSION = 1

Data.DEFAULTS = {
	locked = true,
	quiet = true,
	minimapButton = true,
	hideInCities = true,   -- the window hides while resting (cities and inns)
	mode = "auto",         -- auto | single | greater
	threshold = 300,       -- seconds: refresh a Blessing with less than this left (Blessings last 3600 s on Forever 1.60.1)
	reagentLow = 10,       -- Symbol of Kings count that shows the low-reagent mark in Greater mode
	maxRows = 10,
	blessTarget = true,    -- a friendly player you target (not in your group) appears in the window with a suggested Blessing
	debug = false,
	inspectSpecs = true,   -- v0.3.6: ask nearby group members for their talents (throttled, out of combat) to learn their spec
	alwaysShow = false,    -- v0.3.4: off = the window shows only while someone needs a Blessing (or while unlocked)
	showGroup = false,     -- v0.3.8: list every group member (name, Blessing, timer) instead of only those who need one
	fade = true,           -- v0.3.8: fade the window to low alpha while the mouse is not over it
	fadeAlpha = 0.30,      -- v0.4.1: opacity while faded (0 = invisible .. 1 = no visible fade); default 0.30
	compact = true,        -- v0.3.4: compact layout (smaller rows, header, strip and padding)
}

Data.CHAR_DEFAULTS = {
	frames = {},           -- [frameId] = { point, relPoint, x, y, scale }
	minimapAngle = 200,
	windowEnabled = false, -- the Crusader window starts hidden until you unlock it or turn it on
	windowPinned = false,  -- legacy (before v0.3.4): "always visible" is now the account setting alwaysShow
	autoHideMigrated = false, -- v0.3.4: one-time switch to auto-hide (the old pin no longer keeps the window visible)
	windowMigrated = false, -- v0.3.0: Oath Bar / Aura Bar state copied into the one window
	showAuras = true,      -- the Aura strip (Aura slot, and Righteous Fury when watched) at the top of the window
	overrides = {},        -- [playerName] = blessing key (might | wisdom | kings)
	classAssign = {},      -- [CLASS] = blessing key for the whole class (also used when a member's spec is unknown); v0.3.6: unset = the class default
	specAssign = {},       -- v0.3.6: [CLASS][specKey] = blessing key, overriding the spec default
	specAssignMigrated = false, -- v0.3.6: one-time seed of specAssign from classAssign
	specCustom = {},       -- v0.3.7: [CLASS][specKey] = true when the user changed that spec's Blessing
	classCustom = {},      -- v0.3.7: [CLASS] = true when the user set that class with the class row
	customMigrated = false, -- v0.3.7: one-time marking of customized v0.3.6 assignments
	watchRF = true,        -- v0.3.2: Righteous Fury slot allowed (shown for Protection and before a spec is chosen)
	watchRFAuto = false,   -- v0.3.2: one-time switch of the old default (off) to on
	myBlessing = "auto",   -- v0.4.0: group lock, auto | kings | might | wisdom (with 2+ Paladins, or while locked)
	-- preferredAura = nil: aura key (devotion, retribution, ...) chosen with right-click; nil = first Aura you know
}

function Data.Copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, val in pairs(v) do out[k] = Data.Copy(val) end
	return out
end

local function fill(t, defaults)
	for k, v in pairs(defaults) do
		if t[k] == nil then
			t[k] = Data.Copy(v)
		elseif type(v) == "table" and type(t[k]) == "table" then
			fill(t[k], v)
		end
	end
end
Data.Fill = fill

-- Looks up t[k] as given, then as string, then as number.
function Data.Lookup(t, k)
	if type(t) ~= "table" or k == nil then return nil end
	local v = t[k]
	if v == nil then v = t[tostring(k)] end
	if v == nil and type(k) == "string" then local n = tonumber(k); if n then v = t[n] end end
	return v
end

------------------------------------------------------------------------
-- Class and spec Blessing rules (v0.3.6). ONE table drives everything: which
-- Blessings a class/spec may be given, the default (first entry), and how
-- the talent tree names map to spec keys.
--
-- prefs: allowed Blessings, best first. The first is the default; the rest
-- are the fallbacks when the default is not learned. Anything not listed
-- is never offered or cast (Warrior/Rogue never Wisdom; Mage, Warlock,
-- Priest, Holy Paladin, Elemental/Restoration Shaman and Balance/
-- Restoration Druid never Might). Defaults (Declan): Might for physical
-- DPS, Wisdom for casters and healers, Kings for tanks (Might if Kings is
-- not learned yet). The class-level prefs apply when a spec is unknown.
--
-- match: lower-case text found in the talent tree's display name. The
-- vanilla tree names are used; NONE of them could be verified from the
-- Forever 1.60.1 UI source (it holds no tree data), so /cru spec prints
-- the real names. A tree that matches nothing leaves the spec unknown, and
-- the class prefs apply.
------------------------------------------------------------------------
local MIGHT_FIRST  = { "might", "kings", "wisdom" }
local WISDOM_FIRST = { "wisdom", "kings" }
local function spec(key, name, prefs, tank) return { key = key, name = name, match = key, prefs = prefs, tank = tank } end

Data.SPECS = {
	WARRIOR = { prefs = { "might", "kings" }, specs = {
		spec("arms", "Arms", { "might", "kings" }),
		spec("fury", "Fury", { "might", "kings" }),
		spec("protection", "Protection", { "kings", "might" }, true),
	} },
	ROGUE = { prefs = { "might", "kings" }, specs = {
		spec("assassination", "Assassination", { "might", "kings" }),
		spec("combat", "Combat", { "might", "kings" }),
		spec("subtlety", "Subtlety", { "might", "kings" }),
	} },
	HUNTER = { prefs = MIGHT_FIRST, specs = {
		{ key = "beastmastery", name = "Beast Mastery", match = "beast", prefs = MIGHT_FIRST },
		spec("marksmanship", "Marksmanship", MIGHT_FIRST),
		spec("survival", "Survival", MIGHT_FIRST),
	} },
	PALADIN = { prefs = { "wisdom", "kings", "might" }, specs = {
		spec("holy", "Holy", WISDOM_FIRST),
		spec("protection", "Protection", { "kings", "might", "wisdom" }, true),
		spec("retribution", "Retribution", MIGHT_FIRST),
	} },
	PRIEST = { prefs = WISDOM_FIRST, specs = {
		spec("discipline", "Discipline", WISDOM_FIRST),
		spec("holy", "Holy", WISDOM_FIRST),
		spec("shadow", "Shadow", WISDOM_FIRST),
	} },
	SHAMAN = { prefs = { "wisdom", "kings", "might" }, specs = {
		spec("elemental", "Elemental", WISDOM_FIRST),
		spec("enhancement", "Enhancement", MIGHT_FIRST),
		spec("restoration", "Restoration", WISDOM_FIRST),
	} },
	MAGE = { prefs = WISDOM_FIRST, specs = {
		spec("arcane", "Arcane", WISDOM_FIRST),
		spec("fire", "Fire", WISDOM_FIRST),
		spec("frost", "Frost", WISDOM_FIRST),
	} },
	WARLOCK = { prefs = WISDOM_FIRST, specs = {
		spec("affliction", "Affliction", WISDOM_FIRST),
		spec("demonology", "Demonology", WISDOM_FIRST),
		spec("destruction", "Destruction", WISDOM_FIRST),
	} },
	DRUID = { prefs = { "wisdom", "kings", "might" }, specs = {
		spec("balance", "Balance", WISDOM_FIRST),
		{ key = "feral", name = "Feral", match = "feral", prefs = MIGHT_FIRST },
		spec("restoration", "Restoration", WISDOM_FIRST),
	} },
}

-- The spec entry { key, name, match, prefs, tank } of a class, or nil.
function Data.SpecInfo(class, key)
	local c = Data.SPECS[class]
	if not c or not key then return nil end
	for _, s in ipairs(c.specs) do if s.key == key then return s end end
	return nil
end

-- Allowed Blessings for a spec (or the whole class when key is nil / unknown), best first.
function Data.Prefs(class, key)
	local c = Data.SPECS[class]
	if not c then return { "kings", "might", "wisdom" } end
	local s = Data.SpecInfo(class, key)
	return (s and s.prefs) or c.prefs
end

function Data.Allowed(class, key, blessing)
	for _, k in ipairs(Data.Prefs(class, key)) do if k == blessing then return true end end
	return false
end

-- Blessings every spec of the class may have (what the class row's set-all offers).
function Data.CommonPrefs(class)
	local c = Data.SPECS[class]
	if not c then return { "kings", "might", "wisdom" } end
	local out = {}
	for _, k in ipairs(c.prefs) do
		local all = true
		for _, s in ipairs(c.specs) do if not Data.Allowed(class, s.key, k) then all = false end end
		if all then out[#out + 1] = k end
	end
	return out
end

-- Spec key for a talent tree name ("Feral Combat" -> "feral"), or nil.
function Data.SpecByTreeName(class, name)
	local c = Data.SPECS[class]
	if not c or type(name) ~= "string" then return nil end
	local l = name:lower()
	for _, s in ipairs(c.specs) do if l == s.key or l == s.name:lower() then return s.key end end
	for _, s in ipairs(c.specs) do if l:find(s.match, 1, true) then return s.key end end
	return nil
end

function Data.SpecName(class, key)
	local s = Data.SpecInfo(class, key)
	return s and s.name or nil
end


Data.MIGRATIONS = {
	[1] = function(db, chardb)
		-- 0 -> 1: first release. Record the first version; make sure tables are tables.
		db.firstVersion = db.firstVersion or ns.VERSION
		for _, key in ipairs({ "frames", "overrides", "classAssign" }) do
			if chardb[key] ~= nil and type(chardb[key]) ~= "table" then chardb[key] = nil end
		end
	end,
}

-- v0.3.0 (per character, once): the Oath Bar and Aura Bar became one window.
-- The Oath Bar's saved position and scale, and its enabled / pinned state
-- (or the Aura Bar's, when only that was on), move to the window. The old
-- keys are left alone, so nothing is lost if you go back to v0.2.x.
function Data.MigrateWindow(chardb)
	if chardb.windowMigrated == true then return end
	local frames = chardb.frames
	if type(frames) == "table" and type(frames.oathbar) == "table" and type(frames.window) ~= "table" then
		frames.window = Data.Copy(frames.oathbar)
	end
	local fromBar = chardb.barEnabled == true
	if fromBar or chardb.vigilEnabled == true then
		if chardb.windowEnabled == nil then chardb.windowEnabled = true end
		if chardb.windowPinned == nil then
			chardb.windowPinned = (fromBar and chardb.barPinned or chardb.vigilPinned) == true
		end
	end
	chardb.windowMigrated = true
end

-- v0.3.2 (per character, once): the RF watch was off by default; now it is
-- on by default and the spec decides. Turn it on once; a later choice to
-- switch it off is kept.
function Data.MigrateRFWatch(chardb)
	if chardb.watchRFAuto == true then return end
	chardb.watchRF = true
	chardb.watchRFAuto = true
end

-- v0.3.4 (per character, once): the window now shows only while someone
-- needs a Blessing (unless "Always show window" is ticked). The old pin
-- (windowPinned, set whenever the window was switched on by hand) is cleared
-- and no longer read, so nobody stays pinned from before. Whether the window
-- is on at all (windowEnabled) is left as the player had it.
function Data.MigrateAutoHide(chardb)
	if chardb.autoHideMigrated == true then return end
	chardb.windowPinned = false
	chardb.autoHideMigrated = true
end

-- v0.3.6 (per character, once): Blessings are now chosen per class AND spec.
-- A class value equal to the old default (Kings) is treated as unset, so the
-- new spec defaults take effect. Any genuinely chosen value seeds every spec
-- of the class that may have it (and is kept as the class-level value when
-- the class may have it). Values the class may never have (Wisdom for a
-- Warrior, Might for a Mage...) are dropped.
function Data.MigrateSpecAssign(chardb)
	if chardb.specAssignMigrated == true then return end
	if type(chardb.specAssign) ~= "table" then chardb.specAssign = {} end
	if type(chardb.classAssign) == "table" then
		for class, c in pairs(Data.SPECS) do
			local v = Data.Lookup(chardb.classAssign, class)
			chardb.classAssign[class] = nil
			if type(v) == "string" and v ~= "kings" and Data.Allowed(class, nil, v) then
				chardb.classAssign[class] = v
				local per = {}
				for _, s in ipairs(c.specs) do if Data.Allowed(class, s.key, v) then per[s.key] = v end end
				if next(per) then chardb.specAssign[class] = per end
			end
		end
	end
	chardb.specAssignMigrated = true
end


-- v0.3.7 (per character, once): only assignments the user explicitly changed
-- beat the role. A v0.3.6 spec value counts as changed when it differs from
-- that spec's default, a class value when it differs from the class default
-- or every spec of the class holds it (the class row's set-all). Values equal
-- to the defaults are dropped so role and spec decide.
function Data.MigrateCustom(chardb)
	if chardb.customMigrated == true then return end
	if type(chardb.specCustom) ~= "table" then chardb.specCustom = {} end
	if type(chardb.classCustom) ~= "table" then chardb.classCustom = {} end
	if type(chardb.specAssign) ~= "table" then chardb.specAssign = {} end
	if type(chardb.classAssign) ~= "table" then chardb.classAssign = {} end
	for class, c in pairs(Data.SPECS) do
		local sa = Data.Lookup(chardb.specAssign, class)
		local per, all, same = {}, true, nil
		for _, s in ipairs(c.specs) do
			local v = type(sa) == "table" and sa[s.key] or nil
			if type(v) ~= "string" then all = false
			elseif same == nil then same = v
			elseif same ~= v then all = false end
		end
		local setAll = all and same ~= nil
		if type(sa) == "table" then
			for _, s in ipairs(c.specs) do
				local v = sa[s.key]
				if type(v) == "string" and Data.Allowed(class, s.key, v) and (setAll or v ~= s.prefs[1]) then
					per[s.key] = true
				else
					sa[s.key] = nil
				end
			end
			if not next(per) then chardb.specAssign[class] = nil end
		end
		if next(per) then chardb.specCustom[class] = per end
		local cv = Data.Lookup(chardb.classAssign, class)
		if type(cv) == "string" and Data.Allowed(class, nil, cv) and (cv ~= c.prefs[1] or setAll) then
			chardb.classCustom[class] = true
		else
			chardb.classAssign[class] = nil
		end
	end
	chardb.customMigrated = true
end

local function adopt(name)
	local v = _G[name]
	if type(v) == "table" then return v end
	local t = {}
	if v ~= nil and not C.IsSecret(v) then t._recovered = v end
	_G[name] = t
	return t
end

function Data.Init()
	local db = adopt(ns.DB_NAME)
	local chardb = adopt(ns.CHARDB_NAME)
	local from = C.Num(db.dbVersion) or 0
	for n = from + 1, Data.DB_VERSION do
		local m = Data.MIGRATIONS[n]
		if m then
			local ok, err = pcall(m, db, chardb)
			if not ok then
				db.migrationErrors = db.migrationErrors or {}
				db.migrationErrors[#db.migrationErrors + 1] = "v" .. n .. ": " .. tostring(err)
			end
		end
	end
	if from < Data.DB_VERSION then db.dbVersion = Data.DB_VERSION end
	chardb.dbVersion = math.max(C.Num(chardb.dbVersion) or 0, Data.DB_VERSION)
	local okA, errA = pcall(Data.MigrateAutoHide, chardb) -- before the window migration sets windowMigrated
	if not okA then
		db.migrationErrors = db.migrationErrors or {}
		db.migrationErrors[#db.migrationErrors + 1] = "autohide: " .. tostring(errA)
	end
	local okS, errS = pcall(Data.MigrateSpecAssign, chardb)
	if not okS then
		db.migrationErrors = db.migrationErrors or {}
		db.migrationErrors[#db.migrationErrors + 1] = "specassign: " .. tostring(errS)
	end
	local okC, errC = pcall(Data.MigrateCustom, chardb) -- after MigrateSpecAssign
	if not okC then
		db.migrationErrors = db.migrationErrors or {}
		db.migrationErrors[#db.migrationErrors + 1] = "custom: " .. tostring(errC)
	end
	local okR, errR = pcall(Data.MigrateRFWatch, chardb)
	if not okR then
		db.migrationErrors = db.migrationErrors or {}
		db.migrationErrors[#db.migrationErrors + 1] = "rfwatch: " .. tostring(errR)
	end
	local okM, errM = pcall(Data.MigrateWindow, chardb)
	if not okM then
		db.migrationErrors = db.migrationErrors or {}
		db.migrationErrors[#db.migrationErrors + 1] = "window: " .. tostring(errM)
	end
	fill(db, Data.DEFAULTS)
	fill(chardb, Data.CHAR_DEFAULTS)
	-- A threshold saved as a string ("300") reads back as a number.
	db.threshold = C.Num(db.threshold) or Data.DEFAULTS.threshold
	db.lastVersion = ns.VERSION
	chardb.owner = chardb.owner or C.PlayerKey()
	ns.db, ns.chardb = db, chardb
	return db, chardb
end

local function storable(v)
	if C.IsSecret(v) then return false end
	local t = type(v)
	return v == nil or t == "string" or t == "number" or t == "boolean" or t == "table"
end

function Data.Set(key, value)
	if not ns.db or not storable(value) then return false end
	if type(value) == "table" then value = C.CleanCopy(value) end
	ns.db[key] = value
	ns.Fire("CRUSADER_SETTING_CHANGED", key, value)
	return true
end

function Data.CharGet(key) return ns.chardb and ns.chardb[key] end

function Data.CharSet(key, value)
	if not ns.chardb or not storable(value) then return false end
	if type(value) == "table" then value = C.CleanCopy(value) end
	ns.chardb[key] = value
	ns.Fire("CRUSADER_SETTING_CHANGED", key, value)
	return true
end

function Data.FrameState(id)
	if not ns.chardb then return {} end
	if type(ns.chardb.frames) ~= "table" then ns.chardb.frames = {} end
	local f = ns.chardb.frames
	if type(f[id]) ~= "table" then f[id] = {} end
	return f[id]
end
