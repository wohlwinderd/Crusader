-- Crusader: Specs.lua (v0.3.6)
-- Which spec is a group member? Per-spec Blessing assignments need the answer.
--   you:        your own talent trees (C_Traits), refreshed on talent events.
--   others:     NotifyInspect(unit) -> INSPECT_READY(guid) -> the inspect trait
--               config (id -1, as Forever's own Inspect Talents frame reads it).
--   fallback:   B.DetectSpec (role / power type / forms / auras), then unknown.
-- Inspect rules: only when a displayed row needs the answer, out of combat,
-- never while the Inspect or talent window is open (an inspect would replace
-- what you are looking at), one request at a time, at least GAP seconds
-- apart, a TIMEOUT for lost answers, a cooldown after a failure, results
-- cached per GUID. Crusader never calls ClearInspectPlayer. A cached result
-- stays usable once it is older than TTL, and is asked for again.
-- Every API call is pcall-guarded; any secret value counts as "no answer".
local _, ns = ...
local C = ns.Compat
local D = ns.Data
local Sp = {}
ns.Specs = Sp

Sp.TTL = 900            -- seconds a result counts as fresh
Sp.GAP = 3              -- minimum seconds between two NotifyInspect calls
Sp.TIMEOUT = 8          -- seconds to wait for INSPECT_READY
Sp.FAIL_COOLDOWN = 60   -- seconds before asking again after a failure
Sp.WANT_TTL = 120       -- a request lapses unless a rescan renews it
Sp.MAX_CACHE = 80

local cache = {}        -- [guid] = { class, spec, state, at, trees }
local failed = {}       -- [guid] = time before which we do not ask again
local wanted = {}       -- [guid] = { unit, class, at, seq }
local seq = 0
local pending           -- { guid, unit, at }
local lastNotify = -1e9
local pumping = false
Sp.selfInfo = { spec = nil, state = "unknown", trees = nil }

local function clean(v)
	if v == nil or C.IsSecret(v) then return nil end
	return v
end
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

------------------------------------------------------------------------
-- Reading trees
------------------------------------------------------------------------
-- { { name, points }, ... }, "C_Traits"   or   nil, why.   cfg nil = your active config.
function Sp.TreesFromConfig(cfg)
	local TR, CT, CSI = _G.C_Traits, _G.C_ClassTalents, _G.C_SpecializationInfo
	if type(TR) ~= "table" or type(TR.GetConfigInfo) ~= "function" or type(TR.GetGroupDisplayInfoByTreeID) ~= "function"
		or type(TR.GetGroupCurrencyInfo) ~= "function" then return nil, "C_Traits missing" end
	if cfg == nil then
		if type(CT) == "table" then
			local ok, r = try(CT.GetActiveConfigID)
			if ok then cfg = C.Num(clean(r[1])) end
		end
		if not cfg and type(CSI) == "table" then
			local ok, g = try(CSI.GetActiveSpecGroup)
			g = ok and C.Num(clean(g[1])) or nil
			if g then
				local ok2, r = try(CSI.GetCombatConfigIDForSpecGroup, g)
				if ok2 then cfg = C.Num(clean(r[1])) end
			end
		end
	end
	if not cfg then return nil, "no talent config" end
	local ok, r = try(TR.GetConfigInfo, cfg)
	local tree = ok and field(field(r[1], "treeIDs") or {}, 1) or nil
	tree = C.Num(tree)
	if not tree then return nil, "no tree id" end
	local ok2, d = try(TR.GetGroupDisplayInfoByTreeID, tree)
	local displays = ok2 and d[1] or nil
	if type(displays) ~= "table" or C.IsSecret(displays) or #displays == 0 then return nil, "no tree groups" end
	local ids = {}
	for i, di in ipairs(displays) do ids[i] = field(di, "groupID") end
	local ok3, c = try(TR.GetGroupCurrencyInfo, cfg, ids)
	local infos = ok3 and c[1] or nil
	local trees = {}
	for i, di in ipairs(displays) do
		local name = field(di, "displayName")
		local pts = 0
		if type(infos) == "table" and not C.IsSecret(infos) then
			for _, gi in ipairs(infos) do
				if field(gi, "traitNodeGroupID") == ids[i] then
					local cur = field(field(gi, "currencyInfos") or {}, 1)
					pts = C.Num(field(cur, "spent")) or 0
				end
			end
		end
		trees[#trees + 1] = { name = type(name) == "string" and name or nil, points = pts }
	end
	return trees, "C_Traits"
end

-- spec key, state. state: "spec" | "unspecced" | "tie" | "unrecognized".
-- Every tree must be a known tree of the class, or no guess is made.
function Sp.PickSpec(class, trees)
	if type(trees) ~= "table" or not D.SPECS[class] then return nil, "unrecognized" end
	local total, best, bestKey, tie, n = 0, -1, nil, false, 0
	for _, t in ipairs(trees) do
		local k = D.SpecByTreeName(class, t.name)
		if not k then return nil, "unrecognized" end
		n = n + 1
		local pts = C.Num(t.points) or 0
		total = total + pts
		if pts > best then best, bestKey, tie = pts, k, false
		elseif pts == best then tie = true end
	end
	if n == 0 then return nil, "unrecognized" end
	if total == 0 then return nil, "unspecced" end
	if tie then return nil, "tie" end
	return bestKey, "spec"
end

------------------------------------------------------------------------
-- You
------------------------------------------------------------------------
function Sp.RefreshSelf()
	if C.InCombat() then return false end
	local class = C.PlayerClass()
	local trees = Sp.TreesFromConfig(nil)
	local key, state = nil, "unknown"
	if trees then key, state = Sp.PickSpec(class, trees) end
	local old = Sp.selfInfo.spec
	Sp.selfInfo = { spec = key, state = state, trees = trees }
	if old ~= key then ns.Fire("CRUSADER_SPEC_UPDATED") end
	return true
end

------------------------------------------------------------------------
-- Others: cache and inspect
------------------------------------------------------------------------
local function guidOf(unit)
	if type(unit) ~= "string" then return nil end
	local g = C.Call(C.Fn("UnitGUID"), unit)
	if type(g) == "string" then return g end
	return nil
end
Sp.GuidOf = guidOf

local function cacheCount()
	local n = 0
	for _ in pairs(cache) do n = n + 1 end
	return n
end

local function store(guid, entry)
	if cache[guid] == nil and cacheCount() >= Sp.MAX_CACHE then
		local oldest, at = nil, math.huge
		for g, e in pairs(cache) do if e.at < at then oldest, at = g, e.at end end
		if oldest then cache[oldest] = nil end
	end
	cache[guid] = entry
end

function Sp.Invalidate(guid)
	if guid then cache[guid] = nil; failed[guid] = nil end
end

function Sp.Reset()
	cache, failed, wanted, pending, lastNotify = {}, {}, {}, nil, -1e9
end

-- spec key or nil, source: "self" | "inspect" | "stale" | "heuristic" | "unknown"
function Sp.Get(unit, class, auras)
	if unit == "player" or C.UnitIsUnit(unit, "player") then
		if Sp.selfInfo.spec then return Sp.selfInfo.spec, "self" end
	else
		local guid = guidOf(unit)
		local e = guid and cache[guid]
		if e and e.class == class and e.spec then
			return e.spec, (C.Now() - e.at <= Sp.TTL) and "inspect" or "stale"
		end
	end
	local B = ns.Blessings
	if B and B.DetectSpec then
		local key = B.DetectSpec(unit, class, auras)
		if key then return key, "heuristic" end
	end
	return nil, "unknown"
end

local function inspectWindowOpen()
	for _, n in ipairs({ "InspectFrame", "PlayerSpellsFrame" }) do
		local f = _G[n]
		if type(f) == "table" and type(f.IsShown) == "function" then
			local ok, shown = pcall(f.IsShown, f)
			if ok and shown == true then return true end
		end
	end
	return false
end

-- Why we cannot ask right now (nil = we can).
function Sp.Blocked()
	if ns.db and ns.db.inspectSpecs == false then return "off" end
	if C.Restricted() then return "combat" end
	if inspectWindowOpen() then return "inspect window open" end
	if pending then return "waiting" end
	if C.Call(C.Fn("UnitIsDeadOrGhost"), "player") == true then return "dead" end
	return nil
end

local function unitEligible(unit, guid, now)
	if guidOf(unit) ~= guid then return false end
	if not C.UnitIsPlayer(unit) or not C.UnitUsable(unit) then return false end
	if C.Call(C.Fn("CanInspect"), unit) ~= true then return false end
	if C.Call(C.Fn("CheckInteractDistance"), unit, 1) == false then return false end
	if failed[guid] and now < failed[guid] then return false end
	return true
end

local function later(sec)
	C.After(sec, function() Sp.Pump() end)
end

local function finish(guid, unit, now)
	pending = nil
	wanted[guid] = nil
	local class = C.UnitClassToken(unit)
	local valid = C.Call(C.Fn("C_Traits", "HasValidInspectData"))
	if valid == false then failed[guid] = now + Sp.FAIL_COOLDOWN; return false end
	local cfgId = C.Call(function() return _G.Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID end)
	local trees = Sp.TreesFromConfig(C.Num(cfgId) or -1)
	if not trees then failed[guid] = now + Sp.FAIL_COOLDOWN; return false end
	local key, state = Sp.PickSpec(class, trees)
	store(guid, { class = class, spec = key, state = state, at = now, trees = trees })
	failed[guid] = nil
	ns.Fire("CRUSADER_SPEC_UPDATED")
	return true
end

-- The group unit token that currently has this GUID (or nil).
local function unitForGuid(guid)
	for _, u in ipairs(Sp.GroupUnits()) do
		if guidOf(u) == guid then return u end
	end
	if guidOf("target") == guid then return "target" end
	return nil
end

function Sp.OnInspectReady(_, guid)
	guid = clean(guid)
	if type(guid) ~= "string" then return end
	local now = C.Now()
	if pending and pending.guid == guid then
		local unit = pending.unit
		if guidOf(unit) ~= guid then unit = unitForGuid(guid) end
		if unit then finish(guid, unit, now) else pending = nil; failed[guid] = now + Sp.FAIL_COOLDOWN end
		later(Sp.GAP + 0.1)
		return
	end
	-- Someone else asked (you opened an inspect window, or another addon):
	-- reading the result costs nothing, but never starts or clears anything.
	if not pending and not C.Restricted() then
		local unit = unitForGuid(guid)
		if unit and wanted[guid] then finish(guid, unit, now) end
	end
end

function Sp.Pump()
	if pumping then return end
	pumping = true
	local ok, err = pcall(function()
		local now = C.Now()
		if pending and now - pending.at > Sp.TIMEOUT then
			failed[pending.guid] = now + Sp.FAIL_COOLDOWN
			pending = nil
		end
		for g, w in pairs(wanted) do
			if now - w.at > Sp.WANT_TTL then wanted[g] = nil end
		end
		if Sp.Blocked() then return end
		local wait = Sp.GAP - (now - lastNotify)
		local pick
		for g, w in pairs(wanted) do
			local e = cache[g]
			if e and now - e.at <= Sp.TTL then
				wanted[g] = nil
			elseif unitEligible(w.unit, g, now) and (not pick or w.seq < pick.seq) then
				pick = { guid = g, unit = w.unit, seq = w.seq }
			end
		end
		if not pick then return end
		if wait > 0 then later(wait + 0.05); return end
		lastNotify = now
		local called = try(_G.NotifyInspect, pick.unit)
		if not called then
			failed[pick.guid] = now + Sp.FAIL_COOLDOWN
			return
		end
		pending = { guid = pick.guid, unit = pick.unit, at = now }
		later(Sp.TIMEOUT + 0.5)
	end)
	pumping = false
	if not ok then ns.Debug("specs pump error", err) end
end

-- A row needs this unit's spec. Cheap; safe to call on every scan.
function Sp.Request(unit, class)
	if ns.db and ns.db.inspectSpecs == false then return end
	if unit == "player" or C.UnitIsUnit(unit, "player") then return end
	local guid = guidOf(unit)
	if not guid then return end
	local e = cache[guid]
	if e and e.class == class and C.Now() - e.at <= Sp.TTL then return end
	local w = wanted[guid]
	if w then
		w.unit, w.at = unit, C.Now()
	else
		seq = seq + 1
		wanted[guid] = { unit = unit, class = class, at = C.Now(), seq = seq }
	end
	Sp.Pump()
end

------------------------------------------------------------------------
-- Group helpers and reporting
------------------------------------------------------------------------
function Sp.GroupUnits()
	local out = { "player" }
	local n = C.GroupSize()
	if C.InRaid() then
		for i = 1, n do out[#out + 1] = "raid" .. i end
	elseif C.InGroup() then
		for i = 1, math.max(0, n - 1) do out[#out + 1] = "party" .. i end
	end
	return out
end

-- { name, class, spec, specName, source, age }
function Sp.Describe(unit)
	if not C.UnitExists(unit) then return nil end
	local class = C.UnitClassToken(unit)
	local spec, source = Sp.Get(unit, class, nil)
	local info = { unit = unit, name = C.UnitName(unit), class = class, spec = spec, source = source }
	info.specName = D.SpecName(class, spec)
	local guid = guidOf(unit)
	local e = guid and cache[guid]
	if e then info.age = C.Now() - e.at; info.state = e.state end
	return info
end

-- A unit token for "group", "target", a unit token or a member's name (any case); nil if none.
function Sp.FindUnits(which)
	if which == nil or which == "" or which == "group" then return Sp.GroupUnits() end
	if which == "target" or which == "player" then return { which } end
	local w = which:lower()
	local list = Sp.GroupUnits()
	list[#list + 1] = "target"
	for _, u in ipairs(list) do
		local n = C.UnitName(u)
		if type(n) == "string" and n:lower() == w then return { u } end
	end
	return nil
end

function Sp.Lines(which)
	local units = Sp.FindUnits(which)
	if not units then return { "No group member or target named '" .. tostring(which) .. "'." } end
	local out = {}
	for _, u in ipairs(units) do
		local d = Sp.Describe(u)
		if d then
			local line = string.format("%s (%s): %s [%s]", d.name or u, d.class or "?", d.specName or "unknown", d.source)
			local B = ns.Blessings
			if B and B.Assigned and C.UnitIsPlayer(u) then
				local role = B.Role(u)
				local key, _, reason = B.Assigned(d.name, d.class, d.spec, role)
				local b = key and ns.Spells.byKey[key]
				line = line .. string.format(", role %s -> %s (%s)", role and role:lower() or "none", b and b.short or "none", tostring(reason))
			end
			if d.state and d.state ~= "spec" and not d.spec then line = line .. " inspected: " .. d.state end
			if d.age then line = line .. string.format(", %ds ago", d.age) end
			out[#out + 1] = line
		end
	end
	local why = Sp.Blocked()
	out[#out + 1] = "inspect: " .. (why and ("paused (" .. why .. ")") or "ready")
	return out
end

function Sp.Counts()
	local w = 0
	for _ in pairs(wanted) do w = w + 1 end
	return cacheCount(), w, pending ~= nil
end

------------------------------------------------------------------------
-- Module
------------------------------------------------------------------------
ns.RegisterModule({
	id = "specs",
	OnEnable = function()
		Sp.RefreshSelf()
		local refresh = function() ns.OutOfCombat("specs:self", Sp.RefreshSelf) end
		for _, ev in ipairs({ "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "CHARACTER_POINTS_CHANGED",
			"TRAIT_CONFIG_UPDATED", "PLAYER_LEVEL_UP", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
			ns.On(ev, "specs", refresh)
		end
		-- The one documented talent-change event with a unit: forget that player's result.
		ns.On("PLAYER_SPECIALIZATION_CHANGED", "specs", function(_, unit)
			if unit == nil or unit == "player" then
				ns.OutOfCombat("specs:self", Sp.RefreshSelf)
			elseif type(unit) == "string" then
				Sp.Invalidate(guidOf(unit))
				ns.Fire("CRUSADER_SPEC_UPDATED")
			end
		end)
		ns.On("INSPECT_READY", "specs", Sp.OnInspectReady)
		ns.On("PLAYER_REGEN_ENABLED", "specs", function() Sp.Pump() end)
		ns.On("GROUP_ROSTER_UPDATE", "specs", function()
			local here = {}
			for _, u in ipairs(Sp.GroupUnits()) do local g = guidOf(u); if g then here[g] = true end end
			for g in pairs(wanted) do if not here[g] then wanted[g] = nil end end
			Sp.Pump()
		end)
	end,
})
