local _, ns = ...
local R = {DAYS = 7, BUCKETS = 30}
ns.AccountingArchive = R
local A, P = ns.Accounting, ns.AccountingPool
local DAY = 86400
local function lastAt(event)
    return math.max(event.at or 0, event.to or 0)
end
function R.Purchase(event)
    if not event then return nil end
    if event.kind == "buy" then return event end
    if event.kind == "open" then return event.chain end
    return nil
end
function R.PaidUnit(buy)
    if not buy or not buy.cost or (buy.count or 0) <= 0 or not (buy.basis == nil or buy.basis == "own") then return nil end
    return buy.cost / buy.count
end
function R.NewYield()
    return {count = 0, out = {}, costed = 0, cost = 0, paid = {}}
end
function R.AddYield(y, count, outputs, cost)
    y.count = y.count + count
    for _, output in ipairs(outputs) do
        local entry = y.out[output.itemID]
        if not entry then entry = {units = 0, hits = 0}; y.out[output.itemID] = entry end
        entry.units, entry.hits = entry.units + output.count, entry.hits + count
    end
    if cost then
        y.costed, y.cost = y.costed + count, y.cost + cost
        for _, output in ipairs(outputs) do y.paid[output.itemID] = (y.paid[output.itemID] or 0) + output.count end
    end
end
local function yieldOf(list, key)
    local y = list[key]
    if not y then y = R.NewYield(); list[key] = y end
    return y
end
local function bucket(archive, at)
    archive.days = archive.days or {}
    local day = math.floor(at / DAY)
    local b = archive.days[day]
    if not b then b = {invested = 0, purchases = 0, sold = 0, sales = 0, to = 0}; archive.days[day] = b end
    b.to = math.max(b.to or 0, at)
    return b
end
local function age(archive, now)
    local oldest = math.floor(now / DAY) - R.BUCKETS
    for day, b in pairs(archive.days or {}) do
        if day < oldest then
            local e = archive.earlier or {invested = 0, purchases = 0, sold = 0, sales = 0, to = 0}
            e.invested, e.purchases = e.invested + b.invested, e.purchases + b.purchases
            e.sold, e.sales, e.to = e.sold + b.sold, e.sales + b.sales, math.max(e.to or 0, b.to or day * DAY)
            archive.earlier = e
            archive.days[day] = nil
        end
    end
end
function R.Totals(book, since)
    local archive = book.archive
    if not archive then return nil end
    local t, any = {invested = 0, purchases = 0, sold = 0, sales = 0, to = 0}, false
    local function add(b, to)
        t.invested, t.purchases, t.sold, t.sales = t.invested + b.invested, t.purchases + b.purchases,
            t.sold + b.sold, t.sales + b.sales
        t.to, any = math.max(t.to, to), true
    end
    for day, b in pairs(archive.days or {}) do
        local to = b.to or day * DAY
        if to >= since then add(b, to) end
    end
    if archive.earlier and (since or 0) <= 0 then add(archive.earlier, archive.earlier.to or 0) end
    return any and t or nil
end
local function cutOf(list, before)
    local cut, top = math.huge, 0
    for _, entry in ipairs(list) do
        for _, event in ipairs(entry.book.events) do
            top = math.max(top, event.id or 0)
            if lastAt(event) >= before and (event.id or 0) - 1 < cut then cut = (event.id or 0) - 1 end
        end
    end
    if cut == math.huge then cut = top end
    local moved = true
    while moved do
        moved = false
        for _, entry in ipairs(list) do
            for _, event in ipairs(entry.book.events) do
                if event.id > cut and (event.kind == "reverse" or event.kind == "count") and event.target
                    and event.target <= cut then
                    cut, moved = event.target - 1, true
                end
            end
        end
    end
    return cut
end
local function prefix(book, cut)
    local events = {}
    for _, event in ipairs(book.events) do
        if event.id <= cut then events[#events + 1] = event end
    end
    return {events = events, fee = book.fee, archive = book.archive, unassignedSales = book.unassignedSales,
        trackAll = book.trackAll}
end
local function chainOpen(chain)
    return chain ~= nil and chain.state ~= "lost" and chain.processed < chain.count
end
local function batchOpen(batch)
    return batch ~= nil and batch.count - batch.sold - batch.used > 0
end
local function logged()
    local ids = {}
    for _, entry in ipairs(ns.DisenchantLog.Root().entries) do
        if entry.kind == "disenchant" and entry.ledger then ids[entry.ledger] = true end
    end
    return ids
end
local function foldYields(archive, p, part, gone, rows)
    archive.yields = archive.yields or {}
    local yields, inLog = archive.yields, logged()
    for _, event in ipairs(part.events) do
        local method = event.kind == "disenchant" and "disenchant" or (event.kind == "convert" and event.method)
        if gone[event.id] and method and not p.reversed[event.id] and event.outputs then
            if method == "disenchant" and not inLog[event.id] then
                local input = event.inputs and event.inputs[1]
                local buy = R.Purchase(p.byEvent[event.target or (input and input.chain) or event.chain or 0])
                if buy and buy.itemID then
                    yields.disenchant = yields.disenchant or {}
                    local y = yieldOf(yields.disenchant, buy.itemID)
                    y.link, y.level, y.quality, y.band = y.link or buy.link, y.level or buy.level, y.quality or buy.quality,
                        y.band or buy.band
                    local unit = R.PaidUnit(buy)
                    R.AddYield(y, 1, event.outputs, unit)
                end
            elseif method == "prospect" or method == "mill" then
                local source, units, cost = nil, 0, 0
                for _, input in ipairs(event.inputs or {}) do
                    local buy = input.chain and R.Purchase(p.byEvent[input.chain])
                    source = source or input.itemID or (buy and buy.itemID)
                    units = units + (input.count or 0)
                    local unit = R.PaidUnit(buy)
                    cost = cost and unit and cost + unit * (input.count or 0) or nil
                end
                if source and units > 0 then
                    yields[method] = yields[method] or {}
                    R.AddYield(yieldOf(yields[method], source), units / (ns.Prospect and ns.Prospect.OPERATION or 5),
                        event.outputs, cost)
                end
            end
        end
    end
    for _, row in ipairs(rows) do
        if row.kind == "craft" and row.product then
            yields.craft = yields.craft or {}
            local c = yields.craft[row.product]
            if not c then
                c = {count = 0, gotSum = 0, gotCount = 0, costed = 0, cost = 0, sum = 0}
                yields.craft[row.product] = c
            end
            c.count = c.count + row.count
            if row.got then c.gotSum, c.gotCount = c.gotSum + row.got, c.gotCount + row.count end
            if row.got and row.invested then
                c.costed, c.cost, c.sum = c.costed + row.count, c.cost + row.invested, c.sum + row.got - row.invested
            end
        end
    end
end
local function foldDays(archive, p, part, gone)
    for _, event in ipairs(part.events) do
        if gone[event.id] and not p.reversed[event.id] then
            local buy = R.Purchase(event)
            if buy then
                local chain = p.byChain[event.id]
                if chain and chain.state ~= "lost" and chain.stage ~= "sent" then
                    local b = bucket(archive, event.at or chain.at)
                    b.purchases = b.purchases + 1
                    if buy.basis == nil or buy.basis == "own" then b.invested = b.invested + chain.cost end
                end
            elseif event.kind == "sale" then
                local sale = p.bySale[event.id]
                if sale then
                    local b = bucket(archive, sale.at)
                    b.sales, b.sold = b.sales + 1, b.sold + sale.net
                end
            end
        end
    end
end
local function carryChain(chain, shared)
    return {itemID = chain.itemID, link = chain.link, suffix = chain.suffix, count = chain.count, cost = chain.cost,
        owner = chain.owner, level = chain.level, quality = chain.quality, band = chain.band, at = chain.at,
        source = chain.source, basis = chain.basis, from = chain.from, plan = chain.plan, method = chain.method,
        state = chain.state, received = chain.received, processed = chain.processed,
        pool = shared and {state = shared.state, received = shared.received, processed = shared.processed} or nil}
end
local function carryBatch(batch, index, est, shared, sharedEst)
    return {index = index, itemID = batch.itemID, count = batch.count, cost = batch.cost, sold = batch.sold,
        soldCost = batch.soldCost, used = batch.used, usedCost = batch.usedCost, chain = batch.chain, at = batch.at,
        method = batch.method, est = not batch.cost and est or nil,
        pool = shared and {cost = shared.cost, sold = shared.sold, soldCost = shared.soldCost, used = shared.used,
            usedCost = shared.usedCost, est = not shared.cost and sharedEst or nil} or nil}
end
local function foldBook(book, cut, pool, poolEst, now)
    local part = prefix(book, cut)
    if #part.events == 0 then return end
    local p = A.Project(part, 0, now)
    local rows, est = ns.AccountingFeed.Rows(part, p)
    local opens, kept, gone = {}, {}, {}
    local function open(id, at)
        local event = opens[id]
        if not event then
            event = {id = id, kind = "open", at = at, source = "archive"}
            opens[id] = event
        end
        return event
    end
    for _, chain in ipairs(p.chains) do
        local shared = pool and pool.byChain[chain.id]
        if chainOpen(chain) or chainOpen(shared) then open(chain.id, chain.at).chain = carryChain(chain, shared) end
    end
    for _, batch in ipairs(p.batches) do
        local shared = pool and pool.byBatch[batch.id]
        if batchOpen(batch) or batchOpen(shared) then
            local eventID, index = batch.id:match("^(%d+):(%d+)$")
            local event = open(tonumber(eventID), batch.at)
            event.batches = event.batches or {}
            event.batches[#event.batches + 1] = carryBatch(batch, tonumber(index), est[batch.id], shared,
                poolEst and poolEst[batch.id])
        end
    end
    for _, event in ipairs(part.events) do
        local sale = event.kind == "sale" and p.bySale[event.id]
        local purchase = event.kind == "buy" or (event.kind == "open" and event.chain ~= nil)
        if sale and not sale.count and not p.reversed[event.id] then kept[event.id] = event
        elseif not (purchase and opens[event.id] and opens[event.id].chain) then gone[event.id] = true end
    end
    local archive = book.archive or {through = 0}
    archive.items = archive.items or {}
    for id in pairs(p.materials) do archive.items[id] = true end
    foldDays(archive, p, part, gone)
    foldYields(archive, p, part, gone, rows)
    archive.through = math.max(archive.through or 0, cut)
    age(archive, now)
    local events = {}
    for _, event in pairs(opens) do
        if event.batches then table.sort(event.batches, function(a, b) return a.index < b.index end) end
        events[#events + 1] = event
    end
    for _, event in pairs(kept) do events[#events + 1] = event end
    table.sort(events, function(a, b) return a.id < b.id end)
    for _, event in ipairs(book.events) do
        if event.id > cut then events[#events + 1] = event end
    end
    book.archive, book.events = archive, events
end
function R.FoldLog(before, units)
    local L = ns.DisenchantLog
    local root = L.Root()
    local live = {}
    for _, book in pairs(ns.Store.DB().ledger and ns.Store.DB().ledger.characters or {}) do
        for _, event in ipairs(book.events) do if event.kind ~= "open" then live[event.id] = true end end
    end
    local cancelled = L.Cancelled()
    local summary = root.summary or {before = 0, items = {}}
    local removed, out, folded = {}, {}, 0
    for _, entry in ipairs(root.entries) do
        if entry.kind == "disenchant" and (entry.at or 0) < before and not (entry.ledger and live[entry.ledger]) then
            removed[entry.id] = true
            folded = folded + 1
            if not cancelled[entry.id] and entry.outputs and entry.itemID then
                local y = yieldOf(summary.items, entry.itemID)
                y.level, y.quality, y.band = y.level or entry.level, y.quality or entry.quality, y.band or entry.band
                R.AddYield(y, 1, entry.outputs, entry.chain and units[entry.chain])
            end
        end
    end
    for _, entry in ipairs(root.entries) do
        if removed[entry.id] or (entry.kind == "cancel" and removed[entry.target]) then
            if entry.kind == "cancel" then folded = folded + 1 end
        else out[#out + 1] = entry end
    end
    if folded == 0 then return 0 end
    summary.before = math.max(summary.before or 0, before)
    root.summary, root.entries = summary, out
    return folded
end
function R.PaidUnits()
    local units = {}
    for _, book in pairs(ns.Store.DB().ledger and ns.Store.DB().ledger.characters or {}) do
        for _, event in ipairs(book.events) do
            local unit = R.PaidUnit(R.Purchase(event))
            if unit then units[event.id] = unit end
        end
    end
    return units
end
function R.Run(now)
    now = now or time()
    local before = now - R.DAYS * DAY
    local units = R.PaidUnits()
    local list, total = P.Books("account"), 0
    local cut = cutOf(list, before)
    local pool, poolEst
    if cut > 0 then
        local parts = {}
        for index, entry in ipairs(list) do parts[index] = {book = prefix(entry.book, cut), owner = entry.owner} end
        local book = P.Build(parts)
        pool = A.Project(book, 0, now)
        poolEst = select(2, ns.AccountingFeed.Rows(book, pool))
    end
    local changed = false
    for _, entry in ipairs(list) do
        if cut > (entry.book.archive and entry.book.archive.through or 0) then
            local count = #entry.book.events
            foldBook(entry.book, cut, pool, poolEst, now)
            total, changed = total + math.max(0, count - #entry.book.events), true
        end
    end
    local log = R.FoldLog(before, units)
    total = total + log
    if changed or log > 0 then
        if ns.AccountingFeed then ns.AccountingFeed.Reset() end
        A.Changed()
    end
    return total
end
function R.Progress(book)
    if type(book) ~= "table" then return 0 end
    local top = type(book.archive) == "table" and tonumber(book.archive.through) or 0
    for _, event in ipairs(type(book.events) == "table" and book.events or {}) do
        if type(event) == "table" and (tonumber(event.id) or 0) > top then top = tonumber(event.id) end
    end
    return top or 0
end
local frame = ns.NewFrame("Frame")
ns.Listen(frame, "PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
    if ns.Guard and ns.Guard.state ~= "ok" then return end
    R.Run()
end)
