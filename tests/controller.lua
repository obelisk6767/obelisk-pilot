-- Exercise the asynchronous guardrails without relying on frame timing or a GPU.
local function source(name, ...) return assert(loadfile('Pilot/' .. name .. '.lua'))(...) end
local active, focused = true, true
local card = {}
local exec_count = 0
local actions = source('game/actions')
local fake = {
    ['game/restart'] = source('game/restart'),
    ['game/history'] = source('game/history'),
    ['game/records'] = source('game/records'),
    ['game/stats'] = source(
        'game/stats',
        source('game/records'),
        source('game/execute').calls,
        actions.use_blocked
    ),
    ['game/actions'] = {
        watch_purchases = actions.watch_purchases,
        ready = function() return active end,
        capture = function()
            if not active then return end
            return {
                phase = 'hand',
                hand = { card },
                n_hand = 1,
                jokers = {},
                cons = {},
                shop = {},
                vouchers = {},
                boosters = {},
                pack = {},
                actions = { { name = 'play', lo = 1, hi = 1, mask = 1 } },
                forced = 0,
            }
        end,
        record = function() end,
    },
    ['game/execute'] = {
        validate = source('game/execute').validate,
        execute = function(s, plan)
            assert(s.hand[1] == card and plan.picks[1] == card)
            exec_count = exec_count + 1
            return true
        end,
    },
    ['test/adapter'] = { encode = function() return { data = { 1, 2, 3 } } end },
}
local function modules(name) return assert(fake[name]) end
local function channel()
    return {
        push = function(self, t) table.insert(self, t) end,
        pop = function(self) return table.remove(self, 1) end,
        clear = function(self)
            while #self > 0 do
                table.remove(self)
            end
        end,
    }
end
G = { GAME = {}, SETTINGS = { profile = 1 }, STAGES = { RUN = 1 }, STAGE = 1 }
love = {
    window = { hasFocus = function() return focused end },
    graphics = {},
    thread = {
        newChannel = channel,
        newThread = function()
            return { start = function() end, getError = function() end }
        end,
    },
}
local profiles = {
    { name = 'First', adapter = 'test/adapter', engine = 'fake' },
    { name = 'Second', adapter = 'test/adapter', engine = 'fake' },
}
local config = { key = 'g', model = 1 }
local c = source('controller', modules, function() return '' end, config, profiles)
local saves = 0
local settings = source('settings')
function settings.save() saves = saves + 1 end
local hud = source('hud', c, profiles, settings)
local function advance(n)
    for _ = 1, n do
        c.update(0.1)
    end
end
local function answer(ticket, index)
    c.output:push({ ticket = ticket, result = { index = index or 1, picks = { 1 } } })
    advance(1)
end
advance(6)
local first = c.pending
assert(first and not c.plan)
card = {}
advance(6)
assert(c.pending ~= first)
answer(first)
assert(not c.plan)
answer(c.pending)
advance(20)
assert(c.plan and exec_count == 0)
card = {}
assert(not c.step() and exec_count == 0)
advance(6)
answer(c.pending)
assert(c.plan)
hud.key('g', false)
hud.key('g', true)
advance(20)
assert(exec_count == 1 and not c.plan and not c.pending)
card = {}
advance(6)
answer(c.pending)
assert(c.plan)
hud.key('f8')
hud.key('k')
hud.key('f7')
assert(c.binding)
hud.key('n')
hud.key('p')
assert(c.model_index == 2 and c.config.key == 'n' and saves == 2 and c.menu)
hud.key('m')
advance(20)
assert(exec_count == 1 and not c.pending)
hud.key('escape')
advance(6)
assert(c.mode == 'Auto')
answer(c.pending)
focused = false
advance(20)
assert(not c.plan and exec_count == 1)
focused = true
advance(6)
answer(c.pending)
active = false
advance(10)
assert(exec_count == 1)
active = true
advance(6)
answer(c.pending)
advance(20)
assert(exec_count == 2 and not c.pending)
card = {}
advance(6)
answer(c.pending, 500)
assert(c.error and c.mode == 'Hint' and exec_count == 2)
-- Opting in only lifts Auto's focus requirement. Keep every other guard.
hud.key('f8')
hud.key('b')
hud.key('b', true)
assert(config.background and saves == 3)
hud.key('escape')
focused = false
advance(10)
assert(c.mode == 'Hint' and not c.pending and not c.step())
focused = true
hud.key('f7')
focused = false
advance(6)
assert(c.mode == 'Auto' and c.pending)
answer(c.pending)
active = false
advance(12)
assert(not c.plan and exec_count == 2)
active = true
advance(6)
answer(c.pending)
advance(12)
assert(exec_count == 3)
card = {}
advance(6)
answer(c.pending)
focused = true
hud.key('f8')
focused = false
advance(12)
assert(c.menu and not c.pending and exec_count == 3)
focused = true
hud.key('b')
hud.key('escape')
focused = false
advance(12)
assert(not config.background and not c.pending and exec_count == 3)
focused = true
advance(6)
answer(c.pending)
advance(12)
assert(exec_count == 4)
-- Changing profiles alone must invalidate even a move previewed on the same board.
card = {}
advance(6)
answer(c.pending)
assert(c.plan and c.mode == 'Auto')
G.SETTINGS.profile = 2
assert(not c.step())
advance(6)
assert(c.mode == 'Hint' and c.pending)
answer(c.pending)
advance(12)
assert(c.plan and exec_count == 4)
hud.key('f7')
advance(6)
local old = assert(c.pending)
G.GAME, card = {}, {}
advance(6)
assert(c.mode == 'Hint' and c.pending ~= old)
answer(old)
assert(not c.plan)
answer(c.pending)
advance(12)
assert(c.plan and exec_count == 4)
hud.key('f7')
G.STAGE, active = 0, false
advance(1)
assert(c.mode == 'Hint')
c.set_mode('Auto')
assert(c.mode == 'Hint')
G.STAGE, active = 1, true
G.SETTINGS.profile, G.GAME, card = 1, {}, {}
advance(6)
answer(c.pending)
advance(12)
assert(c.mode == 'Hint' and c.plan and exec_count == 4)
for _, fault in ipairs({
    { result = { index = 1, picks = { nil, 1 } } },
    { result = false },
    { error = 'Nonfinite output from s2_card_score' },
}) do
    hud.key('f7')
    advance(6)
    fault.ticket = assert(c.pending)
    c.output:push(fault)
    advance(12)
    assert(c.error and c.mode == 'Hint' and not c.plan and exec_count == 4)
end
c.stop()
-- Gold Seal payouts are queued. The balance and hand count change after scoring.
G.GAME = { hands_played = 1, hands = { Pair = {} }, pseudorandom = { seed = 'TEST' }, dollars = 3 }
G.FUNCS = {
    evaluate_play = function(payout)
        G.GAME.last_hand_played = 'Pair'
        G.GAME.dollar_buffer = payout
        hand_chips, mult = 30, 22
        return 'done'
    end,
}
advance(1)
c.install()
assert(G.FUNCS.evaluate_play(3) == 'done')
assert(c.history.last.total == 660 and c.history.last.dollars == 3 and G.GAME.dollars == 3)
G.GAME.dollars, G.GAME.dollar_buffer = 6, 0
c.history.free = 3
G.GAME = {
    hands_played = 2,
    last_hand_played = 'Pair',
    hands = { Pair = {} },
    pseudorandom = { seed = 'TEST' },
    pilot_last_score = G.GAME.pilot_last_score,
}
advance(1)
assert(c.history.free == 0 and c.history.last.total == 660 and c.history.last.dollars == 3)
G.FUNCS.evaluate_play(nil)
assert(c.history.last.dollars == 0)
G.GAME = { hands_played = 0, pseudorandom = { seed = 'NEW' } }
advance(1)
assert(not c.history.last)
print(
    'Stale replies, manual changes, double taps, repeat suppression, focus, menu, provider changes and Auto passed.'
)
