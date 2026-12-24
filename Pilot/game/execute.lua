-- Validate the result again against the current snapshot before any mutation.
local E = {}
local alternatives = { select = 'skip_blind', skip_blind = 'select', play = 'discard', discard = 'play' }
E.calls = {
    play = 'play_cards_from_highlighted',
    discard = 'discard_cards_from_highlighted',
    select = 'select_blind',
    skip_blind = 'skip_blind',
    reroll_boss = 'reroll_boss',
    cash = 'cash_out',
    reroll = 'reroll_shop',
    next = 'toggle_shop',
    skip_pack = 'skip_booster',
    buy = 'buy_from_shop',
    buy_use = 'buy_from_shop',
    open = 'use_card',
    redeem = 'use_card',
    sell_joker = 'sell_card',
    sell_cons = 'sell_card',
    use = 'use_card',
    pick = 'use_card',
}
function E.validate(s, result)
    if type(result) ~= 'table' or type(result.picks) ~= 'table' then return end
    local a = s.actions[result.index]
    if not a then return end
    -- Lua's length operator and ipairs can disagree on sparse tables.
    -- Require exactly the consecutive keys 1..count, including for zero targets.
    local count = 0
    for key in next, result.picks do
        if type(key) ~= 'number' or key % 1 ~= 0 or key < 1 or key > a.hi then return end
        count = count + 1
    end
    if count < a.lo or count > a.hi then return end
    local picks, selected = {}, {}
    for position = 1, count do
        local i = rawget(result.picks, position)
        if
            type(i) ~= 'number'
            or i % 1 ~= 0
            or i < 1
            or i > s.n_hand
            or not s.hand[i]
            or selected[i]
            or bit.band(a.mask, 2 ^ (i - 1)) == 0
        then
            return
        end
        selected[i] = true
        picks[position] = s.hand[i]
    end
    if a.hi > 0 and s.forced > 0 and not selected[s.forced] then return end
    if a.fixed then
        if not s.hand[a.fixed] or selected[a.fixed] then return end
        picks[#picks + 1] = s.hand[a.fixed]
    end
    return { action = a, picks = picks }
end
local function highlight(cards)
    G.hand:unhighlight_all()
    for _, c in ipairs(cards) do
        if not c.highlighted then G.hand:add_to_highlighted(c, true) end
    end
    if #G.hand.highlighted ~= #cards then return false end
    for _, c in ipairs(cards) do
        if not c.highlighted then return false end
    end
    return true
end
function E.execute(s, plan)
    local a = plan.action
    if a.left then
        local area = a.name == 'swap_hand' and G.hand or G.jokers
        local i = a.i
        if area.cards[i] ~= a.card or area.cards[i - 1] ~= a.left or a.card.pinned or a.left.pinned then
            return false
        end
        area.cards[i - 1], area.cards[i] = a.card, a.left
        area:set_ranks()
        area:align_cards()
        return true
    end
    local callback = G.FUNCS[E.calls[a.name]]
    local button = a.button
    if not callback or button and button.disable_button then return false end
    local old = { unpack(G.hand.highlighted) }
    if #plan.picks > 0 and not highlight(plan.picks) then
        highlight(old)
        return false
    end
    local function reject()
        if #plan.picks > 0 then highlight(old) end
        return false
    end
    if
        a.card
        and a.card.ability.consumeable
        and (a.name == 'pick' or a.name == 'use' or a.name == 'buy_use')
        and not a.card:can_use_consumeable()
    then
        return reject()
    end
    local e = { config = { ref_table = a.card, id = a.name == 'buy_use' and 'buy_and_use' or nil } }
    if a.name == 'play' or a.name == 'discard' then
        G.FUNCS['can_' .. a.name](e)
        if e.config.button ~= E.calls[a.name] then return reject() end
    elseif a.name == 'select' then
        e = a.button
        if
            not e
            or not e.config.ref_table
            or e.config.ref_table.key ~= G.GAME.round_resets.blind_choices[s.slot]
        then
            return reject()
        end
    elseif a.name == 'skip_blind' then
        e.UIBox = s.box
    elseif a.name == 'cash' then
        e = a.button
    end
    -- Direct callbacks bypass UIElement:click. Match its one-press behavior
    -- while the game animates the old controls out of view.
    local once = button and button.config.one_press
    if once then button.disable_button = true end
    if callback(e) == false then
        if once then button.disable_button = nil end
        return reject()
    end
    local other = alternatives[a.name]
    if other then
        for _, choice in ipairs(s.actions or {}) do
            if choice.name == other and choice.button and choice.button.config.one_press then
                choice.button.disable_button = true
            end
        end
    end
    return true
end
return E
