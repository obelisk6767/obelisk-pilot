local P, marks, controls, click = ...
local lg, C = love.graphics, P.colors
local panels = {}
local names = {
    play = 'Play',
    discard = 'Discard',
    select = 'Select blind',
    skip_blind = 'Skip blind',
    reroll_boss = 'Reroll boss',
    cash = 'Cash out',
    reroll = 'Reroll',
    next = 'Next round',
    skip_pack = 'Skip pack',
    buy = 'Buy',
    buy_use = 'Buy & use',
    redeem = 'Redeem',
    open = 'Open',
    sell_joker = 'Sell joker',
    sell_cons = 'Sell item',
    use = 'Use',
    pick = 'Choose',
    swap_joker = 'Swap',
    swap_hand = 'Swap',
}
local function key(c)
    return c.config.key == 'return' and 'Enter' or c.config.key == 'space' and 'Space' or c.config.key:upper()
end
local function layout(x, y, u)
    lg.push()
    lg.translate(x, y)
    lg.scale(u)
    return function(l, t, w, h, f) return click(x + l * u, y + t * u, w * u, h * u, f) end
end
local function label(plan)
    local a = plan.action
    local text = names[a.name] or a.name
    if a.left then return text .. ' ' .. (a.i - 1) .. ' & ' .. a.i end
    if a.card then return text .. ' #' .. a.i end
    if #plan.picks > 0 then return text .. ' ' .. #plan.picks end
    return text
end

-- Anchor the left edge beyond the card fan, including the raised hand in packs.
-- The remaining space is narrower on 4:3 windows, so scale just the dock to fit.
function panels.dock(c, w, h, u)
    local width, height = 182, 94
    local unit = math.min(w / 22, h / 12.9)
    local x = w / 2 + unit * 7.72
    u = math.min(u, (w - x - 24 * u) / (width + 3))
    local y = h * 0.45 - height * u / 2
    -- A notification slides in from the right, centered vertically. Keep
    -- the action and its click target together in the gap above it.
    local notice = G.achievement_notification and G.achievement_notification.T
    local top = 0
    if notice then
        top, height = 36, 53
        local room = unit * (2.65 - notice.h / 2)
        u = math.min(u, math.max(unit * 0.009, (room - 0.24 * unit) / (height + 10)))
        y = h / 2 - notice.h * unit / 2 - (height + 10 + top) * u - 0.12 * unit
    end
    local hit = layout(x, y, u)
    local hover = hit(-3, top - 3, width + 6, height + 10, controls.open)
    local auto = c.mode == 'Auto'
    local color = auto and C.mint or C.sky
    P.frame(0, top, width, height, hover and C.white or notice and color or C.trim)
    if not notice then
        P.icon('wings', 31, 22, 1.5)
        P.text('Pilot', 57, 21, 28, C.white, 'left', 54, true)
        P.tile(114, 10, 58, 24, 5, C.well)
        P.text(c.mode, 143, 21, 22, color, 'center', 52)
    end
    P.well(8, 41, width - 16, 43, 7)
    if c.plan then
        local _, accent = marks.style(c.plan.action)
        local k = key(c)
        local kw = auto and 0 or math.min(52, math.max(27, P.measure(k, 21) + 10))
        P.text(
            label(c.plan),
            auto and width / 2 or (width - kw - 8) / 2,
            auto and 59 or 62,
            30,
            accent,
            'center',
            auto and width - 35 or width - kw - 48,
            true
        )
        if auto then
            local elapsed = c.time - (c.accepted or c.time)
            local progress = math.min(1, math.max(0, elapsed / math.max(0.001, c.delay)))
            P.rect(18, 77, width - 36, 3, C.slate)
            P.rect(18, 77, (width - 36) * progress, 3, accent)
        else
            P.key(k, width - kw - 17, 50, kw, 24)
        end
    elseif c.error or c.message then
        P.text(
            c.error and 'Retry in settings' or c.message,
            width / 2,
            61,
            22,
            c.error and C.salmon or C.cream,
            'center',
            width - 27
        )
    else
        P.icon('gear', 38, 62, 1.8, C.light)
        P.text('Settings', 55, 61, 22, C.light, 'left', 77)
        P.text('F8', width - 21, 61, 21, C.white, 'right', 31)
    end
    if hover and not notice and (c.plan or c.error or c.message) then
        P.tile(12, height + 12, width - 24, 30, 6, C.deep)
        P.icon('gear', 36, height + 27, 1.6, C.light)
        P.text('F8  Settings', 104, height + 26, 22, C.white, 'center', 109)
    end
    lg.pop()
end

local function choice(hit, x, label, icon, selected, color, handler)
    local over = hit(x, 84, 204, 61, handler)
    local cy = P.button(x, 84, 204, 56, 10, selected and color or C.slate, over)
    local col = selected and C.white or C.light
    P.icon(icon, x + 55, cy + 2, 2.6, C.deep)
    P.icon(icon, x + 55, cy, 2.6, col)
    P.text(label, x + 128, cy, 37, col, 'center', 102, true)
    return over
end
local function model(c, count, hit)
    local y = 285
    P.text('Model', 39, y, 29, C.white, 'left', 138, true)
    if count == 1 then
        local name = c.profile.name
        local length = math.min(207, P.measure(name, 28))
        P.tile(438 - length - 20, y - 5, 10, 10, 3, C.mint)
        P.text(name, 438, y, 28, C.mint, 'right', 207, true)
        return false
    end
    local left = hit(198, y - 22, 43, 45, controls.prev)
    local right = hit(402, y - 22, 43, 45, controls.next)
    P.icon('left', 220, y, 3, left and C.white or C.yellow)
    P.icon('right', 424, y, 3, right and C.white or C.yellow)
    P.text(c.profile.name, 322, y, 29, C.mint, 'center', 148, true)
    return left or right
end
local function toggle(hit, y, label, description, on, handler)
    P.rect(40, y - 2, 396, 2, C.slate)
    local over = hit(27, y, 422, 80, handler)
    if over then P.tile(30, y + 3, 416, 74, 7, C.slate, 0.55) end
    P.text(label, 39, y + 26, 29, C.white, 'left', 292, true)
    P.text(description, 39, y + 55, 21, C.light, 'left', 292)
    local cy = P.button(345, y + 18, 90, 40, 8, on and C.green or C.slate, over)
    P.text(on and 'On' or 'Off', 390, cy, 28, C.white, 'center', 74, true)
end
local warning = 'Pilot stats unsaved. Retrying'
function panels.notice(c, w, u)
    local waiting = c.stats.unsaved()
    local text = waiting and warning or 'Next run in ' .. math.ceil(c.countdown.left) .. 's'
    local label = waiting and 282 or 176
    local width = label + (c.countdown and 140 or 0)
    local hit = layout((w - width * u) / 2, 18 * u, u)
    P.frame(0, 0, width, 50, waiting and C.salmon or C.green)
    P.text(text, label / 2, 24, 26, waiting and C.white or C.mint, 'center', label - 20, true)
    if c.countdown then
        local stop = hit(label, 4, 134, 42, controls.hint)
        P.key('F7', label + 8, 10, 48, 28, stop)
        P.text('Stop', label + 91, 24, 26, stop and C.yellow or C.white, 'center', 60, true)
    end
    lg.pop()
end
function panels.settings(c, count, w, h, u)
    P.rect(0, 0, w, h, C.ink, 0.73)
    local width, height = 476, 578
    local hit = layout((w - width * u) / 2, (h - height * u) / 2, u)
    P.frame(0, 0, width, height, C.bevel)
    local name = 'Obelisk Pilot'
    local title = (width - 91 - math.min(P.measure(name, 46), 320)) / 2
    P.icon('wings', title + 39, 43, 2.6)
    P.text(name, title + 91, 42, 46, C.white, 'left', 320, true)
    local hint = choice(hit, 26, 'Hint', 'eye', c.mode == 'Hint', C.blue, controls.hint)
    local auto = choice(hit, 246, 'Auto', 'fast', c.mode == 'Auto', C.green, controls.auto)
    local desc = c.mode == 'Hint' and 'Highlight the next move without playing it.'
        or 'Play each move after a short preview.'
    if c.stats.unsaved() then
        desc = warning
    elseif c.binding then
        desc = 'Press a key to bind it. Esc cancels.'
    elseif not G.GAME or G.STAGE ~= G.STAGES.RUN then
        desc = 'Start a run to enable Auto.'
    elseif hint or auto then
        desc = 'F7 switches between Hint and Auto.'
    end
    local color = c.stats.unsaved() and C.salmon or c.binding and C.yellow or C.white
    P.text(desc, width / 2, 166, 23, color, 'center', width - 52)
    P.well(26, 191, 424, 290, 10)
    local bind = hit(27, 192, 422, 62, controls.bind)
    if bind or c.binding then P.tile(30, 195, 416, 56, 7, C.slate, 0.55) end
    P.text('Step key', 39, 223, 29, C.white, 'left', 157, true)
    if c.binding then
        P.text('Listening...', 435, 223, 27, C.yellow, 'right', 161, true)
    else
        if bind then P.text('Change', 355, 223, 21, C.light, 'right', 104) end
        P.key(key(c), 363, 205, 74, 36, bind)
    end
    P.rect(40, 253, 396, 2, C.slate)
    model(c, count, hit)
    toggle(hit, 318, 'Auto restart', 'Same deck and stake in Auto', c.config.restart, controls.restart)
    toggle(
        hit,
        400,
        'Background play',
        'Auto plays while you use other apps',
        c.config.background,
        controls.background
    )
    local stats = hit(26, 502, 153, 58, controls.stats)
    local sy = P.button(26, 502, 153, 51, 10, C.slate, stats)
    P.text('Stats', 102, sy, 31, C.white, 'center', 130, true)
    local over = hit(192, 502, 258, 58, controls.close)
    local cy = P.button(192, 502, 258, 51, 10, C.honey, over)
    P.text(c.error and 'Retry in Hint mode' or 'Done', 321, cy, 34, C.white, 'center', 233, true)
    lg.pop()
end
local stakes = { 'White', 'Red', 'Green', 'Black', 'Blue', 'Purple', 'Orange', 'Gold' }
local function deck_name(key) return (key:gsub('^b_', ''):gsub('_', ' '):gsub('^%l', string.upper)) end
local function status(run)
    if not run then
        if G.STAGE == G.STAGES.RUN then return 'Untracked run. Start a new run with Pilot.' end
        return 'Only runs played entirely by one model count.'
    end
    if run.state == 'manual' then return 'Not counted. A manual move was made.' end
    if run.state == 'mixed' then return 'Not counted. More than one model played.' end
    if run.moves == 0 then return 'Ready to track the first model move.' end
    local prefix = run.state == 'win' and 'Won' or run.state == 'loss' and 'Lost' or 'Tracking'
    return prefix
        .. '  /  '
        .. run.model
        .. '  /  '
        .. deck_name(run.deck)
        .. ' Deck  /  '
        .. (stakes[run.stake] or tostring(run.stake))
        .. ' Stake  /  '
        .. run.moves
        .. (run.moves == 1 and ' move' or ' moves')
end

function panels.stats(c, w, h, u)
    local book, run = c.stats.view()
    local rows = book.rows
    local per = 7
    c.stats_pages = math.max(1, math.ceil(#rows / per))
    local page = math.min(c.stats_page, c.stats_pages)
    local width, height = 732, 510
    P.rect(0, 0, w, h, C.ink, 0.73)
    local hit = layout((w - width * u) / 2, (h - height * u) / 2, u)
    P.frame(0, 0, width, height, C.bevel)
    P.icon('wings', 66, 43, 2.2)
    P.text('Model stats', 116, 42, 44, C.white, 'left', 250, true)
    P.text(book.win .. (book.win == 1 and ' win' or ' wins'), 541, 43, 29, C.mint, 'right', 138, true)
    P.text(book.loss .. (book.loss == 1 and ' loss' or ' losses'), 700, 43, 29, C.salmon, 'right', 134, true)
    local issue = c.stats.unsaved() and warning or book.error
    P.text(issue or status(run), 34, 87, 24, issue and C.salmon or C.cream, 'left', 664)
    P.well(24, 113, 684, 313, 9)
    local function columns(y, model, deck, stake, wins, losses, rate, title)
        local size = title and 22 or 26
        P.text(model, 40, y, size, title and C.light or C.white, 'left', 133)
        P.text(deck, 187, y, size, title and C.light or C.white, 'left', 134)
        P.text(stake, 333, y, size, title and C.light or C.cream, 'left', 93)
        P.text(wins, 486, y, size, title and C.light or C.mint, 'right', 55)
        P.text(losses, 575, y, size, title and C.light or C.salmon, 'right', 75)
        P.text(rate, 690, y, size, title and C.light or C.sky, 'right', 100)
    end
    columns(139, 'MODEL', 'DECK', 'STAKE', 'WINS', 'LOSSES', 'WIN RATE', true)
    P.rect(37, 158, 658, 2, C.slate)
    for i = 1, per do
        local r = rows[(page - 1) * per + i]
        if not r then break end
        local y = 179 + (i - 1) * 37
        if i % 2 == 0 then P.rect(29, y - 18, 674, 36, C.slate, 0.26) end
        columns(
            y,
            r.model,
            deck_name(r.deck),
            stakes[r.stake] or tostring(r.stake),
            tostring(r.win),
            tostring(r.loss),
            ('%.1f%%'):format(100 * r.win / (r.win + r.loss))
        )
    end
    if #rows == 0 then
        P.text('No completed runs yet', width / 2, 257, 36, C.white, 'center', 620, true)
        P.text(
            'Let one model play from the first blind to a win or loss.',
            width / 2,
            305,
            23,
            C.light,
            'center',
            620
        )
    end
    if c.stats_pages > 1 then
        local prev = hit(25, 438, 51, 53, controls.previous_page)
        local next_page = hit(194, 438, 51, 53, controls.next_page)
        P.icon('left', 49, 462, 3, page == 1 and C.slate or prev and C.white or C.yellow)
        P.icon('right', 219, 462, 3, page == c.stats_pages and C.slate or next_page and C.white or C.yellow)
        P.text(page .. ' / ' .. c.stats_pages, 134, 462, 26, C.white, 'center', 108)
    else
        P.text('Profile ' .. tostring(G.SETTINGS.profile or 1), 35, 462, 25, C.light, 'left', 280)
    end
    local back = hit(496, 441, 210, 50, controls.back)
    local cy = P.button(496, 441, 210, 44, 9, C.honey, back)
    P.text('Back', 601, cy, 30, C.white, 'center', 181, true)
    lg.pop()
end
return panels
