# Open All Interiors

A mod for GTA VI on PC ([larp-winner](https://github.com/AvixWinner/larp-winner) and builds like it): go into the places
the game keeps shut. Version **12.9.1** of the trustxix fork, based on AvixWinner's V1.

## What it does

- **Break into locked doors.** Face a locked door on foot and use the game's BREAK IN prompt: KICK IT IN, or PICK THE
  LOCK once the story has given you the snap gun. Or shoot the lock from the front.
- **PICK THE LOCK is a small mini-game**: set 3, 4 or 5 pins while the marker is over the window. You can switch it off.
- **No falling into nothing.** Many doors in the city are only a front. A door you cannot walk through stays shut: the
  mod looks for a floor behind it first. If you still walk into nothing
  at an interior and fall through the map, you are put back where you last stood.
- **Or let every door unlock by itself**: switch "Realistic doors" off. This opens doors with nothing behind them too.
- **733 story places are made available** (the mod lists 737 and leaves 4 alone, see Notes).
- **Weapons stay usable** in clubs and safe places.
- **Teleports** to Delights Cabaret, to the next nearest interior, and back.

Cutscenes are left alone: no prompt, no teleport and no weapon change while one plays.

## You need

- GTA VI **1.0.2.1** (Xbox Series files), installed and starting. On another version the mod stays off.
- **VISE 0.9.1**, the script loader by letilav0 ([releases](https://github.com/letilav0/VISE/releases)), with its Luau
  and menu parts. It is not included. Check that its menu opens in game (F4 or Insert) before you add this mod. Versions
  before 0.8.0 cannot play the kick and lockpick animations.

## Install

1. Close the game.
2. Unpack the zip.
3. Drag its `scripts` and `plugins` folders into the `bin` folder of your build. If Windows asks, merge the folders.
   Nothing of VISE is replaced. The files are `scripts\open_access.luau`, six `scripts\lib\open_access_*.luau` and
   `plugins\open_access_doors.asi`.
4. Start the game. The switches are in the VISE menu: Extensions & Custom Menus > Open Access.

`bin\vise.log` then has a line `open_access: ready, version 12.9.1`.

## Keys

| Key | Setting | What it does |
|---|---|---|
| Ctrl+Shift+O | `key_all` | Weapons, doors and story places together, on or off |
| Ctrl+Shift+W | `key_weapons` | Weapons everywhere |
| Ctrl+Shift+D | `key_doors` | Doors |
| Ctrl+Shift+N | `key_next` | Teleport to the next interior |
| Ctrl+Shift+B | `key_back` | Teleport back |
| Ctrl+Shift+L | `key_log` | Write what is around you to `bin\vise.log`, for a report |

If Ctrl, Shift or one of the letters does something else in your controls, pick other keys. Close the game and edit
`bin\scripts\.data\open_access.json` (written at the first start), for example `"key_next":"F7"` or
`"key_back":"ALT+B"`; `"none"` switches a key off. A key is one name, with CTRL, SHIFT and ALT in front as you like: A to
Z, 0 to 9, F1 to F24, NUMPAD0 to NUMPAD9, HOME, END, INSERT, DELETE, PAGEUP, PAGEDOWN, MOUSE4, MOUSE5 and the like. A name
the mod does not know is put back to the default, and `vise.log` says so.

The mini-game takes Enter or A to set a pin and Backspace or B to stop.

## Settings

All of them are in the menu and are remembered.

| Setting | Default | |
|---|---|---|
| Open everything | on | The next one, Doors and Unlock all story places together |
| Weapons everywhere | on | |
| Doors | on | Everything about doors, and the fall guard |
| Realistic doors | on | On: doors stay locked until you break in. Off: doors near you unlock by themselves |
| Kick locked doors in | on | Needs Realistic doors |
| Pick locks with the snap gun | on | Needs Realistic doors |
| Lockpick mini-game | on | Needs Realistic doors. Off: the lock just opens |
| Lockpick difficulty | Normal | Easy 3 pins, Normal 4, Hard 5 |
| Hold open doors that stay locked | on | Realistic doors off |
| Unlock doors I aim at | off | Realistic doors off; at any distance |
| Unlock all story places | on | |
| Show status on screen | on | A line at the top left |
| Diagnostic log | off | More lines in `bin\vise.log`, for a report |

## Notes

- **Use a separate save.** The mod changes what the story allows. If anything about the story looks wrong, switch "Unlock
  all story places" off and restart the game.
- Four places are left alone on purpose: Leonida State Prison, Dept. Of Corrections, Jason's House and Watson Bay
  Safehouse. With those forced open, a player saw Lucia playable while the story has her in jail.
- A door you broke into stays open until you restart the game.
- With "Realistic doors" off, doors stop unlocking by themselves when the game runs short of door records (it has 1250
  and would crash without any left). `vise.log` says so; a restart of the game frees them.
- Doors that are part of a building's wall model are not doors to the game and cannot be opened.
- During missions the mod works as it does otherwise. If a mission needs a door shut or your weapons away, switch "Doors"
  or "Weapons everywhere" off for it.

## Uninstall

Close the game and delete, in `bin`: `scripts\open_access.luau`, the six `scripts\lib\open_access_*.luau`,
`plugins\open_access_doors.asi` and, for your settings, `scripts\.data\open_access.json`.

## What was checked, and what was not

- 57 offline tests pass with VISE 0.9.1's own test program (a stand-in for the game, not the game).
- Seen in game with earlier versions (one PC): the story places, weapons, doors unlocking, the BREAK IN prompt and its
  list (12.5, 12.6), the door map over long sessions (12.7), and both AudaCity stunt jumps completed (12.9).
- **Not confirmed in game yet:** the lockpick mini-game (its card, its buttons, and that your character does not act on
  them), the game's own kick since 12.6, everything new in 12.8, the fall guard putting you back under its new rule (12.9.1), and the jail part of the story
  with the four places left alone.

## Contributors

- **AvixWinner**: the original mod; ideas, play testing and reports.
- **trustxix**: this fork.
- **Claude** (Anthropic's AI model, through Claude Code): the scripts, tests and documentation.

The lists of places and interiors (names, positions, name hashes) come from rage.tools vi-data (build xboxsx-930).

## Licence

GNU General Public License, version 3 or later (`LICENSE.txt`). No game files and no third-party programs are included.
