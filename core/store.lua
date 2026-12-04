local ADDON, ns = ...
local Store = {}
ns.Store = Store
local MAX_LOG = 60
Store.VERSION = 4
Store.RAW_DAYS = 2
Store.RAW_FRESH = 6 * 3600
Store.LIMIT = {min = 2, max = 50, step = 2, default = 10, red = 30}
Store.DERIVED_TTL = 600
Store.LUA_KEYS = 262143
Store.FILE_KEYS = 200000
Store.OTHER_KEYS_TTL = 600
Store.VALUABLE = {"ledger", "disenchantLog", "recipeBook", "alchemyPrices", "disenchantPrices", "collections",
    "hidden", "buyHistory", "stock", "reagentPolicy", "auctionFee", "mailPanel", "auctionWindow", "view",
    "disenchantUI", "prospectUI", "bargainUI", "bidWatch", "listFilters", "levelingRate", "levelingResale", "buyUI",
    "ledgerStock", "ledgerMode", "pins"}
Store.migrations = {}
Store.migrations[2] = function(db)
    local gems = db.gemHistory
    db.gemHistory = nil
    if type(gems) ~= "table" then return end
    db.activityHistory = db.activityHistory or {}
    for key, items in pairs(gems) do
        local market = db.activityHistory[key]
        if not market then
            market = {items = {}, at = 0}
            db.activityHistory[key] = market
        end
        for id, series in pairs(items) do
            local points, byScan = market.items[id] or {}, {}
            for _, point in ipairs(points) do byScan[point.scanID or ""] = point end
            for _, q in ipairs(series) do
                local point = q.scan and byScan[q.scan]
                if point then
                    point.p25 = point.p25 or q.quartile
                else
                    points[#points + 1] = {at = q.at, scanID = q.scan, price = q.price, p25 = q.quartile,
                        lots = q.lots, units = q.units}
                    market.at = math.max(market.at or 0, q.at or 0)
                end
            end
            table.sort(points, function(a, b) return a.at < b.at end)
            if #points > 0 then market.items[id] = points end
        end
    end
end
Store.migrations[3] = function(db)
    local p = db.unfinished
    if type(p) == "table" and type(p.scan) == "table" then
        db.unfinished = {[tostring(p.scan.realm or "") .. "|" .. tostring(p.scan.faction or "")] = p}
    end
end
local function migrate(db)
    local from = tonumber(db.v) or 0
    if from > Store.VERSION then return end
    for v = from + 1, Store.VERSION do
        if Store.migrations[v] then Store.migrations[v](db) end
    end
    db.v = Store.VERSION
end
function Store.Born()
    return string.format("%x-%04x", time(), math.random(0, 65535))
end
function Store.DB()
    local db = AuctionScanDB
    if type(db) ~= "table" then
        db = { v = Store.VERSION }
        AuctionScanDB = db
    elseif db.v ~= Store.VERSION then
        migrate(db)
    end
    if not db.born then
        db.born = Store.Born()
        Store.createdBorn = db.born
    end
    db.exchange, db.sharedHistory = nil, nil
    db.maxScans = 0
    db.storageNotice = nil
    db.seq = db.seq or 0
    db.scans = db.scans or {}
    db.items = db.items or {}
    db.log = db.log or {}
    return db
end
local function scanBytes(scan)
    local bytes = 512
    for _, text in ipairs(scan.lots) do bytes = bytes + #text + 24 end
    for _ in pairs(scan.disenchantItems or {}) do bytes = bytes + 120 end
    return bytes
end
function Store.RawSeconds()
    if Store.DB().history == false then return Store.RAW_FRESH end
    return Store.RAW_DAYS * 86400
end
function Store.Limit()
    local L, value = Store.LIMIT, tonumber(Store.DB().storageLimit)
    if not value then return L.default end
    value = math.floor((value - L.min) / L.step + 0.5) * L.step + L.min
    return math.max(L.min, math.min(L.max, value))
end
function Store.SetLimit(mib)
    local db = Store.DB()
    db.storageLimit = mib
    if Store.Limit() == Store.LIMIT.default then db.storageLimit = nil end
    return Store.Rotate()
end
function Store.Usage()
    local db = Store.DB()
    if db.scanBytesCount ~= #db.scans then
        db.scanBytes = 0
        for _, scan in ipairs(db.scans) do db.scanBytes = db.scanBytes + scanBytes(scan) end
        db.scanBytesCount = #db.scans
    end
    return db.scanBytes or 0
end
local function constants(value, visit, seen)
    local n = #value
    for k, v in pairs(value) do
        local tk = type(k)
        if tk == "string" or (tk == "number" and not (k >= 1 and k <= n and k % 1 == 0)) then visit(k) end
        local tv = type(v)
        if tv == "table" then
            if not seen[v] then seen[v] = true; constants(v, visit, seen) end
        elseif tv == "string" or tv == "number" then
            visit(v)
        end
    end
end
local refs
local rawKeys = 0
local refsList
local refsCount = 0
local otherKeys, otherAt = 0, -math.huge
local function countScan(scan, delta)
    local map = refs
    if not map then return end
    constants(scan, function(c)
        local r = (map[c] or 0) + delta
        if r <= 0 then
            if map[c] then rawKeys = rawKeys - 1 end
            map[c] = nil
        else
            if not map[c] then rawKeys = rawKeys + 1 end
            map[c] = r
        end
    end, {})
end
local function buildRefs(db)
    refs, rawKeys, refsList, refsCount = {}, 0, db.scans, #db.scans
    for _, scan in ipairs(db.scans) do countScan(scan, 1) end
end
local function liveRefs(db)
    if refs and (refsList ~= db.scans or refsCount ~= #db.scans) then refs = nil end
    return refs ~= nil
end
local function otherCount(db, force)
    local now = time()
    if not force and now - otherAt < Store.OTHER_KEYS_TTL then return otherKeys end
    local set, count = {}, 0
    local function visit(c) if not set[c] then set[c] = true; count = count + 1 end end
    local seen = {[db.scans] = true}
    for k, v in pairs(db) do
        visit(k)
        if type(v) == "table" then
            if not seen[v] then seen[v] = true; constants(v, visit, seen) end
        elseif type(v) == "string" or type(v) == "number" then
            visit(v)
        end
    end
    otherKeys, otherAt = count, now
    return count
end
function Store.Keys(force)
    local db = Store.DB()
    local other = otherCount(db, force)
    if not liveRefs(db) then
        local lines = 0
        for _, scan in ipairs(db.scans) do
            lines = lines + #scan.lots + 32
            for _ in pairs(scan.disenchantItems or {}) do lines = lines + 16 end
        end
        if lines + other <= Store.FILE_KEYS then return lines + other, false end
        buildRefs(db)
    end
    return rawKeys + other, true
end
local function weigh(value, depth)
    local bytes, n = depth + 3, #value
    for k, v in pairs(value) do
        local line, tk, tv = depth + 6, type(k), type(v)
        if tk == "string" then line = line + #k + 4
        elseif tk == "number" and k >= 1 and k <= n and k % 1 == 0 then line = line + 10
        else line = line + 14 end
        if tv == "table" then line = line + weigh(v, depth + 1)
        elseif tv == "string" then line = line + #v + 2
        else line = line + 10 end
        bytes = bytes + line
    end
    return bytes
end
local derivedBytes, derivedAt = 0, -math.huge
function Store.Derived(force)
    local now = time()
    if not force and now - derivedAt < Store.DERIVED_TTL then return derivedBytes end
    local db = Store.DB()
    derivedBytes = 0
    for _, key in ipairs({"marketCache", "activityHistory"}) do
        if type(db[key]) == "table" then derivedBytes = derivedBytes + weigh(db[key], 1) end
    end
    derivedAt = now
    return derivedBytes
end
function Store.Occupied(force)
    return Store.Usage() + Store.Derived(force)
end
function Store.Begin(mode)
    local db = Store.DB()
    db.seq = db.seq + 1
    local t = time()
    local realm, faction = GetRealmName() or "", UnitFactionGroup("player") or ""
    return {
        id = realm .. "|" .. faction .. "|" .. t .. "|" .. db.seq,
        t = t,
        realm = realm,
        faction = faction,
        mode = mode,
        total = 0,
        secs = 0,
        lots = {},
    }
end
function Store.Item(id, name, quality)
    local items = Store.DB().items
    if not items[id] and name then
        items[id] = name .. "\t" .. tostring(quality or 0)
        Store.itemsVersion = (Store.itemsVersion or 0) + 1
    end
end
function Store.Log(text)
    local log = Store.DB().log
    log[#log + 1] = date("%d.%m %H:%M:%S") .. " " .. text
    while #log > MAX_LOG do table.remove(log, 1) end
end
local byID
local scansVersion = 0
function Store.Scan(id)
    if not id then return nil end
    local scans = Store.DB().scans
    if not byID or byID.list ~= scans or byID.count ~= #scans or byID.version ~= scansVersion then
        byID = {list = scans, count = #scans, version = scansVersion, scans = {}}
        for _, scan in ipairs(scans) do byID.scans[scan.id] = scan end
    end
    return byID.scans[id]
end
local function keepers(scans)
    local keep, seen = {}, {}
    for i = #scans, 1, -1 do
        local group = scans[i].deGroup
        if group and not seen[group] then seen[group], keep[scans[i]] = true, true end
    end
    if scans[#scans] then keep[scans[#scans]] = true end
    return keep
end
function Store.Rotate(now)
    local db = Store.DB()
    local scans = db.scans
    local bytes, edge = Store.Usage(), (now or time()) - Store.RawSeconds()
    local limit = Store.Limit() * 1048576
    local budget = limit - Store.Derived()
    local keys, exact = Store.Keys()
    local other = exact and keys - rawKeys or 0
    local keep, kept, total = keepers(scans), 0, #scans
    for i = 1, total do
        local scan = scans[i]
        local crowded = exact and rawKeys + other > Store.FILE_KEYS
        if not keep[scan] and ((scan.t or 0) + (scan.secs or 0) < edge or bytes > budget or crowded) then
            bytes = bytes - scanBytes(scan)
            if exact then countScan(scan, -1) end
        else
            kept = kept + 1
            scans[kept] = scan
        end
    end
    for i = total, kept + 1, -1 do scans[i] = nil end
    db.scanBytes, db.scanBytesCount = bytes, kept
    if exact then refsCount, keys = kept, rawKeys + other end
    Store.overKeys = keys > Store.FILE_KEYS and keys or nil
    if kept < total then
        scansVersion = scansVersion + 1
        Store.Log("rotate scans=" .. (total - kept) .. " left=" .. kept .. " bytes=" .. bytes .. " keys=" .. keys)
    end
    if Store.overKeys then Store.Log("keys over budget keys=" .. keys .. " budget=" .. Store.FILE_KEYS) end
    if ns.Activity and bytes + Store.Derived() > limit then
        for _ = 1, ns.Activity.limits.records do
            if ns.Activity.DropOldest() == 0 or bytes + Store.Derived(true) <= limit then break end
        end
        Store.Log("history over limit bytes=" .. (bytes + Store.Derived()) .. " limit=" .. limit)
    end
    return total - kept
end
function Store.ClearScans()
    if ns.Scan and ns.Scan.state and ns.Scan.state.phase ~= "idle" then return false end
    local db = Store.DB()
    local count = #db.scans
    db.scans, db.unfinished, db.pending, db.disenchantDrafts = {}, nil, nil, nil
    db.scanBytes, db.scanBytesCount = 0, 0
    refs, refsList, refsCount, rawKeys = nil, nil, 0, 0
    scansVersion = scansVersion + 1
    Store.overKeys = nil
    if ns.Markets and ns.Markets.DropObservations then ns.Markets.DropObservations() end
    derivedAt = -math.huge
    Store.Log("clear scans=" .. count)
    return true
end
function Store.ClearHistory()
    Store.DB().activityHistory = nil
    derivedAt = -math.huge
    Store.Log("clear history")
end
function Store.SetHistory(on)
    local db = Store.DB()
    if on then db.history = nil else db.history = false end
    if not on then Store.ClearHistory() end
    Store.Rotate()
end
function Store.Settle()
    local edge = time() - Store.RawSeconds()
    for _, scan in ipairs(Store.DB().scans) do
        if (scan.t or 0) + (scan.secs or 0) < edge then return Store.Rotate() end
    end
    return 0
end
local function derive(what, fn, ...)
    local ok, result = pcall(fn, ...)
    if ok then return result end
    Store.Log("cache " .. what .. " error " .. tostring(result))
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(result) end
    return nil
end
local events = ns.NewFrame("Frame")
ns.Listen(events, "PLAYER_LOGIN")
events:SetScript("OnEvent", function() Store.Settle() end)
function Store.Commit(scan)
    local db = Store.DB()
    local bytes = Store.Usage()
    local scans = db.scans
    local counted = liveRefs(db)
    scans[#scans + 1] = scan
    if counted then countScan(scan, 1); refsCount = #scans end
    scansVersion = scansVersion + 1
    db.scanBytes, db.scanBytesCount = bytes + scanBytes(scan), #scans
    local parsed = ns.Markets and derive("markets", ns.Markets.Remember, scan)
    if ns.Family then derive("family", ns.Family.Record, scan, parsed and parsed.lots) end
    return Store.Rotate()
end
