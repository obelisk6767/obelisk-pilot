-- Small drawing primitives in local layout units. No new textures or copied game assets.
local lg = love.graphics
local P = {}
local function rgb(hex)
    return {
        tonumber(hex:sub(1, 2), 16) / 255,
        tonumber(hex:sub(3, 4), 16) / 255,
        tonumber(hex:sub(5, 6), 16) / 255,
        1,
    }
end
local colors = {
    ink = '121f23',
    deep = '1b2a2e',
    well = '213237',
    shell = '394b50',
    trim = '62777b',
    bevel = '829597',
    slate = '506369',
    light = 'bacdd0',
    white = 'fffdf3',
    cream = 'ffefbd',
    yellow = 'ffcd54',
    honey = 'f99d21',
    bronze = 'ae5415',
    blue = '199df6',
    sky = '56cfff',
    red = 'fc5b50',
    salmon = 'ff7868',
    mint = '5be1ad',
    green = '399f7e',
    indigo = '115997',
}
for name, hex in pairs(colors) do
    colors[name] = rgb(hex)
end
P.colors = colors
local C = colors
local function tint(color, a) lg.setColor(color[1], color[2], color[3], a or 1) end
function P.rect(x, y, w, h, color, a)
    tint(color, a)
    lg.rectangle('fill', x, y, w, h)
end

-- Two steps per corner keep the edges crisp at the game's internal resolution.
function P.tile(x, y, w, h, r, color, a)
    r = math.min(r, w / 2, h / 2)
    tint(color, a)
    if r < 1 then
        lg.rectangle('fill', x, y, w, h)
        return
    end
    local d = r * 0.36
    lg.rectangle('fill', x + r, y, w - 2 * r, d)
    lg.rectangle('fill', x + d, y + d, w - 2 * d, r - d)
    lg.rectangle('fill', x, y + r, w, h - 2 * r)
    lg.rectangle('fill', x + d, y + h - r, w - 2 * d, r - d)
    lg.rectangle('fill', x + r, y + h - d, w - 2 * r, d)
end
function P.frame(x, y, w, h, edge)
    P.tile(x - 3, y + 3, w + 6, h + 7, 11, C.ink, 0.46)
    P.tile(x - 3, y - 3, w + 6, h + 8, 11, C.ink)
    P.tile(x, y, w, h + 1, 11, edge or C.trim)
    P.tile(x + 3, y + 3, w - 6, h - 6, 10, C.shell)
end
function P.well(x, y, w, h, r)
    P.tile(x, y + 2, w, h, r, C.slate)
    P.tile(x, y, w, h, r, C.ink)
    P.tile(x + 1, y + 3, w - 2, h - 3, r - 1, C.well)
end
function P.button(x, y, w, h, r, color, over)
    local dy = over and -2 or 0
    P.tile(x, y + 4, w, h, r, C.ink)
    P.tile(x, y + 1, w, h + 1, r, color)
    P.tile(x, y + 1, w, h + 1, r, C.ink, 0.38)
    P.tile(x, y + dy, w, h - 2, r, color)
    P.rect(x + r, y + dy, w - 2 * r, 2, C.white, over and 0.45 or 0.21)
    if over then P.tile(x, y + dy, w, h - 2, r, C.white, 0.10) end
    return y + dy + (h - 2) / 2
end

-- Read the loaded Latin typeface even when the game language uses another font.
local function font()
    local latin = G.FONTS and G.FONTS[1]
    return latin and latin.FONT or G.LANG and G.LANG.font.FONT or lg.getFont()
end
function P.measure(label, size)
    local f = font()
    return f:getWidth(label) * size / f:getHeight()
end
function P.text(label, x, cy, size, color, align, maxwidth, shadow)
    local f = font()
    local width = f:getWidth(label)
    local scale = size / f:getHeight()
    if maxwidth and width * scale > maxwidth then scale = maxwidth / width end
    if align == 'center' then
        x = x - width * scale * 0.5
    elseif align == 'right' then
        x = x - width * scale
    end
    local y = cy - f:getHeight() * scale * 0.5
    if shadow then
        tint(C.ink, 0.55)
        lg.print(label, f, x, y + math.max(1.6, scale * f:getHeight() * 0.07), 0, scale, scale)
    end
    tint(color)
    lg.print(label, f, x, y, 0, scale, scale)
end
function P.key(label, x, y, w, h, lit)
    P.tile(x, y + 3, w, h, 5, C.ink)
    P.tile(x, y + 1, w, h, 5, lit and C.honey or C.bevel)
    P.tile(x, y, w, h - 2, 5, lit and C.yellow or C.white)
    P.text(label, x + w / 2, y + h / 2 - 1, h * 0.93, C.deep, 'center', w - 7)
end

-- Original winged card emblem, with both wings mirrored from the same pixel grid.
local wing = {
    '.........',
    '.........',
    '.........',
    'kkkkkkkkk',
    'kwwwwwwww',
    '.kyyyyyyy',
    '..kbbbbyy',
    '...kwwwwy',
    '....kyyyy',
    '.....kbby',
    '.......ky',
    '........k',
    '.........',
}
local card = {
    '.kkkkkkkkk.',
    'kwwwwwwwwwk',
    'kwcccccccwk',
    'kwccckcccwk',
    'kwcckkkccwk',
    'kwckkkkkcwk',
    'kwkkkkkkkwk',
    'kwkkkkkkkwk',
    'kwckkckkcwk',
    'kwccckcccwk',
    'kwcckkkccwk',
    'kwwwwwwwwwk',
    '.kkkkkkkkk.',
}
local art = {
    wings = {},
    up = { '...#...', '..###..', '.#####.', '#######', '..###..', '..###..', '..###..' },
    cross = { '##...##', '###.###', '.#####.', '..###..', '.#####.', '###.###', '##...##' },
    spark = { '...#...', '...#...', '..###..', '#######', '..###..', '...#...', '...#...' },
    eye = {
        '...#####...',
        '.##.....##.',
        '#...###...#',
        '#...###...#',
        '#...###...#',
        '.##.....##.',
        '...#####...',
    },
    fast = {
        '#.....#....',
        '###...###..',
        '####..####.',
        '#####.#####',
        '####..####.',
        '###...###..',
        '#.....#....',
    },
    gear = {
        '...###...',
        '.#.###.#.',
        '#########',
        '.##...##.',
        '###...###',
        '.##...##.',
        '#########',
        '.#.###.#.',
        '...###...',
    },
    left = { '...##', '..###', '.###.', '###..', '.###.', '..###', '...##' },
    right = { '##...', '###..', '.###.', '..###', '.###.', '###..', '##...' },
}
for y, line in ipairs(wing) do
    art.wings[y] = line .. card[y] .. line:reverse()
end
local palette = { k = C.ink, w = C.white, c = C.cream, y = C.yellow, b = C.honey }
local sprites = {}
for name, rows in pairs(art) do
    local sprite = { w = #rows[1], h = #rows }
    for y, line in ipairs(rows) do
        local x = 1
        while x <= #line do
            local start, key = x, line:sub(x, x)
            repeat
                x = x + 1
            until line:sub(x, x) ~= key
            if key ~= '.' then sprite[#sprite + 1] = { start - 1, y - 1, x - start, palette[key] } end
        end
    end
    sprites[name] = sprite
end
function P.icon(name, cx, cy, unit, color)
    local sprite = sprites[name]
    local x, y = cx - sprite.w * unit / 2, cy - sprite.h * unit / 2
    for _, run in ipairs(sprite) do
        P.rect(x + run[1] * unit, y + run[2] * unit, run[3] * unit, unit, color or run[4])
    end
end
return P
