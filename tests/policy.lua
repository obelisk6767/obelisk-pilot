-- Corrupt one float in memory. Never write to the pinned model on disk.
local function inject(data, key, value)
    local count, pos = data:match('^PILOT1 %d+ %d+ %d+ %d+ (%d+)\n()')
    local offset, size = nil, 0
    for _ = 1, tonumber(count) do
        local name, rows, cols, next_pos = data:match('^(%S+) (%d+) ?(%d*)\n()', pos)
        if name == key then offset = size end
        size = size + tonumber(rows) * (tonumber(cols) or 1) * 4
        pos = next_pos
    end
    local at = pos + assert(offset)
    return data:sub(1, at - 1) .. value .. data:sub(at + 4)
end

local function check_faults(profile, data, obs)
    local file = assert(io.open('Pilot/' .. profile.engine .. '.lua', 'rb'))
    local source = file:read('*a')
    file:close()
    for name, value in pairs({
        act_score = '\0\0\192\127', -- NaN
        s2_card_score = '\0\0\192\127',
        s2_stop_score = '\0\0\128\127', -- infinity
    }) do
        local request = { ticket = 1, observation = obs }
        local requests, responses = {}, {}
        function requests:demand()
            local next_request = request
            request = false
            return next_request
        end
        function responses:push(reply) self[#self + 1] = reply end
        local bytes = inject(data, name .. '.3.weight', value)
        assert(loadfile('Pilot/worker.lua'))(requests, responses, source, bytes, { portable = true })
        assert(#responses == 1 and not responses[1].result)
        assert(responses[1].error:find('Nonfinite output from ' .. name, 1, true), responses[1].error)
    end
end

local function check(profile)
    local file = assert(io.open('Pilot/' .. profile.weights, 'rb'))
    local data = file:read('*a')
    file:close()
    local fixture = assert(profile.weights:match('^weights/(.+)%.bin$'))
    local cases = dofile('tests/fixtures/' .. fixture .. '.lua')
    local continued = dofile('tests/fixtures/pc5si46r.lua')
    assert(#cases == 64, 'Expected all 64 reference decisions')
    if profile.engine == 'models/cest' then check_faults(profile, data, cases[8].obs) end
    -- The native path also uses portable math on non-Apple hosts.
    local paths = require('ffi').os == 'OSX' and { false, true } or { true }
    for _, portable in ipairs(paths) do
        local predict, backend = dofile('Pilot/' .. profile.engine .. '.lua')(
            data,
            { step = profile.options.step, portable = portable }
        )
        local expected_backend = portable and 'portable' or 'Accelerate'
        assert(backend == expected_backend, 'Expected ' .. expected_backend .. ', got ' .. tostring(backend))
        local start = os.clock()
        local n = #cases
        for i = 1, n do
            local c = cases[i]
            local p = predict(c.obs)
            local mask = 0
            for _, v in ipairs(p.picks) do
                mask = mask + 2 ^ (v - 1)
            end
            assert(
                p.index == c.index and mask == c.mask,
                ('Decision %d: got %d/%d, expected %d/%d'):format(i, p.index, mask, c.index, c.mask)
            )
        end
        print(
            profile.name,
            ('%s: %d/%d greedy decisions match, %.1f CPU ms/decision'):format(
                backend,
                n,
                n,
                (os.clock() - start) * 1000 / n
            )
        )
        local worst, count = 0, 0
        for _, case in ipairs(continued) do
            local expected = assert(case[profile.name])
            local logits = {}
            local p = predict(case.obs, logits)
            assert(p.index == expected.index and #p.picks == 0 and #logits == #expected.logits)
            local sum = 0
            for j, z in ipairs(logits) do
                assert(math.abs(z - expected.logits[j]) < 1e-4)
                sum = sum + math.exp(z - logits[p.index])
            end
            for j, z in ipairs(logits) do
                local pct = 100 * math.exp(z - logits[p.index]) / sum
                worst = math.max(worst, math.abs(pct - expected.percent[j]))
                count = count + 1
            end
        end
        assert(count == 17 and worst < 0.001)
        print(('PC5SI46R: %d action probabilities matched within %.6f percentage points.'):format(count, worst))
    end
end
for _, profile in ipairs(dofile('Pilot/models/profiles.lua')) do
    check(profile)
end
