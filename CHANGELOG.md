# Changelog

## 3.2
- Renamed to **NameplateSCT-Vanilla** (the folder, `.toc` and `.lua` file names and the saved settings keep the old `NameplateSCT-Octo` names on purpose)
- Fixed: this client sends the combat log in a different field order. The addon now reads both orders, so the combat log really is used (exact targets, overkill)
- Overkill (`/nsct overkill on`) is now drawn crit-sized and with the crit motion style, so it no longer looks like a small hit
- First-run welcome window with a "Found on your game" check (SuperWoW, ClassicAPI, Nampower, UnitXP), quick start, preset and colour buttons, credits. Open it again with `/nsct welcome` or `/nsct about`
- `/nsct debug` also prints the raw combat-log fields (`RAW` lines) for bug reports
- Docs: "Best with SuperWoW + ClassicAPI", MSBT wording, folder-name note

## 3.1
- Fall damage (and drowning, lava) shows in Personal
- Thorns, Lightning Shield, Retribution Aura and other damage shields now show over the enemy that hit you (combat log `DAMAGE_SHIELD`, plus the "You reflect N damage to X" chat line as a fallback)
- Separate, draggable **alert column** for procs, "cooldown ready", low health and low mana
- Motion style for every column, the damage numbers and the crits: up, down, fountain, arc, static
- Low health / low mana warnings with selectable sounds (`/nsct alert`); sounds for procs and cooldowns are optional
- Settings window now has 5 tabs (Sizes, Show, Styles, Alerts, More)
- `/nsct resetpos`, `/nsct style`, `/nsct alert`

## 3.0
- Draggable scroll columns (`/nsct unlock`), saved per profile
- Settings window (`/nsct config`) with sliders, switches, presets and profile buttons
- Per-character profiles and presets (default, dps, tank, healer, minimal); old settings move into `Default`
- Colour sets, including a colorblind-safe one (`/nsct palette`)
- Tags: `!` for crits, absorbed / resisted / blocked, glancing, crushing
- Rapid DoT / totem / pet ticks merge into one number (`x3`)
- Hide a spell's numbers (`/nsct hide`), hide small hits (`/nsct minhit`), totem damage switch
- Proc alerts (big text) and "cooldown ready" alerts
- Icons are remembered between sessions and shared by all your characters; many more built-in icons
- Heal lines also parsed from the game's own text templates (other client languages)
- Bandage ticks get a bandage icon while "Recently Bandaged" is on you
- Performance cap on numbers on screen
- `/nsct report`, `/nsct lines`, `/nsct changelog`, `/nsct about`
- In-game version check between players of this addon (party, raid, guild)
- Minimap menu shortened; font sizes moved to the settings window

## 2.7
- Health gained from any source (bandages, food) detected from your health bar
- Damage / incoming / aura font sizes grouped; credits added

## 2.6
- Heals, potions and bandages in the aura column; incoming and aura font sizes; caster spell icons

## 2.0
- Self-heals on by default, overkill from the combat log, menu built once, damage on the correct plate (twins and totems)
