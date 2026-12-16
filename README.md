# WhoRolled

A World of Warcraft addon (Interface 16001, WoW: Forever client) that shows who chose Need, Greed or Pass on each loot roll, and keeps a history of past rolls. Standalone: no dependency on any other addon, nothing uploaded.

The addon is still being tested.

## Features

- A bar under each loot roll (the game's roll frame itself is left as it is):
  1. the roll appears: "5 joueurs choisissent"
  2. players choose: the Need / Greed / Pass icons with the number of players for each
  3. the roll is decided: "Garzak gagne 87" with the winning choice's icon (or "Tout le monde a passé")
  4. the bar goes away with the game's roll frame (10 s after the result if the frame stays up)

  A list beside it shows who chose what, with the rolls and class colours: always open by default (click the bar to hide it, or turn "always show" off in the options to have it closed until you click). The bar leaves with the game's roll frame: the roll goes on in the list of recent rolls below
- **List of recent rolls**, like a notification area: a round button, by default right of the loot roll windows (it follows them when they are moved). Click it to open or close the list, shift + left drag to move it.
  - one box per item, newest on top (scroll down for older ones), whichever way the list opens: the item (tooltip on hover, shift-click to link it), the winner with their roll, then one line per player: the icon of their choice (the game's Need / Greed / Pass icons, a watch while still choosing), their name and, on the right, their roll; winner first. Every box has as many lines as the biggest group in the list (10 at most, then "+N"), so the list keeps its size while scrolling. A roll still going on says "En cours – N en attente" and fills in live
  - 5 boxes at once (1 to 10), a scroll bar on the right and the mouse wheel (down: older) for the others; 20 rolls kept (5 to 50)
  - a red badge in the top right corner of the button counts the results that came in since the list was last opened
  - when a roll goes on after you have chosen (or without its window), a watch shows on the button and hovering the button shows that roll. Otherwise hovering the button does nothing
  - the list opens down from a button in the top half of the screen, up from the bottom half, the other way when there is not enough room, with fewer boxes when even that is short: it never covers the button. It extends to the right unless it would not fit. Both can be forced in the options (*Derniers jets* page)
  - while this character's spec is not chosen, a box at the top of the list asks for it, with one button per spec (it counts on the badge until the list is opened); choosing one turns the recommendation on. The small class icon in the list's header changes the spec later
  - *Vider* empties and closes the list (the history window keeps everything), *Historique* opens the history window
- A history window (`/whorolled history`): one line per item with its winner and boss, then the choices grouped by type. Hover an item for its tooltip, shift-click to link it in chat. Movable, resizable, closes with Escape; keeps the last 200 items
- Roll data comes from the client's loot history (`C_LootHistory`). If that turns out to be empty, `/whorolled source chat` reads the loot chat messages instead, matched against the client's own localized strings (works on French and English clients)
- The loot roll frames sit 300 px above the bottom of the screen by default (the game's own spot is on top of the action bars, which would hide the bar under them). They can be moved anywhere with `/whorolled move`, and stay there (each box has a *Centrer horizontalement* button that puts it in the middle of the screen's width, at the same height). The same command shows a blue box for the game's "you won" notification (the pop-up that says you won an item): drag it to put the notification elsewhere. It moves the game's notification holder (`AlertFrame`), so its other pop-ups follow it; until you move it, the game keeps its own spot
- `/whorolled test` plays a fake loot roll to check the display without a dungeon, `/whorolled test 5` five at once. The fake rolls are drawn like the game's own roll window (same size, the game's own art, stacked the same way), marked "Test", and are playable: four fake players choose (the last one only 4 s after you, so the roll goes on after your choice, as with a slow player), you click your choice, and the roll ends when everyone has chosen or the timer runs out (no choice = pass)

- **Need / Greed recommendation**: a glow on the matching button of each loot roll, for your own character: Greed when your class can't use the item, it's lighter armour than yours, or it isn't gear; Need for an upgrade over what you wear (scored with rough per-spec stat values) or a recipe or material for one of your professions. Gear above your level is judged the same way (keeping gear for later is common practice), with the level it needs. A blue glow on Greed means the item is not for your spec but is an upgrade for another spec of your class. Hover over the bar under the roll to see why. The spec is chosen per character in the options (*Recommandation* page) or with `/whorolled spec`, because Forever may not tell addons your talents.

## Options

Everything is in an options page: **Options -> AddOns -> WhoRolled**, `/whorolled`, or the game's add-on menu (the numbered icon by the minimap: left click for the options, right click for the history). It has the bar toggle and how long the result stays, Move / Reset position / Test roll / Test roll x5 buttons, the history (open, number of items kept, clear), the roll data source and debug messages.

## Commands

The same things are available as commands, `/whorolled` (or `/wroll`):

| Command | Effect |
|---|---|
| `/whorolled` | open the options |
| `/whorolled history` | show or hide the history |
| `/whorolled feed` | open or close the list of recent rolls |
| `/whorolled test [1-10]` | play fake rolls, one by default (`/whorolled test 5`: five at once, stacked like real rolls) |
| `/whorolled move` | show a green anchor to drag the loot roll frames (and their panels) anywhere, and a blue one for the "you won" notification; close them (X) to lock. The positions are saved |
| `/whorolled reset` | give the loot roll position back to the game (after a `/reload`), and the "you won" notification's at once |
| `/whorolled attach` | toggle the bar under the loot rolls |
| `/whorolled spec [n]` | list or choose this character's spec, for the recommendation |
| `/whorolled advice [item]` | explain the recommendation for an item (shift-click it) |
| `/whorolled source auto\|api\|chat` | where roll data comes from (`auto`: the loot history API when the client has it) |
| `/whorolled positions` | print where the loot rolls, the recent rolls button and the "you won" notification are (to set the defaults) |
| `/whorolled status` | diagnostic info (client build, API present, source in use, active rolls) |
| `/whorolled debug` | print each loot event in the chat |
| `/whorolled clear` | erase the history |

## Layout

| Path | Content |
|---|---|
| `WhoRolled/` | the addon: `Locales.lua` (strings), `Core.lua` (data, events, chat parsing, slash commands), `UI.lua` (roll frame panels, roll position, history window, test mode), `Feed.lua` (list of recent rolls and its options page), `Options.lua` (options page), `.toc` |
| `spec/` | [busted](https://lunarmodules.github.io/busted/) tests, run against a stubbed WoW API (`spec/helpers.lua`) |
| `tools/` | `check.sh`, the same checks as the CI |
| `.luacheckrc` | luacheck configuration (Lua 5.1, WoW globals) |

## Development

Lua 5.1, as in the WoW client.

```bash
tools/check.sh
```

`tools/check.sh` runs what the CI runs (luacheck, then the busted specs) and installs the Lua tooling first with apt if it is missing (`--no-install` to only check). Without the script: `luacheck . && busted --lua=lua5.1 spec`.

Bump `## Version` in `WhoRolled/WhoRolled.toc` with every change to the addon (patch for fixes, minor for features); the CI fails a pull request that changes `WhoRolled/` without a bump.

To release, run **Actions -> Release -> Run workflow** on main: it releases the `## Version` already committed in the `.toc` (nothing to choose), fails if that version has already been released, and publishes the zip to CurseForge (project 1858336) and as a GitHub release. "Dry run" only checks and tests. The upload needs the `CF_API_TOKEN` repository secret.

## Disclaimer

This is a personal project, and its real purpose is to experiment with AI-assisted coding. The WoW addon is mostly a harmless playground for that: small, low-stakes and easy to test. It was built with AI on purpose, and that's the point of it. Use it if it's useful to you; if it isn't, no hard feelings.

## License

[MIT](LICENSE)
