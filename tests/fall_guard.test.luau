local T = require("vise_test")

local HIGHEST = "PATH::GET_APPROX_HEIGHT_FOR_POINT"
local LOWEST = "PATH::GET_APPROX_FLOOR_FOR_POINT"
local GROUND = "MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD"
local IN_AIR = "ENTITY::IS_ENTITY_IN_AIR"
local INTERIOR = "INTERIOR::GET_INTERIOR_AT_COORDS"
local IN_VEHICLE = "PED::IS_PED_IN_ANY_VEHICLE"
local PUT = "ENTITY::SET_ENTITY_COORDS_NO_OFFSET"
local PUT_SIG = "h,v3,b,b,b,f32"
local FELL = "fall guard: you fell"

local function at(x: number, y: number, z: number, vz: number, in_air: boolean, ms: number)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", x, y, z)
    T.fake("ENTITY::GET_ENTITY_VELOCITY", "v3", 0, 0, vz)
    T.fake(IN_AIR, "b", in_air)
    T.wait(ms)
end

-- Falls freely from z for `seconds`, or until the mod has moved you.
local function fall(x: number, y: number, z: number, seconds: number)
    local t = 0.0
    while t < seconds and T.call_count(PUT) == 0 do
        t += 0.1
        at(x, y, z - 4.9 * t * t, -9.8 * t, true, 100)
    end
end

local function vehicle(inside: boolean)
    T.fake(IN_VEHICLE, "b", inside)
    T.fake("PED::IS_PED_ON_FOOT", "b", not inside)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 7)
end

-- The house of 21 Dec: you stand at its garage door (882 2391), interior 572929 is behind it, and the map square runs
-- from -5.8 to 33.0 (the game's height map, read on 22 Dec).
local function world(saved: { [string]: any }?)
    T.reset()
    if saved ~= nil then
        T.storage_seed("open_access", saved)
    end
    T.reload("open_access")
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake(HIGHEST, "f32", 33.0)
    T.fake(LOWEST, "f32", -5.8)
    T.fake(GROUND, "b", true)
    T.fake(INTERIOR, "i32", 572929)
    vehicle(false)
    at(882, 2391, 4.6, 0, false, 3000)
end

-- What must be left alone ------------------------------------------------------------------------------------------

-- Positions, speeds and map heights of the play log of 22 Dec. An interior's box is there too (497409 in that log).
local function stunt_jump()
    at(1801.9, 665.9, 33.8, 0, false, 1500)
    at(1801.1, 661.4, 35.7, 0.5, true, 1200)
    T.fake(HIGHEST, "f32", 21.9)
    T.fake(LOWEST, "f32", -0.2)
    at(1795.9, 630.2, 24.8, -12.9, true, 700)
    T.fake(HIGHEST, "f32", 24.7)
    at(1794.2, 620.1, 18.4, -15.5, true, 700)
    at(1790.0, 600.0, 8.0, -18.0, true, 600)
    at(1788.0, 595.0, 7.2, 0, false, 1000)
end

T.test("the stunt jump of 22 Dec is left alone", function()
    world()
    local falls = T.log_count(FELL)
    vehicle(true)
    stunt_jump()
    T.assert_not_called(PUT)
    T.equal(T.log_count(FELL), falls)
end)

T.test("the same way down on foot is left alone", function()
    world()
    stunt_jump()
    T.assert_not_called(PUT)
end)

T.test("a vehicle is never moved, also when it falls through the map", function()
    world()
    vehicle(true)
    at(882, 2391, 4.6, 0, false, 2000)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 4.6, 5)
    T.assert_not_called(PUT)
end)

T.test("thrown off a vehicle in the air, you are not moved", function()
    world()
    vehicle(true)
    at(882, 2391, 4.6, 0, false, 1000)
    vehicle(false)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 4.6, 5)
    T.assert_not_called(PUT)
end)

T.test("a fall that began in the open is left alone", function()
    world()
    T.fake(INTERIOR, "i32", 0)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 4.6, 5)
    T.assert_not_called(PUT)
end)

T.test("a fall that began long after you last stood is left alone", function()
    world()
    at(882, 2391, 60, 0, true, 5000)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 60, 6)
    T.assert_not_called(PUT)
end)

T.test("a fall with ground under it is left alone, however deep", function()
    world()
    fall(882, 2393, 4.6, 5)
    T.assert_not_called(PUT)
end)

T.test("a fall above the lowest ground is left alone, also with nothing loaded below", function()
    world()
    at(882, 2391, 60, 0, false, 2000)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 60, 3)
    T.assert_not_called(PUT)
end)

T.test("never having stood on ground, you are not moved", function()
    T.reset()
    T.reload("open_access")
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake(LOWEST, "f32", -5.8)
    T.fake(INTERIOR, "i32", 572929)
    at(882, 2391, 4.6, 0, true, 2000)
    fall(882, 2393, 4.6, 5)
    T.assert_not_called(PUT)
end)

-- What it is for ---------------------------------------------------------------------------------------------------

T.test("through the door of 21 Dec into nothing: back to where you stood", function()
    world()
    local falls = T.log_count(FELL)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 4.6, 5)
    T.equal(T.log_count(FELL), falls + 1)
    local calls = T.calls(PUT, PUT_SIG)
    T.equal(#calls, 1)
    T.near(calls[1][2].x, 882)
    T.near(calls[1][2].y, 2391)
    T.near(calls[1][2].z, 4.6)
end)

T.test("a hop through the door: back to where you stood, not to the top of the hop", function()
    world()
    at(882, 2392, 6.0, 0, true, 700)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 6.0, 5)
    local calls = T.calls(PUT, PUT_SIG)
    T.equal(#calls, 1)
    T.near(calls[1][2].y, 2391)
    T.near(calls[1][2].z, 4.6)
end)

-- The list of spots ------------------------------------------------------------------------------------------------

T.test("the old list, which held jumps, is logged and removed; the new one keeps real falls", function()
    world({ voids = { { 1801.6, 656.5, 35.7, 0 }, { 1802.6, 662.6, 35.7, 0 }, { "x" }, 1 } })
    T.logged("spot 1801.6 656.5 35.7 taken off the list")
    T.logged("spot 1802.6 662.6 35.7 taken off the list")
    T.equal(T.storage_read("open_access").voids, nil)
    T.fake(GROUND, "b", false)
    fall(882, 2393, 4.6, 5)
    local kept = T.storage_read("open_access").map_falls
    T.equal(#kept, 1)
    T.near(kept[1][1], 882)
    T.equal(kept[1][4], 572929)
end)
