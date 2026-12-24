-- Attach marks to visible edges. The hand stays in the game's original selection state.
local P, geometry = ...
local lg, C = love.graphics, P.colors
local M = {}
function M.style(action)
    local name = action.name
    if name == 'play' then return C.blue, C.sky, 'up' end
    if name == 'discard' or name:match('^sell') then return C.red, C.salmon, 'cross' end
    return C.honey, C.yellow, 'spark'
end

local function length(a, b) return math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) end
local function next_card(card)
    local cards = card.area and card.area.cards
    if not cards then return end
    for i, v in ipairs(cards) do
        if v == card then return cards[i + 1] end
    end
end
-- Intersect a fanned card's edge with the next card's left edge. A projection
-- onto the target edge also handles raised cards and differently rotated faces.
local function exposed(a, b, other)
    local x, y = b.x - a.x, b.y - a.y
    local w = length(a, b)
    if not other or w < 1 then return w end
    local dx, dy = other[4].x - other[1].x, other[4].y - other[1].y
    local det = x * dy - y * dx
    if math.abs(det) < 0.01 then return w end
    local t = ((other[1].x - a.x) * dy - (other[1].y - a.y) * dx) / det
    return t > 0 and t < 1 and t * w or w
end
local function tab(a, b, span, u, base, accent, icon, bob)
    local size = math.min(1, math.max(0.46, span / (46 * u)))
    lg.push()
    lg.translate(a.x, a.y)
    lg.rotate(math.atan2(b.y - a.y, b.x - a.x))
    lg.translate(span * 0.5, -(1 + bob) * u)
    lg.scale(size * u)
    -- The tip points into the exposed strip even when the next card overlaps it.
    P.tile(-19, -39, 38, 32, 7, C.ink)
    P.rect(-10, -9, 20, 5, C.ink)
    P.rect(-6, -4, 12, 3, C.ink)
    P.rect(-3, -1, 6, 3, C.ink)
    P.tile(-16, -36, 32, 26, 5, base)
    P.rect(-7, -11, 14, 4, base)
    P.rect(-4, -7, 8, 3, base)
    P.rect(-2, -4, 4, 2, base)
    P.rect(-11, -36, 22, 3, accent)
    P.icon(icon, 0, -21, 2.45, C.deep)
    P.icon(icon, 0, -23, 2.45, C.white)
    lg.pop()
end
local function corner(a, b, u, n, shade, margin)
    lg.push()
    lg.translate(a.x, a.y)
    lg.rotate(math.atan2(b.y - a.y, b.x - a.x))
    lg.scale(u)
    lg.translate(-margin, -margin)
    P.rect(4, -4, n - 2, 8, C.ink)
    P.rect(-4, 4, 8, n - 2, C.ink)
    P.rect(-1, -1, 8, 8, C.ink)
    P.rect(6, -2, n - 6, 4, shade)
    P.rect(-2, 6, 4, n - 6, shade)
    P.rect(1, 1, 5, 5, C.white)
    lg.pop()
end
local function mark(obj, u, kind, base, accent, icon, bob)
    if not obj then return end
    local q = geometry.bounds(obj, kind == 'button')
    if not q then return end
    local w, h = length(q[1], q[2]), length(q[1], q[4])
    if w < 6 * u or h < 6 * u then return end
    if kind == 'hand' then
        local following = geometry.bounds(next_card(obj), false)
        tab(q[1], q[2], exposed(q[1], q[2], following), u, base, accent, icon, bob)
        return
    end
    local n = math.max(8, math.min(18, w * 0.29 / u, h * 0.38 / u))
    local margin = kind == 'button' and 0 or 2
    for i = 1, 4 do
        corner(q[i], q[i % 4 + 1], u, n, accent, margin)
    end
end
function M.draw(c, u)
    local plan = c.plan
    local a = plan.action
    local base, accent, icon = M.style(a)
    local age = math.max(0, c.time - (c.accepted or 0))
    local bob = G.SETTINGS.reduced_motion and 0 or 1.3 * math.sin(4 * age) + 4 * math.max(0, 1 - age * 6) ^ 2
    mark(a.button, u, 'button', base, accent, icon, bob)
    local kind = a.name == 'swap_hand' and 'hand' or 'card'
    mark(a.card, u, kind, base, accent, a.left and 'left' or icon, bob)
    mark(a.left, u, kind, base, accent, 'right', bob)
    for _, card in ipairs(plan.picks) do
        mark(card, u, 'hand', base, accent, icon, bob)
    end
end
return M
