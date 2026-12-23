-- Open All Interiors (open_access.luau): go anywhere in GTA VI 1.0.2.1 under VISE. Needs open_access_doors.asi in
-- bin\plugins for the doors that unlock by themselves and for the game's own break-in. Changes: CHANGELOG.md.
--
-- VISE menu (F4 or Insert, pad RB + D-pad left) > Extensions & Custom Menus > Open Access.
-- Keys (change them in scripts\.data\open_access.json, key_all to key_log):
--       Ctrl+Shift+O  open everything on/off      Ctrl+Shift+W  weapons everywhere
--       Ctrl+Shift+D  doors                       Ctrl+Shift+N  teleport into the next interior
--       Ctrl+Shift+B  teleport back               Ctrl+Shift+L  write what is around you to vise.log
--
-- What it does (natives from rage.tools; lines in vise.log start with "open_access:"):
--  * Story places: clears the story "unavailable" flag on the 737 listed places with interiors, less the 4 the
--    story gates a character with (733), every 20 s (MISC::_SET_UNAVAILABLE_CONTENT_LOCATION).
--  * Doors: open_access_doors.asi reads the game's own door map and lists the doors loaded near you.
--    Realistic doors (default): they keep the game's locks until you break in (BREAK IN prompt or a shot), and only
--    where a floor lies behind the door. Realistic doors off: each locked, stuck or barred door is cleared: a
--    door-flags request, then lock state 0, then the "unlocked" access type, checking after each; a door that stays
--    locked is swung open and held.
--    The mod never lists the objects around you: that gave each one a script handle until it unloaded and used the
--    game's handle pool up (crash 21 Dec 13:00, int3 at 0xd3bbef).
--  * Interiors: the ones you touch are kept loaded so their floor is there (released 40 m away); a teleport holds
--    its target until you are 250 m away. Never the one you stand in: releasing that puts you outside.
--  * Weapons everywhere: clears the "no weapons" bit that clubs and safe places set. The game sets it again each
--    frame there (1247 times in 30 s in a play log), so it is looked at each frame.
--  * A fall through the map puts you back where you last stood.
--  * Safety: a native that crashes inside the game can hang it even though VISE catches the crash, so after one the
--    mod makes no more game calls until the game restarts ("STOPPED" in vise.log).

local MenuBridge = require("menu_bridge")

local VERSION = "12.9.1"
local TAG = "open_access: "
local function log(msg: string)
    vise.log(string.sub(TAG .. msg, 1, 250))
end

if not vise.native.available() then
    log("natives unavailable (this is not GTA VI 1.0.2.1, or VISE does not know it); the mod stays idle")
    return
end
if type(vise.on_unload) ~= "function" or type(vise.hot) ~= "table" then
    log("this VISE is too old (0.9.1 is the version it was made with); the mod stays idle")
    return
end

-- Data modules in scripts/lib.
local ALL_PLACES: { { any } } = require("open_access_places")
-- Never touched, because the story gates a character with them (with all 737 cleared a player saw Lucia playable
-- while the story has her in jail). By hash, so a renamed list entry still counts.
local STORY_PLACES: { [number]: boolean } = {
    [0x9F3676B4] = true, -- Leonida State Prison
    [0x615D6676] = true, -- Dept. Of Corrections
    [0x4487475F] = true, -- Jason's House
    [0x1809C4B8] = true, -- Watson Bay Safehouse
}
local PLACES: { { any } } = {}
for _, p in ipairs(ALL_PLACES) do
    if not STORY_PLACES[p[1]] then
        table.insert(PLACES, p)
    end
end
local INTERIORS: { { any } } = table.clone(require("open_access_interiors"))
for _, it in ipairs(require("open_access_interiors2")) do -- 261 the first list left out
    table.insert(INTERIORS, it)
end
for _, it in ipairs(require("open_access_interiors3")) do -- every copy of repeated buildings (motel rooms)
    table.insert(INTERIORS, it)
end

local DELIGHTS_HASH = 0xCF7E7A01
local ACCESS_UNLOCKED = 0xB2B8414B -- door access type the game's scripts use for "unlocked"

-- ---------------------------------------------------------------------------
-- Settings (remembered: scripts\.data\open_access.json)
-- ---------------------------------------------------------------------------

-- On from the first start; whatever you switch in the menu or with the keys is remembered and wins over these.
local on = { weapons = true, doors = true, aim = false, places = true, force = true, hud = true, realistic = true, kick = true, snapgun = true, minigame = true, diag = false }
local learned = { step = 0 } -- the unlock step that worked last
local STEP_NAMES = { "flags request (mask 1, value 0)", "flags request (value 0, mask 1)", "lock state 0", "access type unlocked" }

-- Detail for a bug report (menu: Diagnostic log).
local function detail(msg: string)
    if on.diag then
        log(msg)
    end
end

local save_failed = false
local function store(key: string, value: any)
    local ok, done = pcall(vise.storage.set, key, value)
    if (not ok or done == false) and not save_failed then
        save_failed = true
        log("your choices cannot be saved: scripts\\.data\\open_access.json is damaged or read-only. Correct the file, or delete it to get a new one")
    end
end

local function stored(key: string): any
    local ok, v = pcall(vise.storage.get, key)
    return if ok then v else nil
end

do
    local saved = stored("settings")
    if type(saved) == "table" then
        for k, v in pairs(saved) do
            if on[k] == nil then
                continue
            elseif type(v) == "boolean" then
                on[k] = v
            else
                log(string.format("setting %s is not true or false; %s is used", tostring(k), tostring(on[k])))
            end
        end
    end
    local l = stored("learned")
    if type(l) == "table" and type(l.step) == "number" and l.step >= 1 and l.step <= #STEP_NAMES and l.step == math.floor(l.step) then
        learned.step = l.step
    end
end

local function save_settings()
    store("settings", on)
end

-- Keys: one text per action at the top level of the settings file, where the launcher's Keybinds page can list them.
-- "CTRL+SHIFT+O" = one key, with the modifiers that must be held (the ones not named must not be); "none" or "" = no
-- key. A value that is no key is put back to the default.
local KEY_DEFAULTS = {
    key_all = "CTRL+SHIFT+O", key_weapons = "CTRL+SHIFT+W", key_doors = "CTRL+SHIFT+D", key_next = "CTRL+SHIFT+N",
    key_back = "CTRL+SHIFT+B", key_log = "CTRL+SHIFT+L",
}
-- The names VISE reads (plugins/luau/src/input_keys.cpp) beside A..Z, 0..9 and F1..F24.
local KEY_NAMES: { [string]: boolean } = {}
for name in string.gmatch("LMB RMB MMB MOUSE1 MOUSE2 MOUSE3 MOUSE4 MOUSE5 XBUTTON1 XBUTTON2 BACKSPACE BACK TAB ENTER RETURN PAUSE "
    .. "CAPSLOCK CAPS ESC ESCAPE SPACE SPACEBAR PAGEUP PGUP PAGEDOWN PGDN END HOME LEFT UP RIGHT DOWN INSERT INS DELETE DEL "
    .. "NUMPAD0 NUMPAD1 NUMPAD2 NUMPAD3 NUMPAD4 NUMPAD5 NUMPAD6 NUMPAD7 NUMPAD8 NUMPAD9 NUM0 NUM1 NUM2 NUM3 NUM4 NUM5 NUM6 "
    .. "NUM7 NUM8 NUM9 MULTIPLY ADD SUBTRACT DECIMAL DIVIDE SEMICOLON EQUALS PLUS COMMA MINUS PERIOD SLASH GRAVE TILDE "
    .. "LBRACKET BACKSLASH RBRACKET APOSTROPHE - = [ ] ; ' , . / \\ `", "%S+") do
    KEY_NAMES[name] = true
end
local key_text: { [string]: string } = {} -- for the menu: " CTRL+SHIFT+O." or ""
local keys: { [string]: () -> boolean } = {}

-- The key and its modifiers; nil when the text names no key VISE reads.
local function parse_key(text: string): (string?, { [string]: boolean }?)
    local mods: { [string]: boolean } = {}
    local key: string? = nil
    for part in string.gmatch(string.upper(text), "[^+%s]+") do
        if part == "CTRL" or part == "SHIFT" or part == "ALT" then
            mods[string.lower(part)] = true
        elseif key == nil then
            key = part
        else
            return nil, nil
        end
    end
    if key == nil then
        return nil, nil
    end
    local f = tonumber(string.match(key, "^F(%d%d?)$") or "")
    if string.match(key, "^[A-Z0-9]$") or KEY_NAMES[key] or (f ~= nil and f >= 1 and f <= 24) then
        return key, mods
    end
    return nil, nil
end

for name, def in pairs(KEY_DEFAULTS) do
    local text = stored(name)
    if type(text) == "string" and (string.match(text, "^%s*$") or string.match(string.lower(text), "^%s*none%s*$")) then
        key_text[name], keys[name] = "", function() return false end
        continue
    end
    local key, mods = nil, nil
    if type(text) == "string" then
        key, mods = parse_key(text)
    end
    if key == nil then
        if text ~= nil then
            log(string.format("%s = %s is not a key like CTRL+SHIFT+O; %s is used", name, tostring(text), def))
        end
        text = def
        key, mods = parse_key(def)
        store(name, def) -- so the file shows what can be changed
    end
    key_text[name], keys[name] = " " .. string.upper(text) .. ".", MenuBridge.bind_key(key :: string, mods)
end

-- ---------------------------------------------------------------------------
-- Native call helpers
-- ---------------------------------------------------------------------------

local failed_once: { [string]: boolean } = {}
-- A native that crashes inside the game ("internal") can leave the game hung even though VISE
-- catches the crash (seen 8 Dec 14:07). After one, the mod makes no more game calls this session.
local halted = false

-- Calls a native inside pcall. Returns ok, results... Logs the first failure per native.
local function call(name: string, sig: string, ...: any)
    if halted then
        return false
    end
    local res = table.pack(pcall(vise.native.call, name, sig, ...))
    if not res[1] then
        local err = tostring(res[2])
        if string.find(err, "internal", 1, true) then
            halted = true
            log("STOPPED: " .. name .. " crashed inside the game (" .. err .. "); no more game calls until the game restarts")
            return false
        end
        if not failed_once[name] then
            failed_once[name] = true
            log("call failed " .. name .. ": " .. err)
        end
        return false
    end
    return true, table.unpack(res, 2, res.n)
end

local function u64_is_zero(v: any): boolean
    if v == nil then
        return true
    end
    if type(v) == "number" then
        return v == 0
    end
    if type(v) == "string" then
        return string.match(v, "^0[xX]0*$") ~= nil
    end
    return false
end

local function hex(s: any): string
    if type(s) ~= "string" then
        return tostring(s)
    end
    return (string.gsub(s, ".", function(c) return string.format("%02X", string.byte(c)) end))
end

local function player_ped(): string?
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        return ped
    end
    return nil
end

local function player_id(): any
    local ok, id = call("PLAYER::PLAYER_ID", "->u64")
    if ok then
        return id
    end
    return nil
end

local function coords_of(ent: string): (boolean, number, number, number)
    local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ent, true)
    if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return true, x, y, z
    end
    return false, 0, 0, 0
end

local function put_at(ped: string, x: number, y: number, z: number)
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
end

local function dist2d(ax: number, ay: number, bx: number, by: number): number
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

-- Why the game, not you, is in charge now (nothing of the mod starts, moves you or re-arms you then), or nil.
local function scene(): string?
    local okC, cut = call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b")
    if okC and cut == true then
        return "a cutscene is playing"
    end
    local okF, faded = call("CAMERA::IS_SCREEN_FADED_OUT", "->b")
    if okF and faded == true then
        return "the screen is faded out"
    end
    return nil
end

local function trouble(ped: string): string?
    local okD, dead = call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true)
    if okD and dead == true then
        return "you are down"
    end
    return scene()
end

-- ---------------------------------------------------------------------------
-- Jobs: one multi-step job at a time (teleports); jobs wait between steps
-- ---------------------------------------------------------------------------

local clock = 0.0
local queued: { name: string, fn: () -> () }? = nil
local job_started = -1.0
local JOB_LIMIT = 40.0 -- two tries of a teleport, 13 s each at most
local job_name = ""

-- A job that hangs stops counting as running after the time limit.
local function job_running(): boolean
    return job_started >= 0 and clock - job_started < JOB_LIMIT
end

local function add_job(name: string, fn: () -> ()): boolean
    if job_running() or queued ~= nil then
        log(name .. ": busy with " .. (if job_running() then job_name else "another step") .. ", try again in a moment")
        return false
    end
    queued = { name = name, fn = fn }
    return true
end

-- ---------------------------------------------------------------------------
-- Weapons everywhere
-- ---------------------------------------------------------------------------

local weapons_cleared = 0
local weapons_last_log = 0.0

local function weapons_blocked(ped: string): boolean?
    local ok, blocked = call("WEAPON::_IS_WEAPON_SELECTION_DISABLED_FOR_PED", "h,u32->b", ped, 0)
    if ok then
        return blocked == true
    end
    return nil
end

local function weapons_tick(ped: string)
    if weapons_blocked(ped) == true and scene() == nil then -- a cutscene keeps your hands empty
        if call("WEAPON::_ENABLE_WEAPON_SELECTION_FOR_PED", "h,b->", ped, false) then
            weapons_cleared += 1
        end
    end
    if weapons_cleared > 0 and clock - weapons_last_log >= 30.0 then
        detail(string.format("weapons: cleared the no-weapons bit %d times in the last %.0f s",
            weapons_cleared, clock - weapons_last_log))
        weapons_cleared = 0
        weapons_last_log = clock
    end
end

-- ---------------------------------------------------------------------------
-- Doors: asking about one
-- ---------------------------------------------------------------------------

-- The door of an entity. _GET_DOOR_FROM_ENTITY crashes on an object that is not a door (8 Dec 14:07), so the entity is
-- asked "object?" and "door?" first. Not remembered: a wrong answer opens a door you are not at, and it is only asked
-- for what you face or aim at, a few times a second.
local function door_of(ent: string): any
    local okO, isobj = call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
    if not okO or isobj ~= true then
        return nil
    end
    local okD, isdoor = call("OBJECT::_IS_PROP_A_DOOR", "h->b", ent)
    if not okD or isdoor ~= true then
        return nil
    end
    local ok, door = call("OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", ent)
    if ok and not u64_is_zero(door) then
        return door
    end
    return nil
end

-- One text per door, "0x" and 16 digits, whichever side named it (a native, the door map, the hash answer).
local function door_key(door: any): string
    local digits = string.gsub(string.upper(tostring(door)), "^0X", "")
    return "0x" .. string.rep("0", 16 - #digits) .. digits
end

local function door_locked(door: any): boolean?
    local ok, locked = call("OBJECT::_IS_LOCKED_DOOR", "u64->b", door)
    if ok then
        return locked == true
    end
    return nil
end

-- An unlocked door can still be STUCK or BARRED: it stays shut (seen 21 Dec at a house, record
-- 0x1FF019CFC4F2788E: lock false, stuck true, closed, ratio 0). Both are bits of the door record's flag set,
-- the same 96-bit set the lock is in (game code, build 1.0.2.1): _IS_LOCKED_DOOR (0x3ce1100) reads word 0 bit 0,
-- _IS_STUCK_DOOR (0x3ce0fe0) word 0 bit 21 (0x200000), _IS_BARRED_DOOR (0x3ce15c0) word 0 bit 10 (0x400) while
-- bit 21 is clear. _REQUEST_SET_DOOR_FLAGS packs its three ints as that set (0x17ca540 -> 0x17ca700, request
-- type 7 + the bool); (true, 1, 0, 0) is the request that clears the lock (step 1). The same request with
-- 0x200000 / 0x400 in word 0 clears stuck / barred. All three readers only read (u64 record -> bool).
local STUCK_BIT, BARRED_BIT = 0x200000, 0x400

local function door_blocked(door: any): (boolean, boolean)
    local okS, stuck = call("OBJECT::_IS_STUCK_DOOR", "u64->b", door)
    local okB, barred = call("OBJECT::_IS_BARRED_DOOR", "u64->b", door)
    return okS and stuck == true, okB and barred == true
end

local function blocked_names(stuck: boolean, barred: boolean): string
    if stuck and barred then
        return "stuck and barred"
    end
    return if stuck then "stuck" else "barred"
end

-- ---------------------------------------------------------------------------
-- Unlocking doors
-- ---------------------------------------------------------------------------

local STEPS: { (any) -> () } = {
    function(d) call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", d, true, 1, 0, 0) end,
    function(d) call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", d, true, 0, 1, 0) end,
    function(d) call("OBJECT::_SET_DOOR_LOCK_STATE", "u64,i32->", d, 0) end,
    function(d) call("OBJECT::_SET_DOOR_ACCESS_TYPE", "u64,u32->", d, ACCESS_UNLOCKED) end,
}

-- The order to try the steps in: the one that worked before first.
local function step_order(): { number }
    local order = {}
    if learned.step >= 1 then
        table.insert(order, learned.step)
    end
    for i = 1, #STEPS do
        if i ~= learned.step then
            table.insert(order, i)
        end
    end
    return order
end

local function hold_open(door: any)
    call("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", door, 1.0, false, 1)
end

type DoorRec = { id: any, tried: { [number]: boolean }, step: number, state: string, nxt: number, seen: number, at: number, relocks: number, free_tries: number, freeing: string?, free_failed: boolean, requested: boolean, broken: boolean, held: boolean }
-- Only the doors this mod asked something of or looks after: with Realistic doors on, the ones you broke into.
local doors: { [string]: DoorRec } = {}
local stats = { seen = 0, unlocked = 0, forced = 0, failed = 0, relocked = 0, freed = 0, blocked = 0, restored = 0, broken = 0 }

-- The doors being visited come from the game's door map: no line per door, they are counted in the doors line instead.
local visiting_registry = false
local function door_log(line: string)
    if not visiting_registry then
        detail(line)
    end
end

local function door_rec(key: string, door: any): DoorRec
    local rec = doors[key]
    if rec == nil then
        rec = { id = door, tried = {}, step = 0, state = "new", nxt = 0, seen = clock, at = clock, relocks = 0, free_tries = 0, freeing = nil, free_failed = false, requested = false, broken = false, held = false }
        doors[key] = rec
        stats.seen += 1
    end
    return rec
end

-- The game keeps every door it uses in a pool of 1250 records and reuses only records no script owns. Each door
-- request makes this script own that door's record for the rest of the session (0x17ca600 sets the owned bit +0x22 & 2;
-- only the end of the owning game script clears it, no native does), and with nothing left to reuse the game stops at
-- its int3 0x135f098 (three crashes, 20 and 21 Dec). The door map says every 5 s how many records are reusable: 453 to
-- 688 in a long session with Realistic doors on, and 142 in the last line before the crash of 21 Dec 15:21, less than a
-- minute earlier. So doors unlock by themselves only while more than twice that is left. A door already asked
-- for costs nothing more, and one you break into yourself is one record.
local pool = { RESERVE = 300, reusable = nil :: number?, told = false }

local function may_request(rec: DoorRec): boolean
    local left = pool.reusable
    if rec.requested or rec.broken or left == nil or left > pool.RESERVE then
        return true
    end
    if not pool.told then
        pool.told = true
        log(string.format("doors: %d of the game's door records are left, so no more doors unlock by themselves for now (BREAK IN still works); a restart of the game frees them", left))
    end
    return false
end

local function mark_requested(rec: DoorRec)
    if not rec.requested then
        rec.requested = true
        if pool.reusable ~= nil then
            pool.reusable -= 1
        end
    end
end

-- Realistic doors. The game keeps most doors locked: door category defaults (DAT_1469cc694/95/96, read
-- live 21 Dec) are 1 -> 0x70B2A1DD and 2 -> 0x40329914, whose definition byte +0x13 (player may open) is 0, and
-- 3 -> 0xB2B8414B UNLOCKED (+0x13 = 1). With on.realistic a door keeps the game's lock, stuck and barred state;
-- a door this mod changed gets it back: _CLEAR_DOOR_FLAGS_REQUEST(door, true) takes back the type-8 flags request
-- every unlock / unstick here makes (0x3cea910 -> 0x1219100 with type 7 + bool, the type _REQUEST_SET_DOOR_FLAGS
-- (true, ...) adds), _RESET_DOOR_ACCESS_TYPE(door) the access type of step 4. Only on a door this mod asked something
-- of: each of the two calls owns the door's record too, and doing it to every door you passed crashed v12.0 to v12.3.
local function give_back(key: string, rec: DoorRec)
    call("OBJECT::_CLEAR_DOOR_FLAGS_REQUEST", "u64,b->", rec.id, true)
    call("OBJECT::_RESET_DOOR_ACCESS_TYPE", "u64->", rec.id)
    stats.restored += 1
    doors[key] = nil
end

-- One look at a door, at most every rec.nxt. followed: a look at a door of the map or between looks (it does not count
-- as the door being seen).
local function door_visit(key: string, door: any, followed: boolean?)
    local known = doors[key]
    if on.realistic and (known == nil or not known.broken) then
        if known ~= nil and known.requested and not known.held then
            give_back(key, known)
        end
        return
    end
    local rec = door_rec(key, door)
    rec.at = clock
    if not followed then
        rec.seen = clock
    end
    if clock < rec.nxt then
        return
    end
    local locked = door_locked(door)
    if locked == nil then
        rec.nxt = clock + 30
        return
    end
    if not locked then
        if rec.state == "trying" then
            rec.state = "unlocked"
            if learned.step ~= rec.step then
                learned.step = rec.step
                store("learned", learned)
            end
            if rec.relocks < 3 then -- a door that keeps being locked is not counted or logged each time
                stats.unlocked += 1
                door_log(string.format("door %s: unlocked by %s", key, STEP_NAMES[rec.step]))
            end
        elseif rec.state == "new" then
            rec.state = "free"
        end
        rec.tried = {}
        -- unlocked but stuck or barred: clear those bits too, then look again
        local stuck, barred = door_blocked(door)
        if stuck or barred then
            if rec.free_tries < 3 then
                if not may_request(rec) then
                    rec.nxt = clock + 5.0
                    return
                end
                rec.free_tries += 1
                rec.freeing = blocked_names(stuck, barred)
                local bits = bit32.bor(if stuck then STUCK_BIT else 0, if barred then BARRED_BIT else 0)
                mark_requested(rec)
                call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", door, true, bits, 0, 0)
                rec.nxt = clock + 0.4
                return
            end
            if not rec.free_failed then
                rec.free_failed = true
                stats.blocked += 1
                door_log(string.format("door %s: still %s after 3 flags requests", key, blocked_names(stuck, barred)))
            end
        elseif rec.freeing ~= nil then
            stats.freed += 1
            door_log(string.format("door %s: was %s; cleared by flags request", key, rec.freeing))
            rec.freeing = nil
            rec.free_tries = 0
        end
        -- looked at again every second once something has locked it again, every 10 s otherwise
        rec.nxt = clock + (if rec.relocks > 0 then 1.0 else 10)
        return
    end
    -- locked
    if not may_request(rec) then
        rec.nxt = clock + 5.0
        return
    end
    if rec.state == "unlocked" or rec.state == "free" then
        rec.relocks += 1
        if rec.relocks <= 3 then
            stats.relocked += 1
        end
        if rec.relocks == 3 then
            door_log("door " .. key .. ": something keeps locking it; it is unlocked again each second while you are near")
        end
        rec.state = "new"
        rec.tried = {}
    end
    local step = nil
    for _, s in ipairs(step_order()) do
        if not rec.tried[s] then
            step = s
            break
        end
    end
    mark_requested(rec)
    if step ~= nil then
        rec.tried[step] = true
        rec.step = step
        STEPS[step](door)
        rec.state = "trying"
        rec.nxt = clock + 0.4
        return
    end
    if on.force then
        hold_open(door)
        -- and the lock is asked to clear again (a script may have put it back just then)
        STEPS[if learned.step >= 1 then learned.step else 1](door)
        if rec.state ~= "forced" then
            rec.state = "forced"
            stats.forced += 1
            door_log("door " .. key .. ": the lock would not clear, so it is held open")
        end
        rec.nxt = clock + 2.0
    else
        if rec.state ~= "failed" then
            rec.state = "failed"
            stats.failed += 1
            door_log("door " .. key .. ": still locked after all 4 steps")
        end
        rec.nxt = clock + 30
    end
end

-- A door being unlocked is looked at again 0.4 s after each step; so is one that is held open or that something
-- locked again, while you were at it in the last 5 s. With Realistic doors on, a door asked for before gets the
-- game's state back here. A door with nothing to give back is forgotten 2 minutes after the last look.
local follow_last = 0.0
local function doors_follow_up()
    if clock - follow_last < 0.1 then
        return
    end
    follow_last = clock
    local given = 0
    for key, rec in pairs(doors) do
        if rec.held then
            continue -- the break-in under way needs what it asked for
        elseif on.realistic and not rec.broken then
            if not rec.requested then
                doors[key] = nil
            elseif given < 8 then
                given += 1
                give_back(key, rec)
            end
        elseif clock >= rec.nxt and (rec.state == "trying" or ((rec.relocks > 0 or rec.state == "forced") and clock - rec.seen < 5.0)) then
            door_visit(key, rec.id, true)
        elseif not rec.requested and not rec.broken and clock - rec.at > 120.0 then
            doors[key] = nil
        end
    end
end

local registry_size = 0 -- doors in the last list from the door map
local doors_last_log = 0.0
local doors_last_line = ""
local function doors_report()
    if not on.diag or clock - doors_last_log < 60.0 then
        return
    end
    doors_last_log = clock
    local line = string.format("doors: %d handled, %d unlocked, %d freed (stuck/barred), %d still stuck/barred, %d held open, %d would not open, %d locked again; realistic %s: %d given back the game's state, %d broken into",
        stats.seen, stats.unlocked, stats.freed, stats.blocked, stats.forced, stats.failed, stats.relocked, if on.realistic then "on" else "off",
        stats.restored, stats.broken)
    if line ~= doors_last_line then
        doors_last_line = line
        log(line)
    end
end

-- Every door loaded near you. The native helper open_access_doors.asi (bin\plugins) walks the game's own door map on
-- request and answers with the door handles (the u64 the door natives take) and the state of the record pool. A part's
-- handles come as one string of 16 hex digits per door: VISE drops an event with more than 512 JSON values. Without the
-- helper no door unlocks by itself (Realistic doors off), and the kick uses the game's clip.
local REGISTRY_EVERY = 5.0 -- seconds between two door lists
local REGISTRY_PER_TICK = 8 -- doors of the list looked at each tick, at least
local REGISTRY_PER_TICK_MAX = 64 -- and at most (a door that is not due costs a table read)
local registry = {
    keys = {} :: { string }, i = 0, seq = -1, parts = {} :: { [number]: string }, got = 0,
    last_req = -100.0, answered = false, busy = 0, error_logged = false, missing_logged = false,
    last_line = -100.0,
}
pcall(function()
    vise.events.on("open_access:doors", function(p: any)
        if type(p) ~= "table" then
            return
        end
        registry.answered = true
        if p.busy then
            registry.busy += 1
            return
        end
        if p.error ~= nil then
            if not registry.error_logged then
                registry.error_logged = true
                log("door map: " .. tostring(p.error) .. "; no door unlocks by itself (BREAK IN still works)")
            end
            return
        end
        if type(p.part) ~= "number" or type(p.parts) ~= "number" or type(p.handles) ~= "string" then
            return
        end
        if type(p.reusable) == "number" then
            pool.reusable = p.reusable
            if p.reusable > pool.RESERVE then
                pool.told = false
            end
        end
        if p.seq ~= registry.seq then
            registry.seq = p.seq
            registry.parts = {}
            registry.got = 0
        end
        if registry.parts[p.part] == nil then
            registry.parts[p.part] = p.handles
            registry.got += 1
        end
        if registry.got < p.parts then
            return
        end
        local list: { string } = {}
        for part = 1, p.parts do
            local s = registry.parts[part] or ""
            for at = 1, #s - 15, 16 do
                table.insert(list, "0x" .. string.sub(s, at, at + 15))
            end
        end
        registry.keys = list
        registry_size = #list
        -- The walk goes on where it was (the map's order changes only when it grows), so every door is reached even
        -- when a pass takes longer than one list.
        if registry.i >= #list then
            registry.i = 0
        end
        registry.parts = {}
        if on.diag and clock - registry.last_line >= 60 then
            registry.last_line = clock
            log(string.format(
                "door registry: %d doors loaded near you of %d registered (%d groups)%s; game records: %d used of %d, %d owned by scripts, %d reusable; %d busy answers so far",
                tonumber(p.total) or #list, tonumber(p.registered) or 0, tonumber(p.groups) or 0,
                if p.truncated then ", list cut short" else "", tonumber(p.used) or 0, tonumber(p.capacity) or 0,
                tonumber(p.owned) or 0, tonumber(p.reusable) or 0, registry.busy))
        end
    end)
end)

local function registry_tick()
    if clock - registry.last_req >= REGISTRY_EVERY then
        registry.last_req = clock
        pcall(vise.events.emit, "open_access:doors_request", {})
        if not registry.answered and clock > 30 and not registry.missing_logged then
            registry.missing_logged = true
            log("door map: no answer from bin\\plugins\\open_access_doors.asi (install it with the mod); no door unlocks by itself (BREAK IN still works)")
        end
    end
    local n = #registry.keys
    if n == 0 or (on.realistic and next(doors) == nil) then
        return
    end
    local per = math.clamp(math.ceil(n / (REGISTRY_EVERY * 60)), REGISTRY_PER_TICK, REGISTRY_PER_TICK_MAX)
    local last = math.min(registry.i + per, n)
    visiting_registry = true
    for i = registry.i + 1, last do
        local key = registry.keys[i]
        door_visit(key, key, true)
    end
    visiting_registry = false
    registry.i = if last >= n then 0 else last
end

-- The door you aim at (works at any range while a weapon is out).
local aim_buf = buffer.create(32)
local aim_last = 0.0

local function aimed_entity(player: any): string?
    buffer.fill(aim_buf, 0, 0)
    local ok, aiming = call("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", "u64,buf->b", player, aim_buf)
    if not ok or aiming ~= true then
        return nil
    end
    local ent = buffer.readstring(aim_buf, 0, 16)
    if vise.native.handle_valid(ent) then
        return ent
    end
    return nil
end

local function aim_tick(player: any)
    if on.realistic or clock - aim_last < 0.15 then
        return
    end
    aim_last = clock
    local ent = aimed_entity(player)
    if ent then
        local door = door_of(ent)
        if door ~= nil then
            door_visit(door_key(door), door)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Breaking in: is there a room, and the shot
-- ---------------------------------------------------------------------------

-- Is there anything behind a door? Many doors of the map are only the front of a building (22 Dec: Sweetbay Inn
-- room 109 opened into black: no floor and nothing drawn). GET_INTERIOR_AT_COORDS cannot tell: it answers with the
-- interior whose box holds the point, also where that interior has no room (grid read live around 109: only one ground
-- floor room of the wing has a floor). A floor can: MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD (v3,buf,buf->b, as in
-- VISE's world_nav) finds one 1 m under you in front of a real room and none in the hollow. (nx, ny) points from the
-- door to you. true = floor, false = nothing, nil = the interior there is still loading (entry_tick asks for it).
-- A door that cannot be checked stays shut: that costs a door, the other way round costs a fall through the map.
local behind = { seen = {} :: { [string]: { v: boolean?, at: number, since: number, told: boolean } }, swept = 0.0,
    z = buffer.create(4), n = buffer.create(16), DIST = { 1.2, 2.0, 3.0 }, WAIT = 8.0, dead_logged = false }

function behind.look(x: number, y: number, z: number, nx: number, ny: number): boolean?
    local loading = false
    for _, d in ipairs(behind.DIST) do
        local bx, by = x - nx * d, y - ny * d
        local ok, found = call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", bx, by, z + 0.5, behind.z, behind.n)
        if not ok then
            if not behind.dead_logged then
                behind.dead_logged = true
                log("the game does not say where floors are, so locked doors stay shut")
            end
            return false
        end
        local g = buffer.readf32(behind.z, 0)
        if found == true and g > z - 3.0 then
            return true
        end
        local okI, id = call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", bx, by, z)
        if okI and type(id) == "number" and id ~= 0 then
            local okR, ready = call("INTERIOR::IS_INTERIOR_READY", "i32->b", id)
            loading = loading or (okR and ready ~= true)
        end
    end
    if loading then
        return nil
    end
    return false
end

-- The same, kept 5 s per door; an interior that is not ready after WAIT s counts as nothing. z = your own height.
function behind.has_room(door: any, x: number, y: number, z: number, nx: number, ny: number): boolean
    local len = math.sqrt(nx * nx + ny * ny)
    if len < 0.3 then
        return false -- not a wall-like hit: no direction to look in
    end
    if clock - behind.swept > 60.0 then -- doors left behind
        behind.swept = clock
        for k, r in pairs(behind.seen) do
            if clock - r.at > 60.0 then
                behind.seen[k] = nil
            end
        end
    end
    local key = door_key(door)
    local rec = behind.seen[key]
    if rec == nil or (rec.v == nil and clock - rec.at >= 0.5) or clock - rec.at >= 5.0 then
        local since = if rec ~= nil and rec.v == nil then rec.since else clock
        rec = { v = behind.look(x, y, z, nx / len, ny / len), at = clock, since = since, told = rec ~= nil and rec.told }
        behind.seen[key] = rec
    end
    local r = rec :: { v: boolean?, at: number, since: number, told: boolean }
    if r.v == true then
        return true
    end
    if (r.v == false or clock - r.since >= behind.WAIT) and not r.told then
        r.told = true
        log(string.format("door %s: nothing behind it (no floor within %.0f m); it stays shut", key, behind.DIST[#behind.DIST]))
    end
    return false
end

local function is_broken(door: any): boolean
    local rec = doors[door_key(door)]
    return rec ~= nil and rec.broken
end

local function break_in(door: any, why: string)
    local key = door_key(door)
    local rec = door_rec(key, door)
    if rec.broken then
        return
    end
    rec.broken = true
    rec.nxt = 0
    stats.broken += 1
    door_visit(key, door)
    log(string.format("door %s: %s; it is open to you from now on", key, why))
end

-- Break in by shooting. While you aim at a door within 25 m that is locked, stuck or barred and fire
-- (PED::IS_PED_SHOOTING h->b, vise-src docs), the door is broken into: unlocked and freed by the same requests
-- as before, and it stays open to you.
local shot = { last = 0.0, unseen = {} :: { [string]: boolean },
    hit = buffer.create(8), at = buffer.create(32), n = buffer.create(32), ent = buffer.create(32) }

-- The door's face, from a ray at chest height to the door a little to either side of its hinge: its point and the
-- direction it faces, or nil when no ray meets the door (you see it edge-on, or something stands in between).
function shot.face(ped: string, ent: string, px: number, py: number, pz: number, ax: number, ay: number, az: number): (number?, number, number, number)
    local dx, dy = ax - px, ay - py
    local len = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
    for _, side in ipairs({ 0.5, -0.5, 0.25, -0.25 }) do
        local tx, ty = ax - dy / len * side + dx / len, ay + dx / len * side + dy / len
        local okH, id = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
            px, py, pz + 0.2, tx, ty, az + 1.2, -1, ped, 7)
        if okH and type(id) == "number" and id ~= 0 then
            buffer.fill(shot.hit, 0, 0)
            buffer.fill(shot.ent, 0, 0)
            local okG, st = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", id, shot.hit, shot.at, shot.n, shot.ent, false)
            if okG and st == 2 and buffer.readu8(shot.hit, 0) ~= 0 and buffer.readstring(shot.ent, 0, 16) == ent then
                return buffer.readf32(shot.at, 0), buffer.readf32(shot.at, 4), buffer.readf32(shot.n, 0), buffer.readf32(shot.n, 4)
            end
        end
    end
    return nil, 0, 0, 0
end

local function break_tick(ped: string)
    if clock - shot.last < 0.1 then
        return
    end
    shot.last = clock
    local okS, shooting = call("PED::IS_PED_SHOOTING", "h->b", ped)
    if not okS or shooting ~= true then
        return
    end
    local player = player_id()
    local ent = if player ~= nil then aimed_entity(player) else nil
    if not ent then
        return
    end
    local door = door_of(ent)
    if door == nil or is_broken(door) then
        return
    end
    local okA, ax, ay, az = coords_of(ent)
    local okP, px, py, pz = coords_of(ped)
    if not okA or not okP or (ax - px) ^ 2 + (ay - py) ^ 2 + (az - pz) ^ 2 > 25.0 * 25.0 then
        return
    end
    local stuck, barred = door_blocked(door)
    if door_locked(door) ~= true and not stuck and not barred then
        return
    end
    local fx, fy, nx, ny = shot.face(ped, ent, px, py, pz, ax, ay, az)
    if fx == nil then
        -- Which side of it is the room is not known, so the floor cannot be looked for: the door stays shut.
        local key = door_key(door)
        if not shot.unseen[key] then
            shot.unseen[key] = true
            log(string.format("door %s: its face is not in view from here, so what lies behind it cannot be checked; shoot it from the front", key))
        end
        return
    end
    -- a door's position is its hinge at floor height; yours is about 1 m above the floor
    if behind.has_room(door, fx, fy, az + 1.0, nx, ny) then
        break_in(door, "lock shot off")
    end
end

-- Break into a locked door: kick it in, or pick its lock with the snap gun. Facing a locked, stuck or barred
-- door within 1.6 m on foot, the game's own interaction prompt BREAK IN shows on the door (prompt_helpers:
-- _REGISTER_STANDALONE_INTERACTION on the door entity, the game's interact key). Its press opens the game's own list
-- menu (list_menu_helpers, the fridge/cupboard kind) with both ways in: KICK IT IN and PICK THE LOCK (greyed until
-- the story gives you the snap gun). Facts used (game build 1.0.2.1):
--   * the door ahead: SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE (from, to, -1, you, 7) and
--     GET_SHAPE_TEST_RESULT (status 2, hit byte, end, normal, entity), the pair Kerosene checked in game;
--   * the snap gun: tool_snap_gun 0xEE916660 (unlock category 0x0907BA2D). UNLOCK_IS_UNLOCKED's handler 0x44cb870
--     -> 0x1500390 reads only its first argument, the unlock hash;
--   * the kick is the game's own break-in task, TASK::_BREACH_DOOR (0x044bcc50 -> 0x044f8090: ped, u32 door hash,
--     bool start -> bool; with start false it only answers whether the door can be breached, with true it gives
--     you the task 0x01d18710 at priority 0x21). The game picks the clip, lines you up and breaks the door. The
--     door hash comes from open_access_doors.asi 1.1.0 (no native gives it). Right before, the door is made
--     breachable through its flag request: word 0 bits 0x200040 (stuck, breachable) to 0x40, so
--     _IS_BREACHABLE_DOOR ((word & 0x200040) == 0x40) is true; the request triple is (mask, value, remove) per bit
--     (0x141360120). The door counts as broken into when _IS_BROKEN_DOOR or the lock clears within 10 s;
--   * a door the game cannot breach (no hash, or _BREACH_DOOR answers false, or the task did not break it within
--     10 s) is kicked with the game's locked-door kick clip (gameplay@interaction_doors@locked@generic@break@static@
--     normal@success@kick kick_0, 3.267 s, through vise.anim.play) and opens when the clip has played;
--   * the lock pick plays the game's lockpick approach clip (scripted@mini_game@approaches@lockpicking@door
--     lf_enter, 1.167 s; that dictionary has no other clip), then the lock opens.
--   * the game's own lockpick is the engine's player action player_action_pick_lock (0xD935E0B4, verb pick_lock;
--     data.rpf data/ai/playeractiondata/playeractions, tuning in .../playeractionlockpicks). PLAYER::
--     _SET_PLAYER_ACTION_TARGET_ENTITY (0x4507b70) takes such an action hash and an entity, but it is not used
--     here yet: the action's conditions are not decoded (so whether a target on a door gets it offered is unknown),
--     no native reads a player action's state (none of the 56 PLAYER_ACTION natives), and success reaches scripts
--     only as a script event
--     (0x52AE9189, RSGS.Americas.Robberies.IDoorEntryManager).
local Prompt = require("prompt_helpers")
local ListMenu = require("list_menu_helpers")
local Lockpick = require("open_access_lockpick")
type EntryClip = { dict: string, clip: string, secs: number }
local KICK_CLIP: EntryClip = { dict = "gameplay@interaction_doors@locked@generic@break@static@normal@success@kick", clip = "kick_0", secs = 3.267 }
local PICK_CLIP: EntryClip = { dict = "scripted@mini_game@approaches@lockpicking@door", clip = "lf_enter", secs = 1.167 }
local SNAP_GUN = 0xEE916660
local CLIP_WAIT = 5.0 -- seconds the clip may take to start (vise.anim.play loads the dictionary first)
local BREACH_WAIT = 6.0 -- seconds the game's break-in gets to open the door
local HASH_WAIT = 2.0 -- seconds the door helper gets to answer with the door's hash
local LIST_LEAVE_M = 2.0 -- the list closes when you are this far from where you opened it
-- Lock (1), stuck (0x200000) and barred (0x400) off, breachable (0x40) on. The one script that sends the player
-- through a door this way (473489e898504d8b, 0x081b2x) clears lock and stuck in the same tick right before
-- _BREACH_DOOR(PLAYER_PED_ID(), ...); 25e164d6 clears barred first. The task notes the lock at its start (0x59c7c80:
-- word 0 bit 0 -> task +0x4fd bit 0). With the lock left on the door was still shut after 10 s (22 Dec).
local BREACHABLE_BITS, BREACHABLE_BIT = 0x200441, 0x40
local ZERO16 = string.rep("\0", 16)
local ray_hit, ray_at, ray_n, ray_e = buffer.create(8), buffer.create(32), buffer.create(32), buffer.create(32)
type EntryAct = { door: any, mode: string, clip: EntryClip?, ped: string, started: number, playing: number?, hash_asked: number?, breach: number? }
local fentry = {
    ent = nil :: string?, door = nil :: any, prompt = nil :: number?, last = 0.0,
    menu_door = nil :: any, menu_ped = nil :: string?, mx = 0.0, my = 0.0, mz = 0.0, -- where you opened the list
    now = 0.0, -- seconds, standing still while the game is paused
    act = nil :: EntryAct?, level = 2, pick_door = nil :: any, picker = nil :: any, snap = false, snap_t = -100.0, failed_logged = false,
    hx = 0.0, hy = 0.0, hz = 0.0, nx = 0.0, ny = 0.0, -- the point of the door ahead, your height, and its face
}
-- door -> the game's u32 door hash, or false when the helper said there is none
local door_hashes: { [string]: number | boolean } = {}
local PICK_ROW = 2
do
    local n = stored("pick_level")
    if type(n) == "number" and n == n then
        fentry.level = math.clamp(math.floor(n), 1, Lockpick.levels())
    end
end
-- The mod's own lockpick mini-game for PICK THE LOCK; only a win reaches break_in.
fentry.picker = Lockpick.new({
    call = call,
    log = log,
    detail = detail,
    done = function(won: boolean, why: string)
        if won then
            break_in(fentry.pick_door, "lock picked")
        else
            log(string.format("door %s: not picked (%s)", tostring(fentry.pick_door), why))
        end
        fentry.pick_door = nil
    end,
})

pcall(function()
    vise.events.on("open_access:door_hash", function(p: any)
        if type(p) ~= "table" or type(p.handle) ~= "string" then
            return
        end
        local key = door_key(p.handle)
        if type(p.hash) == "number" then
            door_hashes[key] = p.hash
        else
            door_hashes[key] = false
            log(string.format("door %s: no hash from the door helper (%s)", p.handle, tostring(p.why)))
        end
    end)
end)

local function door_ahead(ped: string): (string?, any)
    local okP, px, py, pz = coords_of(ped)
    if not okP then
        return nil, nil
    end
    local okF, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not okF or type(fx) ~= "number" or type(fy) ~= "number" then
        return nil, nil
    end
    local z = pz + 0.2
    local ok, id = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
        px, py, z, px + fx * 1.6, py + fy * 1.6, z, -1, ped, 7)
    if not ok or type(id) ~= "number" or id == 0 then
        return nil, nil
    end
    buffer.fill(ray_hit, 0, 0)
    buffer.fill(ray_e, 0, 0)
    local ok2, st = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", id, ray_hit, ray_at, ray_n, ray_e, false)
    if not ok2 or st ~= 2 or buffer.readu8(ray_hit, 0) == 0 then
        return nil, nil
    end
    local ent = buffer.readstring(ray_e, 0, 16)
    if ent == ZERO16 or not vise.native.handle_valid(ent) then
        return nil, nil
    end
    local door = door_of(ent)
    if door == nil then
        return nil, nil
    end
    fentry.hx, fentry.hy, fentry.hz = buffer.readf32(ray_at, 0), buffer.readf32(ray_at, 4), pz
    fentry.nx, fentry.ny = buffer.readf32(ray_n, 0), buffer.readf32(ray_n, 4)
    return ent, door
end

local function has_snap_gun(): boolean
    if clock - fentry.snap_t >= 10.0 then
        fentry.snap_t = clock
        local ok, v = call("UNLOCK::UNLOCK_IS_UNLOCKED", "u32,u32->b", SNAP_GUN, 0)
        local now = ok and v == true
        if now ~= fentry.snap then
            detail(if now then "snap gun: you have it; PICK THE LOCK is offered at locked doors" else "snap gun: not unlocked yet; PICK THE LOCK stays greyed")
        end
        fentry.snap = now
    end
    return fentry.snap
end

local function fentry_prompt_clear()
    if fentry.prompt ~= nil then
        pcall(Prompt.remove, fentry.prompt)
        fentry.prompt = nil
    end
    fentry.ent, fentry.door = nil, nil
end

local function fentry_menu_close()
    if fentry.menu_door ~= nil then
        pcall(ListMenu.close)
        fentry.menu_door, fentry.menu_ped = nil, nil
    end
end

local function play_clip(ped: string, c: EntryClip): string
    if type(vise.anim) ~= "table" or type(vise.anim.play) ~= "function" then
        return "vise.anim unavailable"
    end
    local ok, res = pcall(vise.anim.play, ped, c.dict, c.clip, { loop = false, blend_in = 0.25, blend_out = 0.25, timeout = CLIP_WAIT })
    if not ok then
        return "error " .. tostring(res)
    elseif type(res) == "table" and type((res :: any).status) == "string" then
        return (res :: any).status
    end
    return tostring(res)
end

local function start_clip(ped: string, door: any, mode: string, why: string)
    local c = if mode == "pick" then PICK_CLIP else KICK_CLIP
    local status = play_clip(ped, c)
    log(string.format("door %s: %s (clip %s %s: %s)", tostring(door), why, c.dict, c.clip, status))
    fentry.act = { door = door, mode = mode, clip = c, ped = ped, started = fentry.now, playing = if status == "playing" then fentry.now else nil }
end

local function fentry_let_go(door: any)
    local rec = doors[door_key(door)]
    if rec ~= nil then
        rec.held = false
    end
end

-- A break-in that is under way ends without opening the door: the clip stops, and a door start_breach asked for is
-- given back (doors_follow_up, or the unload handler).
local function fentry_cancel(why: string)
    local a = fentry.act
    if a == nil then
        return
    end
    fentry.act = nil
    fentry_let_go(a.door)
    if a.clip ~= nil and type(vise.anim) == "table" and type(vise.anim.stop) == "function" then
        pcall(vise.anim.stop, a.ped, a.clip.dict, a.clip.clip)
    end
    log(string.format("door %s: the break-in stopped (%s)", tostring(a.door), why))
end

-- Open or broken; the lock says nothing any more, start_breach clears it.
local function door_ratio(door: any): number
    local ok, r = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", door)
    return if ok and type(r) == "number" then math.abs(r) else 0
end

local function door_gave_way(door: any): boolean
    local okB, br = call("OBJECT::_IS_BROKEN_DOOR", "u64->b", door)
    if okB and br == true then
        return true
    end
    return door_ratio(door) > 0.3
end

-- The game's break-in, once the door's hash is known. false = it cannot run for this door (the clip kick does).
local function start_breach(ped: string, a: EntryAct, hash: number): boolean
    local okC, can = call("TASK::_BREACH_DOOR", "h,u32,b->b", ped, hash, false)
    if not okC or can ~= true then
        log(string.format("door %s (hash %d): the game's break-in is not offered for it (%s)", tostring(a.door), hash, if okC then tostring(can) else "call failed"))
        return false
    end
    local rec = door_rec(door_key(a.door), a.door)
    mark_requested(rec)
    rec.held = true
    call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", a.door, true, BREACHABLE_BITS, BREACHABLE_BIT, 0)
    local okS, started = call("TASK::_BREACH_DOOR", "h,u32,b->b", ped, hash, true)
    a.breach = fentry.now
    if not okS or started ~= true then
        log(string.format("door %s (hash %d): the game's break-in did not start (%s)", tostring(a.door), hash, if okS then tostring(started) else "call failed"))
        return false
    end
    log(string.format("door %s (hash %d): kicking it in with the game's break-in", tostring(a.door), hash))
    return true
end

local function finish(a: EntryAct, how: string)
    fentry.act = nil
    fentry_let_go(a.door)
    if a.mode == "pick" then
        break_in(a.door, "lock picked with the snap gun")
        return
    end
    break_in(a.door, how)
    if how ~= "kicked in by the game's break-in" then
        hold_open(a.door)
    end
end

local function fentry_act_tick(ped: string)
    local a = fentry.act :: EntryAct
    local why = if ped ~= a.ped then "you are someone else now" else trouble(ped)
    if why ~= nil then
        fentry_cancel(why)
        return
    end
    if a.mode == "kick" and a.clip == nil then
        if a.breach ~= nil then
            if door_gave_way(a.door) then
                finish(a, "kicked in by the game's break-in")
            elseif fentry.now - (a.breach :: number) >= BREACH_WAIT then
                start_clip(ped, a.door, "kick", string.format("the game's break-in did not open it within %.0f s (open ratio %.2f); kicking it with the game's kick clip", BREACH_WAIT, door_ratio(a.door)))
            end
            return
        end
        local h = door_hashes[door_key(a.door)]
        if type(h) == "number" then
            if not start_breach(ped, a, h) then
                start_clip(ped, a.door, "kick", "kicking it in with the game's kick clip")
            end
        elseif h == false or fentry.now - (a.hash_asked :: number) >= HASH_WAIT then
            start_clip(ped, a.door, "kick", if h == false then "kicking it in with the game's kick clip (no door hash)" else "kicking it in with the game's kick clip (the door helper did not answer)")
        end
        return
    end
    local c = a.clip :: EntryClip
    if a.playing == nil then
        local okI, playing = pcall(function() return vise.anim.is_playing(ped, c.dict, c.clip) end)
        if okI and playing == true then
            a.playing = fentry.now
        elseif fentry.now - a.started < CLIP_WAIT then
            return
        else
            log(string.format("door %s: the clip %s did not start within %.0f s; the door gives way without it", tostring(a.door), c.clip, CLIP_WAIT))
            a.playing = fentry.now - c.secs
        end
    end
    if fentry.now - (a.playing :: number) < c.secs then
        return
    end
    finish(a, "kicked in")
end

local function fentry_choose(row: number)
    local door, ped = fentry.menu_door, fentry.menu_ped
    fentry.menu_door, fentry.menu_ped = nil, nil
    if door == nil or ped == nil then
        return
    end
    if row == PICK_ROW then
        if on.minigame and fentry.picker.start(ped, fentry.level) then
            fentry.pick_door = door
            log(string.format("door %s: picking the lock (mini-game, level %d; clip %s %s: %s)", tostring(door), fentry.level,
                PICK_CLIP.dict, PICK_CLIP.clip, play_clip(ped, PICK_CLIP)))
            return
        end
        start_clip(ped, door, "pick", "picking the lock with the snap gun")
        return
    end
    fentry.act = { door = door, mode = "kick", clip = nil, ped = ped, started = fentry.now, hash_asked = fentry.now }
    if door_hashes[door_key(door)] == nil then
        pcall(vise.events.emit, "open_access:door_hash_request", { handle = tostring(door) })
    end
end

-- The list's rows are game text keys from vise.gameui.text_key (the game shows a key's words wherever it shows
-- that label; ListMenu takes a label hash as a row). Plain words go through VISE::_SET_TEXT_LABEL, which not every
-- installed VISE has (vise.log 21 Dec: "resolve failed for 'VISE::_SET_TEXT_LABEL': not_found", no list).
-- The keys are made once and kept (fixed words).
local row_keys: { [string]: number } = {}
local function row_key(words: string): (number?, string?)
    local k = row_keys[words]
    if k ~= nil then
        return k, nil
    end
    if type(vise.gameui) ~= "table" or type(vise.gameui.text_key) ~= "function" then
        return nil, "this VISE has no vise.gameui.text_key"
    end
    local ok, hash, err = pcall(vise.gameui.text_key, words)
    if not ok then
        return nil, tostring(hash)
    end
    if type(hash) ~= "number" or hash == 0 then
        return nil, tostring(err or "no text key")
    end
    row_keys[words] = hash
    return hash, nil
end

-- The picked row comes from the game's own list event, as in the game's list class (story000 script, type
-- F9609C35, func_5CFAA6): UI event channel 0x26B62001, a 24-byte record { u32 kind, i32 item, u32 what, ... }, kind
-- 0xB841988C = a button on an item, what 0x45021B6F = accept (item 2 is the first row) or 0x37418674 = back. The game
-- keeps the events of a channel with no listener for EVENTS_UI_PEEK_MESSAGE / _POP_MESSAGE (push 0x1b96760, peek
-- 0x4035e90). ListMenu.update is not used: it counts INPUT_GAME_MENU_UP / _DOWN to guess the row, but the list also
-- moves on the stick (INPUT_GAME_MENU_STICK_UP / _DOWN, W and S on the keyboard), so PICK THE LOCK chosen with S was
-- read as row 1 and kicked the door.
local list_ev = {
    CHANNEL = 0x26B62001, BUTTON = 0xB841988C, ACCEPT = 0x45021B6F, BACK = 0x37418674,
    CANCEL = vise.joaat("INPUT_GAME_MENU_CANCEL"), buf = buffer.create(24), cancel_down = true,
}

-- The oldest list event, taken off the game's queue: kind, item, what; nil when there is none.
function list_ev.take(): (number?, number?, number?)
    buffer.fill(list_ev.buf, 0, 0)
    local ok, got = call("UIEVENTS::EVENTS_UI_PEEK_MESSAGE", "u32,buf->b", list_ev.CHANNEL, list_ev.buf)
    if not ok or got ~= true then
        return nil, nil, nil
    end
    call("UIEVENTS::EVENTS_UI_POP_MESSAGE", "u32->", list_ev.CHANNEL)
    return buffer.readu32(list_ev.buf, 0), buffer.readi32(list_ev.buf, 4), buffer.readu32(list_ev.buf, 8)
end

-- Before a list opens: events left from an earlier list are not this list's.
function list_ev.drain()
    for _ = 1, 64 do
        if list_ev.take() == nil then
            break
        end
    end
    list_ev.cancel_down = true -- a button held as the list opens is no press
end

-- Why the list has no business on screen any more, or nil. The game takes a list away for a cutscene or a death and
-- tells nobody (list_menu_helpers), and waiting for a Back press that never comes would end every later break-in.
-- You cannot walk while the list is open, so walking away from where you opened it means that it is gone.
local function list_gone(ped: string): string?
    if ped ~= fentry.menu_ped then
        return "you are someone else now"
    end
    local why = trouble(ped)
    if why ~= nil then
        return why
    end
    local okF, foot = call("PED::IS_PED_ON_FOOT", "h->b", ped)
    if okF and foot ~= true then
        return "you are not on foot"
    end
    local ok, x, y, z = coords_of(ped)
    if ok and (x - fentry.mx) ^ 2 + (y - fentry.my) ^ 2 + (z - fentry.mz) ^ 2 > LIST_LEAVE_M * LIST_LEAVE_M then
        return "you walked away"
    end
    return nil
end

local function fentry_menu_tick(ped: string)
    local gone = list_gone(ped)
    if gone ~= nil then
        log("door menu: closed (" .. gone .. ")")
        fentry_menu_close()
        return
    end
    for _ = 1, 16 do
        local kind, item, what = list_ev.take()
        if kind == nil then
            break
        end
        if kind == list_ev.BUTTON and what == list_ev.BACK then
            fentry_menu_close()
            return
        elseif kind == list_ev.BUTTON and what == list_ev.ACCEPT then
            local row = (item :: number) - 1 -- item 2 = row 1
            if row == 1 or row == PICK_ROW then
                if ListMenu.is_enabled(row) then
                    log(string.format("door menu: the game reports row %d (%s)", row, if row == PICK_ROW then "PICK THE LOCK" else "KICK IT IN"))
                    pcall(ListMenu.close)
                    fentry_choose(row)
                    return
                end
            else
                log(string.format("door menu: the game reports item %s, not a row of this list; nothing done", tostring(item)))
            end
        end
    end
    -- Back also closes the list straight from the button, so it can always be left.
    local okC, down = call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, list_ev.CANCEL)
    local now = okC and down == true
    if now and not list_ev.cancel_down then
        fentry_menu_close()
    end
    list_ev.cancel_down = now
end

-- Opens the list for the door whose BREAK IN was pressed.
local function fentry_open_list(ped: string, door: any)
    local snap = on.snapgun and has_snap_gun()
    local kick_key, e1 = row_key("KICK IT IN")
    local pick_key, e2 = row_key(if snap then "PICK THE LOCK" elseif on.snapgun then "PICK THE LOCK (NEEDS THE SNAP GUN)" else "PICK THE LOCK (SWITCHED OFF)")
    local okO, err = false, e1 or e2
    if kick_key ~= nil and pick_key ~= nil then
        list_ev.drain()
        okO, err = ListMenu.open({
            { text = kick_key, enabled = on.kick },
            { text = pick_key, enabled = snap },
        })
    end
    if okO then
        fentry.menu_door, fentry.menu_ped = door, ped
        local _, x, y, z = coords_of(ped)
        fentry.mx, fentry.my, fentry.mz = x, y, z
        return
    end
    -- No list: the press still does something. Kick when kicking is on, else pick when you can.
    local choice = if on.kick then 1 elseif snap then PICK_ROW else 0
    log(string.format("door menu: the game's list did not open (%s); %s", tostring(err),
        if choice == 1 then "kicking instead" elseif choice == PICK_ROW then "picking the lock instead" else "nothing to do (kick and snap gun are off)"))
    if choice ~= 0 then
        fentry.menu_door, fentry.menu_ped = door, ped
        fentry_choose(choice)
    end
end

local function forced_entry_tick(ped: string, dt: number)
    if fentry.picker.active() then
        fentry.picker.tick(dt)
        return
    end
    if fentry.menu_door ~= nil or fentry.act ~= nil then
        if Lockpick.paused(call) then
            return
        end
        fentry.now += dt
        if fentry.menu_door ~= nil then
            fentry_menu_tick(ped)
        else
            fentry_act_tick(ped)
        end
        return
    end
    if fentry.prompt ~= nil and Prompt.pressed(fentry.prompt) then
        local door = fentry.door
        fentry_prompt_clear()
        if door ~= nil and trouble(ped) == nil then
            fentry_open_list(ped, door)
        end
        return
    end
    if clock - fentry.last < 0.25 then
        return
    end
    fentry.last = clock
    if not (on.kick or on.snapgun) then
        fentry_prompt_clear()
        return
    end
    local okF, foot = call("PED::IS_PED_ON_FOOT", "h->b", ped)
    if not okF or foot ~= true then
        fentry_prompt_clear()
        return
    end
    local ent, door = door_ahead(ped)
    if ent == nil or is_broken(door) then
        fentry_prompt_clear()
        return
    end
    local stuck, barred = door_blocked(door)
    if door_locked(door) ~= true and not stuck and not barred then
        fentry_prompt_clear()
        return
    end
    if trouble(ped) ~= nil or not behind.has_room(door, fentry.hx, fentry.hy, fentry.hz, fentry.nx, fentry.ny) then
        fentry_prompt_clear()
        return
    end
    has_snap_gun()
    if ent == fentry.ent and fentry.prompt ~= nil and Prompt.exists(fentry.prompt) then
        fentry.door = door
        return
    end
    fentry_prompt_clear()
    local id, err = Prompt.on(ent, "BREAK IN")
    if id == nil then
        if not fentry.failed_logged then
            fentry.failed_logged = true
            log("door prompt: the game made none (" .. tostring(err) .. ")")
        end
        return
    end
    if err ~= nil and not fentry.failed_logged then
        fentry.failed_logged = true
        log("door prompt: " .. tostring(err))
    end
    fentry.prompt, fentry.ent, fentry.door = id, ent, door
end

-- Switched off while something is under way.
local function forced_entry_off()
    if fentry.act ~= nil then
        fentry_cancel("switched off")
    end
    if fentry.prompt ~= nil then
        fentry_prompt_clear()
    end
    fentry_menu_close()
end

-- ---------------------------------------------------------------------------
-- Interiors held loaded
-- ---------------------------------------------------------------------------

-- keep = how far from (x, y) you may go before it is released: 40 m for an interior you touched, 250 m for a
-- teleport's target.
type PinRec = { x: number, y: number, keep: number }
local NEAR_KEEP, TELEPORT_KEEP = 40.0, 250.0
local pinned: { [number]: PinRec } = {}
local back_pos: { number }? = nil

local function interior_at(x: number, y: number, z: number): number
    local ok, id = call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
    if ok and type(id) == "number" then
        return id
    end
    return 0
end

-- The interior at the player's position (0 outside). GET_INTERIOR_FROM_ENTITY said 0 with the player
-- standing in Delights' lobby (8 Dec 14:13), so the position is asked instead.
local function interior_of_player(): number
    local ped = player_ped()
    if not ped then
        return 0
    end
    local ok, x, y, z = coords_of(ped)
    if not ok then
        return 0
    end
    return interior_at(x, y, z + 0.5)
end

local function pin(id: number, x: number, y: number, keep: number)
    local p = pinned[id]
    if p == nil then
        call("INTERIOR::PIN_INTERIOR_IN_MEMORY", "i32->", id)
        call("INTERIOR::SET_INTERIOR_ACTIVE", "i32,b->", id, true)
        pinned[id] = { x = x, y = y, keep = keep }
    elseif keep > p.keep then
        p.x, p.y, p.keep = x, y, keep
    end
end

local function unpin(id: number)
    call("INTERIOR::UNPIN_INTERIOR", "i32->", id)
    pinned[id] = nil
end

-- Released only when you are away from it: releasing the one you stand in makes the game put you outside
-- (seen 8 Dec 14:13).
local unpin_last = 0.0
local function unpin_far(ped: string)
    if next(pinned) == nil or clock - unpin_last < 0.5 then
        return
    end
    unpin_last = clock
    local ok, px, py = coords_of(ped)
    if not ok then
        return
    end
    for id, p in pairs(pinned) do
        if dist2d(p.x, p.y, px, py) > p.keep then
            unpin(id)
        end
    end
end

-- A teleport holds one interior at most: every other one an earlier teleport pinned is released, but never the one
-- you stand in.
local function unpin_others(keep: number)
    local here: number? = nil
    for id, p in pairs(pinned) do
        if id ~= keep and p.keep == TELEPORT_KEEP then
            here = here or interior_of_player()
            if id ~= here then
                unpin(id)
            end
        end
    end
end

-- A reload hands what this version holds to the next one (vise.hot); the mod being removed gives it all back. At
-- shutdown there is nothing left to give back to. VISE's own helpers take the prompt and the list away.
do
    local old = vise.hot.take()
    if type(old) == "table" then
        pcall(function()
            pinned = old.pinned
            back_pos = old.back_pos
            for key, broken in pairs(old.doors) do
                local rec = door_rec(key, key)
                rec.requested, rec.broken = true, broken
            end
        end)
    end
end
vise.hot.keep(function()
    local kept: { [string]: boolean } = {}
    for key, rec in pairs(doors) do
        if rec.requested then
            kept[key] = rec.broken
        end
    end
    return { pinned = pinned, back_pos = back_pos, doors = kept }
end)
vise.on_unload(function(reason: string)
    fentry.picker.stop("script unloading")
    if reason == "shutdown" then
        return
    end
    fentry_cancel("script unloading")
    if reason == "reload" then
        return
    end
    local here = interior_of_player()
    for id in pairs(pinned) do
        if id ~= here then
            unpin(id)
        end
    end
    for key, rec in pairs(doors) do
        if rec.requested then
            give_back(key, rec)
        end
    end
end)

-- ---------------------------------------------------------------------------
-- Story places
-- ---------------------------------------------------------------------------

local places_next = 0
local places_ok, places_bad = 0, 0
local places_last_pass = -1000.0
local places_report = false

local function unlock_place(hash: number): boolean
    return (call("MISC::_SET_UNAVAILABLE_CONTENT_LOCATION", "u32,b->", hash, false))
end

local function places_tick()
    if not on.places then
        places_next = 0
        return
    end
    if places_next == 0 then
        if clock - places_last_pass < 20.0 then
            return
        end
        places_next = 1
        places_ok, places_bad = 0, 0
    end
    local last = math.min(places_next + 39, #PLACES)
    for i = places_next, last do
        if unlock_place(PLACES[i][1]) then
            places_ok += 1
        else
            places_bad += 1
        end
    end
    if last >= #PLACES then
        if places_report then
            places_report = false
            detail(string.format("places: cleared the unavailable flag on %d places (%d calls failed); repeats every 20 s", places_ok, places_bad))
        end
        places_next = 0
        places_last_pass = clock
    else
        places_next = last + 1
    end
end

-- ---------------------------------------------------------------------------
-- Teleports (inside jobs only: they wait)
-- ---------------------------------------------------------------------------

-- Moves the player and holds it there until the area (and the interior, if any) is loaded. Returns the interior at the
-- spot (0 if none), the interior at the player afterwards, and whether the game took over meanwhile (then the
-- player is left alone).
local function go_to(x: number, y: number, z: number): (number, number, boolean)
    local ped = player_ped()
    if not ped then
        return 0, 0, true
    end
    call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
    put_at(ped, x, y, z)
    local interior, ready = 0, false
    for i = 1, 48 do -- up to about 12 s
        vise.wait(250)
        ped = player_ped() or ped
        local why = trouble(ped)
        if why ~= nil then
            log("teleport stopped: " .. why)
            return interior, 0, true
        end
        call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
        if interior == 0 then
            interior = interior_at(x, y, z)
            if interior ~= 0 then
                pin(interior, x, y, TELEPORT_KEEP)
                unpin_others(interior)
            end
        end
        if interior ~= 0 and not ready then
            local ok, r = call("INTERIOR::IS_INTERIOR_READY", "i32->b", interior)
            ready = ok and r == true
        end
        put_at(ped, x, y, z)
        if (ready and i >= 6) or (interior == 0 and i >= 12) then
            break
        end
    end
    vise.wait(1000)
    unpin_others(interior)
    return interior, interior_of_player(), false
end

-- Teleports into an interior: its listed spot (inside for most), then the middle of its rooms.
local function enter_interior(label: string, it: { any })
    local tries = { { it[2], it[3], it[4] + 1.0 } }
    local bx, by = it[5] or 0, it[6] or 0
    if math.abs(bx) + math.abs(by) > 1.5 then
        table.insert(tries, { it[2] + bx, it[3] + by, it[4] + 1.0 })
    end
    for n, p in ipairs(tries) do
        local at, inside, stopped = go_to(p[1], p[2], p[3])
        if stopped then
            return
        end
        log(string.format("teleport %s: try %d at %.1f, %.1f, %.1f -> interior there %d, you are in %d", label, n, p[1], p[2], p[3], at, inside))
        if inside ~= 0 then
            return
        end
    end
end

-- Queues a teleport. Not while the game is in charge: it would pull you out of the scene.
local function add_teleport(what: string, fn: () -> ()): boolean
    local ped = player_ped()
    local why = if ped == nil then "no player" else trouble(ped)
    if why ~= nil then
        log(what .. ": not now, " .. why)
        return false
    end
    return add_job("teleport", fn)
end

local function remember_here()
    local ped = player_ped()
    if ped and back_pos == nil then
        local ok, px, py, pz = coords_of(ped)
        if ok then
            back_pos = { px, py, pz }
        end
    end
end

local DELIGHTS_IT = { "Delights Cabaret", -6361.24, 3588.36, 7.80, 0, 2 }
for _, it in ipairs(INTERIORS) do
    if it[1] == "Delights Cabaret" then
        DELIGHTS_IT = it
        break
    end
end

local function teleport_delights()
    add_teleport("teleport to Delights", function()
        remember_here()
        unlock_place(DELIGHTS_HASH)
        enter_interior("Delights Cabaret", DELIGHTS_IT)
    end)
end

-- Nearest interiors by distance; "next" walks outward from the last one used.
local next_from: { x: number, y: number }? = nil
local next_skip: { [string]: boolean } = {}

local function spot_key(it: { any }): string
    return string.format("%s@%.0f,%.0f", it[1], it[2], it[3])
end

local function teleport_next()
    local ped = player_ped()
    if not ped then
        log("teleport next: no player")
        return
    end
    local ok, px, py = coords_of(ped)
    if not ok then
        return
    end
    if next_from == nil or dist2d(next_from.x, next_from.y, px, py) > 400 then
        next_from = { x = px, y = py }
        next_skip = {}
    end
    local from = next_from :: { x: number, y: number }
    local best: { any }?, best_d = nil, math.huge
    for _ = 1, 2 do
        for _, it in ipairs(INTERIORS) do
            local d = dist2d(it[2], it[3], from.x, from.y)
            if d < best_d and not next_skip[spot_key(it)] then
                best, best_d = it, d
            end
        end
        if best ~= nil then
            break
        end
        next_skip = {}
        log("teleport next: went through all interiors; starting over")
    end
    local target = best :: { any }
    if add_teleport("teleport next", function()
        remember_here()
        enter_interior(target[1], target)
    end) then
        next_skip[spot_key(target)] = true
        log(string.format("teleport next: %s, %.0f m from where you started", target[1], best_d))
    end
end

local function teleport_back()
    local p = back_pos
    if not p then
        log("teleport back: nothing to go back to")
        return
    end
    if add_teleport("teleport back", function()
        local _, inside, stopped = go_to(p[1], p[2], p[3])
        if not stopped then
            log(string.format("teleport back: done (interior %d)", inside))
        end
    end) then
        back_pos = nil
        next_from = nil
    end
end

-- ---------------------------------------------------------------------------
-- "What's around me": lines for a report about a place that will not open
-- ---------------------------------------------------------------------------

local function door_state(door: any): string
    local stuck, barred = door_blocked(door)
    local rec = doors[door_key(door)]
    return string.format("locked=%s barred=%s stuck=%s open=%.2f mod=%s", tostring(door_locked(door)), tostring(barred), tostring(stuck),
        door_ratio(door), if rec == nil then "untouched" elseif rec.broken then "broken into" else rec.state)
end

local function around_me()
    local ped = player_ped()
    if not ped then
        log("around me: no player")
        return
    end
    local ok, x, y, z = coords_of(ped)
    if not ok then
        return
    end
    local near: { { d: number, it: { any } } } = {}
    for _, it in ipairs(INTERIORS) do
        local d = dist2d(it[2], it[3], x, y)
        if d < 40 then
            table.insert(near, { d = d, it = it })
        end
    end
    table.sort(near, function(a, b) return a.d < b.d end)
    log(string.format("around me: at %.1f, %.1f, %.1f; interior here %d; weapons blocked=%s; %d listed interiors within 40 m; version %s",
        x, y, z, interior_at(x, y, z + 0.5), tostring(weapons_blocked(ped)), #near, VERSION))
    local held = 0
    for _ in pairs(pinned) do
        held += 1
    end
    log(string.format("around me: %d doors loaded near you, %d looked after, %d broken into; %d interiors held", registry_size,
        stats.seen, stats.broken, held))
    local _, ahead = door_ahead(ped)
    if ahead ~= nil then
        log(string.format("around me: you face door %s: %s; room behind it=%s", door_key(ahead), door_state(ahead),
            tostring(behind.has_room(ahead, fentry.hx, fentry.hy, fentry.hz, fentry.nx, fentry.ny))))
    else
        log("around me: no door right in front of you")
    end
    local player = player_id()
    local ent = if player ~= nil then aimed_entity(player) else nil
    if ent then
        local door = door_of(ent)
        log("around me: you aim at " .. (if door ~= nil then "door " .. door_key(door) .. ": " .. door_state(door) else "entity " .. hex(ent) .. ", not a door"))
    end
    for i = 1, math.min(#near, 12) do
        local it = near[i].it
        local id = interior_at(it[2], it[3], it[4] + 1.0)
        local ready = false
        if id ~= 0 then
            local _, r = call("INTERIOR::IS_INTERIOR_READY", "i32->b", id)
            ready = r == true
        end
        log(string.format("around me: %s at %.1f,%.1f,%.1f (%.0f m): interior %d ready=%s held=%s",
            it[1], it[2], it[3], it[4], near[i].d, id, tostring(ready), tostring(pinned[id] ~= nil)))
    end
end

-- ---------------------------------------------------------------------------
-- Menu, keys and the on-screen line
-- ---------------------------------------------------------------------------

local bridge = MenuBridge.new()
local page = bridge:add_menu("open_access", "Open Access",
    "Enter locked places and use weapons anywhere. Your choices are remembered. Results in vise.log.")

local function set_flag(key: string, value: boolean, what: string)
    on[key] = value
    if key == "places" and value then
        places_last_pass = -1000.0
        places_report = true
    end
    page:set_toggle(key, value)
    page:set_toggle("all", on.weapons and on.doors and on.places)
    save_settings()
    log(what .. (if value then ": ON" else ": OFF"))
end

local function set_all(value: boolean)
    set_flag("weapons", value, "weapons everywhere")
    set_flag("doors", value, "doors")
    set_flag("places", value, "unlock story places")
end

page:add_toggle("all", "Open everything", "Weapons everywhere, doors and all story places together." .. key_text.key_all,
    on.weapons and on.doors and on.places, set_all)
page:add_toggle("weapons", "Weapons everywhere", "Clears the no-weapons bit that clubs and safe places set." .. key_text.key_weapons, on.weapons,
    function(v) set_flag("weapons", v, "weapons everywhere") end)
page:add_toggle("doors", "Doors", "Breaking in (Realistic doors on), or doors that unlock by themselves (Realistic doors off)." .. key_text.key_doors, on.doors,
    function(v) set_flag("doors", v, "doors") end)
page:add_toggle("realistic", "Realistic doors", "Locked doors stay locked, as in the game, until you break in: BREAK IN, or shoot the lock. Off: every door near you unlocks by itself, also where no room lies behind.", on.realistic,
    function(v) set_flag("realistic", v, "realistic doors") end)
page:add_toggle("kick", "Kick locked doors in", "Needs Realistic doors. Facing a locked door on foot: BREAK IN, then KICK IT IN in the game's list (the game's own break-in).", on.kick,
    function(v) set_flag("kick", v, "kick doors in") end)
page:add_toggle("snapgun", "Pick locks with the snap gun", "Needs Realistic doors. BREAK IN also offers PICK THE LOCK once the story gives you the snap gun.", on.snapgun,
    function(v) set_flag("snapgun", v, "snap gun on locked doors") end)
page:add_toggle("minigame", "Lockpick mini-game", "Needs Realistic doors. PICK THE LOCK is a mini-game: set each pin while the marker is over its window. Off: the lock just opens.", on.minigame,
    function(v) set_flag("minigame", v, "lockpick mini-game") end)
local function level_label(): string
    return "Lockpick difficulty: " .. Lockpick.level_name(fentry.level)
end
page:add_action("pick_level", level_label(), "Easy 3 pins, Normal 4, Hard 5, with narrower windows and a faster marker.", function()
    fentry.level = fentry.level % Lockpick.levels() + 1
    store("pick_level", fentry.level)
    page:set_label("pick_level", level_label())
    log(level_label())
end)
page:add_toggle("force", "Hold open doors that stay locked", "Realistic doors off: when a door's lock will not clear, swing it open and keep it open.", on.force,
    function(v) set_flag("force", v, "hold open stuck doors") end)
page:add_toggle("aim", "Unlock doors I aim at", "Realistic doors off: at any distance, with a weapon out.", on.aim,
    function(v) set_flag("aim", v, "unlock doors I aim at") end)
page:add_toggle("places", "Unlock all story places", "Clears the story 'unavailable' flag on " .. #PLACES .. " places every 20 s (not the prison, corrections or the characters' homes). Back up saves first.", on.places,
    function(v) set_flag("places", v, "unlock story places") end)
page:add_toggle("hud", "Show status on screen", "A line at the top left while something is on.", on.hud,
    function(v) set_flag("hud", v, "status line") end)
page:add_action("tp_delights", "Teleport to Delights Cabaret", "Unlocks it and puts you in its lobby.", teleport_delights)
page:add_action("tp_next", "Teleport to the next interior", "To its entrance, inside its area. Nearest first, then the next one out each time." .. key_text.key_next, teleport_next)
page:add_action("tp_back", "Teleport back", "Returns to where you were before the teleports." .. key_text.key_back, teleport_back)
page:add_action("probe", "Log what's around me", "Position, interior, weapon block and doors, for a report about a place that will not open." .. key_text.key_log, around_me)
page:add_toggle("diag", "Diagnostic log", "More lines in vise.log: door counts, interiors near you, the lockpick's pins.", on.diag,
    function(v) set_flag("diag", v, "diagnostic log") end)

local status_line = ""
local status_last = -1.0
local function update_status()
    if clock - status_last < 0.25 then
        return
    end
    status_last = clock
    if halted then
        status_line = "Open Access: stopped (a game call crashed); restart the game"
        return
    end
    if not on.hud or not (on.weapons or on.doors or on.places or on.aim) then
        status_line = ""
        return
    end
    local parts = {}
    if on.weapons then table.insert(parts, "weapons") end
    if on.doors then table.insert(parts, string.format("doors %d open", stats.unlocked + stats.forced)) end
    if on.aim and not on.realistic then table.insert(parts, "aim-unlock") end
    if on.places then table.insert(parts, "places") end
    status_line = "Open Access: " .. table.concat(parts, " | ")
end

pcall(function()
    if vise.ui.available() then
        vise.ui.on_hud(function()
            if status_line ~= "" then
                vise.ui.draw_rect(16, 18, 8 + #status_line * 7.5, 24, 0, 0, 0, 140, 4)
                vise.ui.draw_text(24, 22, status_line, 255, 255, 255, 230)
            end
        end)
    end
end)

local started = false
local last_cmd: string? = nil
local menu_last_poll = 0.0

-- The command already in the menu's file at start is from an earlier session: remembered, not run.
local function poll_menu()
    local ok, raw = pcall(vise.menu.poll_cmd)
    if not ok or type(raw) ~= "string" or #raw == 0 or raw == last_cmd then
        return
    end
    last_cmd = raw
    bridge._last_seq = -math.huge
    bridge:dispatch_command_json(raw)
end

-- ---------------------------------------------------------------------------
-- The entity sets of the interiors near you (Diagnostic log: evidence for the interiors that stay closed)
-- ---------------------------------------------------------------------------
-- Entity sets switch parts of an interior on and off (the story scripts toggle them about 770 times). Their
-- names are hashes in the game data and the scripts, so nothing here changes them: for each listed interior
-- within WITHIN of you, once when first met and again when something changed, one line says whether
-- the game has it (valid, ready) and which of its sets are active and which disabled. In this build
-- DISABLE_INTERIOR(interior, hash) disables one set of the interior (043eb9750 -> 142666a70 adds the hash to
-- the interior's disabled sets), and _IS_INTERIOR_ENTITY_SET_DISABLED reads that; both checks below only
-- read (043e93ab0 / 043e939d0: lookups in the interior's record, nothing allocated or owned).
local sets = { WITHIN = 40.0, EVERY = 10.0, list = nil :: { { any } }?, seen = {} :: { [number]: { sig: string, at: number } }, last = -100.0, i = 0 }

local function hex32(v: number): string
    return string.format("%08X", v)
end

function sets.look(it: { any })
    local hash, label, hashes = it[1], it[2], it[6]
    local okI, id = call("INTERIOR::_GET_INTERIOR_BY_NAME_HASH", "u32->i32", hash)
    if not okI or type(id) ~= "number" or id == 0 then
        id = interior_at(it[3], it[4], it[5])
    end
    local sig = "not loaded"
    if id ~= 0 then
        local _, valid = call("INTERIOR::IS_VALID_INTERIOR", "i32->b", id)
        local _, ready = call("INTERIOR::IS_INTERIOR_READY", "i32->b", id)
        local active, disabled = {}, {}
        for _, set in ipairs(hashes) do
            local okA, a = call("INTERIOR::IS_INTERIOR_ENTITY_SET_ACTIVE", "i32,u32->b", id, set)
            if okA and a == true then
                table.insert(active, hex32(set))
            end
            local okD, dis = call("INTERIOR::_IS_INTERIOR_ENTITY_SET_DISABLED", "i32,u32->b", id, set)
            if okD and dis == true then
                table.insert(disabled, hex32(set))
            end
        end
        sig = string.format("id %d, valid %s, ready %s; %d sets: %d active [%s], %d disabled [%s]", id,
            tostring(valid == true), tostring(ready == true), #hashes, #active, table.concat(active, " "), #disabled,
            table.concat(disabled, " "))
    end
    local rec = sets.seen[hash]
    if rec == nil or rec.sig ~= sig then
        log(string.format("interior sets: %s (0x%s at %.0f %.0f %.0f): %s", label, hex32(hash), it[3], it[4], it[5], sig))
    end
    sets.seen[hash] = { sig = sig, at = clock }
end

-- A few interiors per tick (each look is up to 2 calls per set).
function sets.tick(ped: string)
    if clock - sets.last < 1.0 then
        return
    end
    sets.last = clock
    local ok, px, py = coords_of(ped)
    if not ok then
        return
    end
    local list: { { any } } = sets.list or require("open_access_sets")
    sets.list = list
    local looked = 0
    for _ = 1, #list do
        sets.i = sets.i % #list + 1
        local it = list[sets.i]
        if dist2d(it[3], it[4], px, py) < sets.WITHIN then
            local rec = sets.seen[it[1]]
            if rec == nil or clock - rec.at >= sets.EVERY then
                sets.look(it)
                looked += 1
                if looked >= 2 then
                    return
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Fall guard
-- ---------------------------------------------------------------------------
-- Some interiors the opened doors lead into are drawn but have no floor (21 Dec: a house garage door at
-- 882 2391 led into interior 572929, and the player fell into the black below the map). The guard puts you back where
-- you stood, and only when all of this holds:
--  * you are on foot, and have been since you last stood on ground: a vehicle forgets the points you stood at, so
--    neither a drop in one nor being thrown off one counts;
--  * the fall began within 3 s of standing on ground (ENTITY::IS_ENTITY_IN_AIR false and vertical speed under
--    1.5 m/s, so never the top of a jump), with an interior there or within 6 m (the reach of entry_tick below);
--  * it has gone on for more than 1 s;
--  * you are 6 m or more below the lowest ground of that map square (PATH::GET_APPROX_FLOOR_FOR_POINT). Ground that is
--    not loaded cannot be mistaken for no ground there: that point is under all of it;
--  * nothing is below you: MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD casts from you down to z -1000 (39840).
-- Not during a teleport of the mod's own (it holds you in the air while the place loads) or a cutscene. If a check
-- cannot be made, you are not moved. Each spot is listed (storage "map_falls") and logged.
-- Not PATH::GET_APPROX_HEIGHT_FOR_POINT, as up to 12.8: both read one coarse height map (8 m squares, 256 height steps;
-- 4f470b0 gives a square's highest point, 4de4c80 its lowest). The highest is a roof or a road deck where there is one,
-- so a jump that comes down beside it counted as a fall through the map (22 Dec, AudaCity stunt jump at 1794 620:
-- highest 24.7, lowest -0.2, pulled back at 18.4 on the way down).
-- Signatures: ENTITY::GET_ENTITY_VELOCITY h,i32->v3 (vise-src docs), the rest as this file calls them.
local guard = { nxt = 0.0, fall_t = -1.0, safe = {} :: { { number } }, z = buffer.create(4), n = buffer.create(16) }
local voids: { { any } } = {}
do
    local v = stored("map_falls")
    if type(v) == "table" then
        for _, e in ipairs(v) do
            if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" then
                table.insert(voids, e)
            end
        end
    end
    -- The list of 12.7 and 12.8 ("voids") holds jumps as well as falls, and nothing in it tells which: logged, then removed.
    local old = stored("voids")
    if old ~= nil then
        if type(old) == "table" then
            for _, e in ipairs(old) do
                if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" and type(e[3]) == "number" then
                    log(string.format("fall guard: spot %.1f %.1f %.1f taken off the list (12.7 and 12.8 listed jumps too)", e[1], e[2], e[3]))
                end
            end
        end
        store("voids", nil)
    end
end

-- The lowest ground of the map square at that point.
local function lowest_ground(x: number, y: number): number?
    local ok, h = call("PATH::GET_APPROX_FLOOR_FOR_POINT", "f32,f32->f32", x, y)
    if ok and type(h) == "number" and h == h and h > -150.0 and h < 2000.0 then
        return h
    end
    return nil
end

-- Lists a spot (once per 6 m); returns whether it is new.
local function note_void(x: number, y: number, z: number, interior: any): boolean
    for _, e in ipairs(voids) do
        if math.abs(e[1] - x) < 6.0 and math.abs(e[2] - y) < 6.0 then
            return false
        end
    end
    if #voids >= 200 then
        table.remove(voids, 1)
    end
    table.insert(voids, { math.floor(x * 10 + 0.5) / 10, math.floor(y * 10 + 0.5) / 10, math.floor(z * 10 + 0.5) / 10,
        if type(interior) == "number" then interior else 0 })
    store("map_falls", voids)
    return true
end

-- Interiors are looked for at a point and 3 / 6 m around it.
local ENTRY_OFFSETS = { { 0, 0 }, { 3, 0 }, { -3, 0 }, { 0, 3 }, { 0, -3 }, { 6, 0 }, { -6, 0 }, { 0, 6 }, { 0, -6 } }

-- An interior at that point or next to it, or 0.
local function interior_near(x: number, y: number, z: number): number
    for _, o in ipairs(ENTRY_OFFSETS) do
        local id = interior_at(x + o[1], y + o[2], z)
        if id ~= 0 then
            return id
        end
    end
    return 0
end

local function guard_tick(ped: string)
    if clock < guard.nxt then
        return
    end
    guard.nxt = clock + 0.2
    local okIn, inveh = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    if not okIn or inveh ~= false then
        guard.fall_t = -1.0
        table.clear(guard.safe)
        return
    end
    if job_running() then
        guard.fall_t = -1.0
        return
    end
    local ok, x, y, z = coords_of(ped)
    if not ok then
        return
    end
    local okV, _vx, _vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, 0)
    if not okV or type(vz) ~= "number" then
        return
    end
    if vz > -1.5 and vz < 1.5 then
        local last = guard.safe[#guard.safe]
        if last == nil or clock - last[4] >= 0.5 then
            local okA, in_air = call("ENTITY::IS_ENTITY_IN_AIR", "h->b", ped)
            if okA and in_air == false then
                table.insert(guard.safe, { x, y, z, clock })
                if #guard.safe > 6 then
                    table.remove(guard.safe, 1)
                end
            end
        end
        guard.fall_t = -1.0
        return
    end
    if vz > -5.0 then
        guard.fall_t = -1.0
        return
    end
    if guard.fall_t < 0 then
        guard.fall_t = clock
    end
    if clock - guard.fall_t < 1.0 then
        return
    end
    local low = lowest_ground(x, y)
    if low == nil or z > low - 6.0 or scene() ~= nil then
        return
    end
    local okG, ground = call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, z + 0.5, guard.z, guard.n)
    if not okG or ground ~= false then
        return
    end
    local pick: { number }? = nil
    for i = #guard.safe, 1, -1 do
        if clock - guard.safe[i][4] >= 1.0 then
            pick = guard.safe[i]
            break
        end
    end
    if pick == nil or guard.fall_t - (pick :: { number })[4] > 3.0 then
        return -- the fall did not begin where you stood
    end
    local p = pick :: { number }
    local interior = interior_near(p[1], p[2], p[3])
    if interior == 0 then
        return -- it began in the open
    end
    put_at(ped, p[1], p[2], p[3])
    guard.fall_t = -1.0
    guard.safe = { { p[1], p[2], p[3], clock } }
    local new = note_void(p[1], p[2], p[3], interior)
    log(string.format("fall guard: you fell through the map at %.1f %.1f %.1f (%.1f m under the lowest ground, nothing below, interior %s); put back at %.1f %.1f %.1f%s",
        x, y, z, low - z, tostring(interior), p[1], p[2], p[3], if new then string.format("; spot %d listed", #voids) else "; spot already listed"))
end

-- Interiors next to you get their floor before you walk in. Seen 21 Dec at the house behind the garage
-- door (882 2391, interior 572929 "0x3D2D932A"): its floor IS in the game (a ground probe finds z 3.53 there and
-- GET_INTERIOR_FROM_COLLISION says the collision is 572929's), but it is only there while the interior is
-- ready: it went away (ground none, owner 0) as the player moved off, and came back after PIN_INTERIOR_IN_MEMORY
-- + SET_INTERIOR_ACTIVE, with the player 3.5 km away. The game does this for the interiors its scripts let you
-- into; for the ones the opened doors lead to, nothing did. So every 0.3 s each interior at your point or 3 / 6 m
-- around it is pinned and switched on and collision is asked for where you are. These pins are let go 40 m away
-- (17 pins at once turned the ground black at the Starlet Motel, 8 Dec; here only the ones you touch).
local entry_nxt = 0.0

local function entry_tick(ped: string)
    if clock < entry_nxt then
        return
    end
    entry_nxt = clock + 0.3
    local ok, x, y, z = coords_of(ped)
    if not ok then
        return
    end
    for i, o in ipairs(ENTRY_OFFSETS) do
        local px, py = x + o[1], y + o[2]
        local id = interior_at(px, py, z)
        if id ~= 0 then
            local new = pinned[id] == nil
            if new then
                pin(id, px, py, NEAR_KEEP)
                detail(string.format("interior %d next to you (%.1f %.1f %.1f): held and switched on, so its floor is there when you walk in", id, px, py, z))
            end
            if new or i == 1 then
                call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", px, py, z)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Ticks
-- ---------------------------------------------------------------------------

local function main_tick(dt: number)
    if not started then
        started = true
        local ok, raw = pcall(vise.menu.poll_cmd)
        if ok and type(raw) == "string" then
            last_cmd = raw
        end
        bridge:sync(true)
        places_report = on.places
        log(string.format("ready, version %s (%d places, %d interiors; weapons=%s doors=%s realistic=%s places=%s). VISE menu > Extensions & Custom Menus > Open Access",
            VERSION, #PLACES, #INTERIORS, tostring(on.weapons), tostring(on.doors), tostring(on.realistic), tostring(on.places)))
        return
    end

    if clock - menu_last_poll >= 0.1 then
        menu_last_poll = clock
        poll_menu()
    end

    if keys.key_all() then set_all(not (on.weapons and on.doors and on.places)) end
    if keys.key_weapons() then set_flag("weapons", not on.weapons, "weapons everywhere") end
    if keys.key_doors() then set_flag("doors", not on.doors, "doors") end
    if keys.key_next() then teleport_next() end
    if keys.key_back() then teleport_back() end
    if keys.key_log() then around_me() end
    if bridge:is_dirty() then
        bridge:sync(false)
    end

    update_status()
    if halted then
        return
    end
    local breaking = on.doors and on.realistic
    if not breaking then
        forced_entry_off()
    end
    if fentry.picker.active() and not (breaking and on.minigame) then
        fentry.picker.stop("switched off")
        fentry.pick_door = nil
    end
    if on.weapons or on.doors or on.aim or next(pinned) ~= nil then
        local ped = player_ped()
        if ped then
            unpin_far(ped)
            if on.weapons then
                weapons_tick(ped)
            end
            if on.doors then
                doors_follow_up()
                registry_tick()
                entry_tick(ped)
                guard_tick(ped)
                if on.realistic then
                    break_tick(ped)
                    forced_entry_tick(ped, dt)
                end
                if on.diag then
                    sets.tick(ped)
                    doors_report()
                end
            end
        end
        if on.aim then
            local player = player_id()
            if player ~= nil then
                aim_tick(player)
            end
        end
    end
    places_tick()
end

vise.on_tick(function(raw: number)
    local dt = if type(raw) == "number" and raw > 0 and raw < 1 then raw else 1 / 60
    clock += dt
    main_tick(dt)
end)

-- Runs the queued job. Jobs wait between their steps.
vise.on_tick(function(_dt: number)
    if queued == nil or job_running() then
        return
    end
    local job = queued :: { name: string, fn: () -> () }
    queued = nil
    if halted then
        log(job.name .. ": not run, the mod stopped after a game call crashed")
        return
    end
    job_name = job.name
    job_started = clock
    local ok, err = pcall(job.fn)
    if not ok then
        log(job.name .. " stopped: " .. tostring(err))
    end
    job_started = -1.0
end)
