local T = require("vise_test")

-- The world: you at 100 200 30 facing north, a locked door (entity 9) 1 m ahead that faces you, a floor behind it.
local door_no = 0x5000 -- a reload hands the broken doors over, so each test has a door of its own
local function world(saved: { [string]: any }?)
    door_no += 1
    T.reset()
    if saved ~= nil then
        T.storage_seed("open_access", saved)
    end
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
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 3, "v3", 100, 201, 30.2)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 4, "v3", 0, -1, 0)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 5, "u64,u64", 9, 0)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT", "b", true)
    T.fake("OBJECT::_IS_PROP_A_DOOR", "b", true)
    T.fake("OBJECT::_GET_DOOR_FROM_ENTITY", "u64", door_no)
    T.fake("OBJECT::_IS_LOCKED_DOOR", "b", true)
    T.fake("PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32", 5)
    T.fake("PLAYER::IS_PLAYER_CONTROL_ON", "b", true)
    T.fake("HUD::_CREATE_LOCALIZED_TEXT", "u64", 77)
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", true)
    T.fake_out_buf("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", 3, "f32", 29)
end

local function shoot()
    T.fake("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", "b", true)
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", 2, "u64,u64", 9, 0)
    T.fake("PED::IS_PED_SHOOTING", "b", true)
    T.wait(1000)
end

local REQUEST = "OBJECT::_REQUEST_SET_DOOR_FLAGS"
local PROMPT = "PLAYER::_REGISTER_STANDALONE_INTERACTION"
local PUT = "ENTITY::SET_ENTITY_COORDS_NO_OFFSET"
local GIVE_BACK = "OBJECT::_CLEAR_DOOR_FLAGS_REQUEST"
local CUTSCENE = "ANIMSCENE::_IS_CUTSCENE_PLAYING"

-- What open_access_doors.asi answers: the doors loaded near you, and how many door records can still be reused.
local seq = 0
local function door_map(handles: { number }, reusable: number)
    seq += 1
    local text = ""
    for _, h in handles do
        text ..= string.format("%016X", h)
    end
    vise.events.emit("open_access:doors", { seq = seq, part = 1, parts = 1, total = #handles, groups = 128, truncated = false,
        registered = 1250, owned = 0, reusable = reusable, capacity = 1250, used = 1250, handles = text })
end

local function chord(key: string)
    T.hold("CTRL")
    T.hold("SHIFT")
    T.wait(50)
    T.press(key)
    T.wait(50)
    T.release("CTRL")
    T.release("SHIFT")
end

local function open_list()
    T.wait(1500)
    T.assert_called(PROMPT)
    T.fake("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "b", true)
    T.wait(100)
    T.assert_called("HUD::_OPEN_LIST_MENU_AT_COORDS")
    T.fake("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "b", false)
    T.wait(200)
end

local function pick_row(row: number)
    T.fake_out_buf("UIEVENTS::EVENTS_UI_PEEK_MESSAGE", 2, "u32,i32,u32", 0xB841988C, row + 1, 0x45021B6F)
    T.fake_seq("UIEVENTS::EVENTS_UI_PEEK_MESSAGE", "b", { true, false })
    T.wait(100)
end

local function kick_with_the_game()
    T.fake("TASK::_BREACH_DOOR", "b", true)
    vise.events.emit("open_access:door_hash", { handle = string.format("0x%016X", door_no), hash = 99 })
    open_list()
    pick_row(1)
end

-- Shots -----------------------------------------------------------------------------------------------------------

T.test("a shot opens a locked door with a floor behind it", function()
    world()
    shoot()
    T.assert_called(REQUEST)
end)

T.test("a shot at a door with nothing behind it leaves it shut", function()
    world()
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", false)
    shoot()
    T.assert_not_called(REQUEST)
end)

T.test("a shot at a door no ray meets leaves it shut", function()
    world()
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", false)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 5, "u64,u64", 8, 0) -- something in between
    shoot()
    T.assert_not_called(REQUEST)
end)

T.test("a shot at a door whose face has no direction leaves it shut", function()
    world()
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", false)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT", 4, "v3", 0, 0, 1)
    shoot()
    T.assert_not_called(REQUEST)
end)

T.test("another door on the same entity handle is another door", function()
    world()
    T.wait(1500) -- the first door is known now
    T.fake("OBJECT::_GET_DOOR_FROM_ENTITY", "u64", 0x7777)
    local opened = T.log_count("door 0x0000000000007777: lock shot off")
    shoot()
    T.equal(T.log_count("door 0x0000000000007777: lock shot off"), opened + 1)
end)

-- The list the game takes away -------------------------------------------------------------------------------------

local function list_ends(native: string)
    world()
    open_list()
    T.fake(native, "b", true)
    T.wait(1000)
    T.fake(native, "b", false)
    local before = T.call_count(PROMPT)
    T.wait(1500)
    T.truthy(T.call_count(PROMPT) > before)
end

T.test("dying with the list open does not end breaking in", function()
    list_ends("PED::IS_PED_DEAD_OR_DYING")
end)

T.test("a cutscene with the list open does not end breaking in", function()
    list_ends(CUTSCENE)
end)

T.test("walking off with the list gone does not end breaking in", function()
    world()
    open_list()
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 190, 30)
    local before = T.call_count(PROMPT)
    T.wait(1500)
    T.truthy(T.call_count(PROMPT) > before)
end)

T.test("the pause menu does not run the break-in's clock down", function()
    world()
    kick_with_the_game()
    T.wait(500)
    local late = T.log_count("the game's break-in did not open it")
    T.fake("MISC::_GET_PAUSE_STATE_FLAGS", "i32", 6)
    T.wait(10000)
    T.equal(T.log_count("the game's break-in did not open it"), late)
    T.fake("MISC::_GET_PAUSE_STATE_FLAGS", "i32", 0)
    T.wait(7000)
    T.equal(T.log_count("the game's break-in did not open it"), late + 1)
end)

T.test("a break-in stopped by a cutscene gives the door back and leaves it shut", function()
    world()
    kick_with_the_game()
    local given = T.call_count(GIVE_BACK) -- a reload in the middle of the test before gives its door back
    T.wait(1000)
    T.assert_called("TASK::_BREACH_DOOR")
    T.equal(T.call_count(GIVE_BACK), given) -- not while the break-in needs the door unlocked
    local open = T.log_count("it is open to you from now on")
    T.fake(CUTSCENE, "b", true)
    T.wait(12000)
    T.equal(T.log_count("it is open to you from now on"), open)
    T.equal(T.call_count(GIVE_BACK), given + 1)
end)

-- Cutscenes -------------------------------------------------------------------------------------------------------

T.test("no BREAK IN during a cutscene", function()
    world()
    T.fake(CUTSCENE, "b", true)
    T.wait(1500)
    T.assert_not_called(PROMPT)
end)

T.test("a BREAK IN on screen goes away when a cutscene starts", function()
    world()
    T.wait(1500)
    T.assert_called(PROMPT)
    T.fake(CUTSCENE, "b", true)
    T.wait(1000)
    T.assert_called("PLAYER::_UNREGISTER_STANDALONE_INTERACTION")
end)

T.test("weapons stay as the cutscene wants them, and come back after it", function()
    world()
    T.fake("WEAPON::_IS_WEAPON_SELECTION_DISABLED_FOR_PED", "b", true)
    T.fake(CUTSCENE, "b", true)
    T.wait(500)
    T.assert_not_called("WEAPON::_ENABLE_WEAPON_SELECTION_FOR_PED")
    T.fake(CUTSCENE, "b", false)
    T.wait(500)
    T.assert_called("WEAPON::_ENABLE_WEAPON_SELECTION_FOR_PED")
end)

T.test("no teleport during a cutscene, and one that is under way lets you go", function()
    world()
    T.fake(CUTSCENE, "b", true)
    chord("N")
    T.wait(1000)
    T.assert_not_called(PUT)
    T.fake(CUTSCENE, "b", false)
    chord("N")
    T.wait(600)
    T.assert_called(PUT)
    T.fake(CUTSCENE, "b", true)
    T.wait(300)
    local puts = T.call_count(PUT)
    T.wait(6000)
    T.equal(T.call_count(PUT), puts)
    -- the way back is not forgotten by a press that was refused
    chord("B")
    T.fake(CUTSCENE, "b", false)
    chord("B")
    T.wait(600)
    local calls = T.calls(PUT, "h,v3,b,b,b,f32")
    T.near(calls[#calls][2].x, 100)
    T.near(calls[#calls][2].y, 200)
    T.wait(8000)
end)

T.test("the fall guard leaves a teleport alone and works after it", function()
    world()
    T.fake("PATH::GET_APPROX_FLOOR_FOR_POINT", "f32", 30)
    T.wait(3000)
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", false)
    local falls = T.log_count("fall guard: you fell")
    chord("N")
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 200, -50)
    T.fake("ENTITY::GET_ENTITY_VELOCITY", "v3", 0, 0, -9)
    T.wait(2500)
    T.equal(T.log_count("fall guard: you fell"), falls)
    T.wait(28000)
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 5)
    T.fake("ENTITY::GET_ENTITY_VELOCITY", "v3", 0, 0, 0)
    T.wait(1500)
    T.fake("ENTITY::GET_ENTITY_VELOCITY", "v3", 0, 0, -9)
    T.wait(2500)
    T.truthy(T.log_count("fall guard: you fell") > falls)
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 0) -- away from interior 5, so that it is let go here
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 500, 200, 30)
    T.wait(3000)
end)

-- What the mod holds ----------------------------------------------------------------------------------------------

T.test("a reload does not lose the interiors that are held", function()
    world()
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 77)
    T.fake("INTERIOR::IS_INTERIOR_READY", "b", true)
    T.wait(1000)
    T.assert_called("INTERIOR::PIN_INTERIOR_IN_MEMORY", 1)
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 0)
    T.reload("open_access")
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 260, 30)
    T.wait(4000)
    T.assert_called("INTERIOR::UNPIN_INTERIOR", 1)
end)

T.test("a door that unlocked by itself gets the game's lock back, also after minutes and a reload", function()
    world({ settings = { realistic = false } })
    door_map({ door_no }, 600)
    T.wait(2000)
    T.assert_called(REQUEST)
    door_map({}, 600)
    T.wait(130000)
    T.assert_not_called(GIVE_BACK)
    T.storage_seed("open_access", { settings = { realistic = true } })
    T.reload("open_access")
    T.wait(1000)
    T.assert_called(GIVE_BACK, 1)
    T.assert_called("OBJECT::_RESET_DOOR_ACCESS_TYPE", 1)
end)

T.test("with Realistic doors on, the doors of the map are never asked for anything", function()
    world({ settings = { realistic = true } })
    door_map({ 0x9001, 0x9002, 0x9003 }, 600)
    T.wait(3000)
    T.assert_not_called(REQUEST)
    T.assert_not_called(GIVE_BACK)
    T.assert_not_called("OBJECT::_RESET_DOOR_ACCESS_TYPE")
end)

T.test("doors stop unlocking by themselves while the game is short of door records", function()
    world({ settings = { realistic = false } })
    door_map({ 0x9101, 0x9102 }, 250)
    T.wait(2000)
    T.assert_not_called(REQUEST)
    T.logged("door records are left")
    door_map({ 0x9101, 0x9102 }, 600)
    T.wait(6000)
    T.assert_called(REQUEST)
end)

T.test("the objects around you are never listed, with and without the door helper", function()
    for _, realistic in { true, false } do
        world({ settings = { realistic = realistic } })
        T.wait(8000)
        T.assert_not_called("ENTITY::_GET_ENTITIES_NEAR_POINT")
    end
end)

-- Settings, keys, log -----------------------------------------------------------------------------------------------

T.test("a damaged settings file is survived", function()
    world({ settings = { realistic = false, kick = "yes", weapons = 3 }, learned = { step = 2.5, etype = "x" },
        key_weapons = "CTRL+A+B", key_doors = 5, key_back = "CTRL+FOO", key_next = "SHIFT", pick_level = "hard", voids = { 1, { "x" } } })
    door_map({ door_no }, 600)
    T.wait(2000)
    T.assert_called(REQUEST)
    T.logged("setting kick is not true or false")
    T.logged("key_weapons = CTRL+A+B is not a key")
    T.logged("key_doors = 5 is not a key")
    T.logged("key_back = CTRL+FOO is not a key")
    T.logged("key_next = SHIFT is not a key")
    local data = T.storage_read("open_access")
    T.equal(data.key_weapons, "CTRL+SHIFT+W")
    T.equal(data.key_back, "CTRL+SHIFT+B")
    local off = T.log_count("weapons everywhere: OFF")
    chord("W")
    T.equal(T.log_count("weapons everywhere: OFF"), off + 1)
end)

T.test("keys can be changed and switched off", function()
    world({ settings = { weapons = true }, key_weapons = "F7", key_doors = "none", key_log = "", key_all = "ctrl + shift + F9" })
    T.wait(200)
    local off = T.log_count("weapons everywhere: OFF")
    local doors = T.log_count("doors: OFF")
    chord("W")
    chord("D")
    T.equal(T.log_count("weapons everywhere: OFF"), off)
    T.equal(T.log_count("doors: OFF"), doors)
    local around = T.log_count("around me: at")
    chord("L")
    T.equal(T.log_count("around me: at"), around)
    T.press("F7")
    T.wait(100)
    T.equal(T.log_count("weapons everywhere: OFF"), off + 1)
    local data = T.storage_read("open_access")
    T.equal(data.key_next, "CTRL+SHIFT+N") -- the file shows the ones that were missing
    T.equal(data.key_doors, "none") -- and keeps the ones that were set
    T.equal(data.key_log, "")
    local switched = T.log_count("doors: ON") + T.log_count("doors: OFF")
    chord("F9")
    T.truthy(T.log_count("doors: ON") + T.log_count("doors: OFF") > switched)
end)

T.test("the log is quiet: one ready line with the version", function()
    local ready = T.log_count("ready, version 12.9.1 (733 places, 1745 interiors")
    local all = T.log_count("open_access: ")
    world({ settings = {} })
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 78)
    T.fake("OBJECT::_IS_LOCKED_DOOR", "b", false)
    T.fake("WEAPON::_IS_WEAPON_SELECTION_DISABLED_FOR_PED", "b", true)
    door_map({ 0x9201 }, 600)
    T.wait(65000)
    T.equal(T.log_count("ready, version 12.9.1 (733 places, 1745 interiors"), ready + 1)
    T.equal(T.log_count("open_access: "), all + 1)
end)

T.test("the diagnostic log and Log what's around me", function()
    world({ settings = { diag = true } })
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -1858.7, -981, 4.9) -- Transport Security
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 79)
    T.wait(12000)
    T.logged("interior sets: Transport Security (0x65CC499B")
    T.logged("interior 79 next to you")
    chord("L")
    T.logged("around me: at -1858.7, -981.0, 4.9; interior here 79")
    T.logged(string.format("around me: you face door 0x%016X: locked=true", door_no))
end)
