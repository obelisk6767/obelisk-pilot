-- One small, append-only ledger per game profile. A run ID may settle only once.
local profiles = ... or {}
local records = {}
local aliases = {}
for _, profile in ipairs(profiles) do
    if profile.legacy_name then aliases[profile.legacy_name] = profile.name end
end

-- Preserve the append-only TSV. Normalize equivalent names only when reading.
function records.model_name(name) return aliases[name] or name end

local cache = {}
local function ingest(book, id, model, deck, stake, outcome)
    if book.done[id] then return end
    book.done[id] = outcome
    if outcome ~= 'win' and outcome ~= 'loss' then return end
    model = records.model_name(model)
    local key = model .. '\t' .. deck .. '\t' .. stake
    local row = book.groups[key]
    if not row then
        row = { model = model, deck = deck, stake = stake, win = 0, loss = 0 }
        book.groups[key] = row
        book.rows[#book.rows + 1] = row
        table.sort(book.rows, function(a, b)
            if a.model ~= b.model then return a.model < b.model end
            if a.deck ~= b.deck then return a.deck < b.deck end
            return a.stake < b.stake
        end)
    end
    row[outcome] = row[outcome] + 1
    book[outcome] = book[outcome] + 1
end

function records.get(profile)
    if cache[profile] then return cache[profile] end
    local path = tostring(profile) .. '/pilot-results.tsv'
    local book = { path = path, rows = {}, groups = {}, done = {}, win = 0, loss = 0 }
    cache[profile] = book
    if love.filesystem.getInfo(path) then
        local data = love.filesystem.read(path)
        if not data then
            book.error = 'Could not read results'
            return book
        end
        -- A failed append may leave half a row. Keep the next row separate.
        book.needs_newline = data:find('[^\r\n]$') ~= nil
        for line in data:gmatch('[^\r\n]+') do
            local id, model, deck, stake, outcome =
                line:match('^([%w_-]+)\t([^\t]+)\t([^\t]+)\t(%d+)\t(%a+)\t%d+\t[^\t]*\t%d+$')
            if id then ingest(book, id, model, deck, tonumber(stake), outcome) end
        end
    end
    return book
end

function records.finish(run, outcome, timestamp)
    -- An append can fail after reaching disk. Reconcile by run ID before retrying.
    if cache[run.profile] and cache[run.profile].error then cache[run.profile] = nil end
    local book = records.get(run.profile)
    if book.error then return nil, book.error end
    if book.done[run.id] then return book.done[run.id] end
    local line = table.concat(
        { run.id, run.model, run.deck, run.stake, outcome, run.moves, run.seed, timestamp or os.time() },
        '\t'
    ) .. '\n'
    if not love.filesystem.getInfo(book.path) then
        line = 'run_id\tmodel\tdeck\tstake\tresult\tmoves\tseed\tunix_time\n' .. line
    elseif book.needs_newline then
        line = '\n' .. line
    end
    local ok, err = love.filesystem.append(book.path, line)
    if not ok then
        book.error = 'Could not save result'
        return nil, err or book.error
    end
    book.needs_newline = false
    ingest(book, run.id, run.model, run.deck, run.stake, outcome)
    return outcome
end
return records
