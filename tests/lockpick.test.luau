local T = require("vise_test")

-- The mini-game module on its own: its deps are injected, so the window is known.
local Pick = require("open_access_lockpick")

local world: { [string]: any } = {}
local down: { [number]: boolean } = {}
local ACCEPT, BACK = 0x43DBF61F, 0x308588E6
local results: { { won: boolean, why: string } } = {}
local natives: { [string]: number } = {}
local related: { any } = {} -- the last argument of each DISABLE_CONTROL_ACTION

local function new_game()
    world = { dead = false, foot = true, health = 200, wanted = 0, cutscene = false, faded = false, x = 0, pause = 0 }
    down, results, natives, related = {}, {}, {}, {}
    local game = Pick.new({
        call = function(name: string, _sig: string, ...: any)
            natives[name] = (natives[name] or 0) + 1
            if name == "PAD::IS_CONTROL_PRESSED" then
                local _, hash = ...
                return true, down[hash] == true
            elseif name == "PED::IS_PED_DEAD_OR_DYING" then
                return true, world.dead
            elseif name == "PED::IS_PED_ON_FOOT" then
                return true, world.foot
            elseif name == "ENTITY::GET_ENTITY_HEALTH" then
                return true, world.health
            elseif name == "PLAYER::GET_PLAYER_WANTED_LEVEL" then
                return true, world.wanted
            elseif name == "ANIMSCENE::_IS_CUTSCENE_PLAYING" then
                return true, world.cutscene
            elseif name == "CAMERA::IS_SCREEN_FADED_OUT" then
                return true, world.faded
            elseif name == "MISC::_GET_PAUSE_STATE_FLAGS" then
                return true, world.pause
            elseif name == "PAD::DISABLE_CONTROL_ACTION" then
                table.insert(related, (select(3, ...)))
            elseif name == "ENTITY::GET_ENTITY_COORDS" then
                return true, world.x, 0, 0
            end
            return true
        end,
        log = function(m: string) vise.log(m) end,
        detail = function(m: string) vise.log(m) end,
        done = function(won: boolean, why: string) table.insert(results, { won = won, why = why }) end,
        random = function() return 0.5 end,
    })
    T.truthy(game.start("ped", 1))
    return game
end

local DT = 0.05
local function run(game: any, ticks: number)
    for _ = 1, ticks do
        game.tick(DT)
        T.wait(10) -- drawing a frame counts against one tick's budget
    end
end
local function tap(game: any, hash: number)
    down[hash] = true
    game.tick(DT)
    down[hash] = false
end

T.test("a press in the window sets a pin, three open the lock", function()
    local game = new_game()
    run(game, 15)
    tap(game, ACCEPT) -- t = 0.8, the middle
    T.logged("pin set (1 of 3)")
    run(game, 31)
    tap(game, ACCEPT) -- t = 2.4
    run(game, 31)
    tap(game, ACCEPT) -- t = 4.0
    T.equal(#results, 1)
    T.truthy(results[1].won)
    T.truthy(not game.active())
    T.truthy(#related > 0)
    for _, v in related do
        T.equal(v, false) -- true switches off related actions too, which may be the ones read here
    end
end)

T.test("a miss drops the last pin and the game goes on", function()
    local game = new_game()
    run(game, 15)
    tap(game, ACCEPT)
    run(game, 15)
    tap(game, ACCEPT) -- t = 1.6, the far end
    T.logged("missed at 1.00, 0 pins set")
    T.equal(#results, 0)
    T.truthy(game.active())
    game.stop("test")
end)

T.test("a button held as the game starts is no press", function()
    local game = new_game()
    down[ACCEPT], down[BACK] = true, true
    local set = T.log_count("lockpick: pin set")
    run(game, 40)
    T.equal(#results, 0)
    T.equal(T.log_count("lockpick: pin set"), set)
    game.stop("test")
end)

T.test("back, Backspace and pad B leave", function()
    local game = new_game()
    run(game, 2)
    tap(game, BACK)
    T.equal(results[1].why, "you stopped")
    T.truthy(not results[1].won)
    game = new_game()
    run(game, 2)
    T.hold("BACKSPACE")
    run(game, 1)
    T.equal(#results, 1)
    T.release("BACKSPACE")
    game = new_game()
    run(game, 2)
    T.pad_hold("B")
    run(game, 1)
    T.equal(#results, 1)
    T.pad_release("B")
end)

T.test("walking away, damage, death, vehicle, wanted, cutscene and fade stop it", function()
    for key, value in { x = 2.5, health = 150, dead = true, foot = false, wanted = 1, cutscene = true, faded = true } :: { [string]: any } do
        local game = new_game()
        run(game, 2)
        world[key] = value
        run(game, 1)
        T.truthy(not game.active())
        T.equal(#results, 1)
        T.truthy(not results[1].won)
    end
end)

T.test("a step to the side does not stop it", function()
    local game = new_game()
    world.x = 1.5
    run(game, 5)
    T.truthy(game.active())
    game.stop("test")
    T.equal(#results, 0)
end)

T.test("the pause menu holds the mini-game and its buttons are no presses", function()
    local game = new_game()
    run(game, 15)
    tap(game, ACCEPT) -- one pin, t = 0.8
    local set, missed = T.log_count("lockpick: pin set"), T.log_count("lockpick: missed")
    local blocked = #related
    for _, flags in { 2, 4, 6 } do
        world.pause = flags
        run(game, 10)
        tap(game, ACCEPT)
        tap(game, BACK)
    end
    T.equal(#related, blocked) -- the pause menu keeps its buttons
    down[ACCEPT] = true -- the button that closes the pause menu
    game.tick(DT)
    world.pause = 0
    run(game, 10)
    down[ACCEPT] = false
    T.truthy(game.active())
    T.equal(#results, 0)
    T.equal(T.log_count("lockpick: pin set"), set)
    T.equal(T.log_count("lockpick: missed"), missed)
    run(game, 21)
    tap(game, ACCEPT) -- t = 2.4 of the mini-game's own time: the middle again
    T.equal(T.log_count("lockpick: pin set"), set + 1)
    game.stop("test")
end)
