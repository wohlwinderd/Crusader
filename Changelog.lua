-- Crusader: Changelog.lua
-- In-game changelog (newest first) and the author credit line.
-- CHANGELOG.md mirrors these entries.
local _, ns = ...
local CL = {}
ns.Changelog = CL

CL.CREDIT = "by Raxxiety  twitch.tv/raxxiety"

CL.ENTRIES = {
	{
		version = "0.4.3",
		date = "December 21, 2026",
		new = {
			"New look for the main window: gold bevel and corner diamonds, a soft glow of Light from the top, and a Holy crest with a gold title in the header.",
			"Gold dividers with a diamond in the middle replace the flat hairlines under the header and the Aura strip.",
			"Blessing rows are shaded cards with a gold line along the top; the row you picked with right-click glows.",
			"The Wisdom / Might / Kings buttons are gold-toned and show each Blessing's icon (greyed out until you learn it). The 'All blessed' card sits on a soft glow.",
			"Sizes and spacing are unchanged. No new files: /reload is enough.",
		},
	},
	{
		version = "0.4.2",
		date = "December 17, 2026",
		new = {
			"Changed: the faded opacity is now a 'Fade opacity when not hovered' slider at the bottom of the left column in Options, under 'Low Symbol of Kings warning below'. It matches the other sliders: 0% to 100% in 5% steps, default 30%. The window follows it live, even in combat.",
			"Fixed: the v0.4.1 - / 30% / + stepper beside 'Fade when not hovered' could not be used properly, because the checkbox's click area stretched over the - button and clicking it toggled fade on and off. The stepper is removed and the checkbox is back to its normal width.",
			"/cru fade 20 (and the other /cru fade forms) work as in v0.4.1.",
			"No new files: /reload is enough.",
		},
	},
	{
		version = "0.4.1",
		date = "December 17, 2026",
		new = {
			"New: the faded opacity is adjustable. Options > a - / 30% / + stepper sits on the 'Fade when not hovered' row (5% steps, 0% to 100%). 0% hides the window completely until you hover it; 100% means no visible fade.",
			"/cru fade 20 (or /cru fade 20%, or /cru fade 0.2) sets the faded opacity; a decimal up to 1 counts as a fraction, anything else as a percent. Setting a level turns fade on if it was off. /cru fade, /cru fade on and /cru fade off work as before, and /cru status shows the level ('fades to 30%').",
			"The window moves to the new level at once, even in combat. Saved as fadeAlpha (default 0.30).",
			"No new files: /reload is enough.",
		},
	},
	{
		version = "0.4.0",
		date = "December 17, 2026",
		new = {
			"New: several Paladins in a group. Crusader now reads who cast each Blessing on a player (the aura's caster). A Blessing with no caster listed counts as yours.",
			"Auto gap-fill (default with 2+ Paladins): if you already have a Blessing on someone, Crusader keeps tracking yours. If not, it picks their best Blessing that another Paladin has not already put on them (tank: Kings, Might; healer: Wisdom, Kings; physical DPS: Might, Kings; casters: Wisdom, Kings), following the smart allowed sets and your saved choices. If other Paladins already cover everything that player can use, the row drops off (with Show whole group it shows as covered). Saved per-player choices and on-the-fly picks from the top buttons are kept as they are.",
			"New: group lock 'My Blessing'. A small pill in the header, left of Single/Greater, shows Auto, Kings, Might or Wisdom. Click it to cycle, right-click to go back to Auto. It appears when 2 or more Paladins are in the group, and stays while a lock is set so you can always clear it. Also /cru assign [auto|kings|might|wisdom] (alias /cru lockbless) and Options > My Blessing. Saved per character. A lock skips players who cannot use that Blessing (Might on a Mage, for example); saved per-player choices still win.",
			"With 2+ Paladins, rows are per player with single Blessings, even in Greater mode, so each gap is visible.",
			"Rows: Blessings from other Paladins show as tiny icons (13px, silver rim, slightly dimmed) just left of the timer. The player's name stops before them, so nothing overlaps at any width. Hover a row to see every Blessing on that player, who cast it and the time left, plus why Crusader picked yours (for example 'gap fill (Might covered)' or 'Group lock: Kings').",
			"Solo, or with no other Paladin in the group and no lock, everything works and looks as in v0.3.9.",
			"Fixed: 'Fade when not hovered' did nothing and the window stayed fully visible. Crusader asked the global MouseIsOver, which Forever 1.60.1 does not have, and treated the missing answer as 'hovered'. It now uses the window's own IsMouseOver, which also counts hovering its rows and buttons.",
			"No new files: /reload is enough.",
		},
	},
	{
		version = "0.3.9",
		date = "December 15, 2026",
		new = {
			"Changed: rows no longer print the Blessing name. Each row shows the Blessing's in-game icon (the spellbook icon, or the built-in fallback), the player's name in their class colour, and the time left when a Blessing is on. This fixes the crammed, cut-off text ('No Mi...', 'Kin...') from v0.3.8.",
			"Missing Blessing: the needed Blessing's icon is greyed and dimmed, with a coral rim and a small coral x. The tooltip still names the Blessing and why it was picked.",
			"Row clicks, right-click pick for the Wisdom / Might / Kings buttons, class colours, fade and Show whole group are unchanged.",
			"No new files: /reload is enough.",
		},
	},
	{
		version = "0.3.8",
		date = "December 15, 2026",
		new = {
			"New: each row now reads like a line of text: the player's name in their class colour, the Blessing on them (or 'Missing Might' in coral, 'No Might' when the window is narrow), and the time left when one is on. The old 'missing' word in the time column is gone.",
			"New: the window fades to about 30% while the mouse is not over it and returns to full on hover. Options > Fade when not hovered (on by default), /cru fade [on|off]. It never fades while unlocked or being resized, and it works in combat (only transparency changes).",
			"New: Wisdom, Might and Kings buttons under the header. Right-click a row to pick that player (gold rim), then click a button to give them that Blessing instead of the preset. With nobody picked the buttons cast on your target. A Blessing you have not learned is greyed out and does nothing. Right-click the row again to clear the pick.",
			"The pick holds while that Blessing is on the player, so the row will not nag you to put the preset back; once it falls off the preset returns. It is a one-off and is not saved.",
			"Because right-click now picks a player, the saved per-player Blessing moved: Ctrl-right-click changes it (or the class, in Greater mode) and Shift-right-click clears it.",
			"In combat the buttons keep the last pick and their targets; you cannot re-pick a player until combat ends (the pick and the buttons' unit and spell only change out of combat).",
			"New: Options > Show whole group, or /cru group [on|off]. The window lists every group member (just you when solo) with name, Blessing and timer, and stays up while all are blessed, including in cities. Off by default: the window still hides when nobody needs a Blessing. The list uses single Blessings even in Greater mode and shows up to 40 players.",
			"The Options check boxes sit slightly closer together to make room for the two new ones.",
			"No new files: /reload is enough.",
		},
	},
	{
		version = "0.3.7",
		date = "December 14, 2026",
		new = {
			"Changed: the automatic Blessing pick now uses the group role as well as the spec, so the addon decides for you. Order: your per-player choice, then a spec or class Blessing you changed yourself, then the role, then the detected spec's default, then the class default.",
			"Role rules: Tank gets Kings (Might if you have not learned Kings, or the spec default if Might is not allowed for that spec). Healer gets Wisdom. Damage dealer gets the detected spec's default (Might for physical specs, Wisdom for casters). A Warrior or Rogue marked Healer cannot get Wisdom, so the spec or class default is used.",
			"Examples: a Feral Druid tanking gets Kings, a Feral Druid as damage dealer gets Might. A Protection Paladin queued as damage dealer keeps Kings (its spec default). If the spec is unknown, the role still decides; a damage dealer with an unknown spec gets the class default.",
			"The role comes from the game's group role (UnitGroupRolesAssigned). No role, or NONE, counts as unknown. The window rescans when roles are assigned.",
			"Only Blessings you changed yourself beat the role. From v0.3.6, a saved spec or class value equal to its default is not treated as a choice; a value that differs, and a class set-all, are. Changing a spec in Options marks it as your choice even if you land on the default again; Shift-click resets it.",
			"Blessing row tooltips show why a Blessing was picked, e.g. 'Feral Druid (guessed) - Tank role', 'Fury Warrior - Fury spec', 'class default' or 'your choice'. /cru spec group adds the role and the pick with its reason.",
			"Crusader asks for a player's talents less often: a tank who gets Kings whatever the spec is not inspected.",
			"Greater Blessings still use the class value only.",
			"No new files. If you installed v0.3.6, /reload is enough. If you are coming from v0.3.5 or older, Specs.lua is new since v0.3.6, so quit and restart the game once.",
		},
	},
	{
		version = "0.3.6",
		date = "December 14, 2026",
		new = {
			"New: Blessings are now chosen per class AND per spec. Options > Blessings by class and spec: click a class to open its specs, click a Blessing to change it. The class row shows its Blessing, or Mixed when its specs differ; clicking the class row's Blessing sets all its specs at once. Shift-click a Blessing to go back to the default. Only one class is open at a time and the panel resizes to fit.",
			"Lookup order: player override, then the spec's assignment, then the class assignment, then the spec default. When a player's spec is not known, the class assignment (or the class default) is used.",
			"New defaults: Might for physical damage (Arms, Fury, all Rogue and Hunter specs, Retribution, Enhancement, Feral), Wisdom for casters and healers (Mage, Warlock, Priest, Holy Paladin, Elemental and Restoration Shaman, Balance and Restoration Druid), Kings for tanks (Protection Warrior and Paladin; Might if you do not know Kings yet). Unknown spec: Warrior, Rogue and Hunter get Might; Mage, Warlock and Priest get Wisdom; Paladin, Shaman and Druid get Wisdom.",
			"Only sensible Blessings are offered or cast: Warrior and Rogue never get Wisdom; Mage, Warlock, Priest, Holy Paladin, Elemental/Restoration Shaman and Balance/Restoration Druid never get Might; Hunter, Retribution and Protection Paladin, Enhancement Shaman and Feral Druid may get all three. Clicking only cycles through the allowed ones, and a saved value that is not allowed is ignored. The class row offers only Blessings every spec of that class may have (Paladin, Shaman and Druid: Wisdom or Kings; Warrior and Rogue: Might or Kings).",
			"Migration (once per character): a class assignment equal to the old default, Kings, is treated as unset so the new spec defaults apply. Any other class choice you made is copied to each spec of that class that may have it. Per-player overrides are kept.",
			"How specs are found: you, from your own talent trees. Group members: Crusader asks for their talents (NotifyInspect, then INSPECT_READY) only when a row needs a Blessing and the class result depends on spec, only out of combat, one player at a time at least 3 seconds apart, only for players in inspect range, and never while your Inspect or talent window is open. Results are cached per player for 15 minutes, then asked again, and forgotten when the game reports that player's spec changing. If an inspect gives nothing, Crusader falls back to the group role and, for your target, buffs, then to unknown. Crusader never clears or closes your own inspect window.",
			"New option 'Inspect group members for specs' (on by default). Off = role guesses only.",
			"Blessing row tooltips show the player's spec (e.g. Fury Warrior), and say when it is a guess or an older inspect.",
			"New: /cru spec group, /cru spec target and /cru spec <name> list the spec Crusader has for each player and where it came from (self, inspect, stale, heuristic, unknown). /cru spec alone still prints the raw talent API returns, plus the tree names Crusader looks for. /cru status gains a Specs line.",
			"The talent tree names (Arms, Fury, Protection, Holy, Retribution, Beast Mastery, Combat, Feral, Restoration and so on) are the standard names and could not be verified from the client files. A tree that does not match leaves the spec unknown, and the class default applies. /cru spec shows the real names.",
			"Greater Blessings use the class value only, since one cast covers a whole class.",
			"New file: Specs.lua. Because the Crusader.toc changed, quit and restart the game once; /reload alone will not load it.",
		},
	},
	{
		version = "0.3.5",
		date = "December 14, 2026",
		new = {
			"Fixed: in the compact layout, the Aura slot name (e.g. Devotion) and its status (e.g. Active) were drawn almost on top of each other. Both lines were anchored to the icon, which is only 18 px tall in the compact 26 px slot, too short for a 10 pt line above a 12 pt line.",
			"Both lines are now placed against the slot itself and centred as a pair with a 1 px gap: in the compact slot, 1 px above the name, 1 px between the lines and 2 px below the status. The slot height stays 26 and the text size is unchanged.",
			"The Righteous Fury slot uses the same placement. The roomy layout keeps its old look, within 1 px.",
			"Blessing rows and the status card have one line of text each, centred, so they were not affected in either layout.",
			"No new files: overwrite the Crusader folder and /reload.",
		},
	},
	{
		version = "0.3.4",
		date = "December 13, 2026",
		new = {
			"Changed: the Crusader window now hides until someone needs a Blessing. While it is on, it appears by itself as soon as you, a party or raid member, or a friendly target outside your group needs a Blessing, and hides again as soon as nobody does.",
			"A missing Aura or Righteous Fury no longer brings the window up by itself. The Aura strip still comes along whenever the window is visible.",
			"New option 'Always show window' (off by default, also in the minimap menu): keeps the old behaviour, with the window always visible and an 'All blessed' card when nobody needs a Blessing. The old 'All blessed', 'All blessed (city)' and 'No Blessings learned yet' cards only appear with this option on.",
			"Minimap left-click, /cru blessings, /cru auras and /cru vigil now switch the window on or off, and /cru show switches it on. With auto-hide, a window that is on can be hidden right now, so the toggle follows the on/off setting rather than what is on screen.",
			"While unlocked (/cru unlock) the window stays visible with sample content so you can move and resize it.",
			"Cities: the old city rule stays. While resting in a city or inn, a Blessing need from you or your group does not pop the window; only a friendly target who needs a Blessing does. 'Always show window' shows everything in cities.",
			"Existing characters keep the window on or off as they had it; the old pin is cleared once, so nobody stays pinned from before. A new character's window still starts off: switch it on once with the minimap button or /cru show.",
			"New: 'Compact layout' (on by default, also in the minimap menu). Blessing rows go from 27 to 22 tall (buttons 24 to 20), the header from 26 to 20, Aura strip slots from 32 to 26, side padding from 6 to 4, and the gaps get smaller. Text size is unchanged and the default width stays 310. Untick it for the old roomier layout. Layout changes wait until combat ends.",
			"Show, hide and layout changes still wait until combat ends.",
			"No new files: overwrite the Crusader folder and /reload.",
		},
		commands = { "Changed: /cru show, /cru blessings, /cru auras, /cru unlock" },
	},
	{
		version = "0.3.3",
		date = "December 13, 2026",
		new = {
			"Fixed: the Righteous Fury slot no longer shows for a Retribution or Holy Paladin. Crusader read your spec the way classic clients do, but Forever keeps the class as one entry named 'Paladin' with 0 points and holds the three trees (Holy, Protection, Retribution) in its trait system, so every Paladin looked unspecced.",
			"Your spec is now read the way Forever's own talent window reads it: the active talent config, its trees, and the points spent in each. The tree with the most points decides, matched by name. The slot stays only when Protection clearly leads, or when you have spent no talent points anywhere.",
			"Safe default: Retribution or Holy ahead, a tie with Protection, or talent info Crusader cannot read all hide the slot instead of showing it by mistake.",
			"The spec is also re-checked when your talent config updates (TRAIT_CONFIG_UPDATED), besides talents, spec changes and level up, out of combat only.",
			"/cru spec now prints the raw returns of every talent/spec call Crusader tries, in short lines, so one paste shows what your client gives. Please paste it if the slot still looks wrong.",
			"No new files: overwrite the Crusader folder and /reload.",
		},
		commands = { "Changed: /cru spec" },
	},
	{
		version = "0.3.2",
		date = "December 13, 2026",
		new = {
			"New: the Righteous Fury slot only shows when it makes sense for your spec. It is hidden until you learn Righteous Fury (level 10). Once learned it shows while you have not chosen a spec, and for Protection. If you pick Retribution or Holy, it disappears and the Aura slot fills the strip.",
			"Your spec is read from your talent trees: the tree with the most points, identified by name (Holy, Protection, Retribution). With no points spent, or no readable spec info, you count as unspecced. /cru spec prints exactly what Crusader sees.",
			"The spec is checked again when talents change, when you switch talent builds, on level up and when spells change, out of combat only.",
			"The 'Watch Righteous Fury' option is now 'Watch Righteous Fury (Protection)' and is on by default, so Protection players see the slot without turning it on. Untick it to hide the slot entirely. Existing characters get it switched on once with this update.",
			"Changed: the default window width is now 310 (was 240), the width where 'Righteous Fury' and 'RF Off' fit. Widths you saved stay as they are; /cru reset and the Options reset button restore 310. The 200-420 bounds are unchanged.",
			"No new files: overwrite the Crusader folder and /reload.",
		},
		commands = { "New: /cru spec" },
	},
	{
		version = "0.3.1",
		date = "December 13, 2026",
		new = {
			"New: a small gold resize grip in the bottom-right corner of the Crusader window. It appears while the window is unlocked (/cru unlock). Drag it left or right to change the width, between 200 and 420; the height still follows the content.",
			"Everything reflows with the width: the Aura strip slots split it evenly, Blessing rows and the status card stretch, and long names and the 'Righteous Fury' label get more room. Widen the window a little to read 'Righteous Fury' in full.",
			"The width is saved per character with the position and scale. /cru reset and the Options reset button restore the default width (240).",
			"Resizing works only out of combat. If combat starts mid-drag, the drag stops and the width is kept.",
			"Fix: the minimap button is now named CrusaderMinimapButton, so minimap button managers can find and collect it. It keeps the Minimap as its parent, the standard 31x31 size, its .icon texture and the tracking-border ring.",
			"Once a manager moves the button into its own bar, Crusader no longer re-anchors it or drags it round the minimap. The right-click menu is named CrusaderMinimapMenu.",
			"No new files: overwrite the Crusader folder and /reload.",
		},
	},
	{
		version = "0.3.0",
		date = "December 13, 2026",
		new = {
			"One window: the Oath Bar and the Aura Bar are now a single Crusader window. Top to bottom: the header (title, Single/Greater pill, Symbols badge), a slim Aura strip, a gold hairline, then the Blessing rows (target row first, marked [T]) or the 'All blessed' status card.",
			"The Aura strip holds your Aura slot and, when 'Watch Righteous Fury' is on, the Righteous Fury slot. Same states, tooltips and clicks as before: left-click casts, right-click (out of combat) cycles Auras. Turn the whole strip off with 'Show Aura strip' and the window closes the gap.",
			"One toggle: the minimap button, /cru show, /cru blessings and /cru auras (alias /cru vigil) all show or hide the one window. 'Show Crusader window', 'Show Aura strip', 'Watch Righteous Fury' and 'Show friendly target' are in Options and the minimap menu.",
			"When the window is not pinned it still hides in cities and when nothing is actionable, but a missing Aura (or a watched Righteous Fury that is off) now brings it up (not in a city). The friendly target row still shows in cities.",
			"Your saved Oath Bar position, scale and on/pinned state carry over to the window, so it appears where you already put the Oath Bar. A single position and scale (mouse wheel, 0.5-2.0) are saved per character.",
			"Names on rows and in tooltip titles no longer show the -Realm suffix. Overrides and timers still use the full name.",
			"The window is a little wider (240) so two Aura slots fit side by side.",
			"No new files: overwrite the Crusader folder and /reload.",
		},
		commands = { "Changed: /cru blessings, /cru auras and /cru vigil all toggle the one window" },
	},
	{
		version = "0.2.1",
		date = "December 13, 2026",
		new = {
			"New: target a friendly player who is not in your group and the Oath Bar adds a row for them with a suggested Blessing. Click it to cast; it disappears the moment they are blessed or you deselect them.",
			"The suggestion follows class and spec. Spec comes only from instant clues, never an inspect: Druid forms or Rage/Energy (Feral) and Moonkin Form (Balance), Righteous Fury (Protection Paladin), Seal of Command (Retribution Paladin), Shadowform (Shadow Priest), and an assigned Tank or Healer role. Melee classes lean Might, casters lean Wisdom, Kings first when you know it.",
			"Target rows always cast a single Blessing, never a Greater Blessing, even in Greater mode. They are marked with a rose [T] and a faint rose tint, and show even in a city when the Oath Bar is on.",
			"Right-click a target row (out of combat) to give that player a different Blessing; shift-right-click returns to the suggestion. Tooltip reads 'Friendly target - Feral Druid', 'Suggested: Blessing of Might'.",
			"On by default. Switch it off with 'Show friendly target on Oath Bar' in Options or the minimap right-click menu.",
			"Secret-safe: nothing is read in combat or while auras are hidden, and Crusader never calls NotifyInspect. The row freezes with the rest of the bar and refreshes when combat ends. A secure row keeps casting on 'target', so if you change target mid-fight, the button follows your new target until combat ends.",
			"No new files: overwrite the Crusader folder and /reload.",
		},
	},
	{
		version = "0.2.0",
		date = "December 13, 2026",
		new = {
			"New: the Aura Bar, a compact strip in the same obsidian-and-gold style as the Oath Bar. It shows your active Paladin Aura with a gold rim, or your preferred Aura dimmed under a coral 'No Aura' alert so you never forget one.",
			"Left-click the Aura slot to cast your preferred Aura; right-click (out of combat) to cycle through the Auras you know. The choice is saved per character.",
			"Optional Righteous Fury watch for tanks (off by default): gold rim with minutes left, coral 'RF Off' when it is missing, left-click to cast it. Righteous Fury is a 30-minute buff on Forever 1.60.1.",
			"Only Auras you have learned appear: Devotion, Retribution, Concentration and the Shadow, Frost and Fire Resistance Auras. Sanctity and Crusader Aura do not exist on Forever 1.60.1.",
			"Turn it on with /cru auras (or /cru vigil), the minimap menu ('Show Aura Bar', 'Watch Righteous Fury') or Options. It moves, locks and scales (0.5-2.0) like the Oath Bar.",
			"/cru spells now lists your Auras and Righteous Fury as well as your Blessings.",
			"Secret-safe like the Oath Bar: nothing is scanned in combat, the strip keeps its last known state, rescans after combat, and falls back to your own casts when auras cannot be read.",
			"This update adds a new file: fully restart the game once (/reload will not load it).",
		},
		commands = { "New: /cru auras (alias /cru vigil)" },
	},
	{
		version = "0.1.1",
		date = "December 13, 2026",
		new = {
			"Icons are trimmed (no blurry default border) and sit in crisp 1px gold slots, including the minimap button.",
			"Oath Bar redesign: obsidian gradient panel with drop shadow, gold rim and a rose-pink top accent; tinted header with a gold hairline, a Single/Greater mode pill and a Symbol of Kings badge.",
			"Row cards with alternating dark fills, soft gold hover glow, class-coloured names that truncate cleanly, coral 'missing' and soft-gold timers, and an urgency bar along the bottom of each row.",
			"Row tooltip: 'Left-click: Cast <Blessing> on <Unit>' and (out of combat) 'Right-click: Change Blessing'.",
			"Minimap menu and Options page share the same obsidian-and-gold look; the unlock drag hint is now a neat tab above the frame.",
			"New command: /cru show.",
		},
		fixes = {
			"left-clicking the minimap button now ALWAYS shows or hides the Oath Bar. Before, the bar also hid itself in cities and when everyone was blessed, so the click seemed to do nothing. A bar you switch on (minimap click, /cru blessings, /cru show, menu, Options) stays visible and shows an 'All blessed' status line when nobody needs a Blessing.",
			"Blessings you have not learned (and the unlocked sample rows) show their real Blessing icon instead of a question mark; learned Blessings still use the icon from your spellbook.",
		},
	},
	{
		version = "0.1.0",
		date = "December 13, 2026",
		new = {
			"First release: the Oath Bar Blessing manager for WoW: Forever 1.60.1.",
			"Blessing of Might, Wisdom and Kings (and their Greater versions) found by name in your spellbook, highest rank.",
			"Smart class defaults (Kings first; Might for melee, Wisdom for casters) with per-class and per-player overrides.",
			"Oath Bar lists only the people (or classes, in Greater mode) whose Blessing is missing or has under 5 minutes left. Click to cast, right-click to change the Blessing.",
			"Auto, Single and Greater modes; Symbol of Kings count with a low-reagent mark in Greater mode.",
			"Secret-safe: aura scans stop while C_Secrets hides auras, the bar keeps its last known state and rescans after combat or restrictions.",
			"Movable, lockable, scalable (0.5-2.0) Oath Bar; hides in cities; minimap button; Options, Changelog and Commands pages.",
		},
		commands = { "/crusader or /cru: help, status, blessings, mode, unlock, lock, reset, spells, options" },
	},
}

function CL.ApplyCredit(fs)
	if fs and fs.SetText then fs:SetText(CL.CREDIT) end
end

function CL.Text()
	local out = {}
	for _, e in ipairs(CL.ENTRIES) do
		out[#out + 1] = "|cff" .. ns.GOLD .. "v" .. e.version .. "|r  " .. e.date
		for _, l in ipairs(e.new or {}) do out[#out + 1] = "  - " .. l end
		for _, l in ipairs(e.fixes or {}) do out[#out + 1] = "  - Fix: " .. l end
		for _, l in ipairs(e.commands or {}) do out[#out + 1] = "  - " .. l end
		out[#out + 1] = ""
	end
	return table.concat(out, "\n")
end
