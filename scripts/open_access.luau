-- Open All Interiors V1 (open_access.luau; development version 12.7): go anywhere in GTA VI 1.0.2.1 under VISE 0.3.1.
-- v11 (19 Dec): with the native helper open_access_doors.asi every door in the game's door map is unlocked,
-- not only the ones a scan finds near you (the scans keep running; a door found both ways is one door).
-- v10 (8 Dec late): 'Unlock all story places' skips the places the story itself gates a character
-- with (Leonida State Prison, Dept. Of Corrections, Jason's House, Watson Bay Safehouse). With all
-- 737 cleared every 20 s the player reported Lucia playable while the story has her in jail.
-- v9 (8 Dec): a teleport holds one forced interior at most. v8 kept every teleport target pinned
-- until you were 250 m from it, so a few teleports around one block could hold several rooms loaded
-- at once (what v7 did with 17 motel rooms). Now a teleport releases every interior an earlier one
-- pinned, except the one you stand in.
-- v8 (8 Dec): rooms are no longer forced to load. v3 to v7 pinned and switched on every listed
-- interior within 80 m; with v7's 17 Starlet Motel rooms the ground at the motel turned black and
-- flickered, and the rooms' own things filled the door scans, so the room doors were missed (in-game
-- test 16:17: 105 things within 5 m of a room door, 238 inside a room; the room doors are real
-- locked doors). The game loads the rooms near you by itself; now only a teleport pins its target.
-- Every other door scan is a small one just ahead of you (3.5 m, 2 m if full), so the door you walk
-- up to is always looked at; a door that something locks again is checked every second.
-- v7 (8 Dec): every copy of a repeated building is listed (388 spots: the 17 Starlet Motel rooms,
-- each 24/7 and gas station; 1745 in all); Ctrl+Shift+L lists the doors and interiors near you.
-- v6: doors of listed buildings near you are unlocked before you get there. v5 (withdrawn in v8):
-- interiors a mission switched off were switched back on. v4: everything is on from the first
-- start. Tested 8 Dec on Jack of Hearts (opens in chapter 3): its interior loads, only its doors
-- were locked, and the door-flags request opened all 9 of them.
--
-- VISE menu (F4 or Insert, pad RB + D-pad left) > Extensions & Custom Menus > Open Access.
-- Keys: Ctrl+Shift+O  open everything on/off      Ctrl+Shift+W  weapons everywhere
--       Ctrl+Shift+D  auto-unlock doors around me  Ctrl+Shift+N  teleport into the next interior
--       Ctrl+Shift+B  teleport back                Ctrl+Shift+L  write what is around you to vise.log
-- Your choices are remembered between starts (scripts\.data\open_access.json).
--
-- What it does (natives from rage.tools; results go to vise.log on "open_access:" lines):
--  * Story places: clears the story "unavailable" flag on 737 places with interiors (Delights
--    included) every 20 s (MISC::_SET_UNAVAILABLE_CONTENT_LOCATION). Tested 8 Dec: 737 of 737, and
--    Delights' doors opened with it.
--  * Auto doors: several times a second it lists the things in one of three places in turn: just
--    ahead of you (3.5 m, 2 m if that comes back full), around the entrance of one of the 6 nearest
--    listed buildings within 80 m (12, 6 or 3.5 m), or around you (30, 15 or 7 m). It asks each
--    object "are you a door?" (OBJECT::_IS_PROP_A_DOOR) and clears the lock of each locked door: a
--    door-flags request at script level, then lock state 0, then the "unlocked" access type,
--    checking after each. A door that stays locked is swung open and held. Checked again every
--    10 s, or every second if something locked it again.
--  * Interiors: the game loads the rooms near you by itself. Only a teleport pins its target, and
--    releases it when you are 250 m away (releasing the one you stand in puts you outside).
--  * Weapons everywhere: clears the "no weapons" bit that clubs and safe places set, every frame.
--  * Teleports put you at an interior's entrance, inside its area (tested: Delights, Freedom Tattoo,
--    24/7, June Import & Export).
--  * Safety: a native that crashes inside the game can hang it even though VISE catches the crash, so
--    after one the mod makes no more game calls until the game restarts ("STOPPED" in vise.log).
--  * Self-test (menu): runs every part near Delights and writes PASS / FAIL lines to vise.log.
-- Remove: delete this file and lib\open_access_*.luau, or switch it off in VISE's Luau Scripts page.

local MenuBridge = require("menu_bridge")

local TAG = "open_access: "
local function log(msg: string)
    vise.log(string.sub(TAG .. msg, 1, 250))
end

if not vise.native.available() then
    log("natives unavailable; the mod stays idle")
    return
end

-- Data modules in scripts/lib (VISE caps each Luau file at 64 KB).
local ALL_PLACES: { { any } } = require("open_access_places")
-- v10: never touched (see the top of the file). By hash, so a renamed list entry still counts.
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
for _, it in ipairs(require("open_access_interiors2")) do -- v6: the 261 the first list left out
    table.insert(INTERIORS, it)
end
for _, it in ipairs(require("open_access_interiors3")) do -- v7: every copy of repeated buildings (motel rooms)
    table.insert(INTERIORS, it)
end

local DELIGHTS_HASH = 0xCF7E7A01
local DELIGHTS = { -6361.24, 3588.36, 7.80 }
local ACCESS_UNLOCKED = 0xB2B8414B -- door access type the game's scripts use for "unlocked"
-- v6: the game hands back at most 256 things a scan, and not nearest first, so in busy places a door
-- could be left out of every scan around you (8 Dec 15:28, a play session: 256 objects a scan, 1 door
-- found all session; it opened only once you stood at it). Scans step down while they come back full.
-- v8: every other scan is a small one just ahead of you (Starlet Motel, 8 Dec 16:17: 105 things
-- within 5 m of a room door and 238 inside a room, so even a 7 m scan comes back full there). The
-- scans in between look around the entrance of one of the 6 nearest listed buildings within 80 m
-- (two in three) or around you.
local CLOSE_RADII = { 3.5, 2.0 }
local PLAYER_RADII = { 30.0, 15.0, 7.0 }
local ENTRANCE_RADII = { 12.0, 6.0, 3.5 }
local ENTRANCES_KEPT = 6
local ENTRANCES_WITHIN = 80.0
local GAP_AFTER_CLOSE = 0.1 -- seconds from the end of a scan to the next one
local GAP_AFTER_WIDE = 0.2
local ITEMS_PER_TICK = 25
local DOORS_PER_TICK = 8

-- ---------------------------------------------------------------------------
-- Native call helpers
-- ---------------------------------------------------------------------------

local failed_once: { [string]: boolean } = {}
local seen_native: { [string]: boolean } = {}
local tracing = false -- the self-test logs each native before its first call
-- A native that crashes inside the game ("internal") can leave the game hung even though VISE
-- catches the crash (seen 8 Dec 14:07). After one, the mod makes no more game calls this session.
local halted = false

-- Calls a native inside pcall. Returns ok, results... Logs the first failure per native.
local function call(name: string, sig: string, ...: any)
    if halted then
        return false
    end
    if not seen_native[name] then
        seen_native[name] = true
        if tracing then
            log("selftest: first call of " .. name)
        end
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

-- ---------------------------------------------------------------------------
-- Settings (remembered) and what was learned in game
-- ---------------------------------------------------------------------------

-- On from the first start (v4, 8 Dec: the user expected it to work without pressing Ctrl+Shift+O);
-- whatever you switch in the menu or with the keys is remembered and wins over these.
local on = { weapons = true, doors = true, aim = false, places = true, force = true, hud = true, realistic = true, kick = true, snapgun = true, minigame = true }
local learned = { step = 0, etype = 3 } -- best unlock step; entity type that lists objects
local testing = false
local test_saved: { [string]: boolean }? = nil -- your toggles while the self-test runs

do
    local ok, saved = pcall(vise.storage.get, "settings")
    if ok and type(saved) == "table" then
        for k, v in pairs(saved) do
            if on[k] ~= nil and type(v) == "boolean" then
                on[k] = v
            end
        end
    end
    local okL, l = pcall(vise.storage.get, "learned")
    if okL and type(l) == "table" then
        if type(l.step) == "number" then learned.step = l.step end
        if type(l.etype) == "number" then learned.etype = l.etype end
    end
end

local function save_settings()
    if not testing then
        pcall(vise.storage.set, "settings", on)
    end
end

local function save_learned()
    pcall(vise.storage.set, "learned", learned)
end

-- ---------------------------------------------------------------------------
-- Jobs: one multi-step job at a time (teleports, self-test); jobs wait between steps
-- ---------------------------------------------------------------------------

local clock = 0.0
local queued: { name: string, fn: () -> (), limit: number }? = nil
local job_started = -1.0
local job_limit = 15.0
local job_name = ""

-- A job that died with an error stops counting as running after its time limit.
local function job_running(): boolean
    return job_started >= 0 and clock - job_started < job_limit
end

local function add_job(name: string, fn: () -> (), limit: number?): boolean
    if job_running() or queued ~= nil then
        log(name .. ": busy with " .. (if job_running() then job_name else "another step") .. ", try again in a moment")
        return false
    end
    queued = { name = name, fn = fn, limit = limit or 15.0 }
    return true
end

-- ---------------------------------------------------------------------------
-- How long the mod takes each tick (v8), for Ctrl+Shift+L and a line every 5 minutes
-- ---------------------------------------------------------------------------

local perf = { n = 0, sum = 0.0, max = 0.0, over = 0, skip = false }
local has_clock = type(os) == "table" and type(os.clock) == "function"

local function perf_line(): string
    if perf.n == 0 then
        return "mod time per tick: not measured"
    end
    return string.format("mod time per tick: %.3f ms average, %.2f ms longest, %d of %d ticks over 1 ms",
        perf.sum / perf.n, perf.max, perf.over, perf.n)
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
    if weapons_blocked(ped) == true then
        if call("WEAPON::_ENABLE_WEAPON_SELECTION_FOR_PED", "h,b->", ped, false) then
            weapons_cleared += 1
        end
    end
    if weapons_cleared > 0 and clock - weapons_last_log >= 30.0 then
        log(string.format("weapons: cleared the no-weapons bit %d times in the last %.0f s",
            weapons_cleared, clock - weapons_last_log))
        weapons_cleared = 0
        weapons_last_log = clock
    end
end

-- ---------------------------------------------------------------------------
-- Finding objects and doors (item sets)
-- ---------------------------------------------------------------------------

local scan_set: any = nil

local function itemset(): any
    if scan_set ~= nil then
        local ok, valid = call("ITEMSETS::IS_ITEMSET_VALID", "u64->b", scan_set)
        if ok and valid == true then
            return scan_set
        end
    end
    local ok, h = call("ITEMSETS::CREATE_ITEMSET", "b->u64", true)
    if ok and not u64_is_zero(h) then
        scan_set = h
        return h
    end
    return nil
end

-- Fills the item set with entities of etype near a point; returns how many it holds.
local function fill_near(x: number, y: number, z: number, r: number, etype: number): number
    local set = itemset()
    if set == nil then
        return 0
    end
    call("ITEMSETS::_CLEAR_ITEMSET", "u64->", set)
    call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,u64,i32->i32", x, y, z, r, set, etype)
    local ok, size = call("ITEMSETS::GET_ITEMSET_SIZE", "u64->i32", set)
    if ok and type(size) == "number" and size > 0 then
        return math.min(size, 2000)
    end
    return 0
end

local function entity_at(i: number): string?
    local ok, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, scan_set)
    if not ok or u64_is_zero(item) then
        return nil
    end
    local okE, ent = call("MISC::_GET_ENTITY_FROM_ITEM", "u64->h", item)
    if okE and vise.native.handle_valid(ent) then
        return ent
    end
    return nil
end

-- _GET_DOOR_FROM_ENTITY crashes on an object that is not a door (8 Dec 14:07), so each entity is asked
-- "object?" and "door?" first. Answers are kept for a minute (entity handles get reused).
local door_cache: { [string]: any } = {}
local door_cache_born = 0.0

local function door_of(ent: string): any
    if clock - door_cache_born > 60 then
        door_cache = {}
        door_cache_born = clock
    end
    local c = door_cache[ent]
    if c ~= nil then
        return if c == false then nil else c
    end
    door_cache[ent] = false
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
        door_cache[ent] = door
        return door
    end
    return nil
end

local function door_locked(door: any): boolean?
    local ok, locked = call("OBJECT::_IS_LOCKED_DOOR", "u64->b", door)
    if ok then
        return locked == true
    end
    return nil
end

-- v11f: an unlocked door can still be STUCK or BARRED: it stays shut (seen 21 Dec at a house, record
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

local STEP_NAMES = { "flags request (mask 1, value 0)", "flags request (value 0, mask 1)", "lock state 0", "access type unlocked" }
local STEPS: { (any) -> () } = {
    function(d) call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", d, true, 1, 0, 0) end,
    function(d) call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", d, true, 0, 1, 0) end,
    function(d) call("OBJECT::_SET_DOOR_LOCK_STATE", "u64,i32->", d, 0) end,
    function(d) call("OBJECT::_SET_DOOR_ACCESS_TYPE", "u64,u32->", d, ACCESS_UNLOCKED) end,
}

-- The order to try the steps in: the one that worked before first.
local function step_order(): { number }
    local order = {}
    if learned.step >= 1 and learned.step <= #STEPS then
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

type DoorRec = { id: any, tried: { [number]: boolean }, step: number, state: string, nxt: number, seen: number, relocks: number, near: number, free_tries: number, freeing: string?, free_failed: boolean, restored: boolean?, requested: boolean? }
local doors: { [string]: DoorRec } = {}
local stats = { seen = 0, unlocked = 0, forced = 0, failed = 0, relocked = 0, freed = 0, blocked = 0 }

local visiting_close = false -- the doors being visited come from a scan just ahead of you
-- v11b: the doors being visited come from the game's door map (thousands): no line per door, they are
-- counted in the doors line instead.
local visiting_registry = false
local registry_size = 0 -- doors in the last list from the door map
local function door_log(line: string)
    if not visiting_registry then
        log(line)
    end
end

-- v12: realistic doors. The game keeps most doors locked: door category defaults (DAT_1469cc694/95/96, read
-- live 21 Dec) are 1 -> 0x70B2A1DD and 2 -> 0x40329914, whose definition byte +0x13 (player may open) is 0, and
-- 3 -> 0xB2B8414B UNLOCKED (+0x13 = 1). With on.realistic a door keeps the game's lock, stuck and barred state;
-- a door this mod changed gets it back: _CLEAR_DOOR_FLAGS_REQUEST(door, true) takes back the type-8 flags request
-- every unlock / unstick here makes (0x3cea910 -> 0x1219100 with type 7 + bool, the type _REQUEST_SET_DOOR_FLAGS
-- (true, ...) adds), _RESET_DOOR_ACCESS_TYPE(door) the access type of step 4. A door you break into (broken[]) is
-- unlocked and freed as before and stays so. Keys are normalized: the door map names a door "1FF0..", the
-- natives "0x1FF0..".
local broken: { [string]: boolean } = {}
local realistic_stats = { restored = 0, broken = 0 }

local function door_norm(key: any): string
    local k = string.upper(tostring(key))
    return (string.gsub(k, "^0X", ""))
end

-- One look at a door: called for every door the scan finds, at most every rec.nxt. followed: a look
-- between scans (it does not count as the door being seen).
local function door_visit(key: string, door: any, followed: boolean?)
    local rec = doors[key]
    if rec == nil then
        rec = { id = door, tried = {}, step = 0, state = "new", nxt = 0, seen = clock, relocks = 0, near = -100.0, free_tries = 0, freeing = nil, free_failed = false }
        doors[key] = rec
        stats.seen += 1
    end
    if not followed then
        rec.seen = clock
    end
    if visiting_close then
        rec.near = clock
    end
    if on.realistic and not broken[door_norm(key)] then
        -- v12: the game's own state; take back what this mod asked for.
        -- v12.4: only on a door this mod asked something of in this session (rec.requested). Door requests
        -- end with the game, so a fresh session has none to take back, and each of these two calls makes the
        -- script own the door's record (_CLEAR_DOOR_FLAGS_REQUEST 0x3cce120 -> 0x3cea910 and
        -- _RESET_DOOR_ACCESS_TYPE 0x3cd61c0 -> 0x3cdf010 both call 0x17ca600, which sets the record's owned bit
        -- +0x22 & 2; it is cleared only when the script's resources go). v12.0-12.3 called them on every door
        -- you passed: 464 records owned by scripts at 15:21 on 21 Dec, the pool of 1250 had none left to reuse,
        -- and the game stopped at its int3 0x135f098 (the third crash there).
        if rec.requested and not rec.restored then
            rec.restored = true
            rec.requested = false
            call("OBJECT::_CLEAR_DOOR_FLAGS_REQUEST", "u64,b->", door, true)
            call("OBJECT::_RESET_DOOR_ACCESS_TYPE", "u64->", door)
            realistic_stats.restored += 1
            rec.state = "new"
            rec.tried = {}
            rec.free_tries = 0
            rec.freeing = nil
        end
        return
    end
    rec.restored = false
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
                save_learned()
            end
            if rec.relocks < 3 then -- a door that keeps being locked is not counted or logged each time
                stats.unlocked += 1
                door_log(string.format("door %s: unlocked by %s", key, STEP_NAMES[rec.step]))
            end
        elseif rec.state == "new" then
            rec.state = "free"
        end
        rec.tried = {}
        -- v11f: unlocked but stuck or barred: clear those bits too, then look again
        local stuck, barred = door_blocked(door)
        if stuck or barred then
            if rec.free_tries < 3 then
                rec.free_tries += 1
                rec.freeing = blocked_names(stuck, barred)
                local bits = bit32.bor(if stuck then STUCK_BIT else 0, if barred then BARRED_BIT else 0)
                rec.requested = true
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
        -- v8: looked at again every 2 s while it is just ahead of you, every second once something
        -- has locked it again, every 10 s otherwise
        rec.nxt = clock + (if rec.relocks > 0 then 1.0 elseif clock - rec.near < 3.0 then 2.0 else 10)
        return
    end
    -- locked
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
    if step ~= nil then
        rec.tried[step] = true
        rec.step = step
        rec.requested = true
        STEPS[step](door)
        rec.state = "trying"
        rec.nxt = clock + 0.4
        return
    end
    if on.force then
        rec.requested = true
        hold_open(door)
        -- v8: and the lock is asked to clear again (a script may have put it back just then)
        STEPS[if learned.step >= 1 and learned.step <= #STEPS then learned.step else 1](door)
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

-- The scan, spread over ticks: fill the set, walk its items, then visit the doors found.
local scan = { phase = "idle", turn = 0, kind = "you", rung = 1, ok_you = 0, ent_i = 0, ent_rung = 1, ok_ent = 0, n = 0, i = 0, nxt = 0.0, found = {} :: { [string]: any }, keys = {} :: { string }, k = 0, last_items = 0, last_doors = 0, close_items = 0, close_doors = 0, full_you = 0, full_ent = 0, full_close = 0, px = 0.0, py = 0.0, pt = -10.0 }
-- { x, y, z } of the entrances of the nearest buildings with interiors (interiors_tick keeps it)
local entrances: { { number } } = {}

local function scan_tick(ped: string)
    if scan.phase == "idle" then
        if clock < scan.nxt then
            return
        end
        local ok, x, y, z = coords_of(ped)
        if not ok then
            scan.nxt = clock + 1
            return
        end
        -- v8: every other scan is the small one ahead of you; the ones in between go to an entrance
        -- (two in three, while there are listed buildings near) or around you. A scan that comes
        -- back full looks closer at once, in the same tick; around you and at entrances the radius
        -- that was not full is kept (one size bigger is tried again after 4 scans that were not full).
        scan.turn += 1
        local kind = "close"
        if scan.turn % 2 == 0 then
            kind = if #entrances > 0 and math.floor(scan.turn / 2) % 3 ~= 0 then "ent" else "you"
        end
        local cx, cy, cz, radii, rung, oks = x, y, z, PLAYER_RADII, scan.rung, scan.ok_you
        if kind == "close" then
            -- Ahead of you: 0.6 s of your speed, worked out from where you were at the last such scan
            -- (no extra game call); 2.5 m at most on foot, 8 m in a vehicle. A door's position is
            -- its hinge at floor height, yours is about 1 m above the floor.
            local dt = clock - scan.pt
            if dt > 0.05 and dt < 3.0 then
                local vx, vy = (x - scan.px) / dt, (y - scan.py) / dt
                local sp = math.sqrt(vx * vx + vy * vy)
                if sp > 0.5 and sp < 60.0 then
                    local lead = math.min(sp * 0.6, if sp > 10.0 then 8.0 else 2.5) / sp
                    cx, cy = x + vx * lead, y + vy * lead
                end
            end
            scan.px, scan.py, scan.pt = x, y, clock
            cz, radii, rung, oks = z - 0.5, CLOSE_RADII, 1, 0
        elseif kind == "ent" then
            scan.ent_i = scan.ent_i % #entrances + 1
            local e = entrances[scan.ent_i]
            cx, cy, cz, radii, rung, oks = e[1], e[2], e[3] + 1.0, ENTRANCE_RADII, scan.ent_rung, scan.ok_ent
        end
        scan.n = fill_near(cx, cy, cz, radii[rung], learned.etype)
        local full = scan.n >= 250
        if full then
            if kind == "close" then
                scan.full_close += 1
            elseif kind == "ent" then
                scan.full_ent += 1
            else
                scan.full_you += 1
            end
        end
        while scan.n >= 250 and rung < #radii do
            rung += 1
            oks = 0
            scan.n = fill_near(cx, cy, cz, radii[rung], learned.etype)
        end
        if not full and rung > 1 then
            oks += 1
            if oks >= 4 then
                rung -= 1
                oks = 0
            end
        end
        if kind == "ent" then
            scan.ent_rung, scan.ok_ent = rung, oks
        elseif kind == "you" then
            scan.rung, scan.ok_you = rung, oks
        end
        scan.kind = kind
        scan.i = 0
        scan.found = {}
        scan.phase = "walk"
        if kind == "close" then
            scan.close_items = scan.n
        else
            scan.last_items = scan.n
        end
        return
    end
    if scan.phase == "walk" then
        local last = math.min(scan.i + ITEMS_PER_TICK, scan.n)
        for i = scan.i, last - 1 do
            local ent = entity_at(i)
            if ent then
                local door = door_of(ent)
                if door ~= nil then
                    scan.found[tostring(door)] = door
                end
            end
        end
        scan.i = last
        if scan.i >= scan.n then
            scan.keys = {}
            for k in pairs(scan.found) do
                table.insert(scan.keys, k)
            end
            if scan.kind == "close" then
                scan.close_doors = #scan.keys
            else
                scan.last_doors = #scan.keys
            end
            scan.k = 0
            scan.phase = "doors"
        end
        return
    end
    -- doors
    local last = math.min(scan.k + DOORS_PER_TICK, #scan.keys)
    visiting_close = scan.kind == "close"
    for i = scan.k + 1, last do
        local key = scan.keys[i]
        door_visit(key, scan.found[key])
    end
    visiting_close = false
    scan.k = last
    if scan.k >= #scan.keys then
        scan.phase = "idle"
        scan.nxt = clock + (if scan.kind == "close" then GAP_AFTER_CLOSE else GAP_AFTER_WIDE)
        -- forget doors not seen for 2 minutes
        for key, rec in pairs(doors) do
            if clock - rec.seen > 120 then
                doors[key] = nil
            end
        end
    end
end

-- v6: a door being unlocked is looked at again 0.4 s after each step, not only when a scan happens to
-- find it again. v8: so is a door that is held open or that something locked again, while a scan saw
-- it in the last 5 s.
local follow_last = 0.0
local function doors_follow_up()
    if clock - follow_last < 0.1 then
        return
    end
    follow_last = clock
    for key, rec in pairs(doors) do
        if clock >= rec.nxt and (rec.state == "trying" or ((rec.relocks > 0 or rec.state == "forced") and clock - rec.seen < 5.0)) then
            door_visit(key, rec.id, true)
        end
    end
end

local doors_last_log = 0.0
local doors_last_line = ""
local function doors_report()
    if clock - doors_last_log >= 60.0 and (stats.unlocked + stats.freed + stats.blocked + stats.forced + stats.failed + stats.relocked + realistic_stats.restored + realistic_stats.broken) > 0 then
        doors_last_log = clock
        local key = string.format("%d/%d/%d/%d/%d/%d/%d/%d/%d", stats.seen, stats.unlocked, stats.freed, stats.blocked, stats.forced, stats.failed, stats.relocked, realistic_stats.restored, realistic_stats.broken)
        if key == doors_last_line then
            return
        end
        doors_last_line = key
        log(string.format("doors: %d seen, %d unlocked, %d freed (stuck/barred), %d still stuck/barred, %d held open, %d would not open, %d locked again; realistic %s: %d given back the game's state, %d broken into (last scan: %d objects, %d doors; door map: %d)",
            stats.seen, stats.unlocked, stats.freed, stats.blocked, stats.forced, stats.failed, stats.relocked, if on.realistic then "on" else "off",
            realistic_stats.restored, realistic_stats.broken, scan.last_items, scan.last_doors, registry_size))
    end
end

-- v11: every door the game has registered, not only the ones a scan finds near you. The native helper
-- open_access_doors.asi (bin\plugins) walks the game's own door map on request and answers with the door
-- handles (the u64 the door natives take, the same "0x%016X" text a scan's door has), in parts of up to
-- 1000. Each one goes through door_visit like a scanned door. Without the helper nothing changes.
-- v11c: a part's handles come as one string of 16 hex digits per door (helper 1.0.2): VISE drops an event
-- with more than 512 JSON values, and v11b's one string per door got every part dropped.
-- v11d (helper 1.0.3): only the doors loaded near you come in the list. Every door request makes this script own
-- the game's record of that door for the rest of the session, and the game reuses only records nobody owns; with
-- all 1250 records owned (v11c asked for every registered door) the game stopped when it needed one more
-- (2026-12-20 and 12-21 crashes, research/open-all-interiors/README.md). Once a minute the doors line of the
-- registry says how many records exist, are owned and can be reused.
local REGISTRY_EVERY = 5.0 -- seconds between two door lists
local REGISTRY_PER_TICK = 8 -- doors of the list looked at each tick, at least
local REGISTRY_PER_TICK_MAX = 64 -- and at most (a door that is not due costs a table read)
local registry = {
    keys = {} :: { string }, i = 0, seq = -1, parts = {} :: { [number]: string }, got = 0,
    last_req = -100.0, answered = false, busy = 0, last_total = -1, error_logged = false, missing_logged = false,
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
                log("door registry: " .. tostring(p.error) .. "; only the doors near you are unlocked")
            end
            return
        end
        if type(p.part) ~= "number" or type(p.parts) ~= "number" or type(p.handles) ~= "string" then
            return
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
        local keys: { string } = {}
        for part = 1, p.parts do
            local s = registry.parts[part] or ""
            for at = 1, #s - 15, 16 do
                table.insert(keys, "0x" .. string.sub(s, at, at + 15))
            end
        end
        registry.keys = keys
        registry_size = #keys
        -- v11b: the walk goes on where it was (the map's order changes only when it grows), so every door is
        -- reached even when a pass takes longer than one list (v11 started over at each list: past about
        -- 2,400 doors at 60 fps the rest was never looked at).
        if registry.i >= #keys then
            registry.i = 0
        end
        registry.parts = {}
        if registry.last_total < 0 or clock - registry.last_line >= 60 then
            registry.last_total = tonumber(p.total) or #keys
            registry.last_line = clock
            log(string.format(
                "door registry: %d doors loaded near you of %d registered (%d groups)%s; game records: %d used of %d, %d owned by scripts, %d reusable; %d busy answers so far",
                tonumber(p.total) or #keys, tonumber(p.registered) or 0, tonumber(p.groups) or 0,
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
            log("door registry: no answer from open_access_doors.asi (bin\\plugins); only the doors near you are unlocked")
        end
    end
    local n = #registry.keys
    if n == 0 then
        return
    end
    local per = math.clamp(math.ceil(n / (REGISTRY_EVERY * 60)), REGISTRY_PER_TICK, REGISTRY_PER_TICK_MAX)
    local last = math.min(registry.i + per, n)
    -- followed = true: a door of the map does not count as seen near you, so the once-a-second follow-up of
    -- re-locked doors stays with the doors around you (v11 marked every door of the map as seen).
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
    if clock - aim_last < 0.15 then
        return
    end
    aim_last = clock
    local ent = aimed_entity(player)
    if ent then
        local door = door_of(ent)
        if door ~= nil then
            door_visit(tostring(door), door)
        end
    end
end

-- v12: break in by shooting. While you aim at a door within 25 m that is locked, stuck or barred and fire
-- (PED::IS_PED_SHOOTING h->b, vise-src docs), the door is broken into: unlocked and freed by the same requests
-- as before, and it stays open to you (broken[]).
local break_last = 0.0

-- v12.6: is there anything behind a door? Many doors of the map are only the front of a building (22 Dec: Sweetbay Inn
-- room 109 opened into black: no floor and nothing drawn). GET_INTERIOR_AT_COORDS cannot tell: it answers with the
-- interior whose box holds the point, also where that interior has no room (grid read live around 109: only one ground
-- floor room of the wing has a floor). A floor can: MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD (v3,buf,buf->b, as in
-- VISE's world_nav) finds one 1 m under you in front of a real room and none in the hollow. (nx, ny) points from the
-- door to you. true = floor, false = nothing, nil = the interior there is still loading (entry_tick asks for it).
local behind = { seen = {} :: { [string]: { v: boolean?, at: number, since: number } }, told = {} :: { [string]: boolean },
    z = buffer.create(4), n = buffer.create(16), DIST = { 1.2, 2.0, 3.0 }, WAIT = 8.0 }

function behind.look(x: number, y: number, z: number, nx: number, ny: number): boolean?
    local loading = false
    for _, d in ipairs(behind.DIST) do
        local bx, by = x - nx * d, y - ny * d
        local ok, found = call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", bx, by, z + 0.5, behind.z, behind.n)
        if not ok then
            return true -- cannot be asked: as before v12.6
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
        return true -- not a wall-like hit: no direction to look in
    end
    local key = door_norm(door)
    local rec = behind.seen[key]
    if rec == nil or (rec.v == nil and clock - rec.at >= 0.5) or clock - rec.at >= 5.0 then
        local since = if rec ~= nil and rec.v == nil then rec.since else clock
        rec = { v = behind.look(x, y, z, nx / len, ny / len), at = clock, since = since }
        behind.seen[key] = rec
    end
    local r = rec :: { v: boolean?, at: number, since: number }
    if r.v == true then
        return true
    end
    if (r.v == false or clock - r.since >= behind.WAIT) and not behind.told[key] then
        behind.told[key] = true
        log(string.format("door %s: nothing behind it (no floor within %.0f m); it stays shut", tostring(door), behind.DIST[#behind.DIST]))
    end
    return false
end

local function break_in(door: any, why: string)
    local norm = door_norm(door)
    if broken[norm] then
        return
    end
    broken[norm] = true
    realistic_stats.broken += 1
    local key = tostring(door)
    local rec = doors[key]
    if rec ~= nil then
        rec.nxt = 0
        rec.restored = false
    end
    door_visit(key, door)
    log(string.format("door %s: %s; it is open to you from now on", key, why))
end

local behind_ray = { hit = buffer.create(8), at = buffer.create(32), n = buffer.create(32), ent = buffer.create(32) }

local function break_tick(ped: string)
    if clock - break_last < 0.1 then
        return
    end
    break_last = clock
    local player = player_id()
    if player == nil then
        return
    end
    local okS, shooting = call("PED::IS_PED_SHOOTING", "h->b", ped)
    if not okS or shooting ~= true then
        return
    end
    local ent = aimed_entity(player)
    if not ent then
        return
    end
    local door = door_of(ent)
    if door == nil or broken[door_norm(door)] then
        return
    end
    local okA, ax, ay, az = coords_of(ent)
    local okP, px, py, pz = coords_of(ped)
    if not okA or not okP or (ax - px) ^ 2 + (ay - py) ^ 2 + (az - pz) ^ 2 > 25.0 * 25.0 then
        return
    end
    local stuck, barred = door_blocked(door)
    if door_locked(door) == true or stuck or barred then
        -- v12.6: the door's face, from a ray at chest height to the door 0.5 m to either side of its hinge
        local dx, dy = ax - px, ay - py
        local len = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
        for _, side in ipairs({ 0.5, -0.5 }) do
            local tx, ty = ax - dy / len * side + dx / len, ay + dx / len * side + dy / len
            local okH, id = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
                px, py, pz + 0.2, tx, ty, az + 1.2, -1, ped, 7)
            if okH and type(id) == "number" and id ~= 0 then
                buffer.fill(behind_ray.hit, 0, 0)
                buffer.fill(behind_ray.ent, 0, 0)
                local okG, st = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", id, behind_ray.hit,
                    behind_ray.at, behind_ray.n, behind_ray.ent, false)
                if okG and st == 2 and buffer.readu8(behind_ray.hit, 0) ~= 0 and buffer.readstring(behind_ray.ent, 0, 16) == ent then
                    -- a door's position is its hinge at floor height; yours is about 1 m above the floor
                    if not behind.has_room(door, buffer.readf32(behind_ray.at, 0), buffer.readf32(behind_ray.at, 4), az + 1.0,
                        buffer.readf32(behind_ray.n, 0), buffer.readf32(behind_ray.n, 4)) then
                        return
                    end
                    break
                end
            end
        end
        break_in(door, "lock shot off")
    end
end

-- v12.2: break into a locked door: kick it in, or pick its lock with the snap gun. Facing a locked, stuck or barred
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
type EntryClip = { dict: string, clip: string, secs: number }
local KICK_CLIP: EntryClip = { dict = "gameplay@interaction_doors@locked@generic@break@static@normal@success@kick", clip = "kick_0", secs = 3.267 }
local PICK_CLIP: EntryClip = { dict = "scripted@mini_game@approaches@lockpicking@door", clip = "lf_enter", secs = 1.167 }
local SNAP_GUN = 0xEE916660
local CLIP_WAIT = 5.0 -- seconds the clip may take to start (vise.anim.play loads the dictionary first)
local BREACH_WAIT = 6.0 -- seconds the game's break-in gets to open the door
local HASH_WAIT = 2.0 -- seconds the door helper gets to answer with the door's hash
-- v12.6: lock (1), stuck (0x200000) and barred (0x400) off, breachable (0x40) on. The one script that sends the player
-- through a door this way (473489e898504d8b, 0x081b2x) clears lock and stuck in the same tick right before
-- _BREACH_DOOR(PLAYER_PED_ID(), ...); 25e164d6 clears barred first. The task notes the lock at its start (0x59c7c80:
-- word 0 bit 0 -> task +0x4fd bit 0). v12.2-12.5 left the lock on, and the door was still shut after 10 s (22 Dec).
local BREACHABLE_BITS, BREACHABLE_BIT = 0x200441, 0x40
local ZERO16 = string.rep("\0", 16)
local ray_hit, ray_at, ray_n, ray_e = buffer.create(8), buffer.create(32), buffer.create(32), buffer.create(32)
type EntryAct = { door: any, mode: string, clip: EntryClip?, started: number, playing: number?, hash_asked: number?, breach: number? }
local fentry = {
    ent = nil :: string?, door = nil :: any, prompt = nil :: number?, last = 0.0,
    menu_door = nil :: any, menu_ped = nil :: string?,
    act = nil :: EntryAct?, level = 2, pick_door = nil :: any, pick_clock = 0.0, picker = nil :: any, snap = false, snap_t = -100.0, failed_logged = false,
    hx = 0.0, hy = 0.0, hz = 0.0, nx = 0.0, ny = 0.0, -- the point of the door ahead, your height, and its face
}
-- door (normalized) -> the game's u32 door hash, or false when the helper said there is none
local door_hashes: { [string]: number | boolean } = {}
local PICK_ROW = 2
-- The mod's own lockpick mini-game (lib/open_access_lockpick.luau) for PICK THE LOCK; only a win reaches break_in.
fentry.level = 2
pcall(function()
    local n = vise.storage.get("pick_level")
    if type(n) == "number" then
        fentry.level = math.clamp(math.floor(n), 1, 3)
    end
end)
fentry.picker = (require("open_access_lockpick")).new({
    call = call,
    log = log,
    done = function(won: boolean, why: string)
        if won then
            break_in(fentry.pick_door, "lock picked")
        else
            log(string.format("door %s: not picked (%s)", tostring(fentry.pick_door), why))
        end
        fentry.pick_door = nil
    end,
})
vise.on_unload(function()
    fentry.picker.stop("script unloading")
end)
-- door_hashes key: the handle's hex digits without "0x" and leading zeros (the helper pads to 16 digits)
local function hash_key(door: any): string
    return (string.gsub(door_norm(door), "^0+", ""))
end

pcall(function()
    vise.events.on("open_access:door_hash", function(p: any)
        if type(p) ~= "table" or type(p.handle) ~= "string" then
            return
        end
        local norm = hash_key(p.handle)
        if type(p.hash) == "number" then
            door_hashes[norm] = p.hash
        else
            door_hashes[norm] = false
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
            log(if now then "snap gun: you have it; PICK THE LOCK is offered at locked doors" else "snap gun: not unlocked yet; PICK THE LOCK stays greyed")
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
    fentry.act = { door = door, mode = mode, clip = c, started = clock, playing = if status == "playing" then clock else nil }
end

-- v12.6: open or broken; the lock says nothing any more, start_breach clears it.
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
    call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", a.door, true, BREACHABLE_BITS, BREACHABLE_BIT, 0)
    local okS, started = call("TASK::_BREACH_DOOR", "h,u32,b->b", ped, hash, true)
    if not okS or started ~= true then
        log(string.format("door %s (hash %d): the game's break-in did not start (%s)", tostring(a.door), hash, if okS then tostring(started) else "call failed"))
        return false
    end
    log(string.format("door %s (hash %d): kicking it in with the game's break-in", tostring(a.door), hash))
    a.breach = clock
    return true
end

local function finish(a: EntryAct, how: string)
    fentry.act = nil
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
    if a.mode == "kick" and a.clip == nil then
        if a.breach ~= nil then
            if door_gave_way(a.door) then
                finish(a, "kicked in by the game's break-in")
            elseif clock - (a.breach :: number) >= BREACH_WAIT then
                start_clip(ped, a.door, "kick", string.format("the game's break-in did not open it within %.0f s (open ratio %.2f); kicking it with the game's kick clip", BREACH_WAIT, door_ratio(a.door)))
            end
            return
        end
        local h = door_hashes[hash_key(a.door)]
        if type(h) == "number" then
            if not start_breach(ped, a, h) then
                start_clip(ped, a.door, "kick", "kicking it in with the game's kick clip")
            end
        elseif h == false or clock - (a.hash_asked :: number) >= HASH_WAIT then
            start_clip(ped, a.door, "kick", if h == false then "kicking it in with the game's kick clip (no door hash)" else "kicking it in with the game's kick clip (the door helper did not answer)")
        end
        return
    end
    local c = a.clip :: EntryClip
    if a.playing == nil then
        local okI, playing = pcall(function() return vise.anim.is_playing(ped, c.dict, c.clip) end)
        if okI and playing == true then
            a.playing = clock
        elseif clock - a.started < CLIP_WAIT then
            return
        else
            log(string.format("door %s: the clip %s did not start within %.0f s; the door gives way without it", tostring(a.door), c.clip, CLIP_WAIT))
            a.playing = clock - c.secs
        end
    end
    if clock - (a.playing :: number) < c.secs then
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
            fentry.pick_door, fentry.pick_clock = door, clock
            log(string.format("door %s: picking the lock (mini-game, level %d; clip %s %s: %s)", tostring(door), fentry.level,
                PICK_CLIP.dict, PICK_CLIP.clip, play_clip(ped, PICK_CLIP)))
            return
        end
        start_clip(ped, door, "pick", "picking the lock with the snap gun")
        return
    end
    local norm = hash_key(door)
    local a: EntryAct = { door = door, mode = "kick", clip = nil, started = clock, hash_asked = clock }
    fentry.act = a
    if door_hashes[norm] == nil then
        pcall(vise.events.emit, "open_access:door_hash_request", { handle = tostring(door) })
    end
end

-- v12.3: the list's rows are game text keys from vise.gameui.text_key (the game shows a key's words wherever it shows
-- that label; ListMenu takes a label hash as a row). v12.2 gave ListMenu plain words, which it shows through
-- VISE::_SET_TEXT_LABEL, and the installed VISE has no such native (vise.log 21 Dec 15:1x: "resolve failed for
-- 'VISE::_SET_TEXT_LABEL': not_found", 7 presses, no list); its text hook is vise.gameui.text_key ("text=ready").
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

-- v12.5: the picked row comes from the game's own list event, as in the game's list class (story000 script, type
-- F9609C35, func_5CFAA6): UI event channel 0x26B62001, a 24-byte record { u32 kind, i32 item, u32 what, ... }, kind
-- 0xB841988C = a button on an item, what 0x45021B6F = accept (row = item - 2, 0-based) or 0x37418674 = back. The game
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

local function fentry_menu_tick()
    for _ = 1, 16 do
        local kind, item, what = list_ev.take()
        if kind == nil then
            break
        end
        if kind == list_ev.BUTTON and what == list_ev.BACK then
            fentry_menu_close()
            return
        elseif kind == list_ev.BUTTON and what == list_ev.ACCEPT then
            local row = (item :: number) - 1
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

local function forced_entry_tick(ped: string)
    if fentry.picker.active() then
        local dt = clock - fentry.pick_clock
        fentry.pick_clock = clock
        fentry.picker.tick(dt)
        return
    end
    if fentry.menu_door ~= nil then
        fentry_menu_tick()
        return
    end
    if fentry.act ~= nil then
        fentry_act_tick(ped)
        return
    end
    if fentry.prompt ~= nil and Prompt.pressed(fentry.prompt) then
        local door = fentry.door
        fentry_prompt_clear()
        if door ~= nil then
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
            else
                -- No list: the press still does something. Kick when kicking is on, else pick when you can.
                local choice = if on.kick then 1 elseif snap then PICK_ROW else 0
                log(string.format("door menu: the game's list did not open (%s); %s", tostring(err),
                    if choice == 1 then "kicking instead" elseif choice == PICK_ROW then "picking the lock instead" else "nothing to do (kick and snap gun are off)"))
                if choice ~= 0 then
                    fentry.menu_door, fentry.menu_ped = door, ped
                    fentry_choose(choice)
                end
            end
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
    if ent == nil or broken[door_norm(door)] then
        fentry_prompt_clear()
        return
    end
    local stuck, barred = door_blocked(door)
    if door_locked(door) ~= true and not stuck and not barred then
        fentry_prompt_clear()
        return
    end
    if not behind.has_room(door, fentry.hx, fentry.hy, fentry.hz, fentry.nx, fentry.ny) then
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

-- ---------------------------------------------------------------------------
-- Interiors: where the entrances are; only a teleport pins
-- ---------------------------------------------------------------------------

type PinRec = { x: number, y: number }
local pinned: { [number]: PinRec } = {}
local interiors_last = -100.0

local function interior_at(x: number, y: number, z: number): number
    local ok, id = call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
    if ok and type(id) == "number" then
        return id
    end
    return 0
end

-- v8: only a teleport pins its target. v3 to v7 pinned and switched on every listed interior within
-- 80 m; with the 17 Starlet Motel rooms listed in v7 the ground there turned black and flickered, and
-- the rooms' own things filled the door scans. The game loads the rooms near you by itself (in-game
-- test 8 Dec 16:17, nothing pinned: the room you stood at was ready and solid inside).
local function pin(id: number, x: number, y: number)
    if pinned[id] == nil then
        call("INTERIOR::PIN_INTERIOR_IN_MEMORY", "i32->", id)
        call("INTERIOR::SET_INTERIOR_ACTIVE", "i32,b->", id, true)
        pinned[id] = { x = x, y = y }
    end
end

-- The nearest listed entrances (5 m apart at least) for the door scans. No game calls.
local function interiors_tick(ped: string)
    if clock - interiors_last < 1.5 then
        return
    end
    interiors_last = clock
    local ok, px, py = coords_of(ped)
    if not ok then
        return
    end
    local near = {}
    for _, it in ipairs(INTERIORS) do
        local d = dist2d(it[2], it[3], px, py)
        if d < ENTRANCES_WITHIN then
            table.insert(near, { d = d, it = it })
        end
    end
    table.sort(near, function(a, b) return a.d < b.d end)
    local list = {}
    for _, n in ipairs(near) do
        local dup = false
        for _, e in ipairs(list) do
            if dist2d(e[1], e[2], n.it[2], n.it[3]) < 5.0 then
                dup = true
                break
            end
        end
        if not dup then
            table.insert(list, { n.it[2], n.it[3], n.it[4] })
            if #list >= ENTRANCES_KEPT then
                break
            end
        end
    end
    entrances = list
end

-- A teleport's interior is released only when you are 250 m from it: releasing the one you stand in
-- makes the game put you outside (seen 8 Dec 14:13).
local unpin_last = 0.0
local function unpin_far(ped: string)
    if next(pinned) == nil or clock - unpin_last < 3.0 then
        return
    end
    unpin_last = clock
    local ok, px, py = coords_of(ped)
    if not ok then
        return
    end
    for id, p in pairs(pinned) do
        if dist2d(p.x, p.y, px, py) > 250.0 then
            call("INTERIOR::UNPIN_INTERIOR", "i32->", id)
            pinned[id] = nil
        end
    end
end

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
            log(string.format("places: cleared the unavailable flag on %d places (%d calls failed); repeats every 20 s", places_ok, places_bad))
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

local back_pos: { number }? = nil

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

-- Moves the player and holds it there until the area (and the interior, if any) is loaded.
-- Returns the interior at the spot (0 if none) and the interior at the player afterwards.
-- v9: a teleport holds one interior at most. Every other one an earlier teleport pinned is released,
-- but never the one you stand in (releasing that one makes the game put you outside, seen 8 Dec
-- 14:13).
local function unpin_others(keep: number)
    if next(pinned) == nil then
        return
    end
    local here = interior_of_player()
    for id in pairs(pinned) do
        if id ~= keep and id ~= here then
            call("INTERIOR::UNPIN_INTERIOR", "i32->", id)
            pinned[id] = nil
        end
    end
end

local function go_to(x: number, y: number, z: number): (number, number)
    local ped = player_ped()
    if not ped then
        return 0, 0
    end
    call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
    put_at(ped, x, y, z)
    local interior, ready = 0, false
    for i = 1, 48 do -- up to about 12 s
        vise.wait(250)
        ped = player_ped() or ped
        call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
        if interior == 0 then
            interior = interior_at(x, y, z)
            if interior ~= 0 then
                pin(interior, x, y)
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
    return interior, interior_of_player()
end

-- Teleports into an interior: its listed spot (inside for most), then the middle of its rooms.
-- Returns true when the player ends up in an interior.
local function enter_interior(label: string, it: { any }): boolean
    local tries = { { it[2], it[3], it[4] + 1.0 } }
    local bx, by = it[5] or 0, it[6] or 0
    if math.abs(bx) + math.abs(by) > 1.5 then
        table.insert(tries, { it[2] + bx, it[3] + by, it[4] + 1.0 })
    end
    for n, p in ipairs(tries) do
        local at, inside = go_to(p[1], p[2], p[3])
        log(string.format("teleport %s: try %d at %.1f, %.1f, %.1f -> interior there %d, you are in %d", label, n, p[1], p[2], p[3], at, inside))
        if inside ~= 0 then
            return true
        end
    end
    return false
end

local function remember_here()
    local ped = player_ped()
    if ped then
        local ok, px, py, pz = coords_of(ped)
        if ok then
            back_pos = { px, py, pz }
        end
    end
end

local DELIGHTS_IT = { "Delights Cabaret", DELIGHTS[1], DELIGHTS[2], DELIGHTS[3], 0, 2 }
for _, it in ipairs(INTERIORS) do
    if it[1] == "Delights Cabaret" then
        DELIGHTS_IT = it
        break
    end
end

local function teleport_delights()
    add_job("teleport", function()
        if back_pos == nil then
            remember_here()
        end
        unlock_place(DELIGHTS_HASH)
        enter_interior("Delights Cabaret", DELIGHTS_IT)
    end)
end

-- Nearest interiors by distance; "next" walks outward from the last one used.
local next_from: { x: number, y: number }? = nil
local next_skip: { [string]: boolean } = {}

local function teleport_next()
    local ped = player_ped()
    if not ped then
        log("teleport next: no player ped")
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
    local best, best_d = nil, math.huge
    for _, it in ipairs(INTERIORS) do
        local key = string.format("%s@%.0f,%.0f", it[1], it[2], it[3])
        local d = dist2d(it[2], it[3], from.x, from.y)
        if not next_skip[key] and d < best_d then
            best, best_d = it, d
        end
    end
    if best == nil then
        next_skip = {}
        log("teleport next: went through all interiors; starting over")
        return
    end
    next_skip[string.format("%s@%.0f,%.0f", best[1], best[2], best[3])] = true
    log(string.format("teleport next: %s, %.0f m from where you started", best[1], best_d))
    local target = best
    add_job("teleport", function()
        if back_pos == nil then
            remember_here()
        end
        enter_interior(target[1], target)
    end)
end

local function teleport_back()
    local p = back_pos
    if not p then
        log("teleport back: nothing to go back to")
        return
    end
    back_pos = nil
    next_from = nil
    add_job("teleport", function()
        local _, inside = go_to(p[1], p[2], p[3])
        log(string.format("teleport back: done (interior %d)", inside))
    end)
end

-- ---------------------------------------------------------------------------
-- "What's around me" probe
-- ---------------------------------------------------------------------------

local function probe()
    local ped = player_ped()
    if not ped then
        log("probe: no player ped")
        return
    end
    local ok, x, y, z = coords_of(ped)
    local okI, interior = call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    local near, d = nil, math.huge
    for _, it in ipairs(INTERIORS) do
        local dd = dist2d(it[2], it[3], x, y)
        if dd < d then
            near, d = it, dd
        end
    end
    perf.skip = true -- this tick is long because of the listing below
    log(string.format("probe: at %.1f, %.1f, %.1f; interior here %d, the game counts you in %s; weapons_blocked=%s; nearest listed %s (%.0f m)",
        x, y, z, interior_at(x, y, z + 0.5), if okI then tostring(interior) else "?", tostring(weapons_blocked(ped)),
        if near then near[1] else "none", d))
    log(string.format("probe: doors %d seen, %d unlocked, %d held open, %d would not open; last scan %d objects, %d doors",
        stats.seen, stats.unlocked, stats.forced, stats.failed, scan.last_items, scan.last_doors))
    log(string.format("probe: %d entrances watched; full scans so far: %d around you, %d at entrances, %d ahead of you; last scan ahead: %d things, %d doors",
        #entrances, scan.full_you, scan.full_ent, scan.full_close, scan.close_items, scan.close_doors))
    local held = 0
    for _ in pairs(pinned) do
        held += 1
    end
    log(string.format("probe: %d interiors pinned (teleports only, one at most); %s", held, perf_line()))
    local player = player_id()
    if player ~= nil then
        local ent = aimed_entity(player)
        if ent then
            local door = door_of(ent)
            if door ~= nil then
                log("probe: aiming at door " .. tostring(door) .. ", locked=" .. tostring(door_locked(door)))
            else
                log("probe: aiming at entity " .. hex(ent) .. ", not a door")
            end
        end
    end
    if not ok then
        return
    end
    -- v7: details for a place that will not open: every door within 10 m, then the listed interiors
    -- within 40 m, nearest first. Takes the scan's item set, so the scan starts over afterwards.
    local r = 10.0
    local n = fill_near(x, y, z, r, learned.etype)
    if n >= 250 then -- full: the doors could be cut off, look closer
        r = 4.0
        n = fill_near(x, y, z, r, learned.etype)
    end
    local objects, shown = 0, 0
    for i = 0, math.min(n, 256) - 1 do
        local ent = entity_at(i)
        if ent then
            objects += 1
            local door = door_of(ent)
            if door ~= nil and shown < 12 then
                shown += 1
                local _, ex, ey, ez = coords_of(ent)
                local _, barred = call("OBJECT::_IS_BARRED_DOOR", "u64->b", door)
                local _, stuck = call("OBJECT::_IS_STUCK_DOOR", "u64->b", door)
                local _, ratio = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", door)
                local rec = doors[tostring(door)]
                log(string.format("probe door %s at %.1f,%.1f,%.1f (%.1f m): locked=%s barred=%s stuck=%s open=%.2f mod=%s",
                    tostring(door), ex, ey, ez, dist2d(ex, ey, x, y), tostring(door_locked(door)), tostring(barred),
                    tostring(stuck), if type(ratio) == "number" then ratio else -1, if rec then rec.state else "not seen"))
            end
        end
    end
    log(string.format("probe: %d things within %.0f m (%d entities), %d doors", n, r, objects, shown))
    local list = {}
    for _, it in ipairs(INTERIORS) do
        local dd = dist2d(it[2], it[3], x, y)
        if dd < 40 then
            table.insert(list, { d = dd, it = it })
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    for i = 1, math.min(#list, 12) do
        local it, dd = list[i].it, list[i].d
        local id = interior_at(it[2], it[3], it[4] + 1.0)
        local valid, ready = false, false
        if id ~= 0 then
            local _, v = call("INTERIOR::IS_VALID_INTERIOR", "i32->b", id)
            local _, r = call("INTERIOR::IS_INTERIOR_READY", "i32->b", id)
            valid, ready = v == true, r == true
        end
        log(string.format("probe interior %s at %.1f,%.1f,%.1f (%.0f m): id %d valid=%s ready=%s held=%s",
            it[1], it[2], it[3], it[4], dd, id, tostring(valid), tostring(ready), tostring(pinned[id] ~= nil)))
    end
    scan.phase = "idle"
    scan.nxt = 0
end

-- ---------------------------------------------------------------------------
-- Self-test: runs every part and writes PASS / FAIL lines
-- ---------------------------------------------------------------------------

-- wait_near: wait until the player is within 60 m of this point first (the unattended run).
local function selftest(wait_near: { number }?)
    testing = true
    tracing = true
    local saved = table.clone(on)
    test_saved = saved
    on.doors = false
    on.aim = false
    local pass, fail = 0, 0
    local function check(name: string, cond: boolean, detail: string?)
        if cond then
            pass += 1
        else
            fail += 1
        end
        log(string.format("selftest: %s %s%s", if cond then "PASS" else "FAIL", name, if detail then " (" .. detail .. ")" else ""))
    end
    local function finish(note: string)
        back_pos = nil
        on = saved
        test_saved = nil
        testing = false
        tracing = false
        pcall(function()
            local st = vise.stats()
            log(string.format("selftest: VISE tick cost last %d us, max %d us", st.last_tick_us, st.max_tick_us))
        end)
        log(string.format("selftest: END pass=%d fail=%d%s (learned: unlock step %d, entity type %d)",
            pass, fail, note, learned.step, learned.etype))
    end
    log("selftest: START (it moves you; Teleport back returns you)")

    -- 1. the player, in the world
    local ped: string? = nil
    for _ = 1, (if wait_near then 900 else 60) do
        ped = player_ped()
        if ped then
            local ok, x, y = coords_of(ped)
            if ok and not (x == 0 and y == 0) and (wait_near == nil or dist2d(x, y, wait_near[1], wait_near[2]) < 60) then
                break
            end
        end
        vise.wait(1000)
    end
    vise.wait(if wait_near then 15000 else 2000) -- let the start settle
    ped = player_ped()
    if not ped then
        check("player", false, "no player ped in time")
        finish("")
        return
    end
    local ok0, sx, sy, sz = coords_of(ped)
    check("player", ok0, string.format("ped %s at %.1f, %.1f, %.1f", hex(ped), sx, sy, sz))
    back_pos = { sx, sy, sz }

    -- 2. story places
    local okp, badp = 0, 0
    for i, p in ipairs(PLACES) do
        if unlock_place(p[1]) then
            okp += 1
        else
            badp += 1
        end
        if i % 40 == 0 then
            vise.wait(0)
        end
    end
    check("story places unlocked", okp == #PLACES, string.format("%d ok, %d failed", okp, badp))

    -- 3. Delights from outside, then inside, and weapons there
    local at, inside = go_to(DELIGHTS[1], DELIGHTS[2], DELIGHTS[3] + 1.0)
    log(string.format("selftest: at Delights' listed spot: interior there %d, player in %d", at, inside))
    local pp = player_ped()
    if pp then
        local okI, ent_in = call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", pp)
        log("selftest: GET_INTERIOR_FROM_ENTITY says " .. (if okI then tostring(ent_in) else "?"))
    end
    vise.wait(3000)
    ped = player_ped() or ped
    local okd, dx, dy, dz = coords_of(ped)
    check("teleported to Delights", okd and dist2d(dx, dy, DELIGHTS[1], DELIGHTS[2]) < 15, string.format("%.1f, %.1f, %.1f", dx, dy, dz))
    log("selftest: SNAP delights_first")
    vise.wait(3000)
    local entered = enter_interior("Delights Cabaret", DELIGHTS_IT)
    check("inside Delights", entered)
    log("selftest: SNAP delights_inside")
    vise.wait(4000)
    ped = player_ped() or ped
    local b0 = weapons_blocked(ped)
    if b0 == true then
        call("WEAPON::_ENABLE_WEAPON_SELECTION_FOR_PED", "h,b->", ped, false)
    end
    vise.wait(500)
    local b1 = weapons_blocked(ped)
    check("weapons allowed inside", b1 == false, string.format("blocked before %s, after %s", tostring(b0), tostring(b1)))

    -- 4. three other interiors, the nearest to Delights
    local near_list = {}
    for _, it in ipairs(INTERIORS) do
        local d = dist2d(it[2], it[3], DELIGHTS[1], DELIGHTS[2])
        if d > 20 and d < 3000 then
            table.insert(near_list, { d = d, it = it })
        end
    end
    table.sort(near_list, function(a, b) return a.d < b.d end)
    local tried, got = 0, 0
    for i = 1, math.min(3, #near_list) do
        local it = near_list[i].it
        tried += 1
        if enter_interior(it[1], it) then
            got += 1
        end
        log("selftest: SNAP inside_" .. string.gsub(string.lower(it[1]), "[^%w]", "_"))
        vise.wait(3000)
    end
    check("other interiors entered", got == tried, string.format("%d of %d", got, tried))
    if halted then
        finish(" (stopped: a game call crashed)")
        return
    end

    -- 5. doors: back outside Delights, wait for the objects to stream in
    go_to(DELIGHTS[1], DELIGHTS[2], DELIGHTS[3] + 1.0)
    ped = player_ped() or ped
    okd, dx, dy, dz = coords_of(ped)
    local n, prev = 0, -1
    for _ = 1, 12 do
        vise.wait(2000)
        n = fill_near(dx, dy, dz, 45.0, learned.etype)
        if n > 0 and n == prev then
            break
        end
        prev = n
    end

    -- which entity type lists objects, and doors among them (each object is asked "are you a door?" first)
    local best_type, best_doors, best_objs = learned.etype, -1, 0
    for _, t in ipairs({ 3, 4, 5, 0, 8 }) do
        n = fill_near(dx, dy, dz, 45.0, t)
        local objs, ndoors, first = 0, 0, ""
        for i = 0, math.min(n, 400) - 1 do
            local ent = entity_at(i)
            if ent then
                if first == "" then
                    first = hex(ent)
                end
                local okO, isobj = call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
                if okO and isobj == true then
                    objs += 1
                    if door_of(ent) ~= nil then
                        ndoors += 1
                    end
                end
            end
            if halted then
                break
            end
            if i % 25 == 24 then
                vise.wait(0)
            end
        end
        log(string.format("selftest: type %d at Delights: %d items, %d objects, %d doors, first %s", t, n, objs, ndoors, first))
        if halted then
            break
        end
        if ndoors > best_doors or (ndoors == best_doors and objs > best_objs) then
            best_type, best_doors, best_objs = t, ndoors, objs
        end
    end
    check("objects listed near the player", best_objs > 0, string.format("type %d: %d objects, %d doors", best_type, best_objs, best_doors))
    if halted then
        finish(" (stopped: a game call crashed)")
        return
    end
    if best_objs > 0 then
        learned.etype = best_type
        save_learned()
    end

    n = fill_near(dx, dy, dz, 45.0, learned.etype)
    local found: { [string]: any } = {}
    for i = 0, n - 1 do
        local ent = entity_at(i)
        if ent then
            local door = door_of(ent)
            if door ~= nil then
                found[tostring(door)] = door
            end
        end
        if i % 25 == 24 then
            vise.wait(0)
        end
    end
    local keys = {}
    for k in pairs(found) do
        table.insert(keys, k)
    end
    table.sort(keys)
    check("doors found around Delights", #keys > 0, string.format("%d items, %d doors", n, #keys))
    local locked_before, unlocked_now, held_open = 0, 0, 0
    for idx, key in ipairs(keys) do
        local door = found[key]
        local l0 = door_locked(door)
        local okb, barred = call("OBJECT::_IS_BARRED_DOOR", "u64->b", door)
        local oks, stuck = call("OBJECT::_IS_STUCK_DOOR", "u64->b", door)
        local okr, ratio = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", door)
        local result = "not locked"
        if l0 == true then
            locked_before += 1
            result = "still locked"
            for _, s in ipairs(step_order()) do
                STEPS[s](door)
                vise.wait(400)
                if door_locked(door) == false then
                    result = "unlocked by " .. STEP_NAMES[s]
                    unlocked_now += 1
                    if learned.step ~= s then
                        learned.step = s
                        save_learned()
                    end
                    break
                end
            end
            if result == "still locked" then
                hold_open(door)
                vise.wait(1200)
                local okr2, r2 = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", door)
                result = string.format("still locked; held open, ratio now %s", if okr2 then string.format("%.2f", r2) else "?")
                if okr2 and type(r2) == "number" and math.abs(r2) > 0.5 then
                    held_open += 1
                end
            end
        end
        if idx <= 16 then
            log(string.format("selftest: door %s locked=%s barred=%s stuck=%s ratio=%s -> %s", key, tostring(l0),
                if okb then tostring(barred) else "?", if oks then tostring(stuck) else "?",
                if okr and type(ratio) == "number" then string.format("%.2f", ratio) else "?", result))
        end
        if halted then
            break
        end
    end
    check("locked doors opened", unlocked_now + held_open == locked_before,
        string.format("%d locked, %d unlocked, %d held open", locked_before, unlocked_now, held_open))

    -- the hold-open call itself, on the first door that is shut
    for _, key in ipairs(keys) do
        local door = found[key]
        local okr, r = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", door)
        if okr and type(r) == "number" and math.abs(r) < 0.1 then
            hold_open(door)
            vise.wait(1500)
            local okr2, r2 = call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", door)
            check("a door can be swung open", okr2 and type(r2) == "number" and math.abs(r2) > 0.5,
                string.format("door %s ratio %.2f -> %s", key, r, if okr2 then tostring(r2) else "?"))
            log("selftest: SNAP door_open")
            vise.wait(2000)
            call("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", door, 0.0, false, 1)
            break
        end
    end

    -- 6. the automatic door mode for a few scans, here
    stats = { seen = 0, unlocked = 0, forced = 0, failed = 0, relocked = 0, freed = 0, blocked = 0 }
    doors = {}
    scan.phase = "idle"
    scan.nxt = 0
    scan.last_items = 0
    scan.last_doors = 0
    on.doors = not halted
    vise.wait(8000)
    on.doors = false
    check("auto door scan runs", scan.last_items > 0 and not halted, string.format("last scan %d items, %d doors; %d seen, %d unlocked, %d held open",
        scan.last_items, scan.last_doors, stats.seen, stats.unlocked, stats.forced))

    -- back where it started
    local _, inside_back = go_to(sx, sy, sz)
    log(string.format("selftest: back at the start (interior %d)", inside_back))
    finish(if halted then " (stopped: a game call crashed)" else "")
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
    elseif key == "doors" and value then
        scan.phase = "idle"
        scan.nxt = 0
    end
    page:set_toggle(key, value)
    page:set_toggle("all", on.weapons and on.doors and on.places)
    save_settings()
    log(what .. (if value then ": ON" else ": OFF"))
end

local function set_all(value: boolean)
    set_flag("weapons", value, "weapons everywhere")
    set_flag("doors", value, "auto-unlock doors")
    set_flag("places", value, "unlock story places")
end

page:add_toggle("all", "Open everything", "Weapons everywhere, auto-unlock doors and all story places together. Ctrl+Shift+O.",
    on.weapons and on.doors and on.places, set_all)
page:add_toggle("weapons", "Weapons everywhere", "Clears the no-weapons bit that clubs and safe places set. Ctrl+Shift+W.", on.weapons,
    function(v) set_flag("weapons", v, "weapons everywhere") end)
page:add_toggle("doors", "Auto-unlock doors around me", "Finds the doors within 30 m and unlocks them; checks again every 10 s. Ctrl+Shift+D.", on.doors,
    function(v) set_flag("doors", v, "auto-unlock doors") end)
page:add_toggle("force", "Hold open doors that stay locked", "When a door's lock will not clear, swing it open and keep it open.", on.force,
    function(v) set_flag("force", v, "hold open stuck doors") end)
page:add_toggle("realistic", "Realistic doors", "Locked doors stay locked, as in the game (houses, back doors). Shoot a door's lock to break in. Off: every door near you unlocks by itself.", on.realistic,
    function(v)
        set_flag("realistic", v, "realistic doors")
        for _, r in pairs(doors) do
            r.restored = false
            r.nxt = 0
        end
    end)
page:add_toggle("kick", "Kick locked doors in", "Facing a locked door on foot: BREAK IN, then KICK IT IN in the game's list (the game's own break-in).", on.kick,
    function(v) set_flag("kick", v, "kick doors in") end)
page:add_toggle("snapgun", "Pick locks with the snap gun", "BREAK IN at a locked door also offers PICK THE LOCK once the story gives you the snap gun.", on.snapgun,
    function(v) set_flag("snapgun", v, "snap gun on locked doors") end)
page:add_toggle("minigame", "Lockpick mini-game", "PICK THE LOCK is a mini-game: set each pin while the marker is over its window. Off: the lock just opens.", on.minigame,
    function(v) set_flag("minigame", v, "lockpick mini-game") end)
local function level_label(): string
    return "Lockpick difficulty: " .. (require("open_access_lockpick")).level_name(fentry.level)
end
page:add_action("pick_level", level_label(), "Easy 3 pins, Normal 4, Hard 5, with narrower windows and a faster marker.", function()
    fentry.level = fentry.level % 3 + 1
    pcall(vise.storage.set, "pick_level", fentry.level)
    page:set_label("pick_level", level_label())
    log(level_label())
end)
page:add_toggle("aim", "Unlock doors I aim at", "Any distance, with a weapon out.", on.aim,
    function(v) set_flag("aim", v, "unlock doors I aim at") end)
page:add_toggle("places", "Unlock all story places", "Clears the story 'unavailable' flag on " .. #PLACES .. " places every 20 s (not the prison, corrections or the characters' homes). Back up saves first.", on.places,
    function(v) set_flag("places", v, "unlock story places") end)
page:add_toggle("hud", "Show status on screen", "A line at the top left while something is on.", on.hud,
    function(v) set_flag("hud", v, "status line") end)
page:add_action("tp_delights", "Teleport to Delights Cabaret", "Unlocks it and puts you in its lobby.", teleport_delights)
page:add_action("tp_next", "Teleport to the next interior", "To its entrance, inside its area. Nearest first, then the next one out each time. Ctrl+Shift+N.", teleport_next)
page:add_action("tp_back", "Teleport back", "Returns to where you were before the teleports. Ctrl+Shift+B.", teleport_back)
page:add_action("probe", "Log what's around me", "Position, interior, weapon block, doors. Ctrl+Shift+L.", probe)
page:add_action("selftest", "Run self-test", "Moves you around Delights for about a minute and writes PASS / FAIL to vise.log.",
    function() add_job("selftest", function() selftest(nil) end, 900) end)

local keys = {
    all = MenuBridge.bind_key("O", { ctrl = true, shift = true }),
    weapons = MenuBridge.bind_key("W", { ctrl = true, shift = true }),
    doors = MenuBridge.bind_key("D", { ctrl = true, shift = true }),
    nxt = MenuBridge.bind_key("N", { ctrl = true, shift = true }),
    back = MenuBridge.bind_key("B", { ctrl = true, shift = true }),
    probe = MenuBridge.bind_key("L", { ctrl = true, shift = true }),
}

local status_line = ""
local function update_status()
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
    if on.aim then table.insert(parts, "aim-unlock") end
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

-- Another script can start the self-test or ask for the Ctrl+Shift+L lines (the unattended test runs).
pcall(function()
    vise.events.on("open_access:probe", function(_payload: any)
        add_job("probe", probe, 5)
    end)
    vise.events.on("open_access:selftest", function(payload: any)
        local near: { number }? = nil
        if type(payload) == "table" and type(payload.x) == "number" and type(payload.y) == "number" then
            near = { payload.x, payload.y }
        end
        add_job("selftest", function() selftest(near) end, 1500)
    end)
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
-- Ticks
-- ---------------------------------------------------------------------------

local perf_last = 0.0

-- ---------------------------------------------------------------------------
-- v11e: the entity sets of the interiors near you (evidence for the interiors that stay closed)
-- ---------------------------------------------------------------------------
-- Entity sets switch parts of an interior on and off (the story scripts toggle them about 770 times). Their
-- names are hashes in the game data and the scripts, so nothing here changes them: for each listed interior
-- within SETS_WITHIN of you, once when first met and again when something changed, one line says whether
-- the game has it (valid, ready) and which of its sets are active and which disabled. In this build
-- DISABLE_INTERIOR(interior, hash) disables one set of the interior (043eb9750 -> 142666a70 adds the hash to
-- the interior's disabled sets), and _IS_INTERIOR_ENTITY_SET_DISABLED reads that; both checks below only
-- read (043e93ab0 / 043e939d0: lookups in the interior's record, nothing allocated or owned).
local SETS: { { any } } = require("open_access_sets")
local SETS_WITHIN = 40.0 -- metres (2D) from you: about a building's reach
local SETS_EVERY = 10.0 -- seconds between two looks at the same interior
local sets_seen: { [number]: { sig: string, at: number } } = {}
local sets_last = -100.0
local sets_i = 0

local function hex32(v: number): string
    return string.format("%08X", v)
end

local function interior_sets_look(it: { any })
    local hash, label, sets = it[1], it[2], it[6]
    local okI, id = call("INTERIOR::_GET_INTERIOR_BY_NAME_HASH", "u32->i32", hash)
    if not okI or type(id) ~= "number" or id == 0 then
        id = interior_at(it[3], it[4], it[5])
    end
    local sig: string
    if id == 0 then
        sig = "not loaded"
    else
        local _, valid = call("INTERIOR::IS_VALID_INTERIOR", "i32->b", id)
        local _, ready = call("INTERIOR::IS_INTERIOR_READY", "i32->b", id)
        local active, disabled = {}, {}
        for _, set in ipairs(sets) do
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
            tostring(valid == true), tostring(ready == true), #sets, #active, table.concat(active, " "), #disabled,
            table.concat(disabled, " "))
    end
    local rec = sets_seen[hash]
    if rec == nil or rec.sig ~= sig then
        log(string.format("interior sets: %s (0x%s at %.0f %.0f %.0f): %s", label, hex32(hash), it[3], it[4], it[5], sig))
    end
    sets_seen[hash] = { sig = sig, at = clock }
end

-- A few interiors per tick (each look is up to 2 calls per set).
local function sets_tick(ped: string)
    if clock - sets_last < 1.0 then
        return
    end
    sets_last = clock
    local ok, px, py = coords_of(ped)
    if not ok then
        return
    end
    local looked = 0
    for _ = 1, #SETS do
        sets_i = sets_i % #SETS + 1
        local it = SETS[sets_i]
        if dist2d(it[3], it[4], px, py) < SETS_WITHIN then
            local rec = sets_seen[it[1]]
            if rec == nil or clock - rec.at >= SETS_EVERY then
                interior_sets_look(it)
                looked += 1
                if looked >= 2 then
                    return
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- v11g: fall guard
-- ---------------------------------------------------------------------------
-- Some interiors the opened doors lead into are drawn but have no floor (21 Dec: a house garage door at
-- 882 2391 led into interior 572929, and the player fell into the black below the map). The guard: every
-- 0.2 s a point you stand at (vertical speed under 1.5 m/s) is kept (the last 6, one per 0.5 s). A fall that
-- has gone on for more than 1 s while you are 6 m or more below the terrain height at that point
-- (PATH::GET_APPROX_HEIGHT_FOR_POINT, the call VISE's own world_nav uses) is a fall through the map: you (or
-- the vehicle you are in) are put back at the newest kept point at least 1 s old, and the spot is listed
-- (storage "voids", logged). A fall above the terrain (a roof, a cliff into the sea) is never touched.
-- Signatures: ENTITY::GET_ENTITY_VELOCITY h,i32->v3 (vise-src docs), the rest as this file calls them.
local guard = { nxt = 0.0, fall_t = -1.0, safe = {} :: { { number } }, rescued = 0 }
local voids: { { any } } = {}
do
    local ok, v = pcall(vise.storage.get, "voids")
    if ok and type(v) == "table" then
        for _, e in ipairs(v) do
            if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" then
                table.insert(voids, e)
            end
        end
    end
end

local function terrain_height(x: number, y: number): number?
    local ok, h = call("PATH::GET_APPROX_HEIGHT_FOR_POINT", "f32,f32->f32", x, y)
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
    pcall(vise.storage.set, "voids", voids)
    return true
end

local function guard_tick(ped: string)
    if clock < guard.nxt then
        return
    end
    guard.nxt = clock + 0.2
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
            table.insert(guard.safe, { x, y, z, clock })
            if #guard.safe > 6 then
                table.remove(guard.safe, 1)
            end
        end
        guard.fall_t = -1.0
        return
    end
    if vz > -5.0 then
        return
    end
    if guard.fall_t < 0 then
        guard.fall_t = clock
    end
    if clock - guard.fall_t < 1.0 then
        return
    end
    local th = terrain_height(x, y)
    if th == nil or z > th - 6.0 then
        return
    end
    local pick: { number }? = nil
    for i = #guard.safe, 1, -1 do
        if clock - guard.safe[i][4] >= 1.0 then
            pick = guard.safe[i]
            break
        end
    end
    pick = pick or guard.safe[1]
    if pick == nil then
        return
    end
    local _, interior = call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    local target = ped
    local okIn, inveh = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    if okIn and inveh == true then
        local okVeh, veh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
        if okVeh and vise.native.handle_valid(veh) then
            target = veh
        end
    end
    local p = pick :: { number }
    put_at(target, p[1], p[2], p[3])
    guard.rescued += 1
    guard.fall_t = -1.0
    guard.safe = { p }
    local new = note_void(p[1], p[2], p[3], interior)
    log(string.format("fall guard: you fell through the map at %.1f %.1f %.1f (%.1f m under the terrain, interior %s); put back at %.1f %.1f %.1f%s",
        x, y, z, th - z, tostring(interior), p[1], p[2], p[3], if new then string.format("; spot %d listed", #voids) else "; spot already listed"))
end

-- v11h: interiors next to you get their floor before you walk in. Seen 21 Dec at the house behind the garage
-- door (882 2391, interior 572929 "0x3D2D932A"): its floor IS in the game (a ground probe finds z 3.53 there and
-- GET_INTERIOR_FROM_COLLISION says the collision is 572929's), but it is only there while the interior is
-- ready: it went away (ground none, owner 0) as the player moved off, and came back after PIN_INTERIOR_IN_MEMORY
-- + SET_INTERIOR_ACTIVE, with the player 3.5 km away. The game does this for the interiors its scripts let you
-- into; for the ones the opened doors lead to, nothing did. So every 0.3 s each interior at your point or 3 / 6 m
-- around it is pinned and switched on (pin(), as for teleports) and collision is asked for where you are. These
-- pins are let go 40 m away (17 pins at once turned the ground black in v7; here only the ones you touch).
local ENTRY_OFFSETS = { { 0, 0 }, { 3, 0 }, { -3, 0 }, { 0, 3 }, { 0, -3 }, { 6, 0 }, { -6, 0 }, { 0, 6 }, { 0, -6 } }
local entry = { nxt = 0.0, pins = {} :: { [number]: { number } }, logged = {} :: { [number]: boolean } }

local function entry_tick(ped: string)
    if clock < entry.nxt then
        return
    end
    entry.nxt = clock + 0.3
    local ok, x, y, z = coords_of(ped)
    if not ok then
        return
    end
    for id, at in pairs(entry.pins) do
        if dist2d(at[1], at[2], x, y) > 40.0 then
            call("INTERIOR::UNPIN_INTERIOR", "i32->", id)
            pinned[id] = nil
            entry.pins[id] = nil
        end
    end
    for _, o in ipairs(ENTRY_OFFSETS) do
        local px, py = x + o[1], y + o[2]
        local id = interior_at(px, py, z)
        if id ~= 0 and pinned[id] == nil then
            pin(id, px, py)
            entry.pins[id] = { px, py }
            call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", px, py, z)
            if not entry.logged[id] then
                entry.logged[id] = true
                log(string.format("interior %d next to you (%.1f %.1f %.1f): pinned and switched on, so its floor is there when you walk in",
                    id, px, py, z))
            end
        end
    end
    if interior_at(x, y, z) ~= 0 then
        call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
    end
end

local scan_off_logged = false

local function main_tick()
    if not started then
        started = true
        local ok, raw = pcall(vise.menu.poll_cmd)
        if ok and type(raw) == "string" then
            last_cmd = raw
        end
        bridge:sync(true)
        if on.places then
            places_report = true
        end
        log(string.format("V1 loaded (%d places, %d interiors; on: weapons=%s doors=%s places=%s). VISE menu > Extensions > Open Access",
            #PLACES, #INTERIORS, tostring(on.weapons), tostring(on.doors), tostring(on.places)))
        log(string.format("fall guard: on with doors; %d spots where the map let you fall are listed", #voids))
        return
    end

    if clock - menu_last_poll >= 0.1 then
        menu_last_poll = clock
        poll_menu()
    end

    if keys.all() then set_all(not (on.weapons and on.doors and on.places)) end
    if keys.weapons() then set_flag("weapons", not on.weapons, "weapons everywhere") end
    if keys.doors() then set_flag("doors", not on.doors, "auto-unlock doors") end
    if keys.nxt() then teleport_next() end
    if keys.back() then teleport_back() end
    if keys.probe() then probe() end
    if bridge:is_dirty() then
        bridge:sync(false)
    end

    if halted then
        update_status()
        return
    end
    if next(pinned) ~= nil then
        local ped = player_ped()
        if ped then
            unpin_far(ped)
        end
    end
    if on.weapons or on.doors or on.aim then
        local ped = player_ped()
        if ped then
            if on.weapons then
                weapons_tick(ped)
            end
            if on.doors then
                -- v11i: the object scan only while the door map has not answered. Each object it lists gets a
                -- script handle, from the game's script handle pool (DAT_1498f84a0; 0xd3bb00 takes an entry per
                -- entity, int3 at 0xd3bbef when none is free), and the handle stays until the object unloads. With
                -- v11h keeping the interiors next to you loaded, a scan in a furnished house used the pool up
                -- (crash 21 Dec 13:00). The door map lists every door record with an object, which is every door
                -- the scan could find, with no handles.
                if not registry.answered then
                    scan_tick(ped)
                elseif not scan_off_logged then
                    scan_off_logged = true
                    log("door scan off: the door map from open_access_doors.asi lists the doors (the scan gave every object near you a script handle)")
                end
                doors_follow_up()
                registry_tick()
                interiors_tick(ped)
                sets_tick(ped)
                entry_tick(ped)
                guard_tick(ped)
                if on.realistic then
                    break_tick(ped)
                    forced_entry_tick(ped)
                end
                doors_report()
            end
        end
        if on.aim then
            local player = player_id()
            if player ~= nil then
                aim_tick(player)
            end
        end
    end
    if (fentry.prompt ~= nil or fentry.act ~= nil or fentry.menu_door ~= nil) and not (on.doors and on.realistic) then
        fentry.act = nil
        fentry_prompt_clear()
        fentry_menu_close()
    end
    if fentry.picker.active() and not (on.doors and on.realistic and on.minigame) then
        fentry.picker.stop("switched off")
    end
    places_tick()
    update_status()
    if clock - perf_last >= 300.0 then
        perf_last = clock
        if perf.n > 0 then
            log(perf_line())
            perf.n, perf.sum, perf.max, perf.over = 0, 0.0, 0.0, 0
        end
    end
end

vise.on_tick(function(dt: number)
    clock += (if type(dt) == "number" and dt > 0 and dt < 1 then dt else 1 / 60)
    if not has_clock then
        main_tick()
        return
    end
    local t0 = os.clock()
    main_tick()
    local ms = (os.clock() - t0) * 1000
    if perf.skip then
        perf.skip = false
        return
    end
    perf.n += 1
    perf.sum += ms
    if ms > perf.max then
        perf.max = ms
    end
    if ms > 1.0 then
        perf.over += 1
    end
end)

-- Runs the queued job. Jobs wait between their steps.
vise.on_tick(function(_dt: number)
    if queued == nil or job_running() then
        return
    end
    local job = queued :: { name: string, fn: () -> (), limit: number }
    queued = nil
    if halted and job.name ~= "selftest" then
        log(job.name .. ": not run, the mod stopped after a game call crashed")
        return
    end
    job_name = job.name
    job_started = clock
    job_limit = job.limit
    local ok, err = pcall(job.fn)
    if not ok then
        log(job.name .. " stopped: " .. tostring(err))
        if job.name == "selftest" then
            if test_saved then
                on = test_saved
                test_saved = nil
            end
            testing = false
            log("selftest: END pass=? fail=? (stopped by an error)")
        end
    end
    job_started = -1.0
end)
