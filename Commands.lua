-- Crusader: Commands.lua
-- One command table drives /crusader and /cru, the help text, and the
-- Options > Crusader > Commands page.
local _, ns = ...
local C = ns.Compat
local Commands = {}
ns.Commands = Commands

local function onOff(v) return v and "on" or "off" end

Commands.LIST = {
	{ cmd = "help", desc = "List every command.", fn = function() Commands.PrintHelp() end },
	{ cmd = "status", desc = "Mode, Blessings known, reagents and what the Crusader window is showing.", fn = function() Commands.Status() end },
	{ cmd = "blessings", aliases = { "auras", "vigil" }, desc = "Switch the Crusader window on or off (minimap left-click does the same). On: it appears whenever someone needs a Blessing, or always with 'Always show window'.", fn = function()
		local on = ns.Blessings.ToggleWindow()
		ns.Print("Crusader window " .. (on and ("on" .. ns.Blessings.OnHint()) or "off") .. ".")
	end },
	{ cmd = "show", desc = "Switch the Crusader window on. It shows when someone needs a Blessing and hides when nobody does ('Always show window' keeps it visible).", fn = function()
		ns.Blessings.SetWindowEnabled(true)
		ns.Print("Crusader window on" .. ns.Blessings.OnHint() .. ".")
	end },
	{ cmd = "mode", args = "[auto|single|greater]", desc = "Blessing mode. Auto: single-target solo and in parties, Greater in raids. No argument cycles.", fn = function(arg)
		local m = ns.Blessings.SetMode(arg ~= "" and arg or nil)
		if not m then ns.Print("Unknown mode '" .. tostring(arg) .. "'. Use auto, single or greater."); return end
		ns.Print("Mode: " .. m .. " (now using " .. ns.Blessings.EffectiveMode() .. ").")
	end },
	{ cmd = "group", args = "[on|off]", desc = "Show the whole group in the window (name, Blessing, timer) instead of only people who need a Blessing. No argument toggles.", fn = function(arg)
		local on = ns.Blessings.SetShowGroup(arg == "" and not ns.Blessings.ShowGroup() or arg == "on")
		ns.Print("Whole group: " .. (on and "on" or "off") .. ".")
	end },
	{ cmd = "fade", args = "[on|off|0-100]", desc = "Fade the window when the mouse is not over it. No argument toggles; on/off sets it. A number sets the faded opacity: 0-100 percent (/cru fade 20, /cru fade 0, /cru fade 50%), or a decimal up to 1 (/cru fade 0.2). Setting a level turns fade on.", fn = function(arg)
		local B = ns.Blessings
		if arg ~= "" and arg ~= "on" and arg ~= "off" then
			local pct = arg:match("^(%d+%.?%d*)%%$")
			local n = C.Num(pct or arg)
			if not n then ns.Print("Use /cru fade on, /cru fade off, or a level such as /cru fade 20 (0-100%)."); return end
			local level
			if pct then level = n / 100
			elseif arg:find(".", 1, true) and n <= 1 then level = n
			else level = n / 100 end
			if not B.FadeOn() then B.SetFade(true) end
			local v = B.SetFadeLevel(level)
			ns.Print("Fade: on, " .. math.floor(v * 100 + 0.5) .. "% opacity when not hovered.")
			return
		end
		local on = B.SetFade(arg == "" and not B.FadeOn() or arg == "on")
		ns.Print("Fade: " .. (on and ("on, " .. B.FadePercent() .. "% when not hovered") or "off") .. ".")
	end },
	{ cmd = "assign", aliases = { "lockbless" }, args = "[auto|kings|might|wisdom]", desc = "Group lock for several Paladins: the Blessing you cover. Auto fills the gaps other Paladins leave. No argument cycles; saved per character.", fn = function(arg)
		local B = ns.Blessings
		local v, err = B.SetMyBlessing(arg ~= "" and arg or nil)
		if not v then
			if err == "unlearned" then ns.Print("You have not learned Blessing of " .. tostring(arg):gsub("^%l", string.upper) .. " yet.")
			else ns.Print("Unknown Blessing '" .. tostring(arg) .. "'. Use auto, kings, might or wisdom.") end
			return
		end
		ns.Print("My Blessing: " .. (v == "auto" and "Auto" or ns.Blessings.BlessShort(v)) .. " (Paladins in group: " .. B.PaladinCount() .. ").")
	end },
	{ cmd = "unlock", desc = "Unlock the Crusader window: it stays visible with sample content so you can drag, scale and resize it.", fn = function()
		ns.UI.SetLocked(false)
		ns.Print("Unlocked. Drag the pink box, mouse wheel to scale. /cru lock when done.")
	end },
	{ cmd = "lock", desc = "Lock the window in place.", fn = function()
		ns.UI.SetLocked(true)
		ns.Print("Locked.")
	end },
	{ cmd = "reset", desc = "Put the window back at its default spot and scale.", fn = function()
		ns.UI.ResetAll()
		ns.Print("Position and scale reset.")
	end },
	{ cmd = "spells", desc = "Print the Blessings, Auras and Righteous Fury found in your spellbook (name, rank, id) and your Symbol of Kings count.", fn = function()
		ns.Spells.Refresh()
		ns.Spells.Dump()
	end },
	{ cmd = "spec", args = "[group|target|<name>]", desc = "No argument: print the raw talent/spec API returns Crusader sees (and the Righteous Fury slot). With group, target or a member's name: the spec Crusader has for each, and where it came from (self, inspect, stale, heuristic, unknown).", fn = function(arg)
		if arg ~= nil and arg ~= "" then
			ns.Print("Specs (/cru spec " .. arg .. "), v" .. ns.VERSION .. ":")
			for _, line in ipairs(ns.Specs.Lines(arg)) do ns.Print("  " .. line) end
			return
		end
		ns.Print("Spec detection (/cru spec), v" .. ns.VERSION .. ":")
		for _, line in ipairs(ns.Vigil.SpecReport()) do ns.Print("  " .. line) end
		local own = ns.Specs.selfInfo
		local class = C.PlayerClass()
		ns.Print("  Crusader reads you as: " .. (ns.Data.SpecName(class, own.spec) or "unknown") .. " (" .. tostring(own.state) .. ")")
		local names = {}
		for _, s in ipairs((ns.Data.SPECS[class] or { specs = {} }).specs) do names[#names + 1] = s.name end
		ns.Print("  Tree names Crusader looks for (unverified): " .. table.concat(names, ", "))
	end },
	{ cmd = "options", desc = "Open Options > AddOns > Crusader.", fn = function() ns.Options.Open() end },
	{ cmd = "quiet", args = "[on|off]", desc = "Quiet mode: no chat lines unless you type a command (on by default).", fn = function(arg)
		local v = arg == "" and not (ns.db.quiet ~= false) or arg == "on"
		ns.Data.Set("quiet", v)
		ns.Print("Quiet mode " .. onOff(v) .. ".")
	end },
	{ cmd = "debug", desc = "Toggle debug lines.", fn = function()
		ns.Data.Set("debug", not ns.db.debug)
		ns.Print("Debug " .. onOff(ns.db.debug) .. ".")
	end },
}

Commands.byCmd = {}
for _, e in ipairs(Commands.LIST) do
	Commands.byCmd[e.cmd] = e
	for _, alias in ipairs(e.aliases or {}) do Commands.byCmd[alias] = e end
end

function Commands.HelpLines()
	local out = {}
	for _, e in ipairs(Commands.LIST) do
		out[#out + 1] = "/cru " .. e.cmd .. (e.args and (" " .. e.args) or "") .. " - " .. e.desc ..
			(e.aliases and (" (also /cru " .. table.concat(e.aliases, ", /cru ") .. ")") or "")
	end
	return out
end

function Commands.PrintHelp()
	ns.Print("v" .. ns.VERSION .. " commands (/crusader or /cru):")
	for _, l in ipairs(Commands.HelpLines()) do ns.Print(l) end
end

function Commands.StatusLines()
	local B, S, V = ns.Blessings, ns.Spells, ns.Vigil
	local known = {}
	for _, k in ipairs(S.KnownBuffKeys()) do known[#known + 1] = S.byKey[k].short .. (S.GreaterKnown(k) and "+G" or "") end
	local n = C.ItemCount(S.SYMBOL_OF_KINGS)
	local auras = {}
	for _, k in ipairs(S.KnownAuraKeys()) do auras[#auras + 1] = S.AuraShort(k) end
	local st = V.state
	local active = st.auraMode == "unknown" and "hidden" or (st.aura and S.AuraShort(st.aura) or "none")
	return {
		"Mode: " .. tostring(ns.db.mode) .. " (using " .. B.EffectiveMode() .. ", group: " .. B.GroupKind() .. ")",
		"Blessings known: " .. (#known > 0 and table.concat(known, ", ") or "none yet"),
		"Symbol of Kings: " .. (n and tostring(n) or "unknown") .. (B.ReagentLow() and " (low)" or ""),
		"Window: " .. (ns.chardb.windowEnabled and "on" or "off") .. (B.Window() and B.Window():IsShown() and ", visible now" or ", hidden now") ..
			", " .. (B.AlwaysShow() and "always shown" or "auto-hide") .. (B.ShowGroup() and ", whole group" or "") .. (B.MyBlessing() ~= "auto" and (", my Blessing: " .. B.BlessShort(B.MyBlessing())) or (B.PaladinCount() >= 2 and ", my Blessing: Auto" or "")) .. (B.FadeOn() and (", fades to " .. B.FadePercent() .. "%") or "") .. ", " .. (B.Compact() and "compact" or "normal") .. " layout, " ..
			(ns.UI.IsLocked() and "locked" or "unlocked") ..
			", " .. #B.rows .. " to bless" .. (B.frozen and " (frozen: combat or restrictions)" or "") ..
			", refresh under " .. ns.db.threshold .. "s",
		"Specs: you are " .. (ns.Data.SpecName(C.PlayerClass(), ns.Specs.selfInfo.spec) or "unknown") .. "; " .. (function()
			local cached, wanted, waiting = ns.Specs.Counts()
			local why = ns.Specs.Blocked()
			return cached .. " inspected, " .. wanted .. " waiting, inspect " .. (why and ("paused (" .. why .. ")") or "ready")
		end)() .. ". /cru spec group lists them.",
		"Auras known: " .. (#auras > 0 and table.concat(auras, ", ") or "none yet") .. "; active: " .. active,
		"Aura strip: " .. (ns.chardb.showAuras ~= false and "on" or "off") .. ", Righteous Fury watch " .. (ns.chardb.watchRF and "on" or "off") ..
			(S.RFKnown() and "" or " (not learned)") .. (V.frozen and " (frozen: combat or restrictions)" or ""),
	}
end

function Commands.Status()
	for _, l in ipairs(Commands.StatusLines()) do ns.Print(l) end
end

function Commands.Run(msg)
	if not ns.isPaladin or not ns.ready then return end
	msg = type(msg) == "string" and msg or ""
	local cmd, arg = msg:match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	arg = (arg or ""):lower()
	if cmd == "" then cmd = "help" end
	local e = Commands.byCmd[cmd]
	if not e then
		ns.Print("Unknown command '" .. cmd .. "'. /cru help lists them.")
		return
	end
	local ok, err = pcall(e.fn, arg)
	if not ok then ns.Print("Command failed: " .. tostring(err)) end
end
