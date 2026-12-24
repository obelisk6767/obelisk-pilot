-- Coordinates in logical window pixels, before Balatro's final CRT pass.
local lg = love.graphics
local geometry = {}

-- Native art has transparent gutters inside the 71 by 95 atlas cells.
local sides = { Booster = 7, Voucher = 6, Tarot = 4, Joker = 1, centers = 1 }
-- Left, top, right and bottom gutters for the nonstandard Joker silhouettes.
local custom = {
    j_half = { 1, 1, 1, 34 },
    j_square = { 1, 1, 1, 25 },
    j_photograph = { 1, 1, 1, 16 },
    j_ticket = { 5, 2, 6, 2 },
    j_business = { 3, 1, 3, 1 },
    j_brainstorm = { 1, 1, 0, 0 },
    j_hallucination = { 0, 1, 0, 1 },
}
local function insets(sprite, card)
    local atlas = sprite.atlas
    if not atlas or atlas.px ~= 71 or atlas.py ~= 95 or not sides[atlas.name] then return 0, 0, 0, 0 end
    local side = sides[atlas.name] / atlas.px
    local center = card.config and card.config.center
    local pad = atlas.name == 'Joker' and center and custom[center.key]
    local pos = sprite.sprite_pos
    if pad and pos and center.pos and pos.x == center.pos.x and pos.y == center.pos.y then
        return pad[1] / atlas.px, pad[2] / atlas.py, pad[3] / atlas.px, pad[4] / atlas.py
    end
    return side, 1 / atlas.py, side, 1 / atlas.py
end

local function surface(obj, button)
    if not obj or obj.REMOVED or (obj.states and obj.states.visible == false) then return end
    if button then return obj end
    local children = obj.children
    if not children then return obj end
    if obj.sprite_facing == 'back' then return children.back or obj end
    return children.center or obj
end

-- Project each sprite corner through the game's screen-space card tilt.
-- Tilt uses physical canvas size for the falloff and logical pixels for the pivot.
local function tilt(q, card)
    local cursor = card.tilt_var
    local strength = card.hover_tilt
    if
        G.SETTINGS.reduced_motion
        or not cursor
        or not cursor.mx
        or not cursor.my
        or not strength
        or strength <= 0
        or not G.CANVAS
    then
        return
    end
    local w, h = G.CANVAS:getDimensions()
    local pw, ph = G.CANVAS:getPixelDimensions()
    local canvas = G.CANV_SCALE or 1
    local unit = G.TILESIZE * G.TILESCALE * (card.mouse_damping or 1)
    local halfW, halfH = w / (2 * canvas), h / (2 * canvas)
    local diag2 = pw * pw + ph * ph
    for _, p in ipairs(q) do
        local dx, dy = p.x * canvas - pw / 2, p.y * canvas - ph / 2
        local r = math.sqrt((dx * dx + dy * dy) / diag2)
        local x, y = (p.x - cursor.mx) / unit, (p.y - cursor.my) / unit
        local falloff = (0.006 + 0.06 * math.max(0, 0.3 - r)) / (2 - r)
        local depth = 1 - strength * (x * x + y * y) * falloff
        if depth > 0.5 and depth <= 1 then
            p.x = halfW + (p.x - halfW) / depth
            p.y = halfH + (p.y - halfH) / depth
        end
    end
end

local function point(x, y)
    local px, py = lg.transformPoint(x, y)
    return { x = px, y = py }
end
local function interpolate(a, b, t) return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t } end
function geometry.bounds(obj, button)
    local s = surface(obj, button)
    local v = s and s.VT
    if not v or v.w <= 0 or v.h <= 0 or (v.scale or 1) <= 0 then return end
    local w, h, top = v.w, v.h, 0
    if button then
        local ext = obj.config and obj.config.ext_up or 0
        top = -ext
        h = h + math.abs(ext) - ext
        if obj.pixellated_rect and obj.pixellated_rect.parallax == 0 then
            w, h, top = w * 0.985, h * 0.985, top * 0.985
        end
    elseif s.T and s.atlas and s.scale then
        if s.T.w <= 0 or s.T.h <= 0 then return end
        -- Sprite:draw_self also narrows the textured quad during a flip.
        w = w * (v.w / s.T.w) * (s.atlas.px / s.scale.x)
        h = h * (v.h / s.T.h) * (s.atlas.py / s.scale.y)
    end
    lg.push()
    lg.origin()
    if obj.translate_container then obj:translate_container() end
    -- Reuse the native transform for room motion, parallax, scale and rotation.
    prep_draw(s, 1)
    local q = { point(0, top), point(w, top), point(w, h), point(0, h) }
    lg.pop()
    lg.pop()
    if button then return q end
    tilt(q, obj)
    local l, t, r, b = insets(s, obj)
    if l == 0 and t == 0 and r == 0 and b == 0 then return q end
    local a1, a2 = interpolate(q[1], q[2], l), interpolate(q[2], q[1], r)
    local b1, b2 = interpolate(q[4], q[3], l), interpolate(q[3], q[4], r)
    return { interpolate(a1, b1, t), interpolate(a2, b2, t), interpolate(b2, a2, b), interpolate(b1, a1, b) }
end
return geometry
