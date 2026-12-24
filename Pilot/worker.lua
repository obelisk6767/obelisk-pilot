-- This chunk runs in a separate Lua state. It has no references to live game objects.
local requests, responses, source, bytes, options = ...
local function run()
    local factory = assert(loadstring(source, '@Pilot/engine.lua'))()
    local predict = factory(bytes, options)
    bytes = nil
    collectgarbage()
    while true do
        local req = requests:demand()
        if req == false then return end
        local result = predict(req.observation)
        responses:push({ ticket = req.ticket, result = result })
    end
end
local ok, err = xpcall(run, debug.traceback)
if not ok then responses:push({ error = tostring(err) }) end
