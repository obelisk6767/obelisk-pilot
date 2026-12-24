local function check(profile)
    local file = assert(io.open('Pilot/' .. profile.weights, 'rb'))
    local data = file:read('*a')
    file:close()
    local fixture = assert(profile.weights:match('^weights/(.+)%.bin$'))
    local cases = dofile('tests/fixtures/' .. fixture .. '.lua')
    local continued = dofile('tests/fixtures/pc5si46r.lua')
    assert(#cases == 64, 'Expected all 64 reference decisions')
    -- The native path also uses portable math on non-Apple hosts.
    local paths = require('ffi').os == 'OSX' and { false, true } or { true }
    for _, portable in ipairs(paths) do
        local predict = dofile('Pilot/' .. profile.engine .. '.lua')(
            data,
            { step = profile.options.step, portable = portable }
        )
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
            ('Portable=%s: %d/%d greedy decisions match, %.1f CPU ms/decision'):format(
                tostring(portable),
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
