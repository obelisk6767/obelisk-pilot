-- Reproduce the actor's visible-hand statistics, including the separate flush bit order.
local bit = require('bit')
local flush = { Spades = 1, Hearts = 2, Clubs = 4, Diamonds = 8 }
local function counts()
    local t = {}
    for i = 0, 14 do
        t[i] = 0
    end
    return t
end

local function straights(ranks, need, shortcut, suits, sizes)
    local members, run, straight_flush = {}, {}, false
    local function extend(pos, len)
        if pos > 14 then return end
        local rank = pos == 1 and 14 or pos
        if ranks[rank] == 0 then return end
        run[len] = rank
        if len == need then
            for j = 1, len do
                members[run[j]] = true
            end
            for s = 1, 4 do
                if sizes[s] >= need then
                    local overlap = 0
                    for j = 1, len do
                        if suits[s][run[j]] > 0 then overlap = overlap + 1 end
                    end
                    if overlap >= 2 * need - 5 then straight_flush = true end
                end
            end
        else
            extend(pos + 1, len + 1)
            if shortcut then extend(pos + 2, len + 1) end
        end
    end
    for first = 1, 15 - need do
        extend(first, 1)
    end
    return members, straight_flush
end

return function(snapshot, jokers, hands, banned)
    local ranks, by_suit, sizes = counts(), { counts(), counts(), counts(), counts() }, counts()
    local stat, hi = {}, nil
    local need = jokers.j_four_fingers and 4 or 5
    for i = 1, snapshot.n_hand do
        local c = snapshot.hand[i]
        local item = { rank = 0, bits = 0, hidden = c.facing == 'back' }
        stat[i] = item
        if not item.hidden and c.config.center.key ~= 'm_stone' then
            local rank, suit = c.base.id, c.base.suit
            if rank and rank >= 2 and rank <= 14 and flush[suit] then
                local bits = flush[suit]
                if c.config.center.key == 'm_wild' and not c.debuff then
                    bits = 15
                elseif jokers.j_smeared then
                    bits = bit.band(bits, 5) ~= 0 and 5 or 10
                end
                item.rank, item.bits = rank, bits
                ranks[rank] = ranks[rank] + 1
                if not hi or rank > stat[hi].rank then hi = i end
                for s = 1, 4 do
                    if bit.band(bits, 2 ^ (s - 1)) ~= 0 then
                        sizes[s] = sizes[s] + 1
                        by_suit[s][rank] = by_suit[s][rank] + 1
                    end
                end
            end
        end
    end
    local pairs_count, top = 0, 0
    for r = 2, 14 do
        if ranks[r] >= 2 then pairs_count = pairs_count + 1 end
        top = math.max(top, ranks[r])
    end
    local best_suit, flush_house, flush_five = nil, false, false
    for s = 1, 4 do
        if sizes[s] >= need then
            if not best_suit or sizes[s] > sizes[best_suit] then best_suit = s end
            for r = 2, 14 do
                if ranks[r] >= 5 and by_suit[s][r] >= need then flush_five = true end
                if ranks[r] >= 3 then
                    for p = 2, 14 do
                        if
                            p ~= r
                            and ranks[p] >= 2
                            and math.min(by_suit[s][r], 3) + math.min(by_suit[s][p], 2) >= need
                        then
                            flush_house = true
                        end
                    end
                end
            end
        end
    end
    local straight, sf = straights(ranks, need, jokers.j_shortcut, by_suit, sizes)
    local possible = {
        flush_five,
        flush_house,
        top >= 5,
        sf,
        top >= 4,
        top >= 3 and pairs_count >= 2,
        best_suit ~= nil,
        next(straight) ~= nil,
        top >= 3,
        pairs_count >= 2,
        top >= 2,
        snapshot.n_hand > 0,
    }
    local best, score = 12, -1
    for j = 1, 12 do
        if possible[j] then
            local value = banned[j] and 0 or hands[j].chips * hands[j].mult
            if value > score then
                best, score = j, value
            end
        end
    end
    for i, c in ipairs(stat) do
        c.count, c.suit_count = ranks[c.rank], 0
        for s = 1, 4 do
            if bit.band(c.bits, 2 ^ (s - 1)) ~= 0 then c.suit_count = math.max(c.suit_count, sizes[s]) end
        end
        c.flush = best_suit and bit.band(c.bits, 2 ^ (best_suit - 1)) ~= 0
        c.straight = straight[c.rank]
        if best == 1 or best == 2 or best == 4 or best == 7 then
            c.best = c.flush
        elseif best == 8 then
            c.best = c.straight
        elseif best == 12 then
            c.best = i == hi
        elseif best == 3 or best == 5 then
            c.best = c.count >= 4
        else
            c.best = c.count >= (best == 9 and 3 or 2)
        end
    end
    return stat, possible
end
