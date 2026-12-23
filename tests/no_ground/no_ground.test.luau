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
end

local function shoot()
    T.fake("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", "b", true)
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", 2, "u64,u64", 9, 0)
    T.fake("PED::IS_PED_SHOOTING", "b", true)
    T.wait(1000)
end

local REQUEST = "OBJECT::_REQUEST_SET_DOOR_FLAGS"

-- Run with a natives list that lacks the ground native (tests/run.py): the call fails.
T.test("a door whose floor cannot be asked for stays shut, to a shot and to BREAK IN", function()
    world()
    T.wait(1500)
    T.assert_not_called("PLAYER::_REGISTER_STANDALONE_INTERACTION")
    shoot()
    T.assert_not_called(REQUEST)
    T.logged("the game does not say where floors are")
end)

T.test("the fall guard moves nobody when it cannot ask what is below", function()
    world()
    T.fake("PATH::GET_APPROX_FLOOR_FOR_POINT", "f32", 30)
    T.fake("INTERIOR::GET_INTERIOR_AT_COORDS", "i32", 5)
    T.wait(3000)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 200, -50)
    T.fake("ENTITY::GET_ENTITY_VELOCITY", "v3", 0, 0, -9)
    T.wait(3000)
    T.assert_not_called("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")
end)
