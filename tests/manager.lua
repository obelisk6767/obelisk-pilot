-- Simulate Lovely interpolation with no accessible copy under Mods/Pilot.
local open = io.open
local function read(name)
    local file = assert(open('Pilot/' .. name, 'rb'))
    local data = file:read('*a')
    file:close()
    return data
end
local source = read('bootstrap.lua')
assert(read('lovely.toml'):find('obelisk_pilot_dir = "{{lovely_hack:patch_dir}}"', 1, true))
local function check(dir, virtual)
    local folder = dir:match('[^/\\]+$')
    local prefix = dir:gsub('\\', '/') .. '/'
    local vfs = 'Mods/' .. folder .. '/'
    local patched, count = source:gsub('{{lovely:obelisk_pilot_dir}}', function() return dir end)
    assert(count == 1)
    local bootstrap = assert(loadstring(patched))
    io.open = function(path, mode)
        assert(path:sub(1, #prefix) == prefix)
        if not virtual then return open('Pilot/' .. path:sub(#prefix + 1), mode) end
    end
    love = { graphics = {}, filesystem = {} }
    function love.filesystem.getInfo() return nil end
    function love.filesystem.read(path)
        assert(virtual and path:sub(1, #vfs) == vfs)
        return read(path:sub(#vfs + 1))
    end
    G = { FUNCS = {}, SETTINGS = {}, STAGE = 1, STAGES = { RUN = 1 } }
    BalatroPilot = nil
    bootstrap()
    local pilot = assert(BalatroPilot)
    assert(pilot.profile.name == 'Obelisk 1.1')
    bootstrap()
    assert(BalatroPilot == pilot)
    io.open = open
end
check([[C:\Profiles\My Profile\mods\Team-Obelisk_Pilot]], false)
check([[/Users/Player's Library/Mods/Obelisk Pilot]], false)
check([[C:\Users\René\Balatro\Mods\Team-Obelisk_Pilot]], true)
print('Manager paths, virtual filesystem fallback and duplicate installs passed.')
