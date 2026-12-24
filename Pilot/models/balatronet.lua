-- Adapter for the Jackdaw 80-token actor. Slots and feature indices in the
-- checkpoint are zero-based. Lua arrays and game card positions are one-based.
local load_module, actions = ...
local ids = load_module('models/catalog')
local analyze = load_module('models/hand')
local B = {}
local names = {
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
local ht = {}
for i, n in ipairs(names) do
    ht[n] = 353 + i
end
local suits = { Hearts = 1, Diamonds = 2, Clubs = 3, Spades = 4 }
local bits = { Spades = 1, Hearts = 2, Clubs = 4, Diamonds = 8 }
local shape = { j_half = 412, j_photograph = 413, j_square = 414, j_wee = 415 }
local seal = { Gold = 387, Red = 388, Blue = 389, Purple = 390 }
local packs = { Arcana = 397, Celestial = 398, Spectral = 399, Standard = 400, Buffoon = 401 }
local phase = { blind = 391, hand = 392, cash = 393, shop = 394, pack = 395 }
local state = { Select = 406, Current = 407, Upcoming = 408, Skipped = 409, Defeated = 410 }
local slots = { Small = 403, Big = 404, Boss = 405 }
local verbs = {
    play = 0,
    discard = 1,
    select = 2,
    skip_blind = 3,
    reroll_boss = 4,
    cash = 5,
    reroll = 6,
    next = 7,
    skip_pack = 8,
    buy = 9,
    buy_use = 10,
    redeem = 11,
    open = 12,
    sell_joker = 13,
    sell_cons = 14,
    use = 15,
    pick = 16,
    swap_joker = 17,
    swap_hand = 18,
}
local function flag(x) return x and 1 or 0 end
local function log(x)
    if type(x) ~= 'number' then return 0 end
    return (x < 0 and -1 or 1) * math.min(24, math.log(1 + math.abs(x)))
end
local function zeros(n)
    local t = {}
    for i = 1, n do
        t[i] = 0
    end
    return t
end
local function token(o, slot, kind, keys, numbers)
    local t = { slot, kind, keys, numbers }
    for j = 1, 6 do
        keys[j] = keys[j] or 0
    end
    for j = 1, 32 do
        numbers[j] = numbers[j] or 0
    end
    o.tokens[#o.tokens + 1] = t
    return numbers
end
local function id(c) return ids[c.config.center.key] or 0 end
local function suit(s) return suits[s] and 378 + suits[s] or 0 end
local function rank(n) return n and n >= 2 and 364 + n or 0 end
local function edition(c)
    local e = c.edition or {}
    return e.foil and 383 or e.holo and 384 or e.polychrome and 385 or e.negative and 386 or 0
end
local function ed_stats(c)
    local e = c.edition or {}
    return log(e.chips or (e.foil and 50)),
        log(e.mult or (e.holo and 10)),
        (e.x_mult or (e.polychrome and 1.5) or 1) - 1
end
local function is_playing(c) return c.ability.set == 'Default' or c.ability.set == 'Enhanced' end
local function card_ids(c, group)
    if not is_playing(c) then return { id(c), edition(c), group } end
    local stone = id(c) == ids.m_stone
    return {
        c.ability.set == 'Enhanced' and id(c) or 0,
        stone and 0 or rank(c.base.id),
        stone and 0 or suit(c.base.suit),
        edition(c),
        seal[c.seal] or 0,
        group,
    }
end
local function extras(x)
    if type(x) == 'number' then return log(x), 0, 0 end
    local keys, values = {}, {}
    if type(x) == 'table' then
        for k, v in pairs(x) do
            if type(v) == 'number' or type(v) == 'boolean' then keys[#keys + 1] = k end
        end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for i = 1, math.min(#keys, 3) do
            local v = x[keys[i]]
            values[i] = log(type(v) == 'boolean' and flag(v) or v)
        end
    end
    return values[1] or 0, values[2] or 0, values[3] or 0
end

-- The simulator keeps a steady flag while a joker's effect is ready.
-- Balatro's c.juice alternates on and off during that same decision.
local function joker_ready(c, phase)
    if c.debuff then return false end
    local k, a = c.config.center.key, c.ability
    if k == 'j_loyalty_card' then return a.loyalty_remaining == 0 end
    if k == 'j_invisible' then return type(a.extra) == 'number' and (a.invis_rounds or 0) >= a.extra end
    if phase ~= 'hand' then return false end
    local r = G.GAME.current_round
    return (k == 'j_trading' and r.discards_used == 0) or (k == 'j_dna' and r.hands_played == 0)
end

local function inventory(o, s)
    for i, c in ipairs(s.jokers) do
        local a, k = c.ability, c.config.center.key
        local hidden = c.facing == 'back'
        local keys = {
            hidden and 0 or id(c),
            hidden and 0 or edition(c),
            hidden and 0 or ht[a.to_do_poker_hand],
            0,
            0,
            shape[k],
        }
        local n = token(o, 16 + i, 3, keys, { (i - 1) / 12, flag(hidden) })
        n[8], n[9] = flag(c.pinned), flag(s.sellable[c])
        if not hidden then
            n[10] = flag(joker_ready(c, s.phase))
            n[3], n[4], n[5] = flag(c.debuff), flag(a.eternal), flag(a.perishable)
            n[6], n[7] = a.perishable and (a.perish_tally or 0) / 5 or 1, flag(a.rental)
            n[11], n[12] = log(c.sell_cost), log(c.cost)
            n[13], n[14], n[15], n[16] = log(a.mult), log(a.t_mult), log(a.t_chips), log(a.bonus)
            n[17], n[18], n[19], n[20] = log(a.x_mult), log(a.h_mult), log(a.h_x_mult), log(a.extra_value)
            n[21], n[22], n[23] = extras(a.extra)
            n[24], n[25], n[26] = log(a.invis_rounds), log(a.caino_xmult), log(a.yorick_discards)
            n[27], n[28], n[29] = log(a.loyalty_remaining), log(a.tally), log(a.burnt_hand)
            n[30], n[31], n[32] = ed_stats(c)
        end
    end
    for i, c in ipairs(s.cons) do
        local lo, hi = actions.targets(c)
        local a = c.ability
        token(o, 28 + i, 4, { id(c), edition(c) }, {
            (i - 1) / 6,
            log(c.sell_cost),
            flag(s.usable[c]),
            flag(hi > 0),
            lo / 5,
            hi / 5,
            flag(a.set == 'Tarot'),
            flag(a.set == 'Planet'),
            flag(a.set == 'Spectral'),
            flag(edition(c) == 386),
            log(a.tally),
        })
    end
    local spend = G.GAME.dollars - (G.GAME.bankrupt_at or 0)
    local j = 0
    for group, list in ipairs({ s.shop, s.vouchers, s.boosters }) do
        for i, c in ipairs(list) do
            local a, center = c.ability, c.config.center
            local price = c.cost or 0
            local keys = card_ids(c, 415 + group)
            if group == 3 then keys[4] = packs[center.kind] or 402 end
            local n = token(o, 35 + j, 5, keys, {
                j / 12,
                (i - 1) / (group == 1 and 6 or 4),
                log(price),
                flag(price <= spend or group ~= 2 and price <= 0),
                flag(actions.space(c)),
                flag(s.usable[c]),
                flag(a.eternal),
                flag(a.perishable),
                flag(a.rental),
                flag(a.set == 'Joker'),
                flag(a.set == 'Tarot'),
                flag(a.set == 'Planet'),
                flag(a.set == 'Spectral'),
                flag(group == 2),
                flag(group == 3),
                flag(is_playing(c)),
                flag(a.couponed),
            })
            n[18], n[19], n[20] = ed_stats(c)
            if group == 3 then
                n[21], n[22] = (center.config.choose or 1) / 2, (center.config.extra or 3) / 5
            end
            j = j + 1
        end
    end
    for i, c in ipairs(s.pack) do
        local lo, hi = actions.targets(c)
        local a, stone = c.ability, id(c) == ids.m_stone
        local n = token(o, 46 + i, 6, card_ids(c, packs[s.kind] or 402), {
            (i - 1) / 6,
            flag(s.pickable[c]),
            flag(hi > 0),
            lo / 5,
            hi / 5,
            flag(a.eternal),
            flag(a.perishable),
            flag(a.rental),
            flag(a.set == 'Joker'),
            flag(is_playing(c)),
            flag(a.set == 'Tarot'),
            flag(a.set == 'Planet'),
            flag(a.set == 'Spectral'),
            is_playing(c) and not stone and (c.base.nominal or 0) / 11 or 0,
            log((a.bonus or 0) + (a.perma_bonus or 0)),
        })
        n[16], n[17], n[18] = ed_stats(c)
        n[19], n[20] = flag(stone), flag(id(c) == ids.m_wild)
    end
end

-- Unordered public deck totals. Undealt cards and face-down deals share one pool.
local function deck(o, pareidolia)
    local rows = { zeros(32), zeros(32), zeros(32), zeros(32) }
    local full, rem, enh, steel, stone, nines, faces = 0, 0, 0, 0, 0, 0, 0
    local bucket = { m_glass = 18, m_steel = 19, m_gold = 20, m_lucky = 21, m_bonus = 22, m_mult = 22 }
    for _, c in ipairs(G.playing_cards or {}) do
        local t = rows[suits[c.base.suit] or 1]
        local k, r = c.config.center.key, c.base.id or 0
        full = full + 1
        t[15] = t[15] + 1
        if c.ability.set == 'Enhanced' then enh = enh + 1 end
        if k == 'm_steel' then steel = steel + 1 end
        if k == 'm_stone' then
            stone = stone + 1
        elseif r == 9 then
            nines = nines + 1
        end
        if k ~= 'm_stone' and (pareidolia or r >= 11 and r <= 13) then faces = faces + 1 end
        if c.area == G.deck or c.ability.wheel_flipped or c.area == G.hand and c.facing == 'back' then
            rem = rem + 1
            t[14] = t[14] + 1
            if k == 'm_stone' then
                t[16] = t[16] + 1
            elseif r >= 2 and r <= 14 then
                t[r - 1] = t[r - 1] + 1
            end
            if k == 'm_wild' then t[17] = t[17] + 1 end
            if bucket[k] then t[bucket[k]] = t[bucket[k]] + 1 end
            if c.edition then t[23] = t[23] + 1 end
            if c.seal == 'Red' or c.seal == 'Blue' then t[24] = t[24] + 1 end
            if c.seal == 'Gold' or c.seal == 'Purple' then t[25] = t[25] + 1 end
        end
    end
    for i, t in ipairs(rows) do
        for j = 1, 25 do
            t[j] = t[j] / ((j == 14 or j == 15) and 13 or 4)
        end
        t[26], t[27], t[28], t[29], t[30], t[31], t[32] =
            rem / 52, full / 52, enh / 16, steel / 10, stone / 10, nines / 8, faces / 16
        token(o, 73 + i, 10, { 378 + i }, t)
    end
end

local function hand(o, s, held, seen, hands, banned)
    local stat, possible = analyze(s, held, hands, banned)
    local r = G.GAME.current_round
    for i, x in ipairs(stat) do
        local c = s.hand[i]
        local a = c.ability
        local k, rv = c.config.center.key, x.rank
        local n = token(
            o,
            i,
            2,
            x.hidden and {} or card_ids(c, 0),
            { (i - 1) / 16, flag(x.hidden), 0, flag(a.forced_selection) }
        )
        o.meta[i] = { rv > 0 and rv - 2 or -1, x.bits }
        -- Hand cards have no persistent shake. Leave feature 32 at zero.
        if not x.hidden then
            n[3], n[5] = flag(c.debuff), flag(rv > 0 and (held.j_pareidolia or rv >= 11 and rv <= 13))
            n[6], n[7], n[8] =
                flag(k == 'm_stone'), flag(k == 'm_wild'), rv > 0 and (c.base.nominal or 0) / 11 or 0
            n[9], n[10] = log((a.bonus or 0) + (a.perma_bonus or 0)), log((a.h_mult or 0) + (a.mult or 0))
            n[11], n[12] = log(a.h_x_mult), log((a.p_dollars or 0) + (a.h_dollars or 0))
            n[13], n[14], n[15] = ed_stats(c)
            n[16], n[17], n[18] = flag(a.played_this_ante), x.count / 5, x.suit_count / 5
            n[19], n[20] = flag(x.flush), flag(x.straight)
            n[21], n[22], n[23], n[24] = flag(x.count >= 2), flag(x.count >= 3), flag(x.count >= 4), flag(x.best)
            n[25], n[26] =
                math.max(0, rv - 2) / 12, flag(rv > 0 and (c.base.suit == 'Hearts' or c.base.suit == 'Diamonds'))
            n[27], n[28] = flag(rv >= 2 and rv <= 10 and rv % 2 == 0), flag(rv == 14 or rv <= 9 and rv % 2 == 1)
            n[29] = flag(rv == 2 or rv == 3 or rv == 5 or rv == 8 or rv == 14)
            local function matches(target) return bit.band(x.bits, bits[target.suit] or 0) ~= 0 end
            n[30] = flag(
                not c.debuff
                    and rv > 0
                    and (
                        seen.j_idol and rv == (r.idol_card.id or 14) and matches(r.idol_card)
                        or seen.j_mail and rv == (r.mail_card.id or 14)
                        or seen.j_ancient and matches(r.ancient_card)
                        or seen.j_castle and matches(r.castle_card)
                    )
            )
            n[31] = flag(c.edition)
        end
    end
    return possible
end

local function rules(o, s, seen, bkey)
    local g, r = G.GAME, G.GAME.current_round
    local idol, mail, ancient, castle = seen.j_idol, seen.j_mail, seen.j_ancient, seen.j_castle
    local ir, mr = r.idol_card.id or 14, r.mail_card.id or 14
    local n = token(o, 79, 12, {
        idol and rank(ir),
        idol and suit(r.idol_card.suit),
        mail and rank(mr),
        ancient and suit(r.ancient_card.suit) or castle and suit(r.castle_card.suit),
        ids[g.last_tarot_planet],
        ht[r.most_played_poker_hand] or 365,
    }, {
        flag(idol),
        flag(mail),
        flag(ancient),
        flag(castle),
        flag(g.last_tarot_planet),
        flag(s.forced > 0),
        math.max(0, s.forced - 1) / 16,
        flag(bkey == 'bl_eye'),
        flag(bkey == 'bl_mouth'),
        flag(bkey == 'bl_psychic'),
        flag(bkey == 'bl_needle'),
        flag(bkey == 'bl_water'),
        flag(bkey == 'bl_hook'),
        flag(bkey == 'bl_wall' or bkey == 'bl_final_vessel'),
        flag(
            bkey == 'bl_wheel'
                or bkey == 'bl_house'
                or bkey == 'bl_mark'
                or bkey == 'bl_fish'
                or bkey == 'bl_final_acorn'
        ),
    })
    if ancient then n[15 + suits[r.ancient_card.suit]] = 1 end
    if castle then n[19 + suits[r.castle_card.suit]] = 1 end
    n[24], n[25] = idol and (ir - 2) / 12 or 0, mail and (mr - 2) / 12 or 0
    local u, unique = g.consumeable_usage_total or {}, 0
    for _, v in pairs(g.consumeable_usage or {}) do
        if v.set == 'Planet' and v.count > 0 then unique = unique + 1 end
    end
    n[26], n[27], n[28], n[29] = log(g.unused_discards), log(u.tarot), log(u.planet), unique / 12
    n[30], n[31], n[32] = flag(g.round_resets.boss_rerolled), log(g.ecto_minus), log(g.hands_played)
end

local function candidates(s)
    local result = {}
    for i, a in ipairs(s.actions) do
        local v = assert(verbs[a.name])
        local src, aux = 0, 0
        if v <= 1 then
            aux = 79
        elseif v <= 3 then
            src, aux = 65 + slots[s.slot] - 403, 67
        elseif v == 4 then
            src = 67
        elseif v == 9 or v == 10 then
            src = 34 + a.i
        elseif v == 11 then
            src = 34 + #s.shop + a.i
        elseif v == 12 then
            src = 34 + #s.shop + #s.vouchers + a.i
        elseif v == 13 or v == 17 then
            src = 16 + a.i
        elseif v == 14 or v == 15 then
            src = 28 + a.i
        elseif v == 16 then
            src = 46 + a.i
        elseif v == 18 then
            src = a.i
        end
        if a.left then aux = src - 1 end
        -- Slot 17 starts the Joker area. An off-window card has no token.
        if a.fixed and a.fixed <= s.n_hand then aux = a.fixed end
        result[i] = { v, src, aux, a.lo, a.hi, a.mask }
    end
    return result
end

function B.encode(s)
    if #s.jokers > 12 or #s.cons > 6 or #s.pack > 6 or #s.shop + #s.vouchers + #s.boosters > 12 then
        return nil, 'Position exceeds model limits'
    end
    local g, r, rr = G.GAME, G.GAME.current_round, G.GAME.round_resets
    local back = ids[g.selected_back.effect.center.key] or 295
    local o = {
        tokens = {},
        meta = {},
        extra = zeros(64),
        cond = { back - 280, math.min(8, g.stake) },
        forced = s.forced,
        actions = candidates(s),
    }
    local extra, held, seen = o.extra, {}, {}
    for _, list in ipairs({ s.jokers, s.shop, s.pack }) do
        for _, c in ipairs(list) do
            if c.facing ~= 'back' then
                seen[c.config.center.key] = true
                if list == s.jokers and not c.debuff then held[c.config.center.key] = true end
            end
        end
    end
    local blind = (s.phase == 'hand' and g.blind) or {}
    local active = blind.config and blind.config.blind and blind.config.blind.key
    local bkey = not blind.disabled and active
    local chips = (s.phase == 'cash' or s.phase == 'hand') and g.chips or 0
    local target = blind.chips or 0
    local deficit = math.max(0, target - chips)
    local scale = g.starting_params.ante_scaling or 1
    local money, cap = g.dollars, g.interest_cap or 25
    -- BalatroNet encodes potential interest even on Green Deck. Only the payout is disabled.
    local interest_potential = math.min(math.floor(math.max(0, money) / 5), cap / 5) * (g.interest_amount or 1)
    local js, cs = G.jokers.config.card_limit, G.consumeables.config.card_limit
    token(o, 0, 1, { phase[s.phase], ids[active], packs[s.kind] or 402, back, slots[s.slot] }, {
        rr.ante / 8,
        g.round / 24,
        log(money),
        cap / 50,
        log(interest_potential),
        r.hands_left / 6,
        r.hands_played / 6,
        r.discards_left / 6,
        r.discards_used / 6,
        log(chips),
        log(target),
        target > 0 and math.min(4, chips / target) or 0,
        log(deficit),
        G.hand.config.card_limit / 12,
        js / 8,
        cs / 4,
        log(r.reroll_cost),
        math.min(2, (r.free_rerolls or 0) / 5),
        (g.discount_percent or 0) / 50,
        g.skips / 10,
        #G.deck.cards / 52,
        #G.discard.cards / 52,
        s.kind and g.pack_choices / 2 or 0,
        (blind.mult or 0) / 4,
        flag(blind.boss),
        flag(blind.disabled),
        s.free / 12,
        scale / 2,
        log(money - (g.bankrupt_at or 0)),
        log(s.phase == 'cash' and r.dollars),
        log(g.probabilities.normal),
        math.max(0, math.min(2, (rr.ante - 1) / math.max(1, g.win_ante))),
    })
    for k, on in pairs(g.used_vouchers) do
        local i = ids[k]
        if on and i and i >= 203 and i <= 234 then extra[i - 202] = 1 end
    end
    for i, k in ipairs({ 'bl_goad', 'bl_head', 'bl_club', 'bl_window', 'bl_plant' }) do
        extra[56 + i] = flag(bkey == k)
    end
    extra[62], extra[63], extra[64] = flag(g.shop_free), #s.jokers / math.max(1, js), #s.cons / math.max(1, cs)
    local hands, banned = {}, {}
    local mouth = bkey == 'bl_mouth' and blind.only_hand
    for j, name in ipairs(names) do
        hands[j] = g.hands[name]
        extra[44 + j] = flag(bkey == 'bl_eye' and blind.hands and blind.hands[name])
        banned[j] = extra[44 + j] == 1 or mouth and mouth ~= name
    end
    local possible = hand(o, s, held, seen, hands, banned)
    inventory(o, s)
    for j, name in ipairs(names) do
        local h = hands[j]
        local base = h.chips * h.mult
        extra[32 + j] = flag(possible[j])
        token(o, 52 + j, 7, { 353 + j }, {
            (j - 1) / 12,
            log(h.level),
            log(h.chips),
            log(h.mult),
            log(base),
            log(h.played),
            log(h.played_this_round),
            flag(h.visible),
            extra[32 + j],
            extra[44 + j],
            flag(mouth == name),
            flag(mouth and mouth ~= name),
            flag(r.most_played_poker_hand == name),
            deficit > 0 and log(base / math.max(1, deficit)) or 0,
        })
    end
    local base = get_blind_amount(rr.ante) * scale
    local orbital = (g.orbital_choices or {})[rr.ante] or {}
    local boss_target
    for i, name in ipairs({ 'Small', 'Big', 'Boss' }) do
        local k = rr.blind_choices[name]
        local tag = (rr.blind_tags or {})[name]
        local st = rr.blind_states[name]
        local b = G.P_BLINDS[k] or {}
        local reward = (g.modifiers.no_blind_reward or {})[name] and 0 or b.dollars or 0
        local amount = math.floor(base * (b.mult or 1))
        if i == 3 then boss_target = math.max(1, amount) end
        token(
            o,
            64 + i,
            8,
            { ids[k], 402 + i, state[st] or 411, ids[tag], tag == 'tag_orbital' and ht[orbital[name]] },
            {
                (i - 1) / 2,
                flag(st == 'Current'),
                flag(st == 'Select'),
                flag(st == 'Upcoming'),
                flag(st == 'Skipped'),
                flag(st == 'Defeated'),
                log(amount),
                (b.mult or 1) / 4,
                flag(i == 3),
                flag(i == 3 and blind.boss and blind.disabled),
                reward / 10,
            }
        )
    end
    for i, t in ipairs(g.tags or {}) do
        if i > 6 then break end
        local orbit = t.ability and t.ability.orbital_hand
        token(o, 67 + i, 9, { ids[t.key], ht[orbit] }, { (i - 1) / 6, flag(orbit) })
    end
    deck(o, held.j_pareidolia)
    local l = s.last
    if l then
        token(o, 78, 11, { ht[l.name] }, {
            1,
            log(l.chips),
            log(l.mult),
            log(l.total),
            log(l.dollars),
            flag(l.debuffed),
            math.min(4, l.total / boss_target),
            math.max(-10, math.min(10, log(l.total) - log(boss_target))),
        })
    end
    rules(o, s, seen, bkey)
    return o
end
return B
