-- Crusader: Core.lua (loads last)
-- Start-up. Crusader is completely silent on other classes: if the class
-- is already known at load and is not Paladin, nothing is created at all.
-- Otherwise one gate frame waits for PLAYER_LOGIN; on a non-Paladin it
-- unregisters and stops, with no other frames, events, slash commands or
-- SavedVariables touched.
local ADDON, ns = ...
local C = ns.Compat

local function start()
	if ns.ready then return end
	ns.isPaladin = true
	ns.Data.Init()
	ns.EnsureBus()
	ns.On("PLAYER_REGEN_ENABLED", "combatqueue", function() ns.FlushQueue() end)
	ns.On("CRUSADER_SETTING_CHANGED", "core", function(_, key)
		if key == "locked" then ns.UI.ApplyAll() end
	end)
	-- Slash commands: /crusader and /cru (registered for Paladins only).
	for i, s in ipairs(ns.SLASH) do _G["SLASH_CRUSADER" .. i] = s end
	if type(_G.SlashCmdList) == "table" then _G.SlashCmdList.CRUSADER = function(msg) ns.Commands.Run(msg) end end
	ns.Spells.Refresh()
	ns.ready = true
	ns.Options.Init()
	ns.MinimapButton.Refresh()
	ns.EnableModules()
	ns.UI.ApplyAll()
	ns.Debug("started v" .. ns.VERSION)
end

local gate
local function boot()
	if gate then
		pcall(gate.UnregisterAllEvents, gate)
		gate:SetScript("OnEvent", nil)
	end
	if C.PlayerClass() ~= "PALADIN" then
		ns.isPaladin = false
		return false
	end
	start()
	return true
end
ns.Start = boot

local known = C.PlayerClass()
if known == nil or known == "PALADIN" then
	gate = CreateFrame("Frame")
	gate:RegisterEvent("PLAYER_LOGIN")
	gate:SetScript("OnEvent", boot)
end
