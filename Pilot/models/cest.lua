-- CPU-only, single-position BalatroNet policy. Runs in an isolated LÖVE worker.
-- Storage is contiguous row-major float32. Only live tokens participate in attention.
local ffi, bit = require('ffi'), require('bit')
local function alloc(n) return ffi.new('float[?]', n) end
local function move(dst, src, n) ffi.copy(dst, src, n * 4) end
local function add(dst, src, n)
    for i = 0, n - 1 do
        dst[i] = dst[i] + src[i]
    end
end

-- vDSP uses native-width strides on both Mac architectures. The same model
-- also runs without any system math library on the portable LuaJIT path.
local function accelerate()
    if ffi.os ~= 'OSX' then return end
    ffi.cdef([[
        void vDSP_mtrans(const float*,long,float*,long,unsigned long,unsigned long);
        void vDSP_mmul(const float*,long,const float*,long,float*,long,unsigned long,unsigned long,unsigned long);
    ]])
    return ffi.load('/System/Library/Frameworks/Accelerate.framework/Accelerate')
end
local function product(x, w, y, rows, width, cols)
    for r = 0, rows - 1 do
        for j = 0, cols - 1 do
            local v, a, b = 0, r * width, j * width
            for i = 0, width - 1 do
                v = v + x[a + i] * w[b + i]
            end
            y[r * cols + j] = v
        end
    end
end

local function gelu(x, n)
    for i = 0, n - 1 do
        local v = x[i]
        x[i] = v * 0.5 * (1 + math.tanh(0.7978845608028654 * v * (1 + 0.044715 * v * v)))
    end
    return x
end

local function norm(x, rows, width, scale, bias, film)
    local y = alloc(rows * width)
    for r = 0, rows - 1 do
        local k, sum, ss = r * width, 0, 0
        for i = k, k + width - 1 do
            sum = sum + x[i]
        end
        local mean = sum / width
        for i = k, k + width - 1 do
            ss = ss + (x[i] - mean) ^ 2
        end
        local inv = 1 / math.sqrt(ss / width + 1e-5)
        for j = 0, width - 1 do
            local z = (x[k + j] - mean) * inv
            if scale then z = z * (scale[j] + (film and 1 or 0)) + bias[j] end
            y[k + j] = z
        end
    end
    return y
end

local function attention(qkv, rows, d, heads)
    local size = d / heads
    local scale, stride = 1 / math.sqrt(size), 3 * d
    local out, scores = alloc(rows * d), alloc(rows)
    for r = 0, rows - 1 do
        for h = 0, d - 1, size do
            local m, sum, q = -math.huge, 0, r * stride + h
            for t = 0, rows - 1 do
                local dot, k = 0, t * stride + d + h
                for j = 0, size - 1 do
                    dot = dot + qkv[q + j] * qkv[k + j]
                end
                scores[t] = dot * scale
                m = math.max(m, scores[t])
            end
            for t = 0, rows - 1 do
                scores[t] = math.exp(scores[t] - m)
                sum = sum + scores[t]
            end
            for t = 0, rows - 1 do
                local p, v, a = scores[t] / sum, t * stride + 2 * d + h, r * d + h
                for j = 0, size - 1 do
                    out[a + j] = out[a + j] + p * qkv[v + j]
                end
            end
        end
    end
    return out
end

local function load_tensors(data)
    local pos = 1
    local function line()
        local last = assert(data:find('\n', pos, true), 'Incomplete weight header')
        local row = data:sub(pos, last - 1)
        pos = last + 1
        return row
    end
    local step, d, heads, layers, count = line():match('^PILOT1 (%d+) (%d+) (%d+) (%d+) (%d+)$')
    assert(step and ffi.abi('le'), 'Expected a little-endian PILOT1 file')
    d, heads, layers = tonumber(d), tonumber(heads), tonumber(layers)
    assert(d > 0 and d <= 2048 and heads > 0 and d % heads == 0 and layers <= 32)
    local offsets, sizes, total = {}, {}, 0
    for i = 1, tonumber(count) do
        local name, a, b = line():match('^(%S+) (%d+) ?(%d*)$')
        a, b = tonumber(a), tonumber(b) or 1
        assert(name and not offsets[name] and a > 0 and b > 0, 'Invalid tensor')
        offsets[name], sizes[name] = total, { a, b }
        total = total + a * b
    end
    assert(#data - pos + 1 == total * 4, 'Incomplete or incompatible weights')
    local buffer = alloc(total)
    move(buffer, ffi.cast('const char*', data) + pos - 1, total)
    local w = { buffer = buffer }
    for name, offset in pairs(offsets) do
        w[name] = buffer + offset
    end
    return w, sizes, d, heads, layers, tonumber(step)
end

return function(bytes, options)
    local w, sh, d, heads, layers, step = load_tensors(bytes)
    local dsp
    if not (options and options.portable) then
        local ok, lib = pcall(accelerate)
        if ok then dsp = lib end
    end
    local transposed = {}
    if options and options.step then assert(options.step == step, 'Unexpected model update') end
    local id, cd = sh.table[2], sh['cond_deck.weight'][2]
    local function check(key, a, b)
        local shape = sh[key]
        assert(shape and shape[1] == a and shape[2] == (b or 1), 'Invalid tensor ' .. key)
        return w[key]
    end
    check('table', 512, id)
    check('type_emb.weight', 13, d)
    check('cond_deck.weight', 16, cd)
    check('cond_stake.weight', 9, cd)
    local function linear(name, x, n, input, output)
        local k = name .. '.weight'
        local cols = output or sh[k][1]
        local y = alloc(n * cols)
        local matrix = check(k, cols, input)
        if dsp then
            if not transposed[k] then
                transposed[k] = alloc(cols * input)
                dsp.vDSP_mtrans(matrix, 1, transposed[k], 1, input, cols)
            end
            dsp.vDSP_mmul(x, 1, transposed[k], 1, y, 1, n, cols, input)
        else
            product(x, matrix, y, n, input, cols)
        end
        if w[name .. '.bias'] then
            local b = check(name .. '.bias', cols)
            for r = 0, n - 1 do
                add(y + r * cols, b, cols)
            end
        end
        return y
    end
    local function head(name, x, n, width, out)
        local t = linear(name .. '.1', norm(x, n, width), n, width, d)
        local values = linear(name .. '.3', gelu(t, n * d), n, d, out)
        for i = 0, n * out - 1 do
            if not (math.abs(values[i]) < math.huge) then error('Nonfinite output from ' .. name) end
        end
        return values
    end
    local function trunk(obs)
        local nt, slot = #obs.tokens, {}
        local inp, extra = alloc(nt * (id + 32)), alloc(64)
        for row, tok in ipairs(obs.tokens) do
            slot[tok[1]] = (row - 1) * d
            local dest = inp + (row - 1) * (id + 32)
            for _, key in ipairs(tok[3]) do
                assert(key >= 0 and key < 512 and key % 1 == 0)
                if key ~= 0 then add(dest, w.table + key * id, id) end
            end
            for j = 1, 32 do
                dest[id + j - 1] = tok[4][j] or 0
            end
        end
        assert(slot[0] == 0)
        local x = linear('in_proj', inp, nt, id + 32, d)
        for r, tok in ipairs(obs.tokens) do
            assert(tok[2] >= 1 and tok[2] <= 12 and tok[2] % 1 == 0)
            add(x + (r - 1) * d, w['type_emb.weight'] + tok[2] * d, d)
        end
        for j = 1, 64 do
            extra[j - 1] = obs.extra[j] or 0
        end
        add(x, linear('global_extra_proj', extra, 1, 64, d), d)
        x = norm(x, nt, d, check('in_norm.weight', d), check('in_norm.bias', d))
        local c = alloc(cd)
        local deck, stake = unpack(obs.cond)
        assert(deck >= 0 and deck <= 15 and stake >= 0 and stake <= 8 and deck % 1 == 0 and stake % 1 == 0)
        move(c, w['cond_deck.weight'] + deck * cd, cd)
        add(c, w['cond_stake.weight'] + stake * cd, cd)
        c = linear('cond_mlp.2', gelu(linear('cond_mlp.0', c, 1, cd, cd), cd), 1, cd, cd)
        for layer = 0, layers - 1 do
            local p = 'blocks.' .. layer .. '.'
            local film = linear(p .. 'film', c, 1, cd, 4 * d)
            local h = norm(x, nt, d, film, film + d, true)
            local qkv = linear(p .. 'qkv', h, nt, d, 3 * d)
            add(x, linear(p .. 'proj', attention(qkv, nt, d, heads), nt, d, d), nt * d)
            h = norm(x, nt, d, film + 2 * d, film + 3 * d, true)
            local ff = sh[p .. 'ff1.weight'][1]
            local t = linear(p .. 'ff1', h, nt, d, ff)
            add(x, linear(p .. 'ff2', gelu(t, nt * ff), nt, ff, d), nt * d)
        end
        return norm(x, nt, d, check('out_norm.weight', d), check('out_norm.bias', d)), slot
    end
    local function choose(obs, h, slot, logits)
        local n = #obs.actions
        local refs, verbs = alloc(n * 2 * d), alloc(n * id)
        for i, a in ipairs(obs.actions) do
            local verb, src, aux = unpack(a)
            assert(verb >= 0 and verb < 21 and verb % 1 == 0)
            move(verbs + (i - 1) * id, w.table + (419 + verb) * id, id)
            move(refs + (i - 1) * 2 * d, h + assert(slot[src]), d)
            move(refs + (i - 1) * 2 * d + d, h + assert(slot[aux]), d)
        end
        local features = linear('verb_proj', verbs, n, id, d)
        add(features, linear('act_refs', refs, n, d * 2, d), n * d)
        local ctx = linear('act_ctx', h, 1, d, d)
        for i = 0, n - 1 do
            add(features + i * d, ctx, d)
        end
        local scores = head('act_score', features, n, d, 1)
        local best = 1
        for i = 1, n do
            if logits then logits[i] = scores[i - 1] end
            if scores[i - 1] > scores[best - 1] then best = i end
        end
        return best, features
    end
    local function decode(obs, h, slot, index, features)
        local a = obs.actions[index]
        local lo, hi, mask = a[4], a[5], a[6]
        if hi == 0 then return {} end
        local picks, chosen, counts, last = {}, {}, alloc(17), 0
        local sum = alloc(d)
        local function pick(i)
            local rank, suit = unpack(obs.meta[i])
            picks[#picks + 1], chosen[i] = i, true
            add(sum, h + slot[i], d)
            if rank >= 0 then counts[rank] = counts[rank] + 1 end
            for s = 0, 3 do
                if bit.band(suit, 2 ^ s) ~= 0 then counts[13 + s] = counts[13 + s] + 1 end
            end
        end
        if obs.forced > 0 and bit.band(mask, 2 ^ (obs.forced - 1)) ~= 0 then pick(obs.forced) end
        for k = 0, 4 do
            if #picks >= hi then break end
            local valid = {}
            for i = last + 1, 16 do
                if not chosen[i] and bit.band(mask, 2 ^ (i - 1)) ~= 0 then valid[#valid + 1] = i end
            end
            local n = #valid - math.max(0, lo - #picks - 1)
            if n == 0 then break end
            assert(n > 0)
            local tail = 3 * d
            local input = alloc(tail + 25)
            move(input, h, d)
            move(input + d, features + (index - 1) * d, d)
            for j = 0, d - 1 do
                input[2 * d + j] = sum[j] / math.max(1, #picks)
            end
            for j = 0, 16 do
                input[tail + j] = counts[j] / 4
            end
            input[tail + 17 + k] = 1
            input[tail + 22], input[tail + 23], input[tail + 24] = lo / 5, hi / 5, #picks / 5
            local q = head('s2_query', input, 1, tail + 25, d)
            local matches = alloc(n * 4)
            for j = 1, n do
                local rank, suit = unpack(obs.meta[valid[j]])
                local off = (j - 1) * 4
                if rank >= 0 then
                    matches[off] = math.min(counts[rank], 4) / 4
                    if counts[(rank + 12) % 13] + counts[(rank + 1) % 13] > 0 then matches[off + 1] = 1 end
                end
                for s = 0, 3 do
                    if bit.band(suit, 2 ^ s) ~= 0 and counts[13 + s] > 0 then matches[off + 2] = 1 end
                end
            end
            local cards = linear('s2_match_proj', matches, n, 4, d)
            for j = 1, n do
                add(cards + (j - 1) * d, h + slot[valid[j]], d)
                add(cards + (j - 1) * d, q, d)
            end
            local scores = head('s2_card_score', cards, n, d, 1)
            local best = 1
            for i = 2, n do
                if scores[i - 1] > scores[best - 1] then best = i end
            end
            if #picks >= lo and head('s2_stop_score', q, 1, d, 1)[0] > scores[best - 1] then break end
            last = valid[best]
            pick(last)
        end
        assert(#picks >= lo and #picks <= hi)
        table.sort(picks)
        return picks
    end
    -- Offline checks can supply a table for the legal action scores.
    local function predict(obs, logits)
        local h, slot = trunk(obs)
        local index, features = choose(obs, h, slot, logits)
        return { index = index, picks = decode(obs, h, slot, index, features) }
    end
    return predict, dsp and 'Accelerate' or 'portable'
end
