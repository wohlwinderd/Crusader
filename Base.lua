-- Crusader: Base.lua
-- The framework: name and version, quiet chat, the event bus, the module
-- registry and the out-of-combat queue. Nothing here creates a frame or
-- registers an event at load: the bus is built by ns.EnsureBus() only after
-- Core.lua has confirmed the character is a Paladin.
local ADDON, ns = ...
local C = ns.Compat

ns.NAME = "Crusader"
ns.VERSION = "0.4.2"
ns.DB_NAME = ns.NAME .. "DB"
ns.CHARDB_NAME = ns.NAME .. "CharDB"
ns.SLASH = { "/crusader", "/cru" }
ns.ADDON = ADDON
ns.isPaladin = false
ns.ready = false

-- Forever does not give addons the combat log; Crusader never asks for it.
local FORBIDDEN = { COMBAT_LOG_EVENT_UNFILTERED = true, COMBAT_LOG_EVENT = true }

------------------------------------------------------------------------
-- Chat: ns.Print answers a typed command; ns.Notify is unsolicited and is
-- silent while quiet mode is on (the default); ns.Debug needs /cru debug.
------------------------------------------------------------------------
ns.PINK = "f58cba"
ns.GOLD = "d4af37"
function ns.Print(msg)
	if not ns.isPaladin then return end
	C.Print("|cff" .. ns.PINK .. ns.NAME .. ":|r " .. tostring(msg))
end
function ns.Notify(msg)
	if not ns.db or ns.db.quiet ~= false then return end
	ns.Print(msg)
end
function ns.Debug(...)
	if not ns.db or not ns.db.debug then return end
	local parts = {}
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		parts[#parts + 1] = C.IsSecret(v) and "<secret>" or tostring(v)
	end
	C.Print("|cff888888" .. ns.NAME .. " debug:|r " .. table.concat(parts, " "))
end

------------------------------------------------------------------------
-- Event bus. ns.On(event, owner, fn) / ns.Off(event, owner) / ns.Fire(name, ...)
-- Unit events listed in UNIT_EVENTS use RegisterUnitEvent so the client
-- only wakes Crusader for those units. UNIT_AURA is registered plainly
-- (party and raid members are more than the two units RegisterUnitEvent
-- takes) and filtered in Lua to group units.
------------------------------------------------------------------------
local unpack = unpack or table.unpack
ns.UNIT_EVENTS = {
	UNIT_SPELLCAST_SENT = { "player" },
	UNIT_SPELLCAST_SUCCEEDED = { "player" },
}
local listeners = {}
ns.registered = {}
local bus

local function isGameEvent(e) return not e:find("^" .. ns.NAME:upper() .. "_") end

local function registerGameEvent(event)
	if not bus then return nil end
	local units = ns.UNIT_EVENTS[event]
	if units and type(bus.RegisterUnitEvent) == "function" and pcall(bus.RegisterUnitEvent, bus, event, unpack(units)) then
		return true
	end
	return pcall(bus.RegisterEvent, bus, event)
end

local function dispatch(event, ...)
	local l = listeners[event]
	if not l then return end
	local units = ns.UNIT_EVENTS[event]
	if units then
		local u = ...
		local okUnit = false
		for _, x in ipairs(units) do if x == u then okUnit = true end end
		if not okUnit then return end
	end
	for owner, fn in pairs(l) do
		local ok, err = pcall(fn, event, ...)
		if not ok then ns.Debug("error in", event, "(" .. tostring(owner) .. "):", err) end
	end
end
ns.Fire = function(name, ...) dispatch(name, ...) end

-- Creates the one event frame and registers every event asked for so far.
function ns.EnsureBus()
	if bus then return bus end
	bus = CreateFrame("Frame")
	ns.bus = bus
	bus:SetScript("OnEvent", function(_, event, ...) dispatch(event, ...) end)
	for event in pairs(listeners) do
		if isGameEvent(event) and ns.registered[event] == nil then
			ns.registered[event] = registerGameEvent(event) and true or false
		end
	end
	return bus
end

function ns.On(event, owner, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return false end
	if FORBIDDEN[event] then return false end
	owner = owner or "core"
	if not listeners[event] then
		listeners[event] = {}
		if bus and isGameEvent(event) and ns.registered[event] == nil then
			ns.registered[event] = registerGameEvent(event) and true or false
		end
	end
	listeners[event][owner] = fn
	return ns.registered[event] ~= false
end

function ns.Off(event, owner)
	local l = listeners[event]
	if not l then return end
	l[owner or "core"] = nil
	if next(l) == nil then
		listeners[event] = nil
		if bus and isGameEvent(event) and ns.registered[event] then pcall(bus.UnregisterEvent, bus, event) end
		ns.registered[event] = nil
	end
end

function ns.ListenerCount(event)
	local n = 0
	for _ in pairs(listeners[event] or {}) do n = n + 1 end
	return n
end

-- Coalesce a function: many calls inside "delay" run it once.
function ns.Coalesce(fn, delay)
	local pending = false
	return function()
		if pending then return end
		pending = true
		if not C.After(delay or 0.2, function() pending = false; fn() end) then pending = false; fn() end
	end
end

------------------------------------------------------------------------
-- Out-of-combat queue. Anything touching secure frames (attributes, Show,
-- Hide, SetPoint, creating secure buttons) goes through
-- ns.OutOfCombat(key, fn): it runs now when safe, or once after
-- PLAYER_REGEN_ENABLED. The same key queued twice runs once (latest fn).
------------------------------------------------------------------------
local queue, order = {}, {}
function ns.OutOfCombat(key, fn)
	if type(fn) ~= "function" then return nil end
	if not C.InCombat() then
		local ok, err = pcall(fn)
		if not ok then ns.Debug("error in", key, err) end
		return true
	end
	if not queue[key] then order[#order + 1] = key end
	queue[key] = fn
	return false
end
function ns.QueueSize() return #order end
function ns.FlushQueue()
	if C.InCombat() then return end
	local list = order
	order = {}
	for _, key in ipairs(list) do
		local fn = queue[key]
		queue[key] = nil
		if fn then
			local ok, err = pcall(fn)
			if not ok then ns.Debug("error in queued", key, err) end
		end
	end
end

------------------------------------------------------------------------
-- Module registry: ns.RegisterModule{ id, name, OnEnable, OnDisable }.
------------------------------------------------------------------------
ns.modules, ns.moduleOrder = {}, {}
function ns.RegisterModule(def)
	if type(def) ~= "table" or type(def.id) ~= "string" or ns.modules[def.id] then return nil end
	def.enabled = false
	ns.modules[def.id] = def
	ns.moduleOrder[#ns.moduleOrder + 1] = def.id
	return def
end
function ns.EnableModules()
	for _, id in ipairs(ns.moduleOrder) do
		local def = ns.modules[id]
		if not def.enabled and def.OnEnable then
			local ok, err = pcall(def.OnEnable, def)
			def.enabled = ok
			if not ok then ns.Debug("module", id, "failed:", err) end
		end
	end
end

-- Resting in a city or inn, with "hide in cities" on.
function ns.CityHidden()
	if not ns.db or ns.db.hideInCities == false then return false end
	return C.IsResting()
end
