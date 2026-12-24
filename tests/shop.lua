-- Balatro accepts Buy synchronously, then queues removal and payment.
local function load(name, ...) return assert(loadfile('Pilot/' .. name .. '.lua'))(...) end
local function noop() end
local item = { ability = { set = 'Joker' }, cost = 4 }
local next_item = { ability = { set = 'Joker' }, cost = 4 }
local shop = { cards = { item, next_item } }
item.area, next_item.area = shop, shop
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
    jokers = { cards = {}, config = { card_limit = 1 } },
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
            dollars = 4,
        }
    end,
    FUNCS = {
        use_card = function() return true end,
        reroll_shop = function() return true end,
        toggle_shop = function() return true end,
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
-- Both offers still show as affordable and both would consume the last slot.
local other = { config = { ref_table = next_item }, disable_button = true }
assert(G.FUNCS.buy_from_shop(other) == false and not other.disable_button)
for _, name in ipairs({ 'use_card', 'reroll_shop', 'toggle_shop' }) do
    other.disable_button = true
    assert(G.FUNCS[name](other) == false and not other.disable_button)
end
assert(#queue == 1 and G.GAME.pilot_run.state == 'active' and G.GAME.pilot_run.moves == 1)
for _ = 1, 20 do
    c.update(0.1)
end
assert(not c.pending and not c.plan)

-- The original card has left the shop. The player has room to buy again.
item.area = G.jokers
table.remove(shop.cards, 1)
G.GAME.dollars = 8
preview()
assert(G.FUNCS.buy_from_shop(button) == false)
assert(G.FUNCS.buy_from_shop(other) == nil)
assert(not c.plan and not c.step() and #queue == 2 and queue[2] == next_item)
assert(G.GAME.pilot_run.state == 'manual')
next_item.area = nil
assert(G.FUNCS.use_card(other, true))
assert(G.FUNCS.reroll_shop({}))
print('Shop purchases, duplicate clicks, rejection, stale input and model attribution passed.')
