-- Balatro accepts Buy synchronously, then queues removal and payment.
local function load(name, ...) return assert(loadfile('Pilot/' .. name .. '.lua'))(...) end
local function noop() end
local item = { ability = { set = 'Joker' }, cost = 4 }
local next_item = { ability = { set = 'Joker' }, cost = 4 }
local shop = { cards = { item, next_item } }
item.area, next_item.area = shop, shop
local queue, events, rejected = {}, {}, false
function Event(event) return event end
local function tick() assert(table.remove(events, 1).func()) end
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
    E_MANAGER = { add_event = function(_, event) events[#events + 1] = event end },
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
        use_card = function(e)
            e.used = true
            return true
        end,
        reroll_shop = function() return true end,
        toggle_shop = function() return true end,
        buy_from_shop = function(e)
            if rejected then return false end
            local card = e.config.ref_table
            queue[#queue + 1] = card
            G.E_MANAGER:add_event(Event({
                func = function()
                    assert(table.remove(shop.cards, 1) == card)
                    card.area = nil
                    G.E_MANAGER:add_event(Event({
                        func = function()
                            G.GAME.dollars = G.GAME.dollars - card.cost
                            return true
                        end,
                    }))
                    if e.config.id == 'buy_and_use' then G.FUNCS.use_card(e, true) end
                    return true
                end,
            }))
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

tick() -- The native purchase removes the card and schedules its debit.
assert(not item.area and G.GAME.dollars == 4)
assert(G.FUNCS.buy_from_shop(other) == false)
tick() -- Pilot can now queue a release behind the debit.
assert(G.FUNCS.buy_from_shop(other) == false and G.GAME.pilot_run.state == 'active')
tick()
tick()
assert(G.GAME.dollars == 0 and #events == 0)
assert(G.FUNCS.buy_from_shop(other) == false) -- A stale button cannot spend the old balance.
G.GAME.dollars = 8
preview()
assert(G.FUNCS.buy_from_shop(button) == false)
other.config.id = 'buy_and_use'
assert(G.FUNCS.buy_from_shop(other) == nil)
assert(not c.plan and not c.step() and #queue == 2 and queue[2] == next_item)
assert(G.GAME.pilot_run.state == 'manual')
tick()
assert(other.used and not next_item.area and not G.FUNCS.reroll_shop({}))
while #events > 0 do
    tick()
end
assert(G.GAME.dollars == 4)
assert(G.FUNCS.reroll_shop({}))
print('Shop purchases, duplicate clicks, rejection, stale input and model attribution passed.')
