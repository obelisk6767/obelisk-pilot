local modules, read, config, profiles = ...
local actions = modules('game/actions')
local execute = modules('game/execute')
local scores = modules('game/history')
local restart = modules('game/restart')
local C = { config = config, serial = 0, time = 0, mode = 'Hint', delay = 0.65, count = 0 }
C.stats = modules('game/stats', modules('game/records', profiles), execute.calls, actions.use_blocked)
local function reset_history(game)
    C.history = { free = 0, hand = {}, jokers = {}, last = scores.restore(game, read) }
end
reset_history()

function C.invalidate()
    C.pending, C.plan, C.result, C.signature, C.accepted, C.next_check = nil, nil, nil, nil, nil, 0
end
function C.stop()
    C.countdown = nil
    if C.input then
        C.input:clear()
        C.input:push(false)
    end
    C.input, C.output, C.thread = nil, nil, nil
    C.restarting = nil
    C.invalidate()
end
local function running() return G.GAME and G.STAGES and G.STAGE == G.STAGES.RUN end
local function same_run() return C.run == G.GAME and C.player == G.SETTINGS.profile end

-- Balatro forwards the exact restart arguments to its deferred start_run.
-- A manual start or a loaded save must not inherit permission to play.
function C.sync_run(args)
    local changed = args ~= nil or not same_run()
    local requested = args and args == C.restarting and not args.savetext and C.player == G.SETTINGS.profile
    if C.mode == 'Auto' and (not running() or changed and not requested) then C.set_mode('Hint') end
    if not changed then return end
    C.run, C.player = G.GAME, G.SETTINGS.profile
    C.countdown, C.restarting, C.blocked = nil, nil, nil
    C.invalidate()
    reset_history(C.run)
end
function C.set_mode(mode)
    if mode == 'Auto' then
        if not running() then return end
        C.sync_run()
    end
    C.countdown, C.restarting = nil, nil
    C.mode = mode
    C.error = nil
    C.message = nil
    C.invalidate()
end
function C.fail(err)
    print('[Pilot] ' .. tostring(err))
    C.stop()
    C.mode = 'Hint'
    C.error = 'Paused. Open settings to retry.'
end
function C.select_model(index)
    local profile = assert(profiles[index])
    local adapter = modules(profile.adapter, modules, actions, profile.options or {})
    assert(type(adapter.encode) == 'function', 'Model adapter needs encode(snapshot)')
    C.stop()
    C.profile, C.adapter = profile, adapter
    C.model_index = index
    C.set_mode('Hint')
end
local function start_worker()
    local p = C.profile
    C.input, C.output = love.thread.newChannel(), love.thread.newChannel()
    C.thread = love.thread.newThread(read('worker.lua'))
    C.thread:start(
        C.input,
        C.output,
        read(p.engine .. '.lua'),
        p.weights and read(p.weights) or '',
        p.options or {}
    )
end

-- A pure snapshot signature prevents a reply for one order or card identity
-- from ever being applied to a different arrangement with the same score.
local function signature(s, obs)
    local parts = { tostring(G.GAME), s.phase }
    for _, list in ipairs({ s.hand, s.jokers, s.cons, s.shop, s.vouchers, s.boosters, s.pack }) do
        for _, card in ipairs(list) do
            parts[#parts + 1] = tostring(card)
        end
        parts[#parts + 1] = '.'
    end
    for _, a in ipairs(s.actions) do
        parts[#parts + 1] = a.name
            .. (a.i or '')
            .. '/'
            .. a.mask
            .. '/'
            .. a.lo
            .. '/'
            .. a.hi
            .. '/'
            .. (a.fixed or 0)
    end
    parts[#parts + 1] = s.forced or 0
    local function append(t)
        if type(t) ~= 'table' then
            parts[#parts + 1] = tostring(t)
            return
        end
        if #t > 0 and type(t[1]) == 'number' and type(t[#t]) == 'number' then
            parts[#parts + 1] = table.concat(t, ',')
        else
            local keys = {}
            for k in pairs(t) do
                keys[#keys + 1] = k
            end
            table.sort(keys)
            for _, k in ipairs(keys) do
                parts[#parts + 1] = k
                append(t[k])
            end
        end
    end
    append(obs)
    return table.concat(parts, '|')
end
local function window_ready()
    return (C.mode == 'Auto' and C.config.background)
        or not love.window
        or not love.window.hasFocus
        or love.window.hasFocus()
end
local function allowed() return not C.error and not C.menu and window_ready() and actions.ready() end
local function inspect()
    local s, reason = actions.capture(C.history)
    C.message = reason
    if not s or #s.actions == 0 then return end
    local obs, why = C.adapter.encode(s)
    if not obs then
        C.message = why or 'Unsupported position'
        return
    end
    return s, obs, signature(s, obs)
end

function C.step()
    if not same_run() or not running() or not allowed() or not C.plan then return false end
    local s, _, key = inspect()
    if not s or key ~= C.signature then
        C.invalidate()
        return false
    end
    local plan = execute.validate(s, C.result)
    if not plan or C.blocked == key then
        C.invalidate()
        return false
    end
    C.invalidate()
    C.blocked = key
    C.cooldown = C.time + 0.36
    C.count = C.count + 1
    if not C.stats.execute(C.profile.name, execute.execute, s, plan) then
        C.set_mode('Hint')
        C.message = 'Move unavailable. Change the position.'
        return false
    end
    actions.record(C.history, s, plan.action)
    if C.on_action then C.on_action(s, plan) end
    return true
end

function C.update(dt)
    C.sync_run()
    C.stats.update(dt)
    C.time = C.time + math.min(dt, 0.1)
    if C.output then
        local reply = C.output:pop()
        if reply and reply.error then
            C.fail(reply.error)
            return
        end
        if reply and C.pending and C.pending == reply.ticket then
            if type(reply.result) ~= 'table' then
                C.fail('Provider returned no decision')
                return
            end
            C.pending = nil
            C.result = reply.result
            C.next_check = 0
        end
        if C.thread and C.thread:getError() then
            C.fail(C.thread:getError())
            return
        end
    end
    restart(C, dt, window_ready())
    if C.restarting or C.countdown or not allowed() or C.time < (C.cooldown or 0) then
        C.invalidate()
        return
    end
    if C.next_check and C.time < C.next_check then return end
    C.next_check = C.time + 0.08
    local s, obs, key = inspect()
    if not s then
        C.invalidate()
        return
    end
    if key == C.blocked then
        C.message = 'Waiting for the board to change'
        return
    end
    C.blocked = nil
    if C.signature ~= key then
        C.invalidate()
        C.signature = key
        C.since = C.time
        return
    end
    if C.time - C.since < 0.22 then return end
    if C.result then
        C.plan = execute.validate(s, C.result)
        if not C.plan then
            C.fail('Provider returned an illegal decision')
            return
        end
        C.accepted = C.accepted or C.time
        if C.mode == 'Auto' and C.time >= C.accepted + C.delay then C.step() end
    elseif not C.pending then
        if not C.thread then start_worker() end
        C.serial = C.serial + 1
        C.pending = C.serial
        C.sent = C.time
        C.input:clear()
        C.input:push({ ticket = C.serial, observation = obs })
    elseif C.time - C.sent > 15 then
        C.fail('Prediction timed out')
    end
end

function C.install()
    C.stats.install(C.sync_run)
    -- Reject duplicate shop input before the ledger sees it as a manual action.
    actions.watch_purchases(C.invalidate)
    local evaluate = G.FUNCS.evaluate_play
    G.FUNCS.evaluate_play = function(...)
        local result = evaluate(...)
        -- Scoring fills this buffer before queued payments reach the balance.
        -- Jackdaw snapshots it here, excluding unrelated debits such as The Ox.
        C.history.last = scores.record(G.GAME, hand_chips, mult, G.GAME.dollar_buffer or 0)
        return result
    end
end
C.select_model(config.model or 1)
return C
