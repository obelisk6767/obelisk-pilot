-- Balatro accepts Buy synchronously, then queues removal and payment.
local function load(name, ...) return assert(loadfile('Pilot/' .. name .. '.lua'))(...) end
local function noop() end
local item = { ability = { set = 'Joker' }, cost = 4 }
local shop = { cards = { item } }
item.area = shop
local queue, rejected = {}, false
local button = { config = { ref_table = item } }
love = {
    timer = { getTime = function() return 1 end },
    filesystem = { getInfo = noop, append = function() return true end },
}
G = {
    STAGES = { RUN = 1 },
    STAGE = 1,
    STATES = { SHOP = 2 },
    STATE = 2,
    STATE_COMPLETE = true,
    SETTINGS = { profile = 1 },
    CONTROLLER = {},
    hand = { cards = {}, highlighted = {} },
    jokers = { cards = {}, config = { card_limit = 5 } },
    shop = { alignment = { offset = { y = 0 } }, get_UIE_by_ID = function() return {} end },
    shop_jokers = shop,
    shop_vouchers = { cards = {} },
    shop_booster = { cards = {} },
    start_run = function(self)
        self.GAME = {
            selected_back = { effect = { center = { key = 'b_red' } } },
            stake = 1,
            pseudorandom = { seed = 'SHOP' },
            current_round = { reroll_cost = 5 },
            dollars = 25,
        }
    end,
    FUNCS = {
        buy_from_shop = function(e)
            if rejected then return false end
            queue[#queue + 1] = e.config.ref_table
        end,
    },
}
local c = load('controller', load, noop, {}, load('models/profiles'))
c.install()
c.adapter = { encode = function() return {} end }
c.thread = { getError = noop }
c.input = { clear = noop, push = noop }
c.output = { pop = noop }
local function preview()
    for _ = 1, 10 do
        c.update(0.1)
    end
    assert(c.pending)
    c.output.pop = function() return { ticket = c.pending, result = { index = 1, picks = {} } } end
    c.update(0.1)
    c.output.pop = noop
    assert(c.plan.action.name == 'buy')
end
G:start_run({})
preview()
rejected = true
assert(G.FUNCS.buy_from_shop(button) == false and G.GAME.pilot_run.state == 'active')
rejected = false
assert(c.step())
assert(G.FUNCS.buy_from_shop(button) == false)
assert(#queue == 1 and G.GAME.pilot_run.state == 'active' and G.GAME.pilot_run.moves == 1)
for _ = 1, 20 do
    c.update(0.1)
end
assert(not c.pending and not c.plan)

-- Replace the purchased card with an identical offer at the same position.
item.area = G.jokers
local next_item = { ability = item.ability, cost = item.cost, area = shop }
shop.cards[1] = next_item
preview()
assert(G.FUNCS.buy_from_shop(button) == false)
assert(G.FUNCS.buy_from_shop({ config = { id = 'buy_and_use', ref_table = next_item } }) == nil)
assert(not c.plan and not c.step() and #queue == 2 and queue[2] == next_item)
assert(G.GAME.pilot_run.state == 'manual')
print('Shop purchases, duplicate clicks, rejection, stale input and model attribution passed.')
