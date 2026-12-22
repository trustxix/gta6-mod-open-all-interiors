# Open All Interiors

A mod for [larp-winner](https://github.com/AvixWinner/larp-winner): go anywhere in the game world.
Version **12.7** of the trustxix-custom fork (based on AvixWinner's V1).

- Realistic doors (on by default): locked doors stay locked until you break in. The BREAK IN prompt offers
  KICK IT IN or PICK THE LOCK; you can also shoot a door open. Turn "Realistic doors" off in the menu to have
  doors unlocked for you as in V1.
- PICK THE LOCK is a small mini-game (3, 4 or 5 pins; Enter or A sets a pin, Backspace or B stops). The menu
  has a switch and a difficulty for it.
- No BREAK IN where no floor lies behind the door.
- A fall through the map puts you back where you last stood.
- `open_access_doors.asi` reads the game's own door list, so doors are found without scanning.
- Clears the story's "unavailable" flag on 733 places.
- Keeps your weapons usable indoors.
- Teleports you to named interiors from a menu.

## Requirements

- larp-winner (or the base build it comes from), installed and starting the game.
- Game files.
- **VISE 0.3.1**, a script loader for the port by letilav0 (MIT licence). It is not included here
  and not ours. Get it from https://github.com/letilav0/VISE (its Releases page), install it into
  the build's `bin\` folder by its own instructions, and check that its menu opens in game
  (F4 or Insert) before adding this mod.

## Install

1. Close the game.
2. Download the zip from this repository's Releases page and unpack it.
3. Drag the `scripts` and `plugins` folders into the build's `bin\` folder. If Windows asks, merge the
   folders: the mod adds `scripts\open_access.luau`, six `scripts\lib\open_access_*.luau` files and
   `plugins\open_access_doors.asi`, and replaces nothing of VISE's.
4. Start the game. In the VISE menu: Extensions > Open Access.

Remove it: delete `bin\scripts\open_access.luau`, `bin\scripts\lib\open_access_*.luau` and
`bin\plugins\open_access_doors.asi`.

## Notes

- Use a separate save while it is on. It changes what the story allows.
- Four places are left alone on purpose: Leonida State Prison, Dept. Of Corrections, Jason's House
  and Watson Bay Safehouse. With those forced open, a player saw Lucia playable while the story
  has her in jail.
- "Unlock all story places" is a switch in the menu; turn it off if anything about the story looks
  wrong.
- The lists of places and interiors come from rage.tools vi-data (build xboxsx-930).

## What was checked

12.7: 18 offline tests pass. Breaking in through the prompt was seen in game with versions 12.5 and 12.6; the
lockpick mini-game and the changed kick have not been seen in game yet.

V1: on one PC (VISE 0.3.1) the mod loaded and ran in several play sessions, clearing
the flag on 733 places with no failed calls, and unlocked doors. The rule that skips the four
places passes an offline mock of the game; nobody has replayed the jail part of the story with it.

## Contributors

- **AvixWinner**: owner; ideas, play testing and reports.
- **Claude** (Anthropic's AI model, through Claude Code): the scripts, tests and documentation.

## Licence

GNU General Public License, version 3 or later (`LICENSE.txt`). No game files and no third-party
programs are in this repository.
