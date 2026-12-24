# Emberhollow

A small, self-contained World of Warcraft roleplay addon. The dice rolling and
"typing..." indicator were extracted from [DiceMaster](../DiceMaster); the marker
naming and minimap button are original.

> The folder, `.toc` and saved variables keep the original internal name
> `EmberhollowPactHelper` on purpose — renaming them would break the load path and
> lose everyone's settings. Only the display name and the slash commands changed.

## Features

1. **Rich dice rolling** — turns the plain `Name rolls 14 (1-20)` line into formatted
   results that understand chained dice and modifiers, with crit colouring, e.g.
   `You roll 4 and 6 = 10 (2D6)`. A single `2d12` is read as Daggerheart "Duality
   dice": matching faces colour the total green (crit), otherwise the higher die
   makes it orange (Hope) or purple (Fear).
2. **"Typing..." indicator** — shows your group a small toast while you compose an
   in-character message. Also shows group members typing with RPDice or Simply RP's
   Typing Tracker. Positioned through WoW's built-in Edit Mode.
3. **Marker naming** — give the eight raid target icons (Star … Skull) custom RP
   names, e.g. Skull = "The Cursed Altar", in a resizable panel (`/ember marker`).
   Names sync to your group; anyone can edit them.
4. **Minimap button** — opens the marker panel; drag it around the ring, toggle with
   `/ember minimap`. Also adds a Blizzard addon-compartment entry.

## Commands

| Command | Effect |
| --- | --- |
| `/dice XdY+/-Z` | Roll dice, e.g. `/dice 2d6+1`, `/dice d20`, `/dice 4d4-2`. Terms chain: `/dice 2d6+1d6+3d12+6` (max 10 dice; bare numbers don't count). Also `/emberdice`. |
| `/ember` | Show help. |
| `/ember marker` | Open the marker-names panel (also `mark`). |
| `/ember minimap [on\|off]` | Show or hide the minimap button. |
| `/ember typing [on\|off]` | Toggle the typing indicator (default on). |

The native `/roll` command is hooked too, so ordinary rolls get the same rich
formatting and are shared with other addon users in your party/raid.

## How rolling works

WoW's `/roll` only ever produces a single `Name rolls X (a-b)` line. To present
chained, multi-dice rolls with modifiers, the addon broadcasts the intended roll to
the group (the `EPH1` prefix), drives `RandomRoll()` once per die for real
server-side randomness, then hides the raw system lines and matches them back to the
intent to print one formatted result. Group members without the addon still see the
raw rolls plus a plain-text `<Emberhollow>` summary.

## Moving the typing UI

The "is typing..." bar is registered as a native **Edit Mode** element (via
EditModeExpanded). Open Edit Mode and it appears as a draggable frame, showing a sample
"Someone is typing..." so you can place it even when nobody is. Its position saves per
Edit Mode layout and restores on login, with a Reset button.

## File layout

| File | Responsibility |
| --- | --- |
| `Core.lua` | Namespace, saved variables, addon-comm routing, shared helpers (window styling, launcher click). |
| `Dice.lua` | Roll command, roll/result matching, chat filters, `RandomRoll` hook. |
| `Typing.lua` | Typing detection, the toast and its Edit Mode registration, the typing timeout. |
| `TypingOthers.lua` | Shows typing status from RPDice and Simply RP (receive-only). |
| `Marker.lua` | The marker-naming panel, Clear All, and the `M` sync message handler. |
| `Minimap.lua` | The LibDBIcon minimap button and addon-compartment entry. |
| `Console.lua` | Slash command registration. |
| `Libs/` | LibStub, EditModeExpanded-1.0 (typing UI Edit Mode), LibDataBroker-1.1 + LibDBIcon-1.0 + CallbackHandler-1.0 (minimap button). |

## Running alongside DiceMaster

DiceMaster implements the same dice and typing features. With both enabled they each
hook `RandomRoll` and filter system roll messages, so you'll see **duplicated**
output — disable one. The two use different addon-message prefixes (`EPH1` vs
`DCM4`), so only players who both run this addon share its rich rolls and typing.
