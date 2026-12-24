-- Settings are shared by game profiles. Auto mode is intentionally session-only.
local settings = {}
local filename = 'pilot-settings.txt'

function settings.can_bind(key)
    if not key or key == 'r' or key == 'f7' or key == 'f8' then return false end
    return key == 'space' or key == 'return' or key:match('^%w$') or key:match('^f%d+$')
end

function settings.load(profiles)
    local config = { key = 'g', model = 1, restart = false, background = false }
    local fs = love.filesystem
    if not fs.getInfo(filename) then return config end

    local data = (fs.read(filename) or ''):gsub('\r', '')
    local lines = {}
    for line in (data .. '\n'):gmatch('([^\n]*)\n') do
        lines[#lines + 1] = line
    end
    local key, model, restart, background, old_default = unpack(lines, 1, 5)
    if settings.can_bind(key) then config.key = key end
    config.restart = restart == 'on'
    config.background = background == 'on'

    -- Old files without a default marker follow the current release.
    -- Only restore explicit choices that are still available.
    if old_default and old_default ~= '' and model ~= old_default then
        for i, p in ipairs(profiles) do
            if p.name == model then
                config.model = i
                break
            end
        end
    end
    return config
end

function settings.save(config, profiles)
    local lines = {
        config.key,
        profiles[config.model].name,
        config.restart and 'on' or 'off',
        config.background and 'on' or 'off',
        profiles[1].name,
    }
    local ok, reason = love.filesystem.write(filename, table.concat(lines, '\n') .. '\n')
    if not ok then print('[Pilot] Could not save settings: ' .. tostring(reason)) end
end

return settings
