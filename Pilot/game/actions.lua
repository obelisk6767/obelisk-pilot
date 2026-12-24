-- Live action surface. The controller and HUD use names, never policy logits.
local A = {}
local MAX_HAND = 16 -- The actor's selectable window, not the game's hand size.
local pack_states = {
    TAROT_PACK = 'Arcana',
    PLANET_PACK = 'Celestial',
    SPECTRAL_PACK = 'Spectral',
    STANDARD_PACK = 'Standard',
    BUFFOON_PACK = 'Buffoon',
}
local positions = {
    j_photograph = true,
    j_hanging_chad = true,
    j_raised_fist = true,
    j_triboulet = true,
    j_ancient = true,
    j_idol = true,
    j_bloodstone = true,
    j_baron = true,
}
local function cards(area) return area and area.cards or {} end
local function cost(c) return c.cost or 0 end
local function affordable(c) return cost(c) <= 0 or cost(c) <= G.GAME.dollars - (G.GAME.bankrupt_at or 0) end

local purchase
local function pending_purchase()
    if purchase and purchase.shop ~= G.shop_jokers then purchase = nil end
    return purchase
end

local function after_queue(callback)
    G.E_MANAGER:add_event(Event({
        blocking = false,
        func = function()
            callback()
            return true
        end,
    }))
end

function A.watch_purchases(invalidate)
    local buy = G.FUNCS.buy_from_shop
    if not buy then return end
    local function retry(e)
        if e then e.disable_button = nil end -- Restore the native one-press button.
        return false
    end
    G.FUNCS.buy_from_shop = function(e, ...)
        local card = e.config.ref_table
        if
            pending_purchase()
            or not card
            or not card.area
            or card.area ~= G.shop_jokers
            or not affordable(card)
        then
            return retry(e)
        end
        local result = buy(e, ...)
        -- A rejected purchase returns false. Accepted purchases return nil.
        if result ~= false then
            local order = { shop = G.shop_jokers, button = e }
            purchase = order
            invalidate()
            -- The removal event queues the debit. Enqueue release from behind
            -- removal so it also runs after payment, without a wall-clock delay.
            after_queue(function()
                after_queue(function()
                    if purchase == order then purchase = nil end
                end)
            end)
        end
        return result
    end
    -- Rerolls, vouchers and packs can spend the same balance through other buttons.
    for _, name in ipairs({ 'reroll_shop', 'use_card', 'toggle_shop' }) do
        local callback = G.FUNCS[name]
        if callback then
            G.FUNCS[name] = function(e, ...)
                local order = pending_purchase()
                if order and G.STATE == G.STATES.SHOP then
                    -- Buy & Use calls use_card with the original button and mute flag.
                    if not (name == 'use_card' and e == order.button and select(1, ...)) then return retry(e) end
                end
                return callback(e, ...)
            end
        end
    end
end

local function ui(box, id) return box and box:get_UIE_by_ID(id) end
local function find(node, button)
    if not node then return end
    local cfg = node.config or {}
    if cfg.button == button or cfg.func == button then return node end
    for _, child in pairs(node.children or {}) do
        local match = find(child, button)
        if match then return match end
    end
end
local function key(c) return c.config.center.key end
local function order(list, swap)
    local ids = {}
    for i, c in ipairs(list) do
        ids[i] = tostring(c.sort_id or c)
    end
    if swap then
        ids[swap - 1], ids[swap] = ids[swap], ids[swap - 1]
    end
    return table.concat(ids, ',')
end
function A.ready()
    if
        not G
        or not G.STAGES
        or G.STAGE ~= G.STAGES.RUN
        or not G.STATE_COMPLETE
        or G.OVERLAY_MENU
        or G.OVERLAY_TUTORIAL
        or G.screenwipe
        or G.deck_preview
        or G.SETTINGS.paused
        or not G.hand
        or not G.GAME.current_round
        or (G.GAME.STOP_USE or 0) > 0
        or #cards(G.play) > 0
    then
        return false
    end
    local ctl = G.CONTROLLER
    if not ctl or ctl.locked or (ctl.dragging and ctl.dragging.target) or ctl.is_cursor_down then return false end
    for _, v in pairs(ctl.locks or {}) do
        if v then return false end
    end
    return not pending_purchase()
end

-- Probe the game's own predicate without selecting, animating or moving any card.
function A.targets(c)
    local a = c.ability
    local spec = type(a.consumeable) == 'table' and a.consumeable or c.config.center.config or {}
    if key(c) == 'c_aura' then return 1, 1 end
    if spec.max_highlighted and spec.max_highlighted > 0 then
        return spec.min_highlighted or 1, math.min(5, spec.mod_num or spec.max_highlighted)
    end
    return 0, 0
end
function A.space(c)
    local area
    if c.ability.set == 'Joker' then
        area = G.jokers
    elseif c.ability.consumeable then
        area = G.consumeables
    end
    return not area or #area.cards < area.config.card_limit + (c.edition and c.edition.negative and 1 or 0)
end
-- Mirror Card:check_use without triggering its no-space warning during a preview.
function A.use_blocked(c)
    return c.ability and c.ability.name == 'Ankh' and #G.jokers.cards >= G.jokers.config.card_limit
end
-- Cerulean Bell can select a card outside the 16-bit mask. Reserve its
-- slot here and append the real card only when validating the decision.
local function hand_targets(s, lo, hi, consumable)
    local forced = s.forced_extra or s.forced
    local count, mask = s.n_hand, 2 ^ s.n_hand - 1
    if consumable and key(consumable) == 'c_aura' then
        if forced > 0 and s.hand[forced].edition then return end
        for i = 1, s.n_hand do
            if s.hand[i].edition then
                mask, count = mask - 2 ^ (i - 1), count - 1
            end
        end
    end
    if consumable and forced > 0 and hi == 1 then return { fixed = forced } end
    if s.forced_extra then
        lo, hi = math.max(0, lo - 1), hi - 1
    end
    if count < lo then return end
    return { lo = lo, hi = math.min(count, hi), mask = mask, fixed = s.forced_extra }
end
local function targets(c, s)
    if not c.ability.consumeable then return end
    local lo, hi = A.targets(c)
    if hi > 0 then return hand_targets(s, lo, hi, c) end
    if not A.use_blocked(c) and c:can_use_consumeable() then return {} end
end
local function order_matters(s)
    for _, list in ipairs({ s.cons, s.pack, s.shop }) do
        for _, c in ipairs(list) do
            if c.facing ~= 'back' and key(c) == 'c_death' then return true end
        end
    end
    if s.phase ~= 'hand' then return false end
    for _, c in ipairs(s.jokers) do
        if c.facing == 'back' or positions[key(c)] then return true end
    end
    for i = 1, s.n_hand do
        local c = s.hand[i]
        if c.facing == 'back' or c.edition or c.seal or c.ability.set == 'Enhanced' then return true end
    end
    return false
end

function A.capture(history)
    if not A.ready() then return end
    local g, r, st = G.GAME, G.GAME.current_round, G.STATES
    local s = {
        hand = cards(G.hand),
        jokers = cards(G.jokers),
        cons = cards(G.consumeables),
        shop = cards(G.shop_jokers),
        vouchers = cards(G.shop_vouchers),
        boosters = cards(G.shop_booster),
        pack = cards(G.pack_cards),
        actions = {},
        forced = 0,
        usable = {},
        sellable = {},
        pickable = {},
        free = history.free,
        last = history.last,
        slot = g.blind_on_deck or 'Small',
    }
    if G.STATE == st.BLIND_SELECT then
        s.phase = 'blind'
        s.box = G.blind_select_opts and G.blind_select_opts[s.slot:lower()]
        if
            not G.blind_select
            or not s.box
            or g.facing_blind
            or not G.blind_prompt_box
            or g.round_resets.blind_states[s.slot] ~= 'Select'
        then
            return
        end
    elseif G.STATE == st.SELECTING_HAND then
        s.phase = 'hand'
        if not G.buttons or #s.hand == 0 then return end
    elseif G.STATE == st.ROUND_EVAL then
        s.phase = 'cash'
        if not G.round_eval then return end
        -- Cash Out lives in a separate UIBox anchored to the payout panel.
        for i = #G.I.UIBOX, 1, -1 do
            local box = G.I.UIBOX[i]
            if box == G.round_eval or box.config.major == G.round_eval then
                local cash = ui(box, 'cash_out_button')
                if cash and cash.config.button == 'cash_out' then
                    s.cash = cash
                    break
                end
            end
        end
        if not s.cash then return end
    elseif G.STATE == st.SHOP then
        s.phase = 'shop'
        if
            not G.shop
            or not G.shop_jokers
            or not G.shop_vouchers
            or not G.shop_booster
            or not ui(G.shop, 'next_round_button')
            or G.shop.alignment.offset.y > 0
        then
            return
        end
    else
        for k, kind in pairs(pack_states) do
            if st[k] == G.STATE then s.kind = kind end
        end
        if st.SMODS_BOOSTER_OPENED and G.STATE == st.SMODS_BOOSTER_OPENED then
            local b = SMODS and SMODS.OPENED_BOOSTER
            s.kind = b and b.config.center.kind
        end
        if not s.kind or not G.booster_pack or #s.pack == 0 or (g.pack_choices or 0) <= 0 then return end
        -- At zero hand size the game deals nothing and enables Skip immediately.
        if
            (s.kind == 'Spectral' or s.kind == 'Arcana')
            and #s.hand == 0
            and G.hand.config.card_limit > 0
            and #cards(G.deck) > 0
        then
            return
        end
        s.phase = 'pack'
    end
    if s.phase ~= 'shop' and not (s.phase == 'pack' and G.shop) then
        s.shop, s.vouchers, s.boosters = {}, {}, {}
    end
    if s.phase ~= 'pack' then s.pack = {} end
    -- Keep the full hand for game callbacks, stale replies and swap history.
    s.n_hand = math.min(#s.hand, MAX_HAND)
    for i, c in ipairs(s.hand) do
        if c.ability.forced_selection then
            if i <= s.n_hand then
                s.forced = i
            else
                s.forced_extra = i
            end
            break
        end
    end
    for _, list in ipairs({ s.jokers, s.cons, s.shop, s.vouchers, s.boosters, s.pack, s.hand }) do
        for _, c in ipairs(list) do
            if c.getting_sliced or c.dissolve and c.dissolve > 0 or c.REMOVED then return end
        end
    end
    local function add(name, button, c, i, t)
        t = t or {}
        local a = {
            name = name,
            button = button,
            card = c,
            i = i,
            lo = t.lo or 0,
            hi = t.hi or 0,
            mask = t.mask or 0,
            fixed = t.fixed,
        }
        s.actions[#s.actions + 1] = a
        return a
    end
    local money = (g.dollars or 0) - (g.bankrupt_at or 0)
    if s.phase == 'blind' then
        local button = ui(s.box, 'select_blind_button')
        if not button or button.disable_button or button.config.button ~= 'select_blind' then return end
        add('select', button)
        if s.slot ~= 'Boss' and ui(s.box, 'tag_container') then
            add('skip_blind', find(s.box.UIRoot, 'skip_blind') or ui(s.box, 'tag_container'))
        end
        if
            money >= 10
            and (g.used_vouchers.v_retcon or g.used_vouchers.v_directors_cut and not g.round_resets.boss_rerolled)
        then
            add('reroll_boss', find(G.blind_select.UIRoot, 'reroll_boss'))
        end
    elseif s.phase == 'hand' then
        local t = hand_targets(s, 1, math.min(5, G.hand.config.highlighted_limit or 5))
        if r.hands_left > 0 and not g.blind.block_play then
            add('play', ui(G.buttons, 'play_button'), nil, nil, t)
        end
        if r.discards_left > 0 then add('discard', ui(G.buttons, 'discard_button'), nil, nil, t) end
    elseif s.phase == 'cash' then
        add('cash', s.cash)
    elseif s.phase == 'shop' then
        for i, c in ipairs(s.shop) do
            if affordable(c) and A.space(c) then add('buy', nil, c, i) end
        end
        for i, c in ipairs(s.shop) do
            local t = affordable(c) and targets(c, s)
            if t then
                s.usable[c] = true
                add('buy_use', nil, c, i, t)
            end
        end
        for i, c in ipairs(s.vouchers) do
            if cost(c) <= money then add('redeem', nil, c, i) end
        end
        for i, c in ipairs(s.boosters) do
            if affordable(c) then add('open', nil, c, i) end
        end
        if r.reroll_cost == 0 or r.reroll_cost <= money then add('reroll', find(G.shop.UIRoot, 'can_reroll')) end
        add('next', ui(G.shop, 'next_round_button'))
    elseif s.phase == 'pack' then
        for i, c in ipairs(s.pack) do
            local t
            if c.ability.consumeable then
                t = targets(c, s)
            elseif A.space(c) then
                t = {}
            end
            if t then
                s.pickable[c] = true
                add('pick', nil, c, i, t)
            end
        end
        local skip = find(G.booster_pack.UIRoot, 'skip_booster')
        if skip and skip.disable_button then return end
        if skip then add('skip_pack', skip) end
    end
    for i, c in ipairs(s.cons) do
        local t = targets(c, s)
        if t then
            s.usable[c] = true
            add('use', nil, c, i, t)
        end
    end
    for _, list in ipairs({ s.jokers, s.cons }) do
        for i, c in ipairs(list) do
            if c:can_sell_card() then
                s.sellable[c] = true
                add(list == s.jokers and 'sell_joker' or 'sell_cons', nil, c, i)
            end
        end
    end
    if s.free < 4 then
        local function swaps(list, name, visited, limit)
            for i = 2, limit or #list do
                if not (list[i].pinned or list[i - 1].pinned) and not visited[order(list, i)] then
                    local a = add(name, nil, list[i], i)
                    a.left = list[i - 1]
                end
            end
        end
        if s.phase ~= 'pack' and s.phase ~= 'cash' then swaps(s.jokers, 'swap_joker', history.jokers) end
        if (s.phase == 'hand' or s.phase == 'pack') and order_matters(s) then
            swaps(s.hand, 'swap_hand', history.hand, s.n_hand)
        end
    end
    return s
end

function A.record(history, s, a)
    if a.left then
        history.free = history.free + 1
        local list = a.name == 'swap_hand' and s.hand or s.jokers
        local visited = a.name == 'swap_hand' and history.hand or history.jokers
        visited[order(list)], visited[order(list, a.i)] = true, true
    else
        history.free, history.hand, history.jokers = 0, {}, {}
    end
end
return A
