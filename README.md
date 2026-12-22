# NameplateSCT-Vanilla (beta)

Floating combat text over enemy nameplates for **Vanilla 1.12** (tested on Turtle WoW / OctoWoW 1.12.1).

> **About the folder name:** the addon is called NameplateSCT-Vanilla, but the folder inside `Interface/AddOns` is still **`NameplateSCT-Octo`** (and so are the `.toc` and `.lua` files). That is on purpose, so existing installs and saved settings keep working. Use the folder from the Release zip as it is; no renaming needed.

- Damage, DoTs, totems, heals and misses pop up over the mob you hit; **overkill** (off by default, `/nsct overkill on`) appears as a crit-sized number on a killing blow
- Damage taken scrolls in its own column; auras, mana and health you gain (heals, potions, bandages) scroll in a second one, so nothing stacks
- Crits bigger, small hits smaller, spell and weapon icons, colorblind-friendly colors (cyan = you, orange = totems)
- Tags after the number: `!` for crits, `(40 absorbed)`, `(glancing)`, `(crushing)`; rapid DoT / totem / pet ticks merge into one number (`60 x3`)
- Settings window (5 tabs) with sliders, three colour sets (one is colorblind-safe), presets, per-character profiles
- Three scroll columns you can drag anywhere: incoming damage, auras / health gained, and a separate **alert column** (procs, "cooldown ready", low health, low mana)
- Each column, the damage numbers and the crits have their own motion style: up, down, fountain, arc or static
- Low health and low mana warnings with a sound you can pick (or turn off)
- Fall damage (Personal) and Thorns / Lightning Shield / other damage shields that hit the enemy
- Hides Blizzard's combat text and restores it on logout
- A welcome window on the first run (`/nsct welcome` opens it again) that checks which helper mods were found on your game
- One `.lua` and one `.toc`, no libraries

## Status

Beta. Overkill is off by default (`/nsct overkill on`). First coded by **Meta AI** (meta.ai), then rewritten and extended by **Claude** (AI), directed by the maintainer's prompts and tested in-game on a **Shaman only**. Other classes are untested. Nobody has reviewed the code line by line, so expect rough edges. Forks and fixes are welcome.

## Requirements

**Best with SuperWoW + ClassicAPI** on a 1.12.1 client (VanillaFixes recommended). SuperWoW lets every number land on the right mob; ClassicAPI gives the combat log (exact hits, overkill). Nampower and UnitXP are not needed. Without SuperWoW and ClassicAPI the addon still works from the chat lines, but it is less accurate for same-name mobs and totems, and overkill is not available.

## Install

INSTALL: After unzipping, rename the folder to NameplateSCT-Octo
It must match the .toc file inside, or it will not show in the addons list.
Then put it in Interface/AddOns and restart the game.

Delete any old `NameplateSCT-Octo` folder, drop the new one into `Interface/AddOns` (keep the folder name `NameplateSCT-Octo`), and restart the game. A welcome window opens once on the first run. Type `/nsct config` for the settings window, `/nsct` for the command list, or left-click the minimap button (Cleave icon) for the short menu. Right-click it to toggle Personal.

Upgrading from 2.x: your old settings are moved into a profile called `Default` automatically.

## Commands

Everything also works as `/nameplatesct`. `on/off` is optional; leaving it out toggles the setting.

| Command | What it does |
| --- | --- |
| `/nsct config` | Settings window (Sizes, Show, More tabs) |
| `/nsct unlock` / `/nsct lock` | Drag the three columns (blue boxes) to a new place, then lock them |
| `/nsct resetpos` | Puts the columns back in the default place |
| `/nsct style damage|crit|in|aura|proc <up/down/fountain/arc/static>` | Motion style of each column / the numbers over plates |
| `/nsct alert` | Shows the low health / low mana settings |
| `/nsct alert hp 35`, `alert hp off`, `alert mana 20`, `alert mana off` | Warn when health or mana drops under that percent |
| `/nsct alert sound hp|mana|proc <name or off>` | Sound for each alert (names: `RaidWarning`, `TellMessage`, `igQuestFailed`, `MapPing`, `LEVELUP`, `AuctionWindowOpen`) |
| `/nsct alert test` | Plays and shows the alerts |
| `/nsct palette [default/okabe/contrast]` | Colour set (`okabe` is colorblind-safe: blue / orange / yellow) |
| `/nsct preset default/dps/tank/healer/minimal` | One-click setups (keeps your colours, hidden spells and alert lists) |
| `/nsct profile save Name` / `load Name` / `delete Name` | Named setting profiles; each character remembers its own |
| `/nsct hide <spell>`, `unhide <spell>`, `hidden` | Hide the numbers of noisy spells |
| `/nsct minhit 50` | Hide your hits below 50 (crits always show) |
| `/nsct proc add Name` / `remove Name` / `sound MapPing` / `scale 1.5` | Big alert text (in the alert column) when you gain these buffs |
| `/nsct cd add Earth Shock` / `remove ...` | Shows "Earth Shock READY" when the cooldown ends |
| `/nsct totems`, `tags`, `merge` `on/off` | Totem damage, `!`/absorb tags, merging of rapid ticks |
| `/nsct maxnumbers 40` | Most numbers on screen at once (performance cap) |
| `/nsct report` | Prints version, detected mods and counters to paste into a bug report |
| `/nsct lines` | Prints the last chat lines that mention heals or bandages |
| `/nsct welcome` (also `/nsct about`) | Opens the welcome window: mod check, quick start, credits |
| `/nsct changelog` | Version history |
| `/nsct test` | Shows sample numbers, including the scroll columns |
| `/nsct size 20` | Font size of the damage numbers over nameplates |
| `/nsct size in 22` | Font size of the incoming damage column |
| `/nsct size aura 16` | Font size of the aura, mana and health-gained column |
| `/nsct heals`, `dots`, `overkill`, `misses`, `pet`, `icon` `on/off` | Turns each number type on or off |
| `/nsct personal on/off` | Shows incoming damage and misses |
| `/nsct scroll on/off` | Scrolling columns, or text over your character |
| `/nsct area left/right/center` | Moves the damage-taken column (the other column goes opposite) |
| `/nsct area X Y` | Exact position, e.g. `/nsct area -300 -60` |
| `/nsct auras on/off`, `/nsct mana on/off` | Aura and mana popups (`/nsct heals` also controls health you gain) |
| `/nsct blizz hide/show` | Hides or restores Blizzard's combat text |
| `/nsct debug` | Prints what the addon sees |
| `/nsct guid` | Shows whether nameplate GUIDs match the combat log |
| `/nsct errors`, `/nsct errors clear` | Lists or clears caught Lua errors from all addons |

## Reporting bugs

Include the output of `/nsct report` and `/nsct errors`. For wrong-plate numbers also include `/nsct guid`. For a heal that does not show, use it once and paste `/nsct lines`. For other missing numbers turn on `/nsct debug` and copy the lines it prints.

## Screenshots

![Configuration Window](config.png)

![Damage numbers over a mob](combat.png)

![Testing Number](testing.png)

## Known gaps (good first contributions)

1. Test and fix other classes (Mage, Warrior, Priest and so on), and test at higher levels. So far it was tested mainly on a Shaman, plus low level Druid, Rogue and Paladin characters. Raid compatibility is not confirmed yet.
2. Font choice and number position (above the plate) are not configurable yet.
3. The icon list for other classes is a best guess; wrong icons are corrected automatically from your own spellbook and remembered.
4. Chat-line parsing is English first. Heal lines use the game's own text templates when they exist; the combat log, which does not depend on language, is the main source.
5. Check stances, combo points and hunter pets.
6. Overheal is not shown.
7. Other players' totems can show their damage (the combat log does not say whose totem it is).
8. Cooldown alerts only cover spells in your spellbook, not items or pet abilities.
9. MSBT: it should work alongside this addon. If you see double numbers, turn Personal off in one of them. Not tested much together.
10. The in-game version check only sees other players of this addon in your party, raid or guild (there is no internet access in the 1.12 client).

## Credits

Original addon can be found here: https://www.curseforge.com/wow/addons/nameplate-scrolling-combat-text

Credits to original authors: **mpstark**, **Justwait**.

- **Original addon:** Nameplate Scrolling Combat Text by mpstark and Justwait.
- **WotLK 3.3.5a version:** [NameplateSCT_WoTLK](https://github.com/bkader/NameplateSCT_WoTLK) by **bkader** (MIT license), which this addon is based on.
- **First coder of this 1.12 version:** **Meta AI** (meta.ai).
- **Rewrite, fixes and new features:** **Claude** (AI, Anthropic), from the maintainer's prompts and in-game testing.

## License

MIT, see `LICENSE`. The copyright lines there cover bkader's WotLK version and this project's contributors. The original retail addon has its own license on its CurseForge page; check it before reusing code from there.
