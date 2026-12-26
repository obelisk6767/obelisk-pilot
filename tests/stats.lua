-- Model attribution is independent of Balatro's own saves and achievements.
local files = {}
local next_tick = 0
love = {
    timer = {
        getTime = function()
            next_tick = next_tick + 1
            return next_tick
        end,
    },
    filesystem = {
        getInfo = function(k) return files[k] end,
        read = function(k) return files[k] end,
        append = function(k, s)
            files[k] = (files[k] or '') .. s
            return true
        end,
    },
}
local function copy(t)
    if type(t) ~= 'table' then return t end
    local c = {}
    for k, v in pairs(t) do
        c[k] = copy(v)
    end
    return c
end
local calls = dofile('Pilot/game/execute.lua').calls
local actions = dofile('Pilot/game/actions.lua')
local S
local function boot(profile)
    G = {
        STAGES = { RUN = 1 },
        STAGE = 1,
        SETTINGS = { profile = profile or 1 },
        GAME = {},
        STATES = { GAME_OVER = 99 },
        STATE = 1,
        FUNCS = {},
        CONTROLLER = { dragging = {} },
        hand = { cards = {} },
        jokers = { cards = {} },
    }
    local function action() return true end
    for _, n in pairs(calls) do
        G.FUNCS[n] = action
    end
    G.FUNCS.sort_hand_suit = action
    G.FUNCS.sort_hand_value = action
    function G:start_run(args)
        self.STATE = 1
        self.GAME = args.savetext and args.savetext.GAME
            or {
                selected_back = { effect = { center = { key = args.deck or 'b_red' } } },
                stake = args.stake or 4,
                pseudorandom = { seed = 'REPEAT' },
                hands_played = 0,
                dollars = 4,
            }
    end
    function save_run()
        G.culled_table =
            { GAME = copy(G.GAME), STATE = G.STATE, cardAreas = { hand = { cards = { { sort_id = 5 } } } } }
    end
    local records = dofile('Pilot/game/records.lua')
    S = assert(loadfile('Pilot/game/stats.lua'))(records, calls, actions.use_blocked)
    S.install()
end
local function move(name) assert(S.execute(name or 'Alpha', G.FUNCS.select_blind)) end
local function finish(win)
    G.GAME.won = true -- Also set on a failed Ante 8 boss.
    G.GAME.win_notified = win
    if not win then G.STATE = 99 end
    S.update()
    S.update()
end
local function counts(win, loss, groups)
    local b = S.view()
    assert(b.win == win and b.loss == loss and #b.rows == groups)
end
boot()
G:start_run({})
assert(not S.execute('Another', function() return false end))
move()
G.FUNCS.discard_cards_from_highlighted(nil, true)
G.FUNCS.use_card({}, true)
G.FUNCS.use_card({}, nil, true)
assert(S.execute('Alpha', function()
    save_run()
    return true
end))
local saved = copy(G.culled_table)
assert(saved.GAME.pilot_run.moves == 2)
boot()
G:start_run({ savetext = copy(saved) })
move()
assert(G.GAME.pilot_run.moves == 3)
finish(true)
finish(false) -- Endless
counts(1, 0, 1)
boot()
G:start_run({ savetext = copy(saved) })
finish(false)
counts(1, 0, 1)
G:start_run({})
move()
finish(false)
counts(1, 1, 1)
G:start_run({ deck = 'b_blue' })
move()
finish(false)
G:start_run({ stake = 8 })
move()
finish(true)
G:start_run({})
move('Beta')
finish(true)
counts(3, 2, 4)
local rows = S.view().rows
assert(rows[2].model == 'Alpha' and rows[2].deck == 'b_red' and rows[2].stake == 4)
assert(rows[2].win == 1 and rows[2].loss == 1)
G:start_run({})
move()
save_run()
local mixed = copy(G.culled_table)
move('Beta')
finish(true)
counts(3, 2, 4)
boot()
G:start_run({ savetext = mixed })
finish(true)
counts(3, 2, 4)
for _, name in ipairs({
    'play_cards_from_highlighted',
    'discard_cards_from_highlighted',
    'skip_blind',
    'cash_out',
    'toggle_shop',
    'buy_from_shop',
    'use_card',
    'select_blind',
    'reroll_shop',
    'reroll_boss',
    'skip_booster',
    'sell_card',
    'sort_hand_suit',
    'sort_hand_value',
}) do
    G:start_run({})
    move()
    G.FUNCS[name]({})
    move()
    finish(false)
    assert(G.GAME.pilot_run.state == 'manual', name)
end
counts(3, 2, 4)
G:start_run({})
move()
local a, b = { area = G.hand }, { area = G.hand }
G.hand.cards = { a, b }
G.CONTROLLER.dragging.target = a
S.update()
G.hand.cards = { b, a }
G.CONTROLLER.dragging.target = nil
S.update()
assert(G.GAME.pilot_run.state == 'manual')
finish(false)
G:start_run({})
move()
save_run()
local changed = copy(G.culled_table)
changed.GAME.dollars = 3
G:start_run({ savetext = changed })
assert(not G.GAME.pilot_run)
move()
finish(true)
local old = copy(saved)
old.GAME.pilot_run = nil
G:start_run({ savetext = old })
move()
finish(false)
G:start_run({}) -- No moves
finish(false)
G:start_run({})
move()
G:start_run({}) -- Abandoned
counts(3, 2, 4)
boot(2)
counts(0, 0, 0)
G:start_run({})
move()
finish(true)
counts(1, 0, 1)
boot()
counts(3, 2, 4)

-- The saved model name is the identity, even for identical inference weights.
local ledger = '3/pilot-results.tsv'
local original = 'old-run\tu320k\tb_red\t4\twin\t5\tSEED\t1\n'
files[ledger] = original
boot(3)
assert(S.view().rows[1].model == 'u320k' and files[ledger] == original)
G:start_run({})
move('u320k')
save_run()
local previous = copy(G.culled_table)
boot(3)
G:start_run({ savetext = copy(previous) })
assert(G.GAME.pilot_run.model == 'u320k')
move('Obelisk 1.0')
assert(G.GAME.pilot_run.state == 'mixed')
finish(false)
counts(1, 0, 1)
boot(3)
G:start_run({ savetext = previous })
assert(G.GAME.pilot_run.state == 'mixed')
G:start_run({})
move('Obelisk 1.0')
finish(false)
counts(1, 1, 2)
boot(3)
counts(1, 1, 2)
local groups = S.view().groups
local first, second = groups['u320k\tb_red\t4'], groups['Obelisk 1.0\tb_red\t4']
assert(first.win == 1 and first.loss == 0 and second.win == 0 and second.loss == 1)
G:start_run({})
move('Obelisk 1.1')
finish(true)
boot(3)
counts(2, 1, 3)
assert(S.view().groups['Obelisk 1.1\tb_red\t4'].win == 1)
assert(files[ledger]:sub(1, #original) == original)

-- The filesystem can report an error after the row was actually written.
local append, read = love.filesystem.append, love.filesystem.read
boot(4)
G:start_run({})
move()
love.filesystem.append = function(path, line)
    append(path, line)
    return false, 'simulated late failure'
end
finish(true)
local path = '4/pilot-results.tsv'
local written = files[path]
assert(G.GAME.pilot_run.state == 'pending' and S.unsaved())
love.filesystem.append = append
love.filesystem.read = function() return nil, 'simulated read failure' end
S.update(2)
assert(files[path] == written and S.view().error)
love.filesystem.read = read
G.SETTINGS.profile = 2
assert(S.unsaved())
S.update(6)
assert(not S.unsaved())
G.SETTINGS.profile = 4
assert(files[path] == written and G.GAME.pilot_run.state == 'win' and not S.view().error)
counts(1, 0, 1)

-- A torn row must not consume the next result or mask a manual exclusion.
G:start_run({})
move()
save_run()
local before_manual = copy(G.culled_table)
love.filesystem.append = function(k, line)
    append(k, line:sub(1, 6))
    return false, 'simulated short write'
end
G.FUNCS.sort_hand_suit()
love.filesystem.append = append
G:start_run({})
S.update(2)
move()
finish(false)
boot(4)
G:start_run({ savetext = before_manual })
assert(G.GAME.pilot_run.state == 'manual')
counts(1, 1, 1)

-- Tag rewards run after the model's skip returns, outside S.execute.
boot(5)
for _, kind in ipairs({ 'pack', 'boss' }) do
    G:start_run({})
    assert(S.execute('Alpha', G.FUNCS.skip_blind))
    if kind == 'pack' then
        G.FUNCS.use_card({ config = { ref_table = { from_tag = true } } })
    else
        G.from_boss_tag = true
        G.FUNCS.reroll_boss()
        G.from_boss_tag = nil
    end
    assert(G.GAME.pilot_run.state == 'active' and G.GAME.pilot_run.moves == 1)
    move()
    finish(true)
end
counts(2, 0, 1)
G:start_run({})
move()
G.FUNCS.use_card({ config = { ref_table = {} } })
finish(true)
assert(G.GAME.pilot_run.state == 'manual')
counts(2, 0, 1)

-- Ankh's Use button stays enabled at capacity. The game warns and permits a retry.
boot(6)
G:start_run({})
move()
G.jokers = { cards = { {}, {}, {}, {}, {} }, config = { card_limit = 5 } }
local ankh = { ability = { name = 'Ankh' }, config = { center = { key = 'c_ankh' } } }
local button = { config = { ref_table = ankh } }
assert(G.FUNCS.use_card(button)) -- Still dispatch the native callback.
assert(G.GAME.pilot_run.state == 'active' and not files['6/pilot-results.tsv'])
table.remove(G.jokers.cards)
assert(G.FUNCS.use_card(button))
assert(G.GAME.pilot_run.state == 'manual')
finish(true)
counts(0, 0, 0)

-- A transient read error must not hide a manual exclusion after Continue or reopening Stats.
boot(7)
G:start_run({})
move()
save_run()
local tracked = copy(G.culled_table)
G.FUNCS.sort_hand_value()
local reads = 0
local function fail_read()
    reads = reads + 1
    return nil, 'simulated read failure'
end
boot(7)
love.filesystem.read = fail_read
G:start_run({ savetext = copy(tracked) })
assert(S.view().error and S.view().error and reads == 1)
love.filesystem.read = read
local recovered, run = S.view(true)
assert(not recovered.error and run.state == 'manual')
finish(true)
counts(0, 0, 0)
boot(7)
love.filesystem.read = fail_read
assert(S.view().error and reads == 2)
love.filesystem.read = read
G:start_run({ savetext = copy(tracked) })
assert(not S.view().error and G.GAME.pilot_run.state == 'manual')
print(
    'Stats passed for wins, final boss losses, endless, resumes, duplicate saves, manual and mixed play, profiles and groups.'
)
