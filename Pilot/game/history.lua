-- Only the last completed hand travels with the run. Swaps and pending moves
-- are local to the current session and are never serialized.
local History = {}
local function finite(x) return type(x) == 'number' and math.abs(x) < math.huge end

local function valid(g, r)
    if
        type(r) ~= 'table'
        or r.version ~= 1
        or type(r.name) ~= 'string'
        or r.name ~= g.last_hand_played
        or not (g.hands and g.hands[r.name])
        or not finite(r.hand)
        or r.hand % 1 ~= 0
        or r.hand ~= g.hands_played
        or not (g.pseudorandom and g.pseudorandom.seed == r.seed)
        or type(r.seed) ~= 'string'
        or type(r.debuffed) ~= 'boolean'
        or not finite(r.dollars)
        or not finite(r.chips)
        or not finite(r.mult)
        or not finite(r.total)
        or r.chips < 0
        or r.mult < 0
        or r.total % 1 ~= 0
        or r.debuffed ~= (r.chips == 0)
    then
        return false
    end
    -- The game's text serializer rounds floating point values.
    local product = r.chips * r.mult
    if not finite(product) then return false end
    if math.floor(product) == r.total then return true end
    -- A fractional multiplier can round across an integer boundary on reload.
    if r.chips % 1 == 0 and r.mult % 1 == 0 and product < 1e13 then return false end
    local tolerance = math.max(1, math.abs(r.total)) * 1e-12
    return product >= r.total - tolerance and product < r.total + 1 + tolerance
end

-- Older saves have no score breakdown. A privately replayed hand can be
-- imported only for the exact original save. Never substitute the run high score.
local function recover(read)
    local file = tostring(G.SETTINGS.profile) .. '/save.jkr'
    local raw = love.filesystem.read(file)
    if not raw then return end
    local id = love.data.encode('string', 'hex', love.data.hash('sha256', raw))
    local row = read('recovery/' .. id .. '.txt', true)
    if not row then return end
    local seed, hand, name, chips, mult, total, dollars, debuffed =
        row:match('^PILOT1\t([^\t]+)\t(%d+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([01])%s*$')
    if not seed then return end
    return {
        version = 1,
        seed = seed,
        hand = tonumber(hand),
        name = name,
        chips = tonumber(chips),
        mult = tonumber(mult),
        total = tonumber(total),
        dollars = tonumber(dollars),
        debuffed = debuffed == '1',
    }
end

function History.restore(g, read)
    if not g or not g.last_hand_played or not finite(g.hands_played) or g.hands_played < 1 then return end
    if g.pilot_last_score ~= nil then
        if valid(g, g.pilot_last_score) then return g.pilot_last_score end
        return
    end
    if read then
        local ok, record = pcall(recover, read)
        if ok and valid(g, record) then
            g.pilot_last_score = record
            return record
        end
    end
end

function History.record(g, chips, mult, dollars)
    -- Balatro advances hands_played in the draw-to-discard event after scoring.
    -- Keep the completed count so an intervening unmodded hand invalidates the record.
    g.pilot_last_score = nil
    if
        not (
            finite(chips)
            and finite(mult)
            and finite(chips * mult)
            and finite(dollars)
            and finite(g.hands_played)
            and type(g.last_hand_played) == 'string'
            and g.pseudorandom
            and type(g.pseudorandom.seed) == 'string'
        )
    then
        return
    end
    local record = {
        version = 1,
        seed = g.pseudorandom.seed,
        hand = g.hands_played + 1,
        name = g.last_hand_played,
        chips = chips,
        mult = mult,
        total = math.floor(chips * mult),
        dollars = dollars,
        debuffed = chips == 0,
    }
    g.pilot_last_score = record
    return record
end

return History
