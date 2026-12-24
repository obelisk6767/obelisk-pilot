-- Lovely appends this block once to the desktop game's main script.
do
    local function install()
        if _G.BalatroPilot then return end
        -- Lovely resolves this at patch time, including manager-specific folder names.
        local dir = [==[{{lovely:obelisk_pilot_dir}}]==]
        if dir:sub(1, 2) == '{{' then dir = require('lovely').mod_dir .. '/Pilot' end
        dir = dir:gsub('\\', '/')
        local folder = dir:match('[^/]+$')
        local function read(name, optional)
            local file = io.open(dir .. '/' .. name, 'rb')
            if file then
                local data = file:read('*a')
                file:close()
                return data
            end
            -- The virtual filesystem handles non-ASCII Windows profile names.
            local data = love.filesystem.read('Mods/' .. folder .. '/' .. name)
            if optional then return data end
            return assert(data, 'Missing ' .. folder .. '/' .. name)
        end
        local function load_module(name, ...)
            return assert(loadstring(read(name .. '.lua'), '@Pilot/' .. name .. '.lua'))(...)
        end
        local profiles = load_module('models/profiles')
        local settings = load_module('settings')
        local config = settings.load(profiles)
        local c = load_module('controller', load_module, read, config, profiles)
        local ui = load_module('hud', c, profiles, settings, load_module)
        c.observe_scoring()
        c.stats.install()
        local update, draw, down, up, press, release, quit =
            love.update,
            love.draw,
            love.keypressed,
            love.keyreleased,
            love.mousepressed,
            love.mousereleased,
            love.quit
        local function protect(f, ...)
            local ok, result = pcall(f, ...)
            if not ok then
                c.fail(result)
                return false
            end
            return result
        end
        love.update = function(dt)
            update(dt)
            protect(c.update, dt)
        end
        local painted = false
        local function foreground() return c.menu == true or c.countdown ~= nil end
        function c.paint(menu_layer, fallback)
            if painted or menu_layer ~= foreground() then return end
            painted = true
            local lg = love.graphics
            lg.push('all')
            lg.origin()
            if not fallback then lg.scale(G.CANV_SCALE or 1) end
            lg.setShader()
            lg.setBlendMode('alpha')
            protect(ui.draw)
            lg.pop()
        end
        love.draw = function()
            painted = false
            draw()
            -- A game build with different render hooks can still show the HUD.
            if not painted then c.paint(foreground(), true) end
        end
        local held = {}
        love.keypressed = function(k, scan, repeat_key)
            if held[k] then return end
            if protect(ui.key, k, repeat_key) then
                held[k] = true
                return
            end
            return down(k, scan, repeat_key)
        end
        love.keyreleased = function(k, ...)
            if held[k] then
                held[k] = nil
                return
            end
            return up(k, ...)
        end
        local consumed = {}
        love.mousepressed = function(x, y, b, ...)
            if protect(ui.mouse, x, y, b) then
                consumed[b] = true
                return
            end
            return press(x, y, b, ...)
        end
        love.mousereleased = function(x, y, b, ...)
            if consumed[b] then
                consumed[b] = nil
                return
            end
            return release(x, y, b, ...)
        end
        love.quit = function(...)
            c.stop()
            return quit(...)
        end
        _G.BalatroPilot = c
        print('[Pilot] Ready: ' .. c.profile.name)
    end
    local ok, err = pcall(install)
    if not ok then print('[Pilot] Startup failed: ' .. tostring(err)) end
end
