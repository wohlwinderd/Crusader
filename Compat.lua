-- Crusader: Compat.lua (loads first)
-- Every game API Crusader touches goes through here (the MWAF / RaidReady /
-- Huntsman pattern): check the function exists, call it with pcall, drop
-- secret values. A missing or restricted API on WoW: Forever returns nil
-- instead of erroring, and nothing secret is ever compared or saved.
local _, ns = ...
local C = {}
ns.Compat = C

local unpack = unpack or table.unpack

-- True when v is a secret value (Forever has issecretvalue). Never raises.
function C.IsSecret(v)
	if v == nil then return false end
	local f = _G.issecretvalue
	if type(f) ~= "function" then return false end
	local ok, r = pcall(f, v)
	if not ok then return true end -- cannot tell: treat as secret, never compare
	return r == true
end

-- A number from a number or numeric string, else nil. Exactly one argument,
-- so a second return value can never reach tonumber as its base.
function C.Num(v)
	if C.IsSecret(v) then return nil end
	if type(v) == "number" then return v end
	if type(v) == "string" then return (tonumber(v)) end
	return nil
end

function C.Str(v)
	if C.IsSecret(v) then return nil end
	if type(v) == "string" then return v end
	if type(v) == "number" then return tostring(v) end
	return nil
end

function C.Clean(v)
	if C.IsSecret(v) then return nil end
	return v
end

-- Deep copy without secret keys/values, functions, userdata (SavedVariables-safe).
function C.CleanCopy(v, depth)
	depth = depth or 0
	if C.IsSecret(v) then return nil end
	local t = type(v)
	if t ~= "table" then
		if t == "string" or t == "number" or t == "boolean" then return v end
		return nil
	end
	if depth > 8 then return nil end
	local out = {}
	for k, val in pairs(v) do
		if not C.IsSecret(k) and (type(k) == "string" or type(k) == "number") then
			local c = C.CleanCopy(val, depth + 1)
			if c ~= nil then out[k] = c end
		end
	end
	return out
end

local function scrub(v)
	if v ~= nil and C.IsSecret(v) then return nil end
	return v
end
local function callResults(ok, ...)
	if not ok then return nil end
	local n = select("#", ...)
	if n == 0 then return end
	local r = { ... }
	for i = 1, n do r[i] = scrub(r[i]) end
	return unpack(r, 1, n)
end

-- pcall fn(...); results with secrets replaced by nil; nil when fn is missing or errors.
function C.Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	return callResults(pcall(fn, ...))
end

-- C.Fn("GetTime") or C.Fn("C_Item", "GetItemCount"): the function or nil.
function C.Fn(a, b)
	local t = _G[a]
	if b == nil then return type(t) == "function" and t or nil end
	if type(t) ~= "table" then return nil end
	local f = t[b]
	return type(f) == "function" and f or nil
end

------------------------------------------------------------------------
-- Player, group and state
------------------------------------------------------------------------
function C.Now()
	local t = C.Call(C.Fn("GetTime"))
	return type(t) == "number" and t or 0
end

function C.InCombat()
	if C.Call(C.Fn("InCombatLockdown")) then return true end
	return C.Call(C.Fn("UnitAffectingCombat"), "player") and true or false
end

-- Forever 1.60.1 (Lorekeeper): C_Secrets.ShouldAurasBeSecret() is true while
-- aura data is hidden from addons (combat / restrictions). Every aura scan
-- checks this first. An unreadable answer counts as "secret".
function C.AurasSecret()
	local S = _G.C_Secrets
	if type(S) ~= "table" or type(S.ShouldAurasBeSecret) ~= "function" then return false end
	local ok, r = pcall(S.ShouldAurasBeSecret)
	if not ok then return false end
	if C.IsSecret(r) then return true end
	return r == true
end

-- True while Crusader must not rescan auras or touch secure frames.
function C.Restricted() return C.InCombat() or C.AurasSecret() end

-- English class token of a unit ("PALADIN"), or nil.
function C.UnitClassToken(unit)
	local _, token = C.Call(C.Fn("UnitClass"), unit or "player")
	return type(token) == "string" and token or nil
end
function C.PlayerClass() return C.UnitClassToken("player") end

function C.UnitExists(unit) return C.Call(C.Fn("UnitExists"), unit) and true or false end

-- "Name" (realm dropped for keys), or nil.
function C.UnitName(unit)
	local n, realm = C.Call(C.Fn("UnitName"), unit)
	if type(n) ~= "string" or n == "" then return nil end
	if type(realm) == "string" and realm ~= "" then return n .. "-" .. realm end
	return n
end

function C.UnitUsable(unit)
	if not C.UnitExists(unit) then return false end
	if C.Call(C.Fn("UnitIsDeadOrGhost"), unit) == true then return false end
	local conn = C.Call(C.Fn("UnitIsConnected"), unit)
	if conn == false then return false end
	return true
end

-- Target helpers (v0.2.1). Every answer goes through C.Call, so a secret
-- value or a missing/erroring API becomes nil / false, never an error.
function C.UnitIsPlayer(unit) return C.Call(C.Fn("UnitIsPlayer"), unit) == true end
function C.UnitIsFriend(unit) return C.Call(C.Fn("UnitIsFriend"), "player", unit) == true end
function C.UnitIsUnit(a, b) return C.Call(C.Fn("UnitIsUnit"), a, b) == true end

-- Power type id of a unit: 0 mana, 1 rage, 3 energy (a clean number) or nil.
function C.UnitPowerType(unit)
	local p = C.Call(C.Fn("UnitPowerType"), unit)
	return C.Num(p)
end

-- "TANK", "HEALER", "DAMAGER" or nil ("NONE", unassigned, unreadable).
function C.UnitRole(unit)
	local r = C.Call(C.Fn("UnitGroupRolesAssigned"), unit)
	if r == "TANK" or r == "HEALER" or r == "DAMAGER" then return r end
	return nil
end

function C.PlayerKey()
	local name = C.UnitName("player")
	local realm = C.Call(C.Fn("GetNormalizedRealmName")) or C.Call(C.Fn("GetRealmName"))
	if not name then return nil end
	if type(realm) ~= "string" or realm == "" then realm = "?" end
	return name .. "-" .. realm
end

function C.IsResting() return C.Call(C.Fn("IsResting")) and true or false end

function C.InRaid() return C.Call(C.Fn("IsInRaid")) and true or false end
function C.InGroup() return C.Call(C.Fn("IsInGroup")) and true or false end
function C.GroupSize()
	local n = C.Num((C.Call(C.Fn("GetNumGroupMembers"))))
	return n or 0
end

------------------------------------------------------------------------
-- Timers and chat
------------------------------------------------------------------------
function C.After(sec, fn)
	if type(fn) ~= "function" then return false end
	local after = C.Fn("C_Timer", "After")
	if after and pcall(after, tonumber(sec) or 0, function() pcall(fn) end) then return true end
	return false
end

function C.Print(msg)
	local cf = _G.DEFAULT_CHAT_FRAME
	if cf and cf.AddMessage then pcall(cf.AddMessage, cf, tostring(msg)) end
end

-- Class colour r, g, b (C_ClassColor, then RAID_CLASS_COLORS, then a fallback table).
local FALLBACK_COLORS = {
	PALADIN = { 0.96, 0.55, 0.73 }, WARRIOR = { 0.78, 0.61, 0.43 }, HUNTER = { 0.67, 0.83, 0.45 },
	ROGUE = { 1, 0.96, 0.41 }, PRIEST = { 1, 1, 1 }, SHAMAN = { 0, 0.44, 0.87 },
	MAGE = { 0.25, 0.78, 0.92 }, WARLOCK = { 0.53, 0.53, 0.93 }, DRUID = { 1, 0.49, 0.04 },
}
function C.ClassColor(token)
	token = token or "PALADIN"
	local f = C.Fn("C_ClassColor", "GetClassColor")
	if f then
		local ok, c = pcall(f, token)
		if ok and type(c) == "table" and type(c.r) == "number" and not C.IsSecret(c.r) then return c.r, c.g, c.b end
	end
	local t = _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[token]
	if type(t) == "table" and type(t.r) == "number" and not C.IsSecret(t.r) then return t.r, t.g, t.b end
	local fb = FALLBACK_COLORS[token] or FALLBACK_COLORS.PALADIN
	return fb[1], fb[2], fb[3]
end

------------------------------------------------------------------------
-- Spells
------------------------------------------------------------------------
function C.SpellName(id)
	local n = C.Call(C.Fn("C_Spell", "GetSpellName"), id)
	if type(n) ~= "string" then n = C.Call(C.Fn("GetSpellInfo"), id) end
	return type(n) == "string" and n or nil
end

function C.SpellIcon(spell)
	if spell == nil then return nil end
	local v = C.Call(C.Fn("C_Spell", "GetSpellTexture"), spell)
	if v == nil then v = C.Call(C.Fn("GetSpellTexture"), spell) end
	return C.Num(v) or C.Str(v)
end

-- "Rank 3" -> 3, or nil.
function C.RankNumber(text)
	if type(text) == "number" then return text end
	if type(text) ~= "string" or C.IsSecret(text) then return nil end
	local n = text:match("(%d+)")
	return n and (tonumber(n)) or nil
end

-- The player's spellbook as a list of { name, rank, spellID, icon, passive,
-- future, slot }, plus ok = false when no spellbook API answered.
-- Modern C_SpellBook first (Felsphere pattern), then the legacy
-- GetSpellBookItemName / GetSpellName walk.
function C.SpellBook()
	local out = {}
	local get = C.Fn("C_SpellBook", "GetSpellBookItemInfo")
	local Enum = type(_G.Enum) == "table" and _G.Enum or {}
	if get then
		local bank = (Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
		local FUTURE = Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
		local ranges = {}
		local nLines = C.Num((C.Call(C.Fn("C_SpellBook", "GetNumSpellBookSkillLines"))))
		local getLine = C.Fn("C_SpellBook", "GetSpellBookSkillLineInfo")
		if nLines and getLine then
			for i = 1, math.min(nLines, 30) do
				local info = C.Call(getLine, i)
				if type(info) == "table" then
					local off, num = C.Num(info.itemIndexOffset), C.Num(info.numSpellBookItems)
					if off and num and num > 0 then ranges[#ranges + 1] = { off + 1, off + num } end
				end
			end
		end
		local linear = #ranges == 0
		if linear then ranges[1] = { 1, 600 } end
		for _, r in ipairs(ranges) do
			for slot = r[1], r[2] do
				local info = C.Call(get, slot, bank)
				if type(info) ~= "table" then
					if linear then break end
				else
					local name = C.Str(info.name)
					if name and name ~= "" then
						local itemType = C.Clean(info.itemType)
						local rank = C.Str(info.subName)
						out[#out + 1] = { name = name, rank = (rank and rank ~= "") and rank or nil, spellID = C.Num(info.spellID),
							icon = C.Num(info.iconID) or C.Str(info.iconID), passive = C.Clean(info.isPassive) == true,
							future = (FUTURE ~= nil and itemType == FUTURE), slot = slot }
					end
				end
			end
		end
		if #out > 0 then return out, true end
	end
	local legacy = C.Fn("GetSpellBookItemName") or C.Fn("GetSpellName")
	if legacy then
		for slot = 1, 600 do
			local name, rank = C.Call(legacy, slot, "spell")
			name = C.Str(name)
			if not name then break end
			out[#out + 1] = { name = name, rank = C.Str(rank), slot = slot,
				icon = C.SpellIcon(name) }
		end
		return out, #out > 0
	end
	return out, get ~= nil
end

-- Is a spell known by name? true / false / nil (cannot tell).
function C.KnowsSpellName(name)
	if type(name) ~= "string" or name == "" then return nil end
	local find = C.Fn("C_SpellBook", "FindSpellBookSlotForSpell")
	if find then
		local slot = C.Num((C.Call(find, name)))
		return slot ~= nil
	end
	return nil
end

------------------------------------------------------------------------
-- Auras. Returns list, readable. The list is empty and readable = false
-- when C_Secrets says auras are secret, the API is missing, or any aura's
-- identity came back secret. Callers then keep their last known state.
------------------------------------------------------------------------
function C.Auras(unit, filter)
	local out = {}
	if C.AurasSecret() then return out, false end
	local f = C.Fn("C_UnitAuras", "GetAuraDataByIndex")
	if not f then
		local legacy = C.Fn("UnitBuff")
		if not legacy then return out, false end
		for i = 1, 40 do
			local name, _, _, _, duration, expires = C.Call(legacy, unit, i)
			if name == nil then break end
			out[#out + 1] = { name = C.Str(name), duration = C.Num(duration), expires = C.Num(expires) }
		end
		return out, true
	end
	local readable = true
	for i = 1, 40 do
		local ok, a = pcall(f, unit, i, filter or "HELPFUL")
		if not ok then readable = false; break end
		if a == nil then break end
		if C.IsSecret(a) or type(a) ~= "table" then readable = false; break end
		local name = C.Str(a.name)
		if not name then
			readable = false
		else
			out[#out + 1] = { name = name, spellId = C.Num(a.spellId), expires = C.Num(a.expirationTime), duration = C.Num(a.duration), source = C.Str(a.sourceUnit) }
		end
	end
	return out, readable
end

------------------------------------------------------------------------
-- Stance / shapeshift bar. Paladin Auras are stance-bar toggles on Forever.
-- Returns list of { name, active, spellID, icon }, readable. readable is
-- false when the APIs are missing, the count is zero or anything is secret.
-- Handles both return orders: (icon, active, castable, spellID) and the
-- older (icon, name, active, castable).
------------------------------------------------------------------------
function C.ShapeshiftForms()
	local out = {}
	local count, info = C.Fn("GetNumShapeshiftForms"), C.Fn("GetShapeshiftFormInfo")
	if not count or not info then return out, false end
	local n = C.Num((C.Call(count)))
	if not n or n <= 0 then return out, false end
	for i = 1, math.min(n, 20) do
		local icon, b, c, d = C.Call(info, i)
		local name, active, spellID
		if type(b) == "string" then
			name, active = b, c == true
		else
			active, spellID = b == true, C.Num(d)
			name = spellID and C.SpellName(spellID) or nil
		end
		out[#out + 1] = { name = name, active = active, spellID = spellID, icon = C.Num(icon) or C.Str(icon) }
	end
	return out, true
end

------------------------------------------------------------------------
-- Bags
------------------------------------------------------------------------
-- How many of an item are in your bags: C_Item.GetItemCount, then the
-- global GetItemCount, then a C_Container walk of bags 0-4 (+ reagent bag 5).
-- nil when no API answered.
function C.ItemCount(itemID)
	if type(itemID) ~= "number" then return nil end
	local n = C.Num((C.Call(C.Fn("C_Item", "GetItemCount"), itemID)))
	if n then return n end
	n = C.Num((C.Call(C.Fn("GetItemCount"), itemID)))
	if n then return n end
	local slots, idf = C.Fn("C_Container", "GetContainerNumSlots"), C.Fn("C_Container", "GetContainerItemInfo")
	if not slots or not idf then return nil end
	local total = 0
	for bag = 0, 5 do
		local num = C.Num((C.Call(slots, bag))) or 0
		for s = 1, num do
			local info = C.Call(idf, bag, s)
			if type(info) == "table" and C.Num(info.itemID) == itemID then total = total + (C.Num(info.stackCount) or 1) end
		end
	end
	return total
end
