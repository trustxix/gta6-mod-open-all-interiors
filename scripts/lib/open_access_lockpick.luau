--!strict
-- Open All Interiors: a lockpick mini-game of the mod's own. The game's own one (player_action_pick_lock) cannot be
-- started from a script as far as its code shows.
--
-- A pin tumbler lock: a marker sweeps across a track, a press while it is over the window sets the pin, a miss drops
-- the last set pin. Nothing is lost, there is no alarm, and you can try again as often as you like. The mini-game
-- only reads the game, draws with VISE's UI kit (the game's look, no mouse capture) and, while it is open, switches
-- the action buttons off for that tick (nothing stays off when it ends or the script stops). It makes no door call:
-- `done(true)` is the whole result.
--
-- Input: the menu actions VISE's UI kit reads (ui_kit_game.luau, traced there): accept and back in the game-menu,
-- script-pad and frontend families, through PAD::IS_CONTROL_PRESSED, since which family stays mapped outside the
-- game's own menus is not known from code; and Enter / Backspace and pad A / B as the kit does. The buttons switched
-- off are the on-foot actions of the kit's list (never one it reads): you can still walk away. While the game is paused
-- the mini-game stands still and its card is gone. Not verified in game.
--
-- DISABLE_CONTROL_ACTION(pad, action, related) (0x4bc94f0 -> 0x4bed290 -> 0x198c8a0 -> 0x198c900) switches the action off
-- whatever `related` is; with it true, every action in that action's list of related ones goes off as well (0x14f3780).
-- It stays false: which actions are related is game data, and the accept and back read here must keep working.

local ok_ui, UI = pcall(require, "ui_kit") -- hooks its overlay callback, so it is required while the script loads

local ACCEPT = { 0x43DBF61F, 0x37933367, 0xC7B5340A } -- INPUT_GAME_MENU_ACCEPT, SCRIPT_PAD, INPUT_FRONTEND_ACCEPT
local BACK = { 0x308588E6, 0x22A3B800, 0x156F7119 } -- INPUT_GAME_MENU_CANCEL, SCRIPT_PAD, INPUT_FRONTEND_CANCEL
local BLOCK = {
    0x4CF871D0, 0x972F8D1E, 0xAC4BD4F1, -- phone, character wheel, wheel menu
    0x07CE1E61, 0xF84FA74F, 0xB2F377E8, 0xE30CD707, -- attack, aim, melee, reload
    0xD9D0E1C0, 0x8FFC75D6, 0xDE794E3E, 0xDB096B85, 0x06052D11, -- jump, sprint, cover, duck, dive
    0xCEFD9220, 0x7DCA9C75, 0xB73BCA77, 0xF19BE385, 0xF6BB7378, 0x424BD2D2, -- enter, talk, context, interact
    0x9469BE68, 0xCEE12B50, 0xD0842EDF, 0xF78D7337, 0xF8982F00, -- draw weapon, special, weapons, lock-on
}

-- pins, window width (of the track), seconds for one sweep across
local LEVELS = {
    { name = "Easy", pins = 3, width = 0.24, sweep = 1.6 },
    { name = "Normal", pins = 4, width = 0.17, sweep = 1.35 },
    { name = "Hard", pins = 5, width = 0.13, sweep = 1.15 },
}
local NARROW = 0.07 -- each pin's window is this much narrower than the first, per pin already set
local PAUSED = 0x6 -- MISC::_GET_PAUSE_STATE_FLAGS (0x3eb0870): 2 = the user's pause, 4 = the pause menu's
local AFTER_PRESS = 0.35 -- seconds before another press counts
local LEAVE_M = 2.0

local BOX = { 32, 32, 44, 0.85 }
local PINK = { 253, 138, 180, 1 }
local WINDOW = { 253, 138, 180, 0.5 }
local PALE = { 255, 255, 255, 0.22 }
local WHITE = { 255, 255, 255, 1 }

local Pick = {}

export type Deps = {
    call: (name: string, sig: string, ...any) -> (boolean, ...any),
    log: (string) -> (),
    detail: (string) -> (), -- lines for a bug report
    done: (won: boolean, why: string) -> (),
    random: (() -> number)?,
}

type Game = {
    level: number,
    ped: string,
    set: number, -- pins set
    from: number, -- the window of the next pin
    width: number,
    time: number,
    ready: number, -- presses count from this time
    accept: boolean, -- held at the last tick
    back: boolean,
    x: number,
    y: number,
    z: number,
    health: number,
    wanted: number,
    message: string,
}

function Pick.level_name(level: number): string
    return (LEVELS[level] or LEVELS[2]).name
end

function Pick.levels(): number
    return #LEVELS
end

-- True while the game is paused: its clock stands still, but scripts go on (VISE docs, world-time-density).
function Pick.paused(call: (name: string, sig: string, ...any) -> (boolean, ...any)): boolean
    local ok, flags = call("MISC::_GET_PAUSE_STATE_FLAGS", "->i32")
    return ok and type(flags) == "number" and bit32.band(flags, PAUSED) ~= 0
end

function Pick.new(deps: Deps)
    local random = deps.random or math.random
    local game: Game? = nil
    local hud: any = nil

    local self = {}

    local function marker(g: Game): number
        local x = (g.time / LEVELS[g.level].sweep) % 2
        return if x <= 1 then x else 2 - x
    end

    local function next_window(g: Game)
        g.width = LEVELS[g.level].width * (1 - NARROW * g.set)
        g.from = 0.05 + random() * (0.9 - g.width)
        deps.detail(string.format("lockpick: pin %d of %d, window %.2f to %.2f", g.set + 1, LEVELS[g.level].pins, g.from,
            g.from + g.width))
    end

    local function draw()
        local g = game
        if g == nil then
            return
        end
        local kit = UI :: any
        local w, h = 620, 196
        local x, y = kit.anchor("bottom", w, h, 110)
        kit.draw.rect(x, y, w, h, BOX)
        kit.draw.rect(x, y, 6, h, PINK)
        kit.text("PICK THE LOCK", x + 28, y + 18, {})
        local pins = LEVELS[g.level].pins
        for i = 1, pins do
            kit.draw.rect(x + w - 28 - (pins - i + 1) * 34, y + 18, 22, 30, if i <= g.set then PINK else PALE)
        end
        local tx, tw, ty = x + 28, w - 56, y + 74
        kit.draw.rect(tx, ty, tw, 26, PALE)
        kit.draw.rect(tx + tw * g.from, ty, tw * g.width, 26, WINDOW)
        kit.draw.rect(tx + tw * marker(g) - 3, ty - 6, 6, 38, WHITE)
        kit.text(g.message, x + 28, y + 118, {})
        kit.text("Enter / A: set the pin     Backspace / B: stop", x + 28, y + 154, {})
    end

    local function frame(dt: number): boolean
        local ok, err = pcall((UI :: any).tick, dt)
        if not ok then
            deps.log("lockpick: the card cannot be drawn: " .. tostring(err))
        end
        return ok
    end

    local function held(actions: { number }, key: string, button: string): boolean
        for _, hash in actions do
            local ok, down = deps.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, hash)
            if ok and down == true then
                return true
            end
        end
        local input = (vise :: any).input
        if input == nil then
            return false
        end
        local okK, k = pcall(input.is_down, key)
        local okP, p = pcall(input.pad_is_down, button)
        return (okK and k == true) or (okP and p == true)
    end

    local function number_of(name: string, sig: string, ...: any): number
        local ok, v = deps.call(name, sig, ...)
        return if ok and type(v) == "number" then v else 0
    end

    local function yes(name: string, sig: string, ...: any): boolean
        local ok, v = deps.call(name, sig, ...)
        return ok and v == true
    end

    -- Why the game cannot go on, or nil.
    local function trouble(g: Game): string?
        if yes("PED::IS_PED_DEAD_OR_DYING", "h,b->b", g.ped, true) then
            return "you are down"
        elseif not yes("PED::IS_PED_ON_FOOT", "h->b", g.ped) then
            return "you are not on foot"
        elseif number_of("ENTITY::GET_ENTITY_HEALTH", "h->i32", g.ped) < g.health then
            return "you were hurt"
        elseif number_of("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", g.ped) > g.wanted then
            return "the police are after you"
        elseif yes("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") then
            return "a cutscene started"
        elseif yes("CAMERA::IS_SCREEN_FADED_OUT", "->b") then
            return "the screen faded out"
        end
        local ok, x, y, z = deps.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", g.ped, false)
        if ok and type(x) == "number" and (x - g.x) ^ 2 + (y - g.y) ^ 2 + (z - g.z) ^ 2 > LEAVE_M * LEAVE_M then
            return "you walked away"
        end
        return nil
    end

    function self.available(): boolean
        return ok_ui
    end

    function self.active(): boolean
        return game ~= nil
    end

    local function hide()
        if hud ~= nil then
            hud:remove()
            hud = nil
            frame(0) -- one frame without it, or the overlay keeps showing the last one
        end
    end

    -- Ends the game and takes the card away. `done` is not called: the caller ends it.
    function self.stop(why: string)
        if game == nil then
            return
        end
        game = nil
        deps.log("lockpick: stopped (" .. why .. ")")
        hide()
    end

    local function finish(won: boolean, why: string)
        self.stop(why)
        deps.done(won, why)
    end

    function self.start(ped: string, level: number): boolean
        if not ok_ui or game ~= nil then
            return false
        end
        local ok, x, y, z = deps.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
        if not ok or type(x) ~= "number" then
            return false
        end
        local g: Game = {
            level = math.clamp(math.floor(level), 1, #LEVELS), ped = ped, set = 0, from = 0, width = 0, time = 0,
            ready = AFTER_PRESS, accept = true, back = true, x = x, y = y, z = z,
            health = number_of("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped),
            wanted = number_of("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped),
            message = "Press while the marker is over the pink window.",
        }
        game = g
        next_window(g)
        return true
    end

    function self.tick(dt: number)
        local g = game
        if g == nil then
            return
        end
        if Pick.paused(deps.call) then
            hide()
            g.accept, g.back = true, true -- a button held as the game goes on is no press
            return
        end
        local why = trouble(g)
        if why ~= nil then
            finish(false, why)
            return
        end
        if hud == nil then
            hud = (UI :: any).hud(draw)
        end
        g.time += dt
        for _, hash in BLOCK do
            deps.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, hash, false)
        end
        local back = held(BACK, "BACK", "B")
        local accept = held(ACCEPT, "RETURN", "A")
        local leave, press = back and not g.back, accept and not g.accept
        g.back, g.accept = back, accept
        if leave then
            finish(false, "you stopped")
            return
        end
        if press and g.time >= g.ready then
            g.ready = g.time + AFTER_PRESS
            local at = marker(g)
            if at >= g.from and at <= g.from + g.width then
                g.set += 1
                g.message = "Click."
                deps.detail(string.format("lockpick: pin set (%d of %d)", g.set, LEVELS[g.level].pins))
                if g.set >= LEVELS[g.level].pins then
                    finish(true, "the lock is open")
                    return
                end
            else
                g.set = math.max(0, g.set - 1)
                g.message = "The pick slipped."
                deps.detail(string.format("lockpick: missed at %.2f, %d pins set", at, g.set))
            end
            next_window(g)
        end
        if not frame(dt) then
            finish(false, "the card cannot be drawn")
        end
    end

    return self
end

return Pick
