-- An action belongs to the model only while the validated plan is executing.
local records, calls, use_blocked = ...
local S = {}
local serial, executing = 0, false
local pending = {}
local function field(s) return type(s) == 'string' and #s > 0 and not s:find('%c') end
local function current()
    if G.STAGE == G.STAGES.RUN and G.GAME and G.GAME == S.game then return G.GAME.pilot_run end
end
local function complete(run, result)
    if run.state ~= 'active' then return end
    -- Keep exclusions for previously tracked runs so an older save cannot
    -- later attribute the same mixed game to a single model.
    if run.moves == 0 then
        run.state = result
        return
    end
    local timestamp = os.time()
    local saved, err = records.finish(run, result, timestamp)
    run.state = saved or 'pending'
    if not saved then
        print('[Pilot] Retrying unsaved result: ' .. tostring(err))
        local jobs = pending[run.profile] or {}
        pending[run.profile] = jobs
        jobs[run.id] = { run = run, result = result, timestamp = timestamp, wait = 1 }
    end
end

-- Quitting loses every pending write, including ones from another profile.
function S.unsaved() return next(pending) ~= nil end

-- Keep retrying even if the player starts another run or switches profiles.
local function retry(dt)
    for profile, jobs in pairs(pending) do
        for id, job in pairs(jobs) do
            job.wait = job.wait - dt
            if job.wait <= 0 then
                local saved = records.finish(job.run, job.result, job.timestamp)
                if saved then
                    job.run.state = saved
                    jobs[id] = nil
                else
                    job.wait = 5
                end
            end
        end
        if not next(jobs) then pending[profile] = nil end
    end
end

-- A save rewritten after play with Pilot disabled will retain stale ownership.
-- Match the saved turn, pending action and card order before resuming it.
local function checkpoint(save)
    local g = save.GAME
    local r = g.current_round or {}
    local a = save.ACTION or {}
    local fields = {
        save.STATE or 0,
        g.round or 0,
        g.hands_played or 0,
        g.skips or 0,
        g.dollars or 0,
        g.chips or 0,
        g.blind_on_deck or '-',
        r.discards_used or 0,
        r.reroll_cost or 0,
        a.type or '-',
        a.card or 0,
    }
    for _, name in ipairs({
        'hand',
        'deck',
        'jokers',
        'consumeables',
        'shop_jokers',
        'shop_booster',
        'shop_vouchers',
        'pack_cards',
    }) do
        local area = save.cardAreas and save.cardAreas[name]
        fields[#fields + 1] = '/'
        for _, card in ipairs(area and area.cards or {}) do
            fields[#fields + 1] = card.sort_id or 0
        end
    end
    return table.concat(fields, ',')
end

local function start(continued, verified)
    local g = G.GAME
    local center = g.selected_back and g.selected_back.effect and g.selected_back.effect.center
    local deck = center and center.key
    local seed = g.pseudorandom and g.pseudorandom.seed
    local profile = G.SETTINGS.profile
    S.game = g
    S.drag = nil
    local saved = g.pilot_run
    g.pilot_run = nil
    if not field(deck) or not field(seed) or not profile or type(g.stake) ~= 'number' then return end
    if continued then
        if
            not verified
            or type(saved) ~= 'table'
            or saved.version ~= 1
            or saved.profile ~= profile
            or saved.seed ~= seed
            or saved.deck ~= deck
            or saved.stake ~= g.stake
            or not field(saved.id)
            or type(saved.moves) ~= 'number'
            or saved.moves < 0
            or saved.moves > 0 and not field(saved.model)
        then
            return
        end
        saved.checkpoint = nil
        local job = pending[profile] and pending[profile][saved.id]
        saved.state = records.get(profile, true).done[saved.id] or saved.state
        g.pilot_run = job and job.run or saved
        return
    end
    -- A manually entered seed can be replayed many times. Never consume game RNG.
    serial = serial + 1
    local id = ('%d-%d-%d'):format(os.time(), math.floor(love.timer.getTime() * 1000000), serial)
    g.pilot_run = {
        version = 1,
        id = id,
        profile = profile,
        seed = seed,
        deck = deck,
        stake = g.stake,
        moves = 0,
        state = 'active',
    }
end

function S.manual()
    local run = current()
    if run and not executing then complete(run, 'manual') end
end

function S.execute(model, execute, s, plan)
    local run = current()
    if not run or run.state ~= 'active' then return execute(s, plan) end
    -- Some callbacks save synchronously, including opening a booster.
    local old = run.model
    local mixed = old and old ~= model
    if not field(model) then
        S.manual()
        return execute(s, plan)
    end
    run.model = old or model
    run.moves = run.moves + 1
    if mixed then run.state = 'mixed' end
    executing = true
    local ok, result = pcall(execute, s, plan)
    executing = false
    if not ok or not result then
        run.moves, run.model, run.state = run.moves - 1, old, 'active'
        if not ok then
            S.manual()
            error(result)
        end
        return false
    end
    if mixed then
        run.state = 'active'
        complete(run, 'mixed')
    end
    return result
end

function S.update(dt)
    if next(pending) then retry(dt or 0) end
    local run = current()
    if not run or run.state ~= 'active' then return end
    -- Detect mouse and gamepad reordering. Simply inspecting a card is harmless.
    local card = G.CONTROLLER and G.CONTROLLER.dragging and G.CONTROLLER.dragging.target
    local prev = S.drag
    if prev and prev.card.area == prev.area and prev.area.cards[prev.index] ~= prev.card then
        S.manual()
        return
    end
    S.drag = nil
    if card and card.area and (card.area == G.hand or card.area == G.jokers or card.area == G.consumeables) then
        for i, v in ipairs(card.area.cards) do
            if v == card then
                S.drag = { card = v, area = card.area, index = i }
                break
            end
        end
    end
    -- Balatro sets won even on a failed final boss. Only a clear sets win_notified.
    if G.GAME.win_notified then
        complete(run, 'win')
    elseif G.STATE == G.STATES.GAME_OVER then
        complete(run, 'loss')
    end
end

function S.view(retry_read)
    local profile = G.SETTINGS.profile or 1
    local book, run = records.get(profile, retry_read), current()
    -- A failed read during Continue may have hidden an earlier result or exclusion.
    if run and run.profile == profile and run.state == 'active' then run.state = book.done[run.id] or run.state end
    return book, run
end

local function observe(name)
    local fn = G.FUNCS[name]
    if not fn then return end
    G.FUNCS[name] = function(...)
        -- Shop purchases are deferred and may be rejected for lack of space.
        if name == 'buy_from_shop' then
            local result = fn(...)
            if result ~= false then S.manual() end
            return result
        end
        local event, second, third = ...
        local card = name == 'use_card' and event and event.config and event.config.ref_table
        -- Let the game warn and restore the button without recording a move.
        if card and use_blocked(card) then return fn(...) end
        -- Pack and boss tags trigger after the skip callback has returned.
        local automatic = (name == 'discard_cards_from_highlighted' and second)
            or (name == 'use_card' and (second or third or (card and card.from_tag)))
            or (name == 'reroll_boss' and G.from_boss_tag)
        if not automatic then S.manual() end
        return fn(...)
    end
end

function S.install(on_start)
    local native = G.start_run
    function G:start_run(args, ...)
        local save = args and args.savetext
        local saved = save and save.GAME and save.GAME.pilot_run
        local verified = type(saved) == 'table' and saved.checkpoint == checkpoint(save)
        local result = native(self, args, ...)
        start(save ~= nil, verified)
        if on_start then on_start(args or {}) end
        return result
    end
    local write = save_run
    save_run = function(...)
        local result = write(...)
        local save = G.culled_table
        local run = save and save.GAME and save.GAME.pilot_run
        if run and run.state == 'active' and not G.F_NO_SAVING then run.checkpoint = checkpoint(save) end
        return result
    end
    local watched = { sort_hand_suit = true, sort_hand_value = true }
    for _, name in pairs(calls) do
        watched[name] = true
    end
    for name in pairs(watched) do
        observe(name)
    end
end
return S
