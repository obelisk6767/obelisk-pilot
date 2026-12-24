local c, profiles, settings, modules = ...
local function save() settings.save(c.config, profiles) end
local ui = {}
local lg = love.graphics
local buttons = {}
local function running() return G and G.STAGES and G.STAGE == G.STAGES.RUN end
local function hidden() return G.OVERLAY_MENU or G.OVERLAY_TUTORIAL or G.SETTINGS.paused end
local function menu(value)
    buttons = {}
    c.menu = value
    c.stats_page = nil
    c.binding = false
    c.invalidate()
end
local function mode(value)
    c.binding = false
    if value ~= c.mode then c.set_mode(value) end
end
local function switch() mode(c.mode == 'Hint' and 'Auto' or 'Hint') end
local function toggle_restart()
    c.binding = false
    c.config.restart = not c.config.restart
    c.countdown = nil
    save()
end
local function toggle_background()
    c.binding = false
    c.config.background = not c.config.background
    save()
end
local function cycle(dir)
    if #profiles == 1 then return end
    c.binding = false
    local index = (c.model_index - 1 + (dir or 1)) % #profiles + 1
    c.select_model(index)
    c.config.model = index
    save()
end
local function close()
    if c.error then
        c.stop()
        c.set_mode('Hint')
    end
    menu(false)
end
local function stats_page(page)
    buttons = {}
    c.binding = false
    if page and not c.stats_page then c.stats.view(true) end
    c.stats_page = page and math.max(1, math.min(page, c.stats_pages or 1)) or nil
end
function ui.key(k, repeating)
    if c.menu then
        if repeating then return true end
        if c.stats_page then
            if k == 'escape' or k == 's' or k == 'return' then
                stats_page()
            elseif k == 'f8' then
                menu(false)
            elseif k == 'left' then
                stats_page(c.stats_page - 1)
            elseif k == 'right' then
                stats_page(c.stats_page + 1)
            end
        elseif c.binding then
            if k == 'escape' then
                c.binding = false
            elseif settings.can_bind(k) then
                c.config.key = k
                c.binding = false
                save()
            end
        elseif k == 'escape' or k == 'f8' or k == 'return' then
            close()
        elseif k == 'm' or k == 'f7' then
            switch()
        elseif k == 'n' then
            toggle_restart()
        elseif k == 'b' then
            toggle_background()
        elseif k == 's' then
            stats_page(1)
        elseif k == 'k' then
            c.binding = true
        elseif k == 'p' then
            cycle()
        end
        return true
    end
    if c.countdown and k == 'f7' then
        if not repeating then mode('Hint') end
        return true
    end
    if hidden() then
        if
            k ~= 'f8'
            or not running()
            or not (G.STATES and G.STATE == G.STATES.GAME_OVER or G.GAME and G.GAME.win_notified)
        then
            return false
        end
    end
    if k == 'f8' then
        menu(true)
        return true
    end
    if not running() then return false end
    if k == 'f7' then
        if not repeating then switch() end
        return true
    end
    if k == c.config.key then
        if not repeating then c.step() end
        return true
    end
    return false
end
local function inside(btn, x, y) return x >= btn.x and y >= btn.y and x < btn.x + btn.w and y < btn.y + btn.h end
function ui.mouse(x, y, b)
    if b == 1 then
        for _, btn in ipairs(buttons) do
            if inside(btn, x, y) then
                btn.f()
                return true
            end
        end
    end
    return c.menu
end
local function click(x, y, w, h, f)
    local btn = { x = x, y = y, w = w, h = h, f = f }
    buttons[#buttons + 1] = btn
    return inside(btn, love.mouse.getPosition())
end
local controls = {
    open = function() menu(true) end,
    hint = function() mode('Hint') end,
    auto = function() mode('Auto') end,
    restart = toggle_restart,
    background = toggle_background,
    bind = function() c.binding = not c.binding end,
    prev = function() cycle(-1) end,
    next = function() cycle(1) end,
    stats = function() stats_page(1) end,
    back = function() stats_page() end,
    previous_page = function() stats_page(c.stats_page - 1) end,
    next_page = function() stats_page(c.stats_page + 1) end,
    close = close,
}
local panels, marks
function ui.foreground() return c.menu == true or c.countdown ~= nil or c.stats.unsaved() end
function ui.draw()
    buttons = {}
    local dock = running() and not hidden() and not G.screenwipe and G.STATE ~= G.STATES.GAME_OVER
    if not dock and not ui.foreground() then return end
    if not panels then
        local paint = modules('ui/paint')
        marks = modules('ui/marks', paint, modules('ui/geometry'))
        panels = modules('ui/panels', paint, marks, controls, click)
    end
    local w, h = lg.getDimensions()
    local u = math.min(w / 1280, h / 720)
    if u <= 0 then return end
    if c.menu then
        local scale = math.min(w / 990, h / 660)
        if c.stats_page then
            panels.stats(c, w, h, scale)
        else
            panels.settings(c, #profiles, w, h, scale)
        end
        return
    end
    if dock and not c.countdown then
        if c.plan then marks.draw(c, u) end
        panels.dock(c, w, h, u)
    end
    if c.countdown or c.stats.unsaved() then panels.notice(c, w, u) end
end
return ui
