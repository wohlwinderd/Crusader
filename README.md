# Crusader

Standalone Paladin class addon for **WoW: Forever** (1.60.1, interface 16001), built around effortless Blessing management, with your Aura and Righteous Fury in the same window. No other addons or libraries needed.

Made by Raxxiety — twitch.tv/raxxiety. GPL-3.0 (see LICENSE).

## One window

Crusader is one movable window, top to bottom:

1. **Header:** the title, a Single / Greater pill and your Symbol of Kings count.
2. **Aura strip:** a slim row with your Aura slot and, when *Watch Righteous Fury* is on, a Righteous Fury slot. Switch the whole strip off with *Show Aura strip* and the window closes the gap.
3. **Blessings:** under a thin gold hairline, only the people who need a Blessing (a friendly target outside your group comes first, marked **[T]**). With *Always show window* on, a small status card (*All blessed*, *All blessed (city)*, *No Blessings learned yet*) shows instead when nobody needs one.

One on/off switch drives all of it: the minimap button (left-click), `/cru show`, `/cru blessings` and `/cru auras` (alias `/cru vigil`). Movable, lockable and scalable (0.5-2.0); position and scale are saved per character. Names show without the `-Realm` suffix.

## When the window shows (auto-hide)

- **By default the window hides until someone needs a Blessing.** While it is on, it appears by itself when you, a party or raid member, or a friendly target outside your group needs a Blessing, and hides again when nobody does.
- A missing Aura or Righteous Fury does not bring the window up by itself. The Aura strip is shown along with the window whenever it is visible.
- **Wisdom / Might / Kings buttons** (v0.3.8) sit under the header. Right-click a row to pick that player (gold rim), then click a button to give them that Blessing instead of the preset; with nobody picked they cast on your target. Ctrl-right-click changes the saved Blessing, Shift-right-click clears it.
- **Show whole group** (Options, `/cru group`, off by default) lists everyone with Blessing and time. **Fade when not hovered** (Options, `/cru fade`, on by default) dims the window to about 30% until the mouse is over it. Adjust the faded opacity with the *Fade opacity when not hovered* slider (0-100%, 5% steps), or `/cru fade 20` (0-100%; 0% hides it until hovered).
- **Always show window** (Options or minimap menu, off by default) keeps the window visible all the time, with the status card when nobody needs a Blessing.
- **Minimap left-click** and `/cru blessings` (also `/cru auras`, `/cru vigil`) switch the window on or off; `/cru show` switches it on. On means it appears whenever someone needs a Blessing. Because it may be hidden while everyone is blessed, the click follows the on/off setting, not what is on screen.
- **Unlocked** (`/cru unlock`) the window stays visible with sample content so you can move and resize it.
- **Cities:** while resting in a city or inn (*Hide in cities*), a Blessing need from you or your group does not pop the window; only a friendly target who needs a Blessing does. *Always show window* shows everything in cities.
- A new character's window starts off: switch it on once.

## Compact layout

*Compact layout* (Options or minimap menu, on by default) makes the window slimmer: Blessing rows 22 tall instead of 27 (buttons 20 instead of 24), header 20 instead of 26, Aura strip slots 26 instead of 32, side padding 4 instead of 6, and smaller gaps. Text size is unchanged, and the width (default 310) and resizing are unaffected. Untick it for the roomier layout.

## Blessings

- **Only what needs doing.** Lists only the people (Single mode) or classes (Greater mode) whose Blessing is missing or has under 5 minutes left.
- **Click to cast.** Each row is a combat-safe secure button that casts the exact assigned Blessing (your highest rank) on that player. Right-click a row to switch to the next Blessing for that player (or class, in Greater mode); Shift-right-click goes back to the default.
- **Per class and per spec.** Options > *Blessings by class and spec*: click a class to open its specs, click a Blessing to change it. The class row shows *Mixed* when its specs differ; clicking its Blessing sets every spec at once. Shift-click resets. Lookup order (v0.3.7): player override, spec or class Blessing you changed yourself, the group role, the detected spec's default, the class default. Tank role: Kings (Might if Kings is not learned). Healer role: Wisdom. Damage role: the spec default. A role whose Blessing is not allowed for the class/spec is skipped. Only choices you made yourself beat the role; defaults never do. Tooltips and /cru spec group show the reason (Tank role, Fury spec, class default, your choice). Greater Blessings use the class value only.
- **Smart defaults.** Might for physical damage (Arms, Fury, Rogue, Hunter, Retribution, Enhancement, Feral), Wisdom for casters and healers, Kings for tanks (Might until you know Kings). Warriors and Rogues are never offered Wisdom; Mage, Warlock, Priest, Holy Paladin, Elemental/Restoration Shaman and Balance/Restoration Druid are never offered Might. It always falls back to an allowed Blessing you actually know. The table is in Data.lua (Data.SPECS).
- **Specs of other players.** Crusader reads your own talent trees. For group members it asks for their talents (NotifyInspect / INSPECT_READY) only when a row needs a Blessing and the class's answer depends on spec: out of combat, one player at a time, 3 s apart, in inspect range, never while your Inspect or talent window is open, cached 15 minutes. Without an answer it uses the group role, then the class value. Switch with *Inspect group members for specs*. Tree names are the standard names (unverified on Forever); /cru spec shows the real ones.
- **Friendly target.** Click a friendly player who is not in your group and they appear first with a suggested single Blessing for their class and spec (instant clues and any spec Crusader already has; a friendly target can also be inspected when in range).
- **Solo, 5-man and raid.** Auto mode uses single-target Blessings solo and in parties and Greater Blessings in raids (when you know one). Force Single or Greater with `/cru mode`.
- **Symbol of Kings.** Your count shows in the header and turns red when it runs low (below 10 by default) in Greater mode.
- **Several Paladins (v0.4.0).** With 2 or more Paladins in the group, Crusader reads who cast each Blessing. By default (My Blessing: Auto) it keeps tracking a Blessing you already gave, and otherwise fills the gap with the player's best Blessing that another Paladin has not already put on them, following the smart allowed sets. A small header pill left of Single/Greater locks you to one Blessing (Auto, Kings, Might, Wisdom; click to cycle, right-click for Auto), also `/cru assign` and Options > *My Blessing*. Rows show other Paladins' Blessings as tiny silver-rimmed icons left of the timer, and the row tooltip lists every Blessing with its caster. Rows are per player while several Paladins are grouped. Solo play is unchanged.
- **Secret-safe.** While WoW: Forever hides aura data (combat or other restrictions), the window keeps its last known state and rescans as soon as restrictions lift. When an aura can't be read, Crusader uses a timer from your own cast; it never guesses.
- Completely silent on non-Paladin characters.

## Aura strip

- **Your Aura at a glance.** Shows the Paladin Aura you have active with a gold rim. With none active it shows your preferred Aura dimmed under a coral **No Aura** alert.
- **Left-click** casts your preferred Aura; **right-click** (out of combat) cycles through the Auras you know and remembers the choice per character. Only Auras you have learned appear.
- **Righteous Fury slot (on by default, spec-aware).** Once you know Righteous Fury (level 10), the Aura strip adds a slot with the minutes left, or a coral **RF Off**. Left-click casts it. It shows while you have spent no talent points and while Protection clearly leads, and never for Retribution or Holy, a tie, or a spec Crusader cannot read (the Aura slot then fills the strip). Untick *Watch Righteous Fury (Protection)* in Options or the minimap menu to hide it entirely. `/cru spec` prints the raw talent/spec API returns Crusader sees.
- Seals are not part of Crusader: cast them from your action bars.

## Forever 1.60.1 Aura and Righteous Fury rules (verified by Lorekeeper)

- Six Paladin Auras exist: **Devotion** (lv 1), **Retribution** (16), **Concentration** (22), and the raid-wide **Shadow**, **Frost** and **Fire Resistance** Auras (28 / 32 / 36). Sanctity Aura and Crusader Aura do not exist.
- Auras are stance-bar toggles: no mana cost, one active at a time.
- **Righteous Fury** (spell 25780, level 10) is a 30-minute self-buff, not a toggle.

## Forever 1.60.1 Blessing rules (verified by Lorekeeper on build 1.60.1.71346)

- Three buff Blessings exist: **Might, Wisdom and Kings** (Kings is baseline at level 20), each with a Greater version. All last **1 hour**, single-target and Greater.
- Sanctuary, Light and Salvation were removed from live Forever 1.60.1, so Crusader doesn't include them.
- Greater Blessings use **1 Symbol of Kings**.
- Blessing of Protection (10 s), Freedom (10 s) and Sacrifice (30 s) are single-target and overwrite the target's buff Blessing. After combat, that player shows up on the Oath Bar again so you can re-bless them.

## Install

1. Close the game completely.
2. Unzip so that the folder is `World of Warcraft\_forever_\Interface\AddOns\Crusader` (the folder name must be plain `Crusader`, not nested and not versioned).
3. Start the game. **A full restart is needed on first install and whenever an update adds files**; `/reload` does not load new files.
4. If the AddOns list says "out of date", check `/dump select(4, GetBuildInfo())` (should be 16001) or tick "Load out of date AddOns".

## Getting started

The window starts hidden. Type `/cru unlock` to show it with sample content, drag it where you want it (mouse wheel scales), drag the gold grip in the bottom-right corner to change the width (200-420; default 310), then `/cru lock`. If you used v0.2.x, the window appears where your Oath Bar was.

| Command | What it does |
| --- | --- |
| `/cru help` | List every command |
| `/cru status` | Mode, Blessings known, reagents, what the window is showing |
| `/cru show` | Switch the window on (it appears when someone needs a Blessing) |
| `/cru blessings` | Switch the window on or off (also `/cru auras`, `/cru vigil`) |
| `/cru mode [auto\|single\|greater]` | Blessing mode (no argument cycles) |
| `/cru unlock` / `/cru lock` | Show it with samples and move, scale and resize it / lock it |
| `/cru reset` | Default position and scale |
| `/cru spec [group\|target\|name]` | No argument: raw talent/spec API returns, your spec, the tree names Crusader looks for. With an argument: the spec Crusader has for each player and where it came from (self, inspect, stale, heuristic, unknown) |
| `/cru spells` | Blessings, Auras and Righteous Fury found in your spellbook, plus your Symbol of Kings count |
| `/cru options` | Open Options > AddOns > Crusader |

`/crusader` works the same as `/cru`. Escape never closes a Crusader window.
