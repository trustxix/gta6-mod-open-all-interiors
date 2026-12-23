# Changelog

## 12.9.1 (2026-12-22)

- The fall guard acts only when you walk into nothing: on foot, from ground you stood on, at an interior or within 6 m
  of one. It never acts in a vehicle, after being thrown off one, or on a fall that began in the open.
- Its list of spots starts over. The old one held jumps too; its entries are written to vise.log once.

## 12.9 (2026-12-22)

- The fall guard no longer pulls you back in the middle of a jump. It took a drop beside a roof or a raised road for a
  fall through the map, because it compared you with the highest point of the map square. AudaCity stunt jumps could
  not be completed that way. Now it acts only below the lowest ground of the square and with nothing under you.
- It puts you back where you stood, never at the top of a jump.

## 12.8 (2026-12-22)

Doors
- A shot no longer opens a door that has nothing behind it. Before, that check was skipped when the door's face was not in
  view, and skipped altogether when the game did not answer where the floor is. Now such a door stays shut; shoot it from
  the front.
- Dying, a cutscene or walking off while the KICK / PICK list was open no longer ends all further break-ins.
- A break-in that a death or a cutscene stops leaves the door as the game had it, and its animation stops.
- With Realistic doors off, doors stop unlocking by themselves before the game runs out of door records (it would crash).
- Switching Realistic doors on gives every door that had unlocked by itself its lock back, also ones left minutes ago.
- The mod no longer lists the objects around you when the door helper is missing. That could use up the game's object
  handles and crash it. Without the helper no door unlocks by itself, and the log says so.

Cutscenes, pause, teleports
- No BREAK IN, no teleport and no weapon change during a cutscene or while the screen is faded out. A teleport under way
  lets you go when one starts.
- The pause menu holds the lockpick mini-game and a running kick instead of taking its buttons for presses.
- The fall guard no longer pulls you out of a teleport.
- "Teleport back" keeps its place when it is refused; "next interior" starts over in the same press after the last one.

Settings and log
- All keys can be changed or switched off (`scripts\.data\open_access.json`, `key_all` to `key_log`).
- A damaged settings file no longer stops the mod.
- The log has one ready line with the version. Counts and details are behind the new "Diagnostic log" switch, off by default.
- After a script reload, held interiors and doors are carried over; removing the script gives them back.
- The self-test is gone from the menu. It was a development tool.

The door helper (`open_access_doors.asi` 1.1.0) is unchanged.

## 12.7 (2026-12-22)

First public version of this fork.
- Realistic doors: locked doors stay locked until you break in, by kick, lockpick or shot.
- The lockpick mini-game, with three difficulties.
- No BREAK IN where no floor lies behind the door.
- The fall guard.
- `open_access_doors.asi` reads the game's own door map.
- Doors that are stuck or barred are freed too, and interiors next to you are kept loaded so that their floor is there.

## V1 (2026-12-08)

AvixWinner's version: doors unlock as you walk up, story places, weapons indoors, teleports.
