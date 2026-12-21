-- Crusader: MinimapButton.lua
-- Standalone button on the minimap rim (no LibDBIcon). Angle saved per
-- character. Left-click shows or hides the Crusader window; drag moves it round
-- the rim; right-click opens a menu. Toggles keep the menu open and update
-- their tick; it closes on an outside click, a second right-click, or
-- choosing Options, Commands or Changelog.
local _, ns = ...
local C = ns.Compat
local UI = ns.UI
local MB = {}
ns.MinimapButton = MB

local ICON = "Interface\\Icons\\Spell_Magic_MageArmor" -- shown until the Kings icon is read from your spellbook
local MENU_W, MENU_HEADER_H, MENU_ROW_H = 236, 24, 20
local button, menu, catcher

-- True while the button is still a child of Minimap. A minimap button
-- manager may reparent it; then Crusader must not re-anchor it.
function MB.OnMinimap()
	if not button then return false end
	if type(button.GetParent) ~= "function" then return true end
	local ok, p = pcall(button.GetParent, button)
	if not ok then return true end
	return p == nil or p == _G.Minimap
end

local function angle()
	local a = C.Num(ns.Data.CharGet("minimapAngle"))
	return a or 200
end

function MB.UpdatePosition()
	if not button or not _G.Minimap then return end
	if not MB.OnMinimap() then return end -- a button manager owns it now: leave its position alone
	local a = math.rad(angle())
	local mw = C.Num((Minimap:GetWidth())) or 140
	local r = mw / 2 + 2
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function MB.HideMenu()
	if menu then menu:Hide() end
	if catcher then catcher:Hide() end
end

MB.ENTRIES = {
	{ label = "Show Crusader window", get = function() return ns.chardb.windowEnabled == true end,
		set = function(v) ns.Blessings.SetWindowEnabled(v) end },
	{ label = "Always show window", get = function() return ns.db.alwaysShow == true end,
		set = function(v) ns.Blessings.SetAlwaysShow(v) end },
	{ label = "Compact layout", get = function() return ns.db.compact ~= false end,
		set = function(v) ns.Blessings.SetCompact(v) end },
	{ label = "Show Aura strip", get = function() return ns.chardb.showAuras ~= false end,
		set = function(v) ns.Vigil.SetShowAuras(v) end },
	{ label = "Watch Righteous Fury (Protection)", get = function() return ns.chardb.watchRF == true end,
		set = function(v) ns.Vigil.SetWatchRF(v) end },
	{ label = "Show friendly target", get = function() return ns.db.blessTarget == true end,
		set = function(v) ns.Blessings.SetBlessTarget(v) end },
	{ label = "Lock frames", get = function() return UI.IsLocked() end,
		set = function(v) UI.SetLocked(v) end },
	{ label = "Hide in cities", get = function() return ns.db.hideInCities ~= false end,
		set = function(v) ns.Data.Set("hideInCities", v); ns.Blessings.Render() end },
	{ label = "Quiet mode", get = function() return ns.db.quiet ~= false end,
		set = function(v) ns.Data.Set("quiet", v) end },
	{ label = function() return "Mode: " .. ns.db.mode end, cycle = function() ns.Blessings.SetMode(nil) end },
	{ label = "Options", separator = true, action = function() ns.Options.Open() end },
	{ label = "Commands", action = function() ns.Options.Open("commands") end },
	{ label = "Changelog", action = function() ns.Options.Open("changelog") end },
}

local function labelOf(e) return type(e.label) == "function" and e.label() or e.label end

local function refreshMenu()
	if not menu then return end
	for _, row in ipairs(menu.rows) do
		row.text:SetText(labelOf(row.entry))
		if row.tick then row.tick:SetShown(row.entry.get() and true or false) end
	end
end
MB.RefreshMenu = refreshMenu

local function buildMenu()
	if menu then return menu end
	menu = CreateFrame("Frame", "CrusaderMinimapMenu", UIParent)
	menu:SetFrameStrata("DIALOG")
	menu:SetClampedToScreen(true)
	menu.rows = {}
	UI.Skin(menu, 0.97, true)
	UI.HeaderStrip(menu, MENU_HEADER_H)
	menu.title = UI.Text(menu, "header")
	menu.title:SetPoint("TOPLEFT", 9, -6)
	menu.title:SetTextColor(UI.PINK[1], UI.PINK[2], UI.PINK[3])
	menu.title:SetText("Crusader")
	menu.version = UI.Text(menu, "small")
	menu.version:SetPoint("TOPRIGHT", -8, -8)
	menu.version:SetJustifyH("RIGHT")
	menu.version:SetTextColor(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3])
	menu.version:SetText("v" .. tostring(ns.VERSION))
	local y = MENU_HEADER_H + 4
	for i, e in ipairs(MB.ENTRIES) do
		if e.separator then
			local sep = menu:CreateTexture(nil, "ARTWORK")
			sep:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -(y + 3))
			sep:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -8, -(y + 3))
			sep:SetHeight(1)
			sep:SetColorTexture(UI.GOLD[1], UI.GOLD[2], UI.GOLD[3], 0.35)
			y = y + 7
		end
		local row = CreateFrame("Button", nil, menu)
		row:SetSize(MENU_W - 12, MENU_ROW_H)
		row:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -y)
		row.entry = e
		row.text = UI.Text(row, "normal")
		row.text:SetPoint("LEFT", 24, 0)
		UI.Hover(row)
		if e.get then
			local box = CreateFrame("Frame", nil, row)
			box:SetSize(12, 12)
			box:SetPoint("LEFT", 6, 0)
			local well = box:CreateTexture(nil, "BACKGROUND")
			well:SetAllPoints(box)
			well:SetColorTexture(0, 0, 0, 0.8)
			UI.Border(box, UI.GOLD, 0.9, 0)
			row.tick = box:CreateTexture(nil, "OVERLAY")
			row.tick:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
			row.tick:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
			row.tick:SetColorTexture(UI.PINK[1], UI.PINK[2], UI.PINK[3], 1)
		end
		row:SetScript("OnClick", function()
			if e.set then e.set(not e.get()); refreshMenu()
			elseif e.cycle then e.cycle(); refreshMenu()
			elseif e.action then MB.HideMenu(); e.action() end
		end)
		menu.rows[#menu.rows + 1] = row
		y = y + MENU_ROW_H
	end
	menu:SetSize(MENU_W, y + 5)
	menu:Hide()
	catcher = CreateFrame("Button", nil, UIParent)
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("DIALOG")
	catcher:SetFrameLevel(1)
	catcher:RegisterForClicks("AnyUp")
	catcher:SetScript("OnClick", MB.HideMenu)
	catcher:Hide()
	return menu
end

function MB.ToggleMenu()
	buildMenu()
	if menu:IsShown() then MB.HideMenu(); return false end
	menu:ClearAllPoints()
	menu:SetPoint("TOPRIGHT", button, "BOTTOMLEFT", 0, 0) -- top edge pinned
	refreshMenu()
	catcher:Show()
	menu:SetFrameLevel(10)
	menu:Show()
	return true
end
function MB.Menu() return menu end

local function create()
	if button or not _G.Minimap then return button end
	-- Named (global CrusaderMinimapButton) so minimap button managers find it.
	button = CreateFrame("Button", ns.NAME .. "MinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(20, 20)
	button.icon:SetPoint("CENTER")
	button.icon:SetTexture((ns.Spells and ns.Spells.Icon("kings")) or ICON)
	UI.Trim(button.icon)
	button.ring = button:CreateTexture(nil, "OVERLAY")
	button.ring:SetSize(52, 52)
	button.ring:SetPoint("TOPLEFT")
	button.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	button:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then MB.ToggleMenu()
		else MB.HideMenu(); ns.Blessings.ToggleWindow() end
	end)
	button:SetScript("OnDragStart", function(self)
		if not MB.OnMinimap() then return end
		self:SetScript("OnUpdate", function()
			if not MB.OnMinimap() then self:SetScript("OnUpdate", nil); return end
			local mx, my = Minimap:GetCenter()
			local cx, cy = C.Call(C.Fn("GetCursorPosition"))
			if type(mx) ~= "number" or type(cx) ~= "number" then return end
			local s = Minimap:GetEffectiveScale() or 1
			ns.Data.CharSet("minimapAngle", math.deg(math.atan2(cy / s - my, cx / s - mx)))
			MB.UpdatePosition()
		end)
	end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	UI.AttachTooltip(button, "Crusader", { "Left-click: switch the Crusader window on or off", "Right-click: menu", "Drag: move this button" })
	return button
end

function MB.Refresh()
	if not ns.db then return end
	if ns.db.minimapButton == false then
		if button then button:Hide() end
		MB.HideMenu()
		return
	end
	create()
	if button then
		local icon = ns.Spells and ns.Spells.Icon("kings")
		if icon then button.icon:SetTexture(icon); UI.Trim(button.icon) end
		MB.UpdatePosition()
		button:Show()
	end
end
function MB.Button() return button end
