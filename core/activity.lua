local _, ns = ...
local A = {}
ns.Activity = A
A.limits = {markets = 4, items = 2048, records = 18, days = 180, samples = 24}
A.TIERS = {{days = 7, span = 1, mark = "d"}, {days = 28, span = 7, mark = "w"}, {days = 180, span = 30, mark = "m"}}
function A.On()
    return ns.Store.DB().history ~= false
end
function A.Slot(at, now)
    local age, day = now - at, math.floor(at / 86400)
    for _, tier in ipairs(A.TIERS) do
        if age < tier.days * 86400 then return tier.mark .. math.floor(day / tier.span) end
    end
    return nil
end
local function median(list)
    if #list == 0 then return nil end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local total, seen = 0, 0
    for _, entry in ipairs(list) do total = total + entry[2] end
    for i, entry in ipairs(list) do
        seen = seen + entry[2]
        if seen * 2 > total then return entry[1] end
        if seen * 2 == total then return list[i + 1] and (entry[1] + list[i + 1][1]) / 2 or entry[1] end
    end
    return list[#list][1]
end
local function push(list, value)
    list = list or {}
    list[#list + 1] = value
    while #list > A.limits.samples do table.remove(list, 1) end
    return list
end
local function plain(values)
    local list = {}
    for _, value in ipairs(values) do list[#list + 1] = {value, 1} end
    return median(list)
end
local FLOW = {"added", "addedUnits", "gone", "goneUnits", "early", "earlyUnits"}
local function absorb(record, sample)
    record.n = (record.n or 0) + 1
    record.at, record.scanID = sample.at, sample.scanID
    if sample.price then
        record.pv = push(record.pv, sample.price)
        record.price = plain(record.pv)
        record.low = math.min(record.low or sample.price, sample.price)
        record.high = math.max(record.high or sample.price, sample.price)
    end
    if sample.units then
        record.uv = push(record.uv, sample.units)
        record.units, record.lots = plain(record.uv), sample.lots
    end
    local flow = sample.flow
    if flow then
        record.compared = (tonumber(record.compared) or 0) + 1
        record.from = record.from or flow.from
        record.added = (record.added or 0) + flow.added
        record.addedUnits = (record.addedUnits or 0) + flow.addedUnits
        record.gone = (record.gone or 0) + flow.gone
        record.goneUnits = (record.goneUnits or 0) + flow.goneUnits
        record.early = (record.early or 0) + flow.beforeExpiry
        record.earlyUnits = (record.earlyUnits or 0) + flow.beforeExpiryUnits
    end
end
local function combine(group)
    if #group == 1 and group[1].n then return group[1] end
    local last, prices, units = group[#group], {}, {}
    local record = {at = last.at, scanID = last.scanID, lots = last.lots, n = 0}
    for _, point in ipairs(group) do
        local n = point.n or 1
        record.n = record.n + n
        if point.price then
            prices[#prices + 1] = {point.price, n}
            record.low = math.min(record.low or math.huge, point.low or point.price)
            record.high = math.max(record.high or 0, point.high or point.price)
        end
        if point.units then units[#units + 1] = {point.units, n} end
        if point.gone then
            record.compared = (record.compared or 0) + (tonumber(point.compared) or 1)
            record.from = record.from or point.from
            for _, field in ipairs(FLOW) do record[field] = (record[field] or 0) + (point[field] or 0) end
        end
        if point.pv then for _, value in ipairs(point.pv) do record.pv = push(record.pv, value) end end
        if point.uv then for _, value in ipairs(point.uv) do record.uv = push(record.uv, value) end end
    end
    record.price, record.units = median(prices), median(units)
    if record.pv and #record.pv == record.n then record.price = plain(record.pv) end
    if record.uv and #record.uv == record.n then record.units = plain(record.uv) end
    return record
end
function A.Compact(points, now)
    local out, group, slot = {}, nil, nil
    local today = A.Slot(now, now)
    local function flush()
        if not group then return end
        local record = combine(group)
        record.slot = slot
        if slot ~= today then record.pv, record.uv = nil, nil end
        out[#out + 1] = record
    end
    for _, point in ipairs(points) do
        local mark = A.Slot(point.at, now)
        if mark then
            if mark == slot then group[#group + 1] = point
            else flush(); group, slot = {point}, mark end
        end
    end
    flush()
    while #out > A.limits.records do table.remove(out, 1) end
    return out
end
local function flowOf(observation, item)
    local previous
    for _, scanID in ipairs(item and item.order or {}) do
        local other = item.observations[scanID]
        if other and scanID ~= observation.scanID and other.scope == observation.scope
            and other.at <= (observation.since or observation.at) and (not previous or other.at > previous.at) then
            previous = other
        end
    end
    return previous and A.Compare(previous, observation)
end
local function series(key, id, at)
    local db = ns.Store.DB()
    db.activityHistory = db.activityHistory or {}
    local markets = db.activityHistory
    local market = markets[key]
    if not market then
        local count, oldest, stamp = 0, nil, math.huge
        for name, value in pairs(markets) do
            count = count + 1
            if value.at < stamp then oldest, stamp = name, value.at end
        end
        if count >= A.limits.markets then markets[oldest] = nil end
        market = {items = {}, at = at}; markets[key] = market
    end
    local points = market.items[id]
    if not points then
        local count, oldest, stamp = 0, nil, math.huge
        for itemID, list in pairs(market.items) do
            count = count + 1
            local tail = list[#list]
            if (tail and tail.at or 0) < stamp then oldest, stamp = itemID, tail and tail.at or 0 end
        end
        if count >= A.limits.items then market.items[oldest] = nil end
        points = {}; market.items[id] = points
    end
    return market, points
end
local function put(market, id, points, sample)
    local now = math.max(time(), sample.at)
    local slot, last = A.Slot(sample.at, now), points[#points]
    if not slot then
        if #points == 0 then market.items[id] = nil end
        return
    end
    if last and last.slot == slot and last.n then absorb(last, sample)
    else
        local record = {slot = slot}
        absorb(record, sample)
        points[#points + 1] = record
    end
    local list = A.Compact(points, now)
    market.items[id] = #list > 0 and list or nil
    market.at = math.max(market.at or 0, sample.at)
end
local function seen(points, scanID, at)
    local last = points[#points]
    return last ~= nil and (last.scanID == scanID or last.at > at)
end
function A.Record(id, observation, key, item)
    if not observation.complete or not A.On() then return end
    if observation.scope ~= "item" and not (ns.gemByItem and ns.gemByItem[id]) and not (ns.Crafting and ns.Crafting.items[id]) then return end
    local market, points = series(key, id, observation.at)
    if seen(points, observation.scanID, observation.at) then return end
    local lots = not observation.truncated and ns.Markets.Lots(observation)
    local count = observation.count
    if not count and lots then
        count = 0
        for _, lot in ipairs(lots) do
            if lot.count > 0 and lot.buyout > 0 then count = count + 1 end
        end
    end
    if not count then
        if #points == 0 then market.items[id] = nil end
        return
    end
    put(market, id, points, {at = observation.at, scanID = observation.scanID, price = observation.price,
        lots = count, units = observation.units, flow = flowOf(observation, item)})
end
function A.Add(key, id, point)
    if not A.On() then return end
    local market, points = series(key, id, point.at)
    if seen(points, point.scanID, point.at) then return end
    put(market, id, points, point)
end
function A.CompactAll(history, now)
    now = now or time()
    for _, market in pairs(history or {}) do
        for id, points in pairs(market.items or {}) do
            local list = A.Compact(points, now)
            market.items[id] = #list > 0 and list or nil
        end
    end
end
ns.Store.migrations[4] = function(db)
    A.CompactAll(db.activityHistory)
end
function A.DropOldest()
    local dropped = 0
    for _, market in pairs(ns.Store.DB().activityHistory or {}) do
        for id, points in pairs(market.items) do
            if #points > 0 then table.remove(points, 1); dropped = dropped + 1 end
            if #points == 0 then market.items[id] = nil end
        end
    end
    return dropped
end
function A.Points(id)
    if not A.On() then return {} end
    local keys, history = ns.Markets.Keys(), ns.Store.DB().activityHistory or {}
    if #keys == 1 then
        local market = history[keys[1]]
        return market and market.items[id] or {}
    end
    local result, marks = {}, {}
    for _, key in ipairs(keys) do
        local market = history[key]
        for _, point in ipairs(market and market.items[id] or {}) do
            local mark = point.scanID or point.at
            if not marks[mark] then marks[mark] = true; result[#result + 1] = point end
        end
    end
    table.sort(result, function(a, b) return a.at < b.at end)
    return result
end
local function own(id)
    local M = ns.Markets
    if A.On() then
        for _, key in ipairs(M.Keys()) do
            local item = M.ItemAt(key, id)
            for _, scanID in ipairs(item and item.order or {}) do
                local observation = item.observations[scanID]
                observation.scanID = scanID
                A.Record(id, observation, key, item)
            end
        end
    end
    return A.Points(id)
end
function A.History(id, days, volume)
    local result = {points = {}, volume = volume}
    for _, point in ipairs(own(id)) do
        if point.at >= time() - days * 86400 and (volume or point.price) then
            result.points[#result.points + 1] = {at = point.at, price = volume and point.lots or point.price,
                quartile = volume and point.units or point.price}
        end
    end
    return result
end
local function window(id, days, now)
    local list = {}
    for _, point in ipairs(own(id)) do
        if point.at >= now - days * 86400 and point.at <= now then list[#list + 1] = point end
    end
    return list
end
A.ANCHOR_DAYS = 180
function A.Board(id, days)
    local now = time()
    local from = now - days * 86400
    local list = window(id, days, now)
    if #list > 0 and days < A.ANCHOR_DAYS then
        local before
        for _, point in ipairs(window(id, A.ANCHOR_DAYS, now)) do
            if point.at < from and point.price then before = point end
        end
        if before then
            table.insert(list, 1, {at = from, price = before.price, low = before.low, high = before.high,
                lots = before.lots, units = before.units, anchor = before.at})
        end
    end
    local board = {id = id, days = days, points = list, quote = ns.Markets.Quote(id), count = 0, changes = 0,
        compared = 0, added = 0, addedUnits = 0, early = 0, earlyUnits = 0, late = 0, lateUnits = 0,
        from = list[1] and list[1].at or from, to = math.max(now, list[#list] and list[#list].at or now)}
    local prices, daily = {}, {}
    for _, point in ipairs(list) do
        if point.price then
            prices[#prices + 1] = point.price
            daily[math.floor(point.at / 86400)] = point.price
            board.first, board.last = board.first or point, point
        end
        if point.units then board.supplyFirst, board.supply = board.supplyFirst or point, point end
        if point.gone then
            board.compared = board.compared + (tonumber(point.compared) or 1)
            board.added, board.addedUnits = board.added + point.added, board.addedUnits + point.addedUnits
            board.early, board.earlyUnits = board.early + point.early, board.earlyUnits + (point.earlyUnits or 0)
            board.late = board.late + point.gone - point.early
            board.lateUnits = board.lateUnits + point.goneUnits - (point.earlyUnits or 0)
        end
    end
    table.sort(prices)
    local n = #prices
    board.count = n
    if n == 0 then return board end
    board.low, board.high = prices[1], prices[n]
    for _, point in ipairs(list) do
        if point.low then board.low = math.min(board.low, point.low) end
        if point.high then board.high = math.max(board.high, point.high) end
    end
    board.median = (prices[math.floor((n + 1) / 2)] + prices[math.ceil((n + 1) / 2)]) / 2
    local returns, sum = {}, 0
    for day, price in pairs(daily) do
        if daily[day - 1] and daily[day - 1] > 0 then
            local r = price / daily[day - 1] - 1
            returns[#returns + 1], sum = r, sum + r
        end
    end
    board.changes = #returns
    if #returns >= 3 then
        local variance = 0
        for _, r in ipairs(returns) do variance = variance + (r - sum / #returns) ^ 2 end
        board.volatility = math.sqrt(variance / (#returns - 1)) * 100
    end
    return board
end
function A.Buckets(board, count)
    local span, buckets = math.max(1, board.to - board.from), {}
    for _, point in ipairs(board.points) do
        local index = math.min(count, math.max(1, math.floor((point.at - board.from) / span * count) + 1))
        local b = buckets[index]
        if not b then
            b = {index = index, points = 0, compared = 0, added = 0, addedUnits = 0, early = 0, earlyUnits = 0,
                late = 0, lateUnits = 0}
            buckets[index] = b
        end
        b.points, b.at = b.points + 1, point.at
        if point.price then b.price = math.min(b.price or point.price, point.price) end
        if point.price then
            b.low = math.min(b.low or math.huge, point.low or point.price)
            b.high = math.max(b.high or 0, point.high or point.price)
        end
        if point.units then b.units, b.lots = point.units, point.lots end
        if point.anchor then b.anchor = point.anchor end
        if point.gone then
            b.compared = b.compared + (tonumber(point.compared) or 1)
            b.added, b.addedUnits = b.added + point.added, b.addedUnits + point.addedUnits
            b.early, b.earlyUnits = b.early + point.early, b.earlyUnits + (point.earlyUnits or 0)
            b.late = b.late + point.gone - point.early
            b.lateUnits = b.lateUnits + point.goneUnits - (point.earlyUnits or 0)
        end
    end
    return buckets
end
function A.Candles(board, shift)
    local byDay, order = {}, {}
    for _, point in ipairs(board.points) do
        if point.price then
            local day = math.floor((point.at + shift) / 86400)
            local candle = byDay[day]
            if not candle then
                candle = {day = day, at = day * 86400 - shift + 43200, open = point.price, close = point.price,
                    high = point.high or point.price, low = point.low or point.price, points = 0}
                byDay[day] = candle
                order[#order + 1] = candle
            end
            candle.close = point.price
            candle.high = math.max(candle.high, point.high or point.price)
            candle.low = math.min(candle.low, point.low or point.price)
            candle.points = candle.points + 1
        end
    end
    table.sort(order, function(a, b) return a.day < b.day end)
    return order
end
local function groups(observation)
    local lots = ns.Markets.Lots(observation)
    if not lots then return nil end
    local result = {}
    for _, lot in ipairs(lots) do
        if lot.buyout > 0 and lot.count > 0 then
            if lot.owner == "" then return nil end
            local key = table.concat({lot.item, lot.suffix, lot.count, lot.minBid, lot.buyout, lot.owner}, ":")
            local entry = result[key] or {lots = 0, stack = lot.count, earliest = math.huge}
            local minimum = ({0, 1800, 7200, 43200})[lot.timeLeft] or 0
            entry.earliest = math.min(entry.earliest, (observation.since or observation.at) + minimum)
            entry.lots = entry.lots + 1
            result[key] = entry
        end
    end
    return result
end
function A.Compare(previous, current)
    if not previous or not current or not previous.complete or not current.complete
        or previous.truncated or current.truncated or #(previous.rows or {}) >= 500 or #(current.rows or {}) >= 500
        or previous.scope ~= current.scope or previous.at > (current.since or current.at) then return nil end
    if current.scope ~= "item" and current.scope ~= "family" and current.scope ~= "market" then return nil end
    local before, after = groups(previous), groups(current)
    if not before or not after then return nil end
    local result = {from = previous.at, at = current.at, added = 0, gone = 0, beforeExpiry = 0,
        expiryPossible = 0, addedUnits = 0, goneUnits = 0, beforeExpiryUnits = 0, expiryPossibleUnits = 0,
        oldUnits = previous.units, units = current.units}
    for key, old in pairs(before) do
        local missing = math.max(0, old.lots - (after[key] and after[key].lots or 0))
        result.gone, result.goneUnits = result.gone + missing, result.goneUnits + missing * old.stack
        local reason = current.at < old.earliest and "beforeExpiry" or "expiryPossible"
        result[reason] = result[reason] + missing
        result[reason .. "Units"] = result[reason .. "Units"] + missing * old.stack
    end
    for key, entry in pairs(after) do
        local added = math.max(0, entry.lots - (before[key] and before[key].lots or 0))
        result.added, result.addedUnits = result.added + added, result.addedUnits + added * entry.stack
    end
    return result
end
function A.Recent(id)
    local item = ns.Markets.Item(id)
    local current = item and item.observations[item.quote.scanID]
    if not current then return nil end
    for i = #item.order, 1, -1 do
        local scanID = item.order[i]
        if scanID ~= item.quote.scanID then
            local result = A.Compare(item.observations[scanID], current)
            if result then return result end
        end
    end
    return nil
end
