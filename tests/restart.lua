-- Test the actual controller, HUD, run ledger and delayed native callbacks.
local function load(name, ...) return assert(loadfile('Pilot/' .. name .. '.lua'))(...) end
local files, focused = {}, true
love = {
    window = { hasFocus = function() return focused end },
    graphics = {},
    timer = { getTime = function() return 1 end },
    filesystem = {
        getInfo = function(name) return files[name] end,
        read = function(name) return files[name] end,
        append = function(name, text)
            files[name] = (files[name] or '') .. text
            return true
        end,
    },
}
G = {
    STAGES = { RUN = 1 },
    STAGE = 1,
    STATES = { GAME_OVER = 8 },
    STATE = 1,
    SETTINGS = { profile = 1, paused = true },
    FUNCS = {},
    CONTROLLER = {},
    start_run = function(self, args) self.GAME = args.game end,
}
local expected, calls = 'loss', 0
local config = { key = 'g', model = 1 }
local c = load('controller', load, function() end, config, load('models/profiles'))
c.install()
local saves = 0
local settings = load('settings')
function settings.save() saves = saves + 1 end
local hud = load('hud', c, {}, settings, load)
local function frames(n)
    for i = 1, n do
        c.update(0.05)
    end
end
local queued
local function newgame(seed)
    local args = queued or {}
    queued = nil
    args.game = {
        selected_back = { name = 'Blue Deck', effect = { center = { key = 'b_blue' } } },
        viewed_back = { name = 'Red Deck' },
        stake = 4,
        pseudorandom = { seed = seed },
    }
    G:start_run(args)
    c.stats.execute(c.profile.name, function() return true end)
    G.OVERLAY_MENU = nil
    G.STATE = 1
    frames(1)
end
local function popup(id, action)
    local button = { config = { id = id, button = action or 'notify_then_setup_run' } }
    return { get_UIE_by_ID = function(_, key) return key == id and button end }
end
G.FUNCS.exit_overlay_menu = function()
    assert(c.stats.view().done[G.GAME.pilot_run.id] == expected)
    G.OVERLAY_MENU = nil
end
G.FUNCS.start_run = function(button, args)
    assert(not G.OVERLAY_MENU and button.config.id == 'restart_button')
    assert(args.stake == 4 and args.challenge == G.GAME.challenge_tab and not args.seed and not args.savetext)
    calls = calls + 1
    queued = args
end
newgame('ONE')
G.OVERLAY_MENU = popup('from_game_over')
G.STATE = 8
G.GAME.won = true
c.set_mode('Auto')
frames(80)
assert(not c.countdown and calls == 0)
hud.key('f8')
hud.key('n')
hud.key('m')
hud.key('f8')
assert(config.restart and saves == 1 and c.mode == 'Hint')
frames(80)
assert(not c.countdown and calls == 0)
c.set_mode('Auto')
frames(20)
assert(c.countdown)
local left = c.countdown.left
focused = false
frames(100)
focused = true
hud.key('f8')
frames(100)
hud.key('f8')
assert(calls == 0 and c.countdown.left == left)
hud.key('f7')
frames(100)
assert(c.mode == 'Hint' and not c.countdown and calls == 0)
c.set_mode('Auto')
frames(20)
G.OVERLAY_MENU = popup('unrelated')
frames(100)
assert(not c.countdown and calls == 0)
-- An unlocked Challenges tab reuses the loss dialog's ID on a different button.
G.OVERLAY_MENU = popup('from_game_over', 'challenge_list')
frames(100)
assert(not c.countdown and calls == 0)
G.OVERLAY_MENU = popup('from_game_over')
frames(70)
assert(calls == 1 and c.mode == 'Auto')
G.OVERLAY_MENU = popup('from_game_over')
frames(100)
assert(calls == 1 and c.stats.view().loss == 1)
newgame('TWO')
assert(c.mode == 'Auto' and not c.restarting)
G.GAME.win_notified = true
expected = 'win'
G.OVERLAY_MENU = popup('pause')
frames(100)
assert(calls == 1 and c.stats.view().win == 1)
G.OVERLAY_MENU = popup('from_game_won')
frames(10)
G.screenwipe = true
frames(100)
assert(calls == 1 and not c.countdown)
G.screenwipe = nil
G.GAME.challenge = 'challenge1'
frames(80)
assert(calls == 1)
G.GAME.challenge_tab = { id = 'challenge1' }
frames(70)
assert(calls == 2 and c.stats.view().win == 1 and c.stats.view().loss == 1)
assert(select(2, files['1/pilot-results.tsv']:gsub('\n', '')) == 3)
newgame('THREE')
expected = 'loss'
G.STATE = 8
G.OVERLAY_MENU = popup('from_game_over')
hud.key('f8')
hud.key('b')
assert(config.restart and config.background and saves == 2)
focused = false
frames(80)
assert(calls == 2 and c.countdown.left == 3)
focused = true
hud.key('f8')
focused = false
frames(80)
assert(calls == 3 and c.stats.view().loss == 2)
frames(80)
assert(calls == 3)

-- A transient failure must hold the restart until the result is on disk.
local append, attempts = love.filesystem.append, 0
love.filesystem.append = function(path, line)
    attempts = attempts + 1
    if attempts == 1 then return false, 'simulated disk error' end
    return append(path, line)
end
expected = 'win'
for i = 1, 3 do
    newgame('WIN' .. i)
    G.GAME.win_notified = true
    G.OVERLAY_MENU = popup('from_game_won')
    if i == 1 then
        frames(10)
        assert(G.GAME.pilot_run.state == 'pending' and c.stats.view().error)
        assert(c.countdown.waiting and c.countdown.left == 3 and attempts == 1)
    end
    frames(100)
    assert(calls == 3 + i and c.stats.view().win == 1 + i and not c.stats.view().error)
end
assert(attempts == 4)

-- A persistent error must not hammer the disk or advance to another run.
attempts = 0
love.filesystem.append = function()
    attempts = attempts + 1
    return false, 'simulated full disk'
end
newgame('FULL')
expected = 'loss'
G.STATE = 8
G.OVERLAY_MENU = popup('from_game_over')
frames(200)
assert(calls == 6 and c.countdown.waiting and c.countdown.left == 3)
assert(attempts > 1 and attempts < 10 and c.stats.view().loss == 2)
love.filesystem.append = append
frames(200)
assert(calls == 7 and c.stats.view().loss == 3)
-- A manual restart with the same options cannot consume Pilot's request.
assert(queued and c.restarting)
queued = { stake = queued.stake }
newgame('MANUAL')
assert(c.mode == 'Hint' and not c.restarting)
c.set_mode('Auto')
G.STATE = 8
G.OVERLAY_MENU = popup('from_game_over')
frames(80)
assert(calls == 8 and queued)
G.SETTINGS.profile = 2
newgame('DIFFERENT-PROFILE')
assert(c.mode == 'Hint' and not c.restarting)
print('Restart passed for results, ledger order, Hint, focus, background play, menus and challenge settings.')
