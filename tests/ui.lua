-- Exercise the HUD layout, hit boxes, and targeting at several display ratios.
local function load_module(name, ...) return assert(loadfile('Pilot/' .. name .. '.lua'))(...) end
local w, h, ox, oy, sx, sy, leftmost
local xy, yx = 0, 0
local mx, my = -10, -10
local stack, labels = {}, {}
local font = {
    getWidth = function(_, s) return #s * 10 end,
    getHeight = function() return 20 end,
}
local function transform(x, y) return ox + sx * x + xy * y, oy + yx * x + sy * y end
local function inside(x, y)
    x, y = transform(x, y)
    leftmost = math.min(leftmost, x)
    assert(x >= 0 and y >= 0 and x <= w and y <= h)
end
local function bounds(x, y, width, height)
    inside(x, y)
    inside(x + width, y)
    inside(x, y + height)
    inside(x + width, y + height)
end
local lg = {
    getDimensions = function() return w, h end,
    getFont = function() return font end,
    push = function() stack[#stack + 1] = { ox, oy, sx, sy, xy, yx } end,
    pop = function()
        ox, oy, sx, sy, xy, yx = unpack(table.remove(stack))
    end,
    origin = function()
        ox, oy, sx, sy, xy, yx = 0, 0, 1, 1, 0, 0
    end,
    transformPoint = transform,
    translate = function(x, y)
        ox, oy = transform(x, y)
    end,
    rotate = function(angle)
        local c, s = math.cos(angle), math.sin(angle)
        sx, xy, yx, sy = sx * c + xy * s, xy * c - sx * s, yx * c + sy * s, sy * c - yx * s
    end,
    scale = function(x, y)
        y = y or x
        sx, xy, yx, sy = sx * x, xy * y, yx * x, sy * y
    end,
    setColor = function(r, g, b, a) assert(r and g and b and a) end,
    rectangle = function(_, x, y, width, height)
        assert(width >= 0 and height >= 0)
        bounds(x, y, width, height)
    end,
    print = function(s, f, x, y, r, scale)
        local width = f:getWidth(s) * scale
        bounds(x, y, width, f:getHeight() * scale)
        labels[s] = { ox + x * sx, ox + (x + width) * sx, oy + y * sy }
    end,
}
love = { graphics = lg, mouse = { getPosition = function() return mx, my end } }
function prep_draw(s, scale)
    local v = s.VT
    local offset = s.layered_parallax or { x = 0, y = 0 }
    lg.push()
    lg.scale(G.TILESIZE * G.TILESCALE)
    lg.translate(v.x + v.w / 2 + offset.x, v.y + v.h / 2 + offset.y)
    lg.rotate(v.r or 0)
    lg.scale((v.scale or 1) * scale)
    lg.translate(-v.w / 2, -v.h / 2)
end
G = { STAGE = 1, STAGES = { RUN = 1 }, STATE = 2, STATES = { GAME_OVER = 3 }, SETTINGS = {}, TILESIZE = 20 }
local profiles = load_module('models/profiles')
local saved
local c = { config = { key = 'g' }, time = 1, accepted = 0.7, delay = 0.65 }
local pending = false
c.stats = { unsaved = function() return pending end }
function c.invalidate() c.plan = nil end
function c.set_mode(value)
    c.mode = value
    c.invalidate()
end
function c.select_model(i)
    c.model_index = i
    c.profile = profiles[i]
    c.set_mode('Hint')
end
local settings = load_module('settings')
function settings.save() saved = c.config.key end
local hud = load_module('hud', c, profiles, settings, load_module)
local function draw()
    labels = {}
    leftmost = w
    hud.draw()
    assert(#stack == 0)
end
for _, size in ipairs({ { 800, 600 }, { 1280, 720 }, { 1728, 1117 }, { 2560, 1080 } }) do
    w, h = unpack(size)
    ox, oy, sx, sy = 0, 0, 1, 1
    local unit = math.min(w / 22, h / 12.9)
    G.TILESCALE = unit / 20
    c.select_model(1)
    local cx, cy = w / 2 + unit * 9.2, h * 0.45
    mx, my = cx, cy
    draw()
    assert(labels.Settings and labels.Hint)
    assert(leftmost > w / 2 + unit * 7.5, 'Dock overlaps a raised hand')
    assert(hud.mouse(cx, cy, 1) and c.menu)
    local function press(x, y)
        local u = math.min(w / 990, h / 660)
        mx, my = w / 2 + (x - 238) * u, h / 2 + (y - 289) * u
        draw()
        assert(hud.mouse(mx, my, 1))
    end
    press(322, 110)
    assert(c.mode == 'Auto')
    press(94, 110)
    assert(c.mode == 'Hint')
    press(420, 224)
    assert(c.binding)
    draw()
    assert(labels['Obelisk Pilot'])
    assert(labels['Listening...'])
    hud.key('space')
    assert(saved == 'space')
    assert(labels['Obelisk 1.1'])
    press(425, 283)
    assert(c.model_index == 1)
    -- The same settings panel supports additional user-supplied models.
    profiles[2] = { name = 'Extra' }
    press(425, 283)
    assert(c.model_index == 2)
    press(219, 282)
    assert(c.model_index == 1)
    profiles[2] = nil
    press(380, 355)
    draw()
    assert(c.config.restart and labels.On and labels.Off and labels['Background play'])
    assert(labels['Background play'][2] < labels.Off[1])
    press(390, 439)
    draw()
    assert(c.config.background and c.config.restart and labels.On and not labels.Off)
    hud.key('n')
    assert(not c.config.restart and c.config.background)
    press(65, 426)
    assert(not c.config.background and not c.config.restart)
    press(232, 531)
    assert(not c.menu)
    draw()
    assert(not hud.mouse(1, 1, 1))
    local book = { win = 0, loss = 0, rows = {} }
    local refreshes = 0
    function c.stats.view(refresh)
        if refresh then refreshes = refreshes + 1 end
        return book
    end
    assert(hud.key('f8'))
    press(100, 522)
    draw()
    assert(c.stats_page == 1 and labels['No completed runs yet'])
    for i = 1, 9 do
        book.rows[i] = { model = 'Agent ' .. i, deck = 'b_checkered', stake = 8, win = i, loss = i }
    end
    book.win, book.loss = 45, 45
    draw()
    assert(c.stats_pages == 2 and labels['Agent 7'] and labels['50.0%'] and not labels['Agent 8'])
    hud.key('right')
    draw()
    assert(labels['Agent 8'] and not labels['Agent 1'])
    hud.key('left')
    draw()
    assert(labels['Agent 1'])
    hud.key('escape')
    assert(c.menu and not c.stats_page and refreshes == 1)
    hud.key('s')
    assert(c.stats_page and refreshes == 2)
    hud.key('f8')
    assert(not c.menu and not c.stats_page)
    G.STATE = G.STATES.GAME_OVER
    G.SETTINGS.paused = true
    local warning = 'Pilot stats unsaved. Retrying'
    pending = true
    assert(hud.foreground())
    draw()
    assert(labels[warning] and not labels.Stop and not labels.Pilot)
    c.mode = 'Auto'
    draw()
    assert(labels[warning] and not labels.Stop)
    pending = false
    c.countdown = { left = 2.8 }
    draw()
    assert(labels['Next run in 3s'] and labels.Stop)
    pending, c.countdown.waiting = true, true
    draw()
    assert(labels[warning] and labels.Stop)
    assert(hud.key('f7') and c.mode == 'Hint')
    c.countdown = nil
    draw()
    assert(labels[warning] and not labels.Stop and not labels.F7)
    assert(hud.key('f8') and c.menu)
    draw()
    assert(labels[warning])
    hud.key('s')
    draw()
    assert(labels[warning])
    hud.key('f8')
    G.STAGE = 0
    draw()
    assert(labels[warning] and not labels.Pilot)
    G.STAGE = 1
    G.STATE = 2
    G.SETTINGS.paused = false
    draw()
    assert(labels[warning] and labels.Pilot)
    pending = false
    draw()
    assert(not hud.foreground() and not labels[warning] and labels.Pilot)
    c.plan = { action = { name = 'reroll_boss' }, picks = {} }
    draw()
    assert(labels['Reroll boss'][2] < labels.Space[1])
    G.achievement_notification = { T = { h = 2.86 } }
    draw()
    local label = labels['Reroll boss']
    assert(not labels.Pilot and labels.Space and label[3] < h / 2 - unit * 1.43)
    assert(not hud.mouse(cx, cy, 1))
    assert(hud.mouse((label[1] + label[2]) / 2, label[3] + 1, 1) and c.menu)
    hud.key('escape')
    G.achievement_notification = nil
    local area = { cards = {} }
    local choice = { name = 'play', button = { VT = { x = 9, y = 10, w = 2.5, h = 1.6 } } }
    for i = 1, 16 do
        area.cards[i] = {
            area = area,
            VT = {
                x = 6 + (i - 1) * 0.65,
                y = 7,
                w = 2,
                h = 2.6,
                scale = 0.95,
                r = (i - 8) * 0.02,
            },
        }
    end
    c.plan = { action = choice, picks = { unpack(area.cards, 1, 5) } }
    for _, reduced in ipairs({ true, false }) do
        G.SETTINGS.reduced_motion = reduced
        draw()
        assert(labels['Play 5'] and labels.Space)
    end
    c.mode = 'Auto'
    choice.name = 'discard'
    draw()
    assert(labels['Discard 5'] and not labels.Space)
    G.SETTINGS.paused = true
    draw()
    assert(not next(labels) and not hud.mouse(cx, cy, 1))
    G.SETTINGS.paused = false
end

local geometry = load_module('ui/geometry')
local function near(x, y) assert(math.abs(x - y) < 1e-5, x .. ' vs ' .. y) end
G.TILESCALE = 5
local layer = {
    VT = { x = 2, y = 1, w = 2, h = 1, scale = 0.8 },
    layered_parallax = { x = 0.1, y = -0.03 },
    translate_container = function() lg.translate(9, 13) end,
}
lg.scale(2)
local box = geometry.bounds(layer, true)
near(box[1].x, 239)
near(box[1].y, 120)
near(box[3].x, 399)
near(box[3].y, 200)
assert(sx == 2 and sy == 2 and #stack == 0)
lg.origin()
layer.VT.r = math.pi / 2
box = geometry.bounds(layer, true)
near(box[1].x, 359)
near(box[1].y, 80)
near(box[3].x, 279)
near(box[3].y, 240)

local face = {
    VT = { x = 2, y = 1, w = 0.71, h = 0.95, scale = 0.95 },
    T = { w = 0.71, h = 0.95 },
    atlas = {
        px = 71,
        py = 95,
    },
    scale = {
        x = 71,
        y = 95,
    },
}
local card = { children = { center = face }, sprite_facing = 'front' }
for name, pad in pairs({ Joker = 1, centers = 1, Tarot = 4, Voucher = 6, Booster = 7 }) do
    face.atlas.name = name
    box = geometry.bounds(card, false)
    near(box[1].x, 235.5 - 0.95 * (35.5 - pad))
    near(box[3].x, 235.5 + 0.95 * (35.5 - pad))
    near(box[3].y - box[1].y, 93 * 0.95)
end
face.atlas.name = 'Joker'
face.sprite_pos = { x = 7, y = 0 }
face.scale.y = 95 / 1.7
face.VT.h = 0.95 / 1.7
face.T.h = face.VT.h
card.config = { center = { key = 'j_half', pos = face.sprite_pos } }
box = geometry.bounds(card, false)
near(box[3].y - box[1].y, 60 * 0.95)
G.CANVAS =
    { getDimensions = function() return 1280, 720 end, getPixelDimensions = function() return 2560, 1440 end }
card.hover_tilt, card.tilt_var = 1, { mx = 210, my = 103 }
G.SETTINGS.reduced_motion = false
assert(geometry.bounds(card, false)[3].x < box[3].x)
G.SETTINGS.reduced_motion = true
near(geometry.bounds(card, false)[3].x, box[3].x)
card.REMOVED = true
assert(not geometry.bounds(card, false) and #stack == 0)
print('HUD controls, notifications, dense hands, card silhouettes and transformed targets passed.')
