-- Crusader: Spells.lua
-- The ONE place that names Paladin Blessings, Auras and Righteous Fury.
-- Buttons never hard-code a spell id: each spell is found by NAME in your
-- own spellbook (highest rank you have learned) and the secure button casts
-- that name. Seals are not here on purpose: they live on your action bars.
--
-- VERIFIED for WoW: Forever 1.60.1 (build 1.60.1.71346) by Lorekeeper, Dec 13 2026:
--   * Only three buff Blessings exist: Might, Wisdom, Kings (Kings is baseline
--     at level 20). Each has a Greater version. ALL last 1 hour (3600 s),
--     single-target and Greater alike.
--   * Sanctuary, Light and Salvation (and their Greater versions) were removed
--     from live Forever 1.60.1. Crusader does not know about them.
--   * Greater Blessings consume 1 Symbol of Kings (item 21177, stacks to 100).
--   * Utility Blessings are single-target only and overwrite the buff
--     Blessing on that target: Protection (10 s), Freedom (10 s), Sacrifice (30 s).
--
-- VERIFIED for WoW: Forever 1.60.1 by Lorekeeper, Dec 13 2026:
--   * Exactly six Paladin Auras: Devotion (lv 1), Retribution (lv 16),
--     Concentration (lv 22), Shadow Resistance (lv 28), Frost Resistance
--     (lv 32), Fire Resistance (lv 36). The three resistance Auras are
--     raid-wide. Sanctity Aura and Crusader Aura do NOT exist on Forever.
--   * Auras are persistent stance-bar toggles: no mana cost, one active at a time.
--   * Righteous Fury (spell 25780, trained at lv 10) is a 30-minute (1800 s)
--     self-buff, not a toggle.
local _, ns = ...
local C = ns.Compat
local S = {}
ns.Spells = S

S.BUFF_DURATION = 3600         -- seconds, single and Greater (verified 1.60.1)
S.SYMBOL_OF_KINGS = 21177      -- Greater Blessing reagent (verified 1.60.1)
S.SYMBOL_OF_KINGS_NAME = "Symbol of Kings"

-- Fallback icons, shown only until your own spellbook supplies the live icon
-- (unlearned Blessings and unlocked sample rows never show a question mark).
-- Paths are the classic Blessing icons; Greater versions share the single icon.
local ICON_DIR = "Interface\\Icons\\"
S.FALLBACK_ICONS = {
	might      = ICON_DIR .. "Spell_Holy_FistOfJustice",
	wisdom     = ICON_DIR .. "Spell_Holy_SealOfWisdom",
	kings      = ICON_DIR .. "Spell_Magic_MageArmor",
	protection = ICON_DIR .. "Spell_Holy_SealOfProtection",
	freedom    = ICON_DIR .. "Spell_Holy_SealOfValor",
	sacrifice  = ICON_DIR .. "Spell_Holy_SealOfSacrifice",
}

-- Buff Blessings, in display / cycle order.
S.BUFFS = {
	{ key = "might",  name = "Blessing of Might",  greater = "Greater Blessing of Might",  short = "Might",  duration = 3600 },
	{ key = "wisdom", name = "Blessing of Wisdom", greater = "Greater Blessing of Wisdom", short = "Wisdom", duration = 3600 },
	{ key = "kings",  name = "Blessing of Kings",  greater = "Greater Blessing of Kings",  short = "Kings",  duration = 3600 },
}

-- Utility Blessings (single target, overwrite the target's buff Blessing).
S.UTILITY = {
	{ key = "protection", name = "Blessing of Protection", duration = 10 },
	{ key = "freedom",    name = "Blessing of Freedom",    duration = 10 },
	{ key = "sacrifice",  name = "Blessing of Sacrifice",  duration = 30 },
}

S.byKey = {}
for _, b in ipairs(S.BUFFS) do S.byKey[b.key] = b end
for _, b in ipairs(S.UTILITY) do S.byKey[b.key] = b end

-- Lower-case spell name -> { key, greater = bool } for aura and cast matching.
S.byName = {}
for _, b in ipairs(S.BUFFS) do
	S.byName[b.name:lower()] = { key = b.key, greater = false }
	S.byName[b.greater:lower()] = { key = b.key, greater = true }
end
for _, b in ipairs(S.UTILITY) do S.byName[b.name:lower()] = { key = b.key, utility = true } end

-- Auras, in display / cycle order. Update this table if Forever changes them.
S.AURAS = {
	{ key = "devotion",      name = "Devotion Aura",           short = "Devotion",      level = 1 },
	{ key = "retribution",   name = "Retribution Aura",        short = "Retribution",   level = 16 },
	{ key = "concentration", name = "Concentration Aura",      short = "Concentration", level = 22 },
	{ key = "shadowres",     name = "Shadow Resistance Aura",  short = "Shadow Res.",   level = 28, raid = true },
	{ key = "frostres",      name = "Frost Resistance Aura",   short = "Frost Res.",    level = 32, raid = true },
	{ key = "fireres",       name = "Fire Resistance Aura",    short = "Fire Res.",     level = 36, raid = true },
}

-- Righteous Fury: 30-minute self-buff (verified 1.60.1). spellID is for reference
-- and cast matching; the button casts it by name.
S.RIGHTEOUS_FURY = { key = "rf", name = "Righteous Fury", short = "Righteous Fury", spellID = 25780, level = 10, duration = 1800 }
S.RF_DURATION = S.RIGHTEOUS_FURY.duration

S.AURA_ICONS = {
	devotion      = ICON_DIR .. "Spell_Holy_DevotionAura",
	retribution   = ICON_DIR .. "Spell_Holy_AuraOfLight",
	concentration = ICON_DIR .. "Spell_Holy_MindSooth",
	shadowres     = ICON_DIR .. "Spell_Shadow_SealOfKings",
	frostres      = ICON_DIR .. "Spell_Frost_WizardMark",
	fireres       = ICON_DIR .. "Spell_Fire_SealOfFire",
	rf            = ICON_DIR .. "Spell_Holy_SealOfFury",
}

S.auraByKey, S.auraByName = {}, {}
for _, a in ipairs(S.AURAS) do
	S.auraByKey[a.key] = a
	S.auraByName[a.name:lower()] = a.key
end

-- Rebuilt by S.Refresh(): key -> { name, rank, spellID, icon } for single and Greater.
S.single, S.greaterKnown = {}, {}
S.aura, S.rf = {}, nil      -- aura key -> { name, rank, spellID, icon }; Righteous Fury entry or nil
S.bookOK = false
S.refreshes = 0

local function matches(entryName, cand)
	local e, c = entryName:lower(), cand:lower()
	return e == c or e:sub(1, #c + 2) == c .. " ("
end

local function better(a, b)
	if not b then return true end
	local ra, rb = C.RankNumber(a.rank) or 0, C.RankNumber(b.rank) or 0
	if ra ~= rb then return ra > rb end
	return (a.spellID or 0) > (b.spellID or 0)
end

local function find(book, name)
	local best
	for _, e in ipairs(book) do
		if not e.passive and not e.future and matches(e.name, name) and better(e, best) then best = e end
	end
	if best then return { name = name, rank = best.rank, spellID = best.spellID, icon = best.icon or C.SpellIcon(best.spellID or name) } end
	-- The book could not be walked: ask by name.
	if #book == 0 and C.KnowsSpellName(name) then return { name = name, icon = C.SpellIcon(name) } end
	return nil
end

function S.Refresh()
	local book, ok = C.SpellBook()
	S.bookOK = ok
	S.single, S.greaterKnown = {}, {}
	S.aura, S.rf = {}, nil
	for _, a in ipairs(S.AURAS) do S.aura[a.key] = find(book, a.name) end
	S.rf = find(book, S.RIGHTEOUS_FURY.name)
	for _, b in ipairs(S.BUFFS) do
		S.single[b.key] = find(book, b.name)
		S.greaterKnown[b.key] = find(book, b.greater)
	end
	for _, b in ipairs(S.UTILITY) do S.single[b.key] = find(book, b.name) end
	S.refreshes = S.refreshes + 1
	ns.Fire("CRUSADER_SPELLS_CHANGED")
end

function S.Known(key) return S.single[key] ~= nil end
function S.GreaterKnown(key) return S.greaterKnown[key] ~= nil end
function S.AnyGreater()
	for _, b in ipairs(S.BUFFS) do if S.greaterKnown[b.key] then return true end end
	return false
end
function S.AnyBuff()
	for _, b in ipairs(S.BUFFS) do if S.single[b.key] then return true end end
	return false
end

-- Spell name for the secure "spell" attribute (casts your highest rank).
function S.CastName(key, greater)
	local e = greater and S.greaterKnown[key] or S.single[key]
	return e and e.name or nil
end

function S.Icon(key, greater)
	local e = greater and S.greaterKnown[key] or S.single[key]
	if e and e.icon then return e.icon end
	return S.FALLBACK_ICONS[key]
end

-- Known buff keys in cycle order.
function S.KnownBuffKeys()
	local out = {}
	for _, b in ipairs(S.BUFFS) do if S.single[b.key] then out[#out + 1] = b.key end end
	return out
end

-- Auras ------------------------------------------------------------------
function S.AuraKnown(key) return S.aura[key] ~= nil end
function S.KnownAuraKeys()
	local out = {}
	for _, a in ipairs(S.AURAS) do if S.aura[a.key] then out[#out + 1] = a.key end end
	return out
end
function S.AuraCastName(key) local e = S.aura[key]; return e and e.name or nil end
function S.AuraIcon(key)
	local e = S.aura[key]
	if e and e.icon then return e.icon end
	return S.AURA_ICONS[key]
end
function S.AuraShort(key) local a = S.auraByKey[key]; return a and a.short or nil end
-- Aura key for a spell or buff name ("Devotion Aura" -> "devotion"), else nil.
function S.IdentifyAura(name)
	if type(name) ~= "string" or C.IsSecret(name) then return nil end
	return S.auraByName[name:lower()]
end

-- Righteous Fury ----------------------------------------------------------
function S.RFKnown() return S.rf ~= nil end
function S.RFCastName() return S.rf and S.rf.name or nil end
function S.RFIcon() return (S.rf and S.rf.icon) or S.AURA_ICONS.rf end
function S.IsRF(name)
	return type(name) == "string" and not C.IsSecret(name) and name:lower() == S.RIGHTEOUS_FURY.name:lower()
end

-- Which Blessing a spell or aura name is: info table or nil.
function S.Identify(name)
	if type(name) ~= "string" or C.IsSecret(name) then return nil end
	return S.byName[name:lower()]
end

function S.Dump()
	local out = {}
	out[#out + 1] = "Blessings found in your spellbook (" .. (S.bookOK and "spellbook read" or "spellbook NOT readable") .. "):"
	local function line(label, e)
		if e then
			out[#out + 1] = "  " .. label .. ": " .. e.name .. (e.rank and (" (" .. e.rank .. ")") or "") .. (e.spellID and (" id " .. e.spellID) or "")
		else
			out[#out + 1] = "  " .. label .. ": not learned"
		end
	end
	for _, b in ipairs(S.BUFFS) do
		line(b.name, S.single[b.key])
		line(b.greater, S.greaterKnown[b.key])
	end
	for _, b in ipairs(S.UTILITY) do line(b.name, S.single[b.key]) end
	local n = C.ItemCount(S.SYMBOL_OF_KINGS)
	out[#out + 1] = "  Symbol of Kings (item " .. S.SYMBOL_OF_KINGS .. "): " .. (n and tostring(n) or "unknown")
	out[#out + 1] = "Auras found in your spellbook:"
	for _, a in ipairs(S.AURAS) do line(a.name, S.aura[a.key]) end
	out[#out + 1] = "Righteous Fury:"
	line(S.RIGHTEOUS_FURY.name, S.rf)
	for _, l in ipairs(out) do ns.Print(l) end
	return out
end
