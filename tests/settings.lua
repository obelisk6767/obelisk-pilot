-- Simulate bootstrap across launches, including a Windows CRLF settings file.
local saved
package.loaded.lovely = { mod_dir = '.' }
local function launch()
    G = { FUNCS = {}, STAGES = { RUN = 1 }, STAGE = 1, SETTINGS = { profile = 1 } }
    love = {
        graphics = {},
        filesystem = {
            getInfo = function(path)
                assert(path == 'pilot-settings.txt')
                return saved ~= nil
            end,
            read = function(path)
                assert(path == 'pilot-settings.txt')
                return saved
            end,
            write = function(path, s)
                assert(path == 'pilot-settings.txt')
                saved = s
                return true
            end,
        },
    }
    BalatroPilot = nil
    dofile('Pilot/bootstrap.lua')
    return assert(BalatroPilot)
end
local function tap(key)
    love.keypressed(key)
    love.keyreleased(key)
end
local model = 'Obelisk 1.1'
local profiles = dofile('Pilot/models/profiles.lua')
assert(#profiles == 1 and profiles[1].name == model)
assert(profiles[1].weights == 'weights/obelisk-1.1.bin' and profiles[1].options.step == 500000)

local function check(key, restart, background)
    local c = launch()
    assert(c.profile.name == model and c.mode == 'Hint')
    assert(c.config.key == key and c.config.restart == restart and c.config.background == background)
end
check('g', false, false)
for _, key in ipairs({ 'r', 'f7', 'f8', 'escape', 'ctrl+g', '' }) do
    saved = key .. '\nunknown\noff\noff\n'
    check('g', false, false)
end

-- Older two-, three-, four- and five-line files retain the non-model preferences.
saved = 'space\r\nretired\r\n'
check('space', false, false)
saved = 'b\r\nretired\r\non\r\n'
check('b', true, false)
saved = 'b\r\nretired\r\noff\r\non'
check('b', false, true)
saved = 'space\nObelisk 1.0\non\non\nObelisk 1.0\n'
check('space', true, true)

tap('f8')
tap('m')
assert(BalatroPilot.mode == 'Hint') -- A run is required before arming Auto.
G.GAME = {}
tap('m')
tap('p')
assert(BalatroPilot.mode == 'Auto' and BalatroPilot.profile.name == model)
tap('b')
tap('n')
assert(saved == 'space\nObelisk 1.1\noff\noff\nObelisk 1.1\n')
check('space', false, false)

-- An installation with an extra adapter can still persist its explicit choice.
local settings = dofile('Pilot/settings.lua')
local extra = { profiles[1], { name = 'Extra' } }
saved = 'g\r\nExtra\r\non\r\noff\r\nObelisk 1.1\r\n'
assert(settings.load(extra).model == 2)
check('g', true, false)
print('Model selection, single-profile behavior, hotkeys, switches and Hint startup passed.')
