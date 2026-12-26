-- Recreate the first two public positions from the same seeded Rust rollout.
local function module(path, ...) return assert(loadfile('Pilot/' .. path .. '.lua'))(...) end
local A = module('game/actions')
local adapter = module('models/balatronet', module, A)
local exec = module('game/execute')
local cases = dofile('tests/fixtures/obelisk-1.1.lua')
local hands = {
    'Flush Five',
    'Flush House',
    'Five of a Kind',
    'Straight Flush',
    'Four of a Kind',
    'Full House',
    'Flush',
    'Straight',
    'Three of a Kind',
    'Two Pair',
    'Pair',
    'High Card',
}
local chips = { 160, 140, 120, 100, 60, 40, 35, 30, 30, 20, 10, 5 }
local mults = { 16, 14, 12, 8, 7, 4, 4, 4, 3, 2, 2, 1 }
local function area(n) return { cards = {}, config = { card_limit = n }, highlighted = {} } end
local function box()
    return {
        get_UIE_by_ID = function(_, id)
            return { config = { button = id == 'select_blind_button' and 'select_blind' or 'skip_blind' } }
        end,
    }
end
local game = {
    round = 0,
    stake = 8,
    selected_back = { effect = { center = { key = 'b_red' } } },
    dollars = 4,
    bankrupt_at = 0,
    win_ante = 8,
    chips = 0,
    skips = 0,
    interest_cap = 25,
    unused_discards = 0,
    discount_percent = 0,
    ecto_minus = 1,
    modifiers = { no_blind_reward = { Small = true } },
    hands = {},
    blind = {},
    starting_params = { ante_scaling = 1 },
    used_vouchers = {},
    probabilities = { normal = 1 },
    blind_on_deck = 'Small',
    current_round = {
        hands_left = 4,
        discards_left = 3,
        hands_played = 0,
        discards_used = 0,
        reroll_cost = 5,
        idol_card = {},
        mail_card = {},
        most_played_poker_hand = 'High Card',
    },
    round_resets = {
        ante = 1,
        blind_states = { Small = 'Select', Big = 'Upcoming', Boss = 'Upcoming' },
        blind_tags = { Small = 'tag_polychrome', Big = 'tag_uncommon' },
        blind_choices = { Small = 'bl_small', Big = 'bl_big', Boss = 'bl_window' },
    },
}
G = {
    GAME = game,
    STAGES = { RUN = 1 },
    STAGE = 1,
    STATES = { BLIND_SELECT = 7, SELECTING_HAND = 1, ROUND_EVAL = 8, SHOP = 5 },
    STATE = 7,
    STATE_COMPLETE = true,
    CONTROLLER = {},
    SETTINGS = {},
    blind_select = true,
    blind_prompt_box = true,
    blind_select_opts = { small = box() },
    buttons = box(),
    hand = area(8),
    jokers = area(5),
    consumeables = area(2),
    deck = area(52),
    discard = area(52),
    playing_cards = {},
    P_BLINDS = {
        bl_small = { mult = 1, dollars = 3 },
        bl_big = { mult = 1.5, dollars = 4 },
        bl_window = {
            mult = 2,
            dollars = 5,
        },
    },
}
function get_blind_amount() return 300 end
for i, name in ipairs(hands) do
    game.hands[name] =
        { chips = chips[i], mult = mults[i], level = 1, visible = i > 3, played = 0, played_this_round = 0 }
end
for _, suit in ipairs({ 'Hearts', 'Diamonds', 'Clubs', 'Spades' }) do
    for rank = 2, 14 do
        local card = {
            facing = 'front',
            config = { center = { key = 'c_base' } },
            ability = { set = 'Default' },
            base = { suit = suit, id = rank, nominal = rank == 14 and 11 or math.min(10, rank) },
            area = G.deck,
            sort_id = #G.playing_cards + 1,
        }
        table.insert(G.playing_cards, card)
        table.insert(G.deck.cards, card)
    end
end
local function equal(a, b, path)
    if type(b) == 'table' then
        assert(type(a) == 'table', path)
        for i, v in pairs(b) do
            equal(a[i], v, path .. '.' .. i)
        end
    else
        assert(
            type(a) == 'number' and math.abs(a - b) < 1e-5,
            path .. ' got ' .. tostring(a) .. ' expected ' .. tostring(b)
        )
    end
end
local history = { free = 0, hand = {}, jokers = {} }
local function check(i)
    local state = assert(A.capture(history))
    local obs = adapter.encode(state)
    for j = #obs.meta + 1, 16 do
        obs.meta[j] = { 0, 0 }
    end
    local expected = cases[i].obs
    assert(#obs.tokens == #expected.tokens and #obs.actions == #expected.actions)
    equal(obs, expected, 'frame' .. i)
    return state
end
check(1)
-- Global feature 5 is interest potential in the training encoder, independent of payouts.
game.selected_back.effect.center.key = 'b_green'
game.modifiers.no_interest, game.dollars = true, 25
local green = adapter.encode(assert(A.capture(history)))
assert(math.abs(green.tokens[1][4][5] - math.log(6)) < 1e-6)
game.selected_back.effect.center.key = 'b_red'
game.modifiers.no_interest, game.dollars = nil, 4
game.blind = { config = { blind = { key = 'bl_small' } }, chips = 300, mult = 1 }
game.round_resets.blind_states.Small = 'Current'
game.round = 1
G.STATE = 1
for _, i in ipairs({ 13, 38, 37, 23, 22, 34, 46, 40 }) do
    local c = G.playing_cards[i]
    c.area = G.hand
    table.insert(G.hand.cards, c)
    for k, v in ipairs(G.deck.cards) do
        if v == c then
            table.remove(G.deck.cards, k)
            break
        end
    end
end
local state = check(2)
-- Face-down discards remain in the public deck preview until revealed.
do
    local hidden, undealt = table.remove(G.hand.cards, 1), G.deck.cards[1]
    hidden.facing, hidden.ability.wheel_flipped, hidden.area = 'back', true, G.discard
    G.discard.cards = { hidden }
    local before = adapter.encode(A.capture(history))
    local hearts
    for _, t in ipairs(before.tokens) do
        if t[1] == 74 then hearts = t[4] end
    end
    assert(hearts[13] * 4 == 1 and hearts[26] * 52 == 45)
    hidden.base, undealt.base = undealt.base, hidden.base
    equal(adapter.encode(A.capture(history)), before, 'hidden discard')
    hidden.base, undealt.base = undealt.base, hidden.base
    hidden.facing, hidden.ability.wheel_flipped, hidden.area = 'front', nil, G.hand
    G.discard.cards = {}
    table.insert(G.hand.cards, 1, hidden)
end
-- The PC5SI46R shop and this test position both target a 600-chip boss.
local H = module('game/history')
local saved =
    { last_hand_played = 'Pair', hands = game.hands, hands_played = 1, pseudorandom = { seed = 'PC5SI46R' } }
H.record(saved, 30, 22, 0)
saved.hands_played = 2
history.last = assert(H.restore(saved))
local function score_token(o)
    for _, t in ipairs(o.tokens) do
        if t[1] == 78 then return t end
    end
    error('Missing last hand score')
end
local reference = dofile('tests/fixtures/pc5si46r.lua')
equal(score_token(adapter.encode(A.capture(history))), score_token(reference[1].obs), 'last score')
history.last = nil
check(2)

-- The JWHPEEAJ opening hand used to lose every Auto preview to Trading Card's
-- periodic shake. Only a change to the actual effect should change the input.
do
    local function joker(key, ability)
        return {
            config = { center = { key = key } },
            ability = ability or {},
            can_sell_card = function() return true end,
        }
    end
    local jokers = {
        joker('j_trading'),
        joker('j_dna'),
        joker('j_loyalty_card', { loyalty_remaining = 0 }),
        joker('j_invisible', { invis_rounds = 2, extra = 2 }),
        joker('j_jolly'),
    }
    G.jokers.cards = jokers
    local function observe(expected)
        local obs = adapter.encode(A.capture(history))
        local count = 0
        for _, t in ipairs(obs.tokens) do
            if t[2] == 3 then
                count = count + 1
                assert(t[4][10] == expected[count], 'Unexpected readiness for joker ' .. count)
            elseif t[2] == 2 then
                assert(t[4][32] == 0)
            end
        end
        assert(count == #expected)
        return obs
    end
    local ready = { 1, 1, 1, 1, 0 }
    local before = observe(ready)
    -- Same silhouette and available moves. Hidden effects cannot identify a Joker.
    for _, c in ipairs(jokers) do
        c.facing = 'back'
    end
    local hidden = observe({ 0, 0, 0, 0, 0 })
    jokers[1], jokers[5] = jokers[5], jokers[1]
    equal(observe({ 0, 0, 0, 0, 0 }), hidden, 'hidden Jokers')
    jokers[1], jokers[5] = jokers[5], jokers[1]
    for _, c in ipairs(jokers) do
        c.facing = 'front'
    end
    for _, c in ipairs(jokers) do
        c.juice = { scale = 0.1 }
    end
    G.hand.cards[1].juice = {}
    equal(observe(ready), before, 'shaking')
    G.hand.cards[1].juice = nil
    game.current_round.hands_played = 1
    observe({ 1, 0, 1, 1, 0 })
    game.current_round.hands_played = 0
    game.current_round.discards_used = 1
    observe({ 0, 1, 1, 1, 0 })
    game.current_round.discards_used = 0
    jokers[1].debuff = true
    jokers[3].ability.loyalty_remaining = 1
    jokers[4].ability.invis_rounds = 1
    observe({ 0, 1, 0, 0, 0 })
    jokers[1].debuff = false
    G.STATE = G.STATES.BLIND_SELECT
    game.round_resets.blind_states.Small = 'Select'
    observe({ 0, 0, 0, 0, 0 })
    G.STATE = G.STATES.SELECTING_HAND
    game.round_resets.blind_states.Small = 'Current'
    G.jokers.cards = {}
    check(2)
end
local function plan(s, index, ...) return exec.validate(s, { index = index, picks = { ... } }) end
assert(plan(state, 2, 8).action.name == 'discard')
assert(not plan(state, 1, 1, 1) and not plan(state, 1, 9) and not plan(state, 1) and not plan(state, 3, 4))
for _, picks in ipairs({
    { nil, 2, 3 },
    { 1, nil, 3 },
    { 1, 2, [5] = 5 },
    { [0] = 2, 1 },
    { [1.5] = 2, 1 },
    { 1, extra = 2 },
    { 1, [1000] = 2 },
}) do
    assert(not exec.validate(state, { index = 1, picks = picks }))
end
assert(#G.hand.highlighted == 0)
G.hand.cards[5].ability.forced_selection = true
state = A.capture(history)
assert(not plan(state, 2, 4) and plan(state, 2, 4, 5))
local tarot = {
    config = { center = { key = 'c_death' } },
    ability = { set = 'Tarot', consumeable = { max_highlighted = 2, min_highlighted = 2 } },
    can_sell_card = function() return false end,
}
G.consumeables.cards = { tarot }
state = A.capture(history)
assert(plan(state, 3, 1, 5) and not plan(state, 3, 5))
tarot.config.center.key = 'c_aura'
G.hand.cards[5].edition = { foil = true }
state = A.capture(history)
for _, a in ipairs(state.actions) do
    assert(a.name ~= 'use')
end
G.hand.cards[5].edition = nil
state = A.capture(history)
assert(plan(state, 3).picks[1] == G.hand.cards[5])
local swap = state.actions[4]
assert(not swap)
G.consumeables.cards = {}
G.hand.cards[5].ability.forced_selection = nil
G.hand.cards[1].facing = 'back'
G.hand.cards[2].facing = 'back'
state = A.capture(history)
local first = adapter.encode(state)
local hand = G.hand.cards
assert(first.meta[1][1] == -1 and first.meta[1][2] == 0 and first.tokens[2][3][2] == 0)
hand[1].base, hand[2].base = hand[2].base, hand[1].base
equal(adapter.encode(state), first, 'hidden')
swap = state.actions[3]
assert(swap.name == 'swap_hand')
A.record(history, state, swap)
hand[1], hand[2] = hand[2], hand[1]
for _, a in ipairs(A.capture(history).actions) do
    assert(a.name ~= 'swap_hand' or a.i ~= 2)
end
history.free = 4
assert(#A.capture(history).actions == 2)
G.SETTINGS.paused = true
assert(A.capture(history) == nil)
G.SETTINGS.paused = false
G.CONTROLLER.locked = true
assert(A.capture(history) == nil)
G.CONTROLLER.locked = false

-- The Serpent can deal beyond the actor's window. Only visible cards affect
-- hand features, swap eligibility and the 16-bit selection mask.
do
    local cards, moves = {}, { free = 0, hand = {}, jokers = {} }
    G.hand.cards = cards
    local function draw()
        local card = table.remove(G.deck.cards)
        card.area = G.hand
        cards[#cards + 1] = card
    end
    for _ = 1, 18 do
        draw()
    end
    cards[17].seal = 'Purple'
    local s = A.capture(moves)
    local obs = adapter.encode(s)
    assert(s.hand == cards and #cards == 18 and #obs.meta == 16 and #obs.actions == 2)
    equal(obs.actions[1], { 0, 0, 79, 1, 5, 65535 }, 'play')
    assert(plan(s, 1, 16) and not plan(s, 1, 17) and not plan(s, 2, 18))
    local tail = cards[17]
    G.hand.cards = { unpack(cards, 1, 16) }
    equal(adapter.encode(A.capture(moves)), obs, 'invisible tail')
    G.hand.cards = cards
    local first_card = table.remove(cards, 1)
    s = A.capture(moves)
    assert(plan(s, 1, 16).picks[1] == tail and #s.actions == 17)
    assert(s.actions[17].name == 'swap_hand' and s.actions[17].i == 16)
    assert(adapter.encode(s).tokens[17][3][5] == 390)
    table.insert(cards, 1, first_card)

    -- Slot 16 is a normal forced token. Slot 17 must never alias Joker 1.
    cards[16].ability.forced_selection = true
    s = A.capture(moves)
    assert(adapter.encode(s).forced == 16 and plan(s, 1, 16) and not plan(s, 1, 1))
    cards[16].ability.forced_selection = nil
    cards[17].ability.forced_selection = true
    s = A.capture(moves)
    local forced = adapter.encode(s)
    assert(forced.forced == 0)
    equal(forced.tokens, obs.tokens, 'forced outside the window')
    equal(forced.actions[1], { 0, 0, 79, 0, 4, 65535 }, 'forced play')
    equal(forced.actions[2], { 1, 0, 79, 0, 4, 65535 }, 'forced discard')
    for i = 1, 2 do
        local single, five = plan(s, i), plan(s, i, 1, 2, 3, 16)
        assert(#single.picks == 1 and single.picks[1] == tail)
        assert(
            #five.picks == 5 and five.picks[1] == cards[1] and five.picks[4] == cards[16] and five.picks[5] == tail
        )
        assert(not plan(s, i, 17) and not plan(s, i, 1, 2, 3, 4, 5))
    end

    G.consumeables.cards = { tarot }
    s = A.capture(moves)
    equal(adapter.encode(s).actions[3], { 15, 29, 0, 0, 0, 0 }, 'forced Aura')
    assert(plan(s, 3).picks[1] == tail and not plan(s, 3, 1))
    tail.edition = { foil = true }
    assert(not A.capture(moves).usable[tarot])
    tail.edition = nil
    tarot.config.center.key = 'c_death'
    s = A.capture(moves)
    equal(adapter.encode(s).actions[3], { 15, 29, 0, 1, 1, 65535 }, 'forced Death')
    local pair = plan(s, 3, 16)
    assert(pair.picks[1] == cards[16] and pair.picks[2] == tail)
    assert(not plan(s, 3) and not plan(s, 3, 1, 2))
    tarot.config.center.key = 'c_magician'
    tarot.ability.consumeable.min_highlighted = 1
    s = A.capture(moves)
    equal(adapter.encode(s).actions[3], { 15, 29, 0, 0, 1, 65535 }, 'forced Magician')
    assert(plan(s, 3).picks[1] == tail and plan(s, 3, 1).picks[2] == tail)
    tarot.ability.consumeable.min_highlighted = 2
    tarot.config.center.key = 'c_aura'
    G.consumeables.cards = {}

    cards[17].ability.forced_selection = nil
    cards[17].seal = nil
    for _ = 19, 33 do
        draw()
    end
    cards[33].ability.forced_selection = true
    s = A.capture(moves)
    assert(#adapter.encode(s).meta == 16 and not plan(s, 1, 33) and plan(s, 1).picks[1] == cards[33])
    cards[33].ability.forced_selection = nil
    for i = #cards, 1, -1 do
        cards[i].area = G.deck
        table.insert(G.deck.cards, cards[i])
    end
    G.hand.cards = hand
end
local obs, why = adapter.encode({ jokers = {}, cons = {}, pack = { 1, 2, 3, 4, 5, 6, 7 } })
assert(not obs and why == 'Position exceeds model limits')

-- A previous round's payout UI may still exist while the new one animates in.
G.STATE = G.STATES.ROUND_EVAL
G.round_eval = { config = {}, get_UIE_by_ID = function() end }
local function payout(major)
    local button = { config = { button = 'cash_out' } }
    return {
        config = { major = major },
        get_UIE_by_ID = function(_, id)
            if id == 'cash_out_button' then return button end
        end,
    },
        button
end
local previous = payout({})
local current, button = payout(G.round_eval)
G.I = { UIBOX = { previous } }
assert(not A.capture(history))
G.I.UIBOX = { current, previous }
assert(A.capture(history).actions[1].button == button)
button.config.button = nil
assert(not A.capture(history))

-- The old buttons can still receive a click before the game removes the panel.
local function press_once(s, index, sibling)
    local a = s.actions[index]
    local presses, accept = 0, false
    local function press()
        if not accept then return false end
        presses = presses + 1
    end
    G.FUNCS = { [exec.calls[a.name]] = press }
    local move = assert(plan(s, index))
    assert(not exec.execute(s, move) and not a.button.disable_button)
    accept = true
    assert(exec.execute(s, move) and a.button.disable_button)
    if not a.button.disable_button then press() end
    assert(not exec.execute(s, move) and presses == 1)
    if sibling then assert(sibling.disable_button) end
end
local function once(name) return { config = { button = name, one_press = true, ref_table = { key = 'bl_small' } } } end
G.STATE = G.STATES.BLIND_SELECT
game.round_resets.blind_states.Small = 'Select'
for i = 1, 2 do
    local select, skip = once('select_blind'), once('skip_blind')
    G.blind_select_opts.small = {
        UIRoot = skip,
        get_UIE_by_ID = function(_, id) return id == 'select_blind_button' and select or skip end,
    }
    local s = assert(A.capture(history))
    press_once(s, i, s.actions[3 - i].button)
    assert(not A.capture(history))
end

-- A positive hand limit means the deal is still pending. With no hand slots,
-- the game lets the player skip an unusable pack even with cards in the deck.
G.STATES.TAROT_PACK, G.STATES.SPECTRAL_PACK = 10, 11
G.hand.cards = {}
game.pack_choices = 1
G.pack_cards = { cards = { tarot } }
for _, pack in ipairs({ G.STATES.TAROT_PACK, G.STATES.SPECTRAL_PACK }) do
    G.STATE = pack
    G.booster_pack = { UIRoot = once('skip_booster') }
    G.hand.config.card_limit = 1
    assert(not A.capture(history))
    G.hand.config.card_limit = 0
    local s = assert(A.capture(history))
    assert(#s.actions == 1 and s.actions[1].name == 'skip_pack')
    assert(adapter.encode(s))
    press_once(s, 1)
    assert(not A.capture(history))
end
print(
    'Encoder matched 2 Rust observations. Visibility, legality, swaps, pause, limits and cash-out checks passed.'
)
