# Open All Interiors

A mod for [larp-winner](https://github.com/AvixWinner/larp-winner): go anywhere in the game world.
Version **V1**.

- Unlocks doors as you walk up to them.
- Clears the story's "unavailable" flag on 733 places.
- Keeps your weapons usable indoors.
- Teleports you to named interiors from a menu.

## Requirements

- larp-winner (or the base build it comes from), installed and starting the game.
- GTA VI 1.0.2.1, Xbox Series files. Other game versions were not tried.
- **VISE 0.3.1**, a script loader for the port by letilav0 (MIT licence). It is not included here
  and not ours. Get it from https://github.com/letilav0/VISE (its Releases page), install it into
  the build's `bin\` folder by its own instructions, and check that its menu opens in game
  (F4 or Insert) before adding this mod.

## Install

1. Close the game.
2. Download the zip from this repository's Releases page and unpack it.
3. Drag the `scripts` folder into the build's `bin\` folder. If Windows asks, merge the folders:
   the mod adds `scripts\open_access.luau` and four `scripts\lib\open_access_*.luau` files and
   replaces nothing of VISE's.
4. Start the game. In the VISE menu: Extensions > Open Access.

Remove it: delete `bin\scripts\open_access.luau` and `bin\scripts\lib\open_access_*.luau`.

## Notes

- Use a separate save while it is on. It changes what the story allows.
- Four places are left alone on purpose: Leonida State Prison, Dept. Of Corrections, Jason's House
  and Watson Bay Safehouse. With those forced open, a player saw Lucia playable while the story
  has her in jail.
- "Unlock all story places" is a switch in the menu; turn it off if anything about the story looks
  wrong.
- The lists of places and interiors come from rage.tools vi-data (build xboxsx-930).

## What was checked

On one PC (GTA VI 1.0.2.1, VISE 0.3.1) the mod loaded and ran in several play sessions, clearing
the flag on 733 places with no failed calls, and unlocked doors. The rule that skips the four
places passes an offline mock of the game; nobody has replayed the jail part of the story with it.

## Contributors

- **AvixWinner**: owner; ideas, play testing and reports.
- **Claude** (Anthropic's AI model, through Claude Code): the scripts, tests and documentation.

## Licence

GNU General Public License, version 3 or later (`LICENSE.txt`). No game files and no third-party
programs are in this repository.
