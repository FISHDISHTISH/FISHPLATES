# FISHPLATES

Plater-style nameplates for World of Warcraft **Mists of Pandaria 5.4.8** (Interface 50400), with profiles, a searchable settings window and a live preview.

## Features

**Nameplates**
- Custom health bars, names, health text, level, raid markers and boss/elite indicators
- Separate settings for enemy, neutral and friendly NPCs and players
- Threat colouring, execute highlight, target glow and target arrows
- Target and nearer plates are drawn on top, with an optional overlap / stack / spread setting
- Custom colours per NPC
- Hide totems, pets and summons

**Crowd control and auras**
- CC icons with timers beside the health bar: stuns, incapacitates, fears, silences, roots, disarms, dazes and slows (slows off by default)
- Add missing spells by name or ID
- Optional applier name under each icon
- Debuffs and enemy buffs, with an aura blacklist

**Cast bars**
- Updated every frame for smooth movement
- Spell icon, cast time and interruptible / uninterruptible colours

**Text**
- Size, opacity, outline and shadow for each text element
- Bundled fonts, plus LibSharedMedia-3.0 fonts and textures if installed

**Profiles**
- Saved per character, with starter layouts and import / export

## Installation

1. Download or clone this repository.
2. Put the files in `World of Warcraft\Interface\AddOns\FISHPLATES\`. The folder must be named `FISHPLATES`.
3. Restart the game, or `/reload` if you are only updating the code.
4. Run `/fp show` to turn on enemy nameplates, then `/fp` to open the settings.

```
FISHPLATES/
├── FISHPLATES.toc
├── FISHPLATES.lua
├── Arrows/
├── fonts/
└── images/
```

## Dependencies

None are required.

| Addon | What it adds |
|---|---|
| FojjiCore | The default `FojjiForever` bar texture (a flat texture is used without it) |
| LibSharedMedia-3.0 | More fonts and bar textures |
| LibDataBroker-1.1 | A launcher for broker displays |

## Commands

`/fp` and `/fishplates` do the same thing.

| Command | Action |
|---|---|
| `/fp` | Open the settings |
| `/fp show` | Turn on enemy nameplates |
| `/fp minimap` | Show or hide the minimap button |
| `/fp npc add [name]` | Give an NPC (or your target) a custom colour |
| `/fp npc remove [name]` | Remove that colour |
| `/fp npc list` | Open the NPC colour list |
| `/fp hidemode hide\|alpha` | Choose how Blizzard's plate is hidden |
| `/fp distance <yards>` | Set nameplate range, if the client supports it |
| `/fp reset` | Reset the active profile |
| `/fp dump` | Print nameplate frame details for bug reports |

## Known limitations

The 5.4.8 client gives addons limited information about nameplates:

- Exact unit data is only available for your target and mouseover. Auras on other plates come from the combat log.
- With several same-named enemies, target or mouse over one before its CC icons appear. Timers can be missing until the duration is known.
- Player class colours need the client to have seen the player's class (group, guild, chat, combat, `/who`, friend list, scoreboard, target or mouseover).

## Reporting bugs

Run `/fp dump` near the affected nameplate and include the output in your issue, along with what you expected to happen.
