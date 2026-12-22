local T = require("vise_test")

-- The BREAK IN list at a locked door. The picked row must be the one the game's list event names, whatever moved the
-- highlight (W/S move it through INPUT_GAME_MENU_STICK_*, which no script counts).
local KICK = "gameplay@interaction_doors@locked@generic@break@static@normal@success@kick"
local PICK = "scripted@mini_game@approaches@lockpicking@door"

local door_no = 0x1234 -- a reload hands the broken doors over, so each test has a door of its own
local function setup()
    door_no += 1
    T.reset()
    T.reload("open_access")
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 200, 30)
    T.fake("ENTITY::GET_ENTITY_FORWARD_VECTOR", "v3", 0, 1, 0)
    T.fake("PED::IS_PED_ON_FOOT", "b", true)
    T.fake("UNLOCK::UNLOCK_IS_UNLOCKED", "b", true)
    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "i32", 7)
    T.fake("SHAPETEST::GET_SHAPE_TEST_RESULT", "u32", 2)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 2, "i32", 1)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 5, "u64,u64", 9, 0)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT", "b", true)
    T.fake("OBJECT::_IS_PROP_A_DOOR", "b", true)
    T.fake("OBJECT::_GET_DOOR_FROM_ENTITY", "u64", door_no)
    T.fake("OBJECT::_IS_LOCKED_DOOR", "b", true)
    T.fake("PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32", 5)
    T.fake("PLAYER::IS_PLAYER_CONTROL_ON", "b", true)
    T.fake("HUD::_CREATE_LOCALIZED_TEXT", "u64", 77)
    -- the door is 1 m north of you and faces you; behind it there is a floor 1 m under you
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 3, "v3", 100, 201, 30.2)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 4, "v3", 0, -1, 0)
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", true)
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 3, "f32", 29)
end

local function offer_list()
    T.wait(1500)
    T.assert_called("PLAYER::_REGISTER_STANDALONE_INTERACTION")
    T.fake("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "b", true)
    T.wait(100)
    T.assert_called("HUD::_OPEN_LIST_MENU_AT_COORDS")
    T.fake("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "b", false)
    T.wait(200)
end

local function open_list()
    setup()
    offer_list()
end

local function send(kind: number, item: number, what: number)
    T.fake_out_buf("UIEVENTS::EVENTS_UI_PEEK_MESSAGE", 2, "u32,i32,u32", kind, item, what)
    T.fake_seq("UIEVENTS::EVENTS_UI_PEEK_MESSAGE", "b", { true, false })
    T.wait(100)
end

T.test("with the mini-game off, PICK THE LOCK plays the lockpick clip, never the kick", function()
    setup()
    T.storage_seed("open_access", { settings = { minigame = false } })
    T.reload("open_access")
    offer_list()
    local kicks = T.log_count(KICK)
    send(0xB841988C, 3, 0x45021B6F)
    T.logged("the game reports row 2 (PICK THE LOCK)")
    T.logged("picking the lock with the snap gun (clip " .. PICK)
    T.equal(T.log_count(KICK), kicks)
    T.assert_not_called("TASK::_BREACH_DOOR")
    T.assert_called("HUD::_CLOSE_LIST_MENU")
end)

T.test("KICK IT IN kicks", function()
    open_list()
    send(0xB841988C, 2, 0x45021B6F)
    T.logged("the game reports row 1 (KICK IT IN)")
    T.wait(4000)
    T.logged("kicking it in")
end)

T.test("a move of the highlight and back do nothing to the door", function()
    open_list()
    local rows = T.log_count("the game reports row")
    send(0x984750E7, 3, 0)
    T.assert_not_called("HUD::_CLOSE_LIST_MENU")
    send(0xB841988C, 3, 0x37418674)
    T.assert_called("HUD::_CLOSE_LIST_MENU")
    T.equal(T.log_count("the game reports row"), rows)
end)

T.test("the floor is looked for behind the door, not in front of it", function()
    open_list()
    local looks = T.calls("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf:4,buf:4")
    T.truthy(#looks >= 1)
    T.near(looks[1][1].y, 202.2, 0.01) -- 1.2 m beyond the door at y 201
end)

T.test("a door with nothing behind it offers no BREAK IN", function()
    setup()
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", false)
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 276225) -- the building's box still answers
    T.fake("INTERIOR::IS_INTERIOR_READY", "b", true)
    T.wait(2000)
    T.assert_not_called("PLAYER::_REGISTER_STANDALONE_INTERACTION")
    T.logged("nothing behind it")
end)

T.test("a floor far below (the storey under it) is not a room", function()
    setup()
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 3, "f32", 25.6)
    T.wait(2000)
    T.assert_not_called("PLAYER::_REGISTER_STANDALONE_INTERACTION")
end)

T.test("an interior that is still loading is waited for", function()
    setup()
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", false)
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 5)
    T.fake("INTERIOR::IS_INTERIOR_READY", "b", false)
    T.wait(2000)
    T.assert_not_called("PLAYER::_REGISTER_STANDALONE_INTERACTION")
    T.fake("INTERIOR::IS_INTERIOR_READY", "b", true)
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", true)
    T.wait(1500)
    T.assert_called("PLAYER::_REGISTER_STANDALONE_INTERACTION")
end)

T.test("the game's break-in gets an unlocked door and counts only once it is open", function()
    open_list()
    T.fake("TASK::_BREACH_DOOR", "b", true)
    vise.events.emit("open_access:door_hash", { handle = string.format("0x%016X", door_no), hash = 99 })
    send(0xB841988C, 2, 0x45021B6F)
    T.wait(300)
    local flags = T.calls("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32")
    T.equal(flags[#flags][3], 0x200441)
    T.equal(flags[#flags][4], 0x40)
    T.fake("OBJECT::_IS_LOCKED_DOOR", "b", false)
    local done = T.log_count("kicked in by the game's break-in")
    T.wait(1000)
    T.equal(T.log_count("kicked in by the game's break-in"), done) -- unlocked is not open
    T.fake("OBJECT::_GET_DOOR_OPEN_RATIO", "f32", -0.9)
    T.wait(300)
    T.equal(T.log_count("kicked in by the game's break-in"), done + 1)
end)

-- The mini-game (on by default). No door native runs for it: only a win reaches break_in.
local function start_picking(level: number?)
    setup()
    T.storage_seed("open_access", { settings = { minigame = true, diag = true }, pick_level = level or 2 })
    T.reload("open_access")
    offer_list()
    send(0xB841988C, 3, 0x45021B6F)
    T.logged("picking the lock (mini-game, level " .. (level or 2))
end

local function door_writes(): number
    return T.call_count("OBJECT::_REQUEST_SET_DOOR_FLAGS") + T.call_count("OBJECT::_SET_DOOR_OPEN_RATIO")
        + T.call_count("OBJECT::_SET_DOOR_LOCK_STATE") + T.call_count("OBJECT::_SET_DOOR_ACCESS_TYPE")
        + T.call_count("TASK::_BREACH_DOOR")
end

T.test("the mini-game leaves the door alone until it is won; B stops it", function()
    start_picking()
    local before = door_writes()
    local stopped = T.log_count("not picked (you stopped)")
    T.wait(2000)
    T.pad_press("B")
    T.wait(300)
    T.equal(T.log_count("not picked (you stopped)"), stopped + 1)
    T.equal(door_writes(), before)
end)

T.test("walking away stops the mini-game", function()
    start_picking()
    T.wait(300)
    local gone = T.log_count("not picked (you walked away)")
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 195, 30)
    T.wait(300)
    T.equal(T.log_count("not picked (you walked away)"), gone + 1)
end)

T.test("a reload stops the mini-game", function()
    start_picking()
    T.wait(300)
    local unloads = T.log_count("lockpick: stopped (script unloading)")
    T.reload("open_access")
    T.wait(300)
    T.equal(T.log_count("lockpick: stopped (script unloading)"), unloads + 1)
end)

T.test("winning the mini-game breaks in", function()
    local seen: { [number]: number } = {}
    for k = 0, 95 do
        seen[k] = T.log_count(string.format("of 3, window %.2f to", k / 100))
    end
    start_picking(1)
    local picked = T.log_count("lock picked")
    local before = door_writes()
    local now = 0.1 -- send() lets 0.1 s pass, the game starting on its first tick
    for pin = 1, 3 do
        local from: number? = nil
        for k = 0, 95 do
            local c = T.log_count(string.format("of 3, window %.2f to", k / 100))
            if c > seen[k] then
                seen[k], from = c, k / 100
            end
        end
        T.truthy(from)
        T.equal(door_writes(), before)
        -- the marker is in the middle of the window at `mid` and on its way back at 3.2 - mid (a sweep is 1.6 s on Easy)
        local mid = ((from :: number) + 0.24 * (1 - 0.07 * (pin - 1)) / 2) * 1.6
        local at = math.huge
        for turn = 0, 4 do
            for _, t in { turn * 3.2 + mid, turn * 3.2 + 3.2 - mid } do
                if t > now + 0.4 and t < at then
                    at = t
                end
            end
        end
        T.wait((at - now) * 1000)
        T.pad_press("A")
        T.wait(100)
        now = at + 0.15
    end
    T.equal(T.log_count("lock picked"), picked + 1)
    T.truthy(door_writes() > before)
end)
