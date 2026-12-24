-- Check the persisted score independently of the policy and the game process.
local H = dofile('Pilot/game/history.lua')
local function game()
    return {
        hands_played = 2,
        last_hand_played = 'Pair',
        hands = { Pair = {}, Straight = {} },
        pseudorandom = { seed = 'TEST' },
        round_scores = { hand = { amt = 900 } },
    }
end
local function copy(r)
    local t = {}
    for k, v in pairs(r) do
        t[k] = v
    end
    return t
end
local g = game()
assert(not H.restore(g)) -- A run high score is insufficient.
g.hands_played = 1
local record = assert(H.record(g, 30, 22, 0))
assert(not H.restore(g))
g.hands_played = 2
assert(H.restore(g) == record and record.total == 660 and record.name == 'Pair')
local loaded = game()
loaded.pilot_last_score = copy(record)
assert(H.restore(loaded).chips == 30 and H.restore(loaded).mult == 22)
for k, v in pairs({
    seed = 'OTHER',
    version = 2,
    name = 'Straight',
    hand = 1,
    total = 659,
    dollars = math.huge,
    mult = 0 / 0,
    chips = -1,
    debuffed = true,
}) do
    loaded.pilot_last_score = copy(record)
    loaded.pilot_last_score[k] = v
    assert(not H.restore(loaded), k)
end
g.hands_played = 3
assert(not H.restore(g)) -- Another hand with Pilot disabled, even of the same type.
H.record(g, 0, 0, -2)
g.hands_played = 4
assert(H.restore(g).debuffed and g.pilot_last_score.dollars == -2 and g.pilot_last_score.total == 0)
H.record(g, 6, 4 / 3, 2)
g.hands_played = 5
g.pilot_last_score.mult = tonumber(('%.14g'):format(g.pilot_last_score.mult))
assert(H.restore(g).total == 8)
assert(not H.record(g, 8, math.huge, 0) and not g.pilot_last_score)

-- The filename is derived from the compressed save in the active profile.
G = { SETTINGS = { profile = 3 } }
local bytes = 'original'
love = {
    filesystem = {
        read = function(file)
            assert(file == '3/save.jkr')
            return bytes
        end,
    },
    data = {
        hash = function(kind, data)
            assert(kind == 'sha256')
            return data
        end,
        encode = function(kind, fmt, data)
            assert(kind == 'string' and fmt == 'hex')
            return data
        end,
    },
}
local row = 'PILOT1\tTEST\t2\tPair\t30\t22\t660\t0\t0\n'
local function read(name, optional)
    assert(optional)
    if name == 'recovery/original.txt' then return row end
end
local recovered = game()
assert(H.restore(recovered, read).total == 660)
bytes = 'different'
assert(not H.restore(game(), read))
assert(H.restore(recovered).total == 660)
bytes = 'original'
local other = game()
other.pseudorandom.seed = 'NEW'
assert(not H.restore(other, read))
row = 'invalid'
assert(not H.restore(game(), read))
bytes = nil
assert(not H.restore(game(), read))
print('Score persistence, stale hands, malformed records and recovery checks passed.')
