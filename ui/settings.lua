local _, ns = ...
local UI = {}
UI.__index = UI
ns.SettingsUI = UI
local WIDTH = 580
local INSET = 14
local MIB = 1048576
local function minimapDB()
    local db = ns.Store.DB()
    if type(db.minimap) ~= "table" then db.minimap = {} end
    return db.minimap
end
function UI.MinimapAngle(value)
    if value then minimapDB().angle = value end
    return tonumber(minimapDB().angle) or 200
end
function UI.MinimapShown()
    return minimapDB().shown == true
end
function UI.SetMinimapShown(on)
    local db = minimapDB()
    db.shown, db.hidden = on and true or nil, nil
    if UI.minimap then UI.minimap:Reveal(on) end
    if UI.view then UI.view:Render() end
end
function UI.MinimapFree()
    return minimapDB().free == true
end
function UI.MinimapPos(x, y)
    local db = minimapDB()
    if x then db.x, db.y = math.floor(x + 0.5), math.floor(y + 0.5) end
    return tonumber(db.x), tonumber(db.y)
end
function UI.SetMinimapFree(on)
    minimapDB().free = on and true or nil
    if UI.minimap then UI.minimap:Place() end
    if UI.view then UI.view:Render() end
end
local function labeledCheck(parent, text, changed)
    local K = ns.TradeKit
    local check = K.Check(parent, changed)
    check.label = K.Label(parent, text, 0, 0, 150, "secondary")
    check.label:ClearAllPoints(); check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
    check.label:SetWidth(math.ceil((check.label:GetStringWidth() or 100) + 4))
    return check
end
local function armedButton(parent, text, run)
    local K = ns.TradeKit
    local button
    button = K.Button(parent, text, 130, function()
        if not rawget(button, "armed") then button.armed = true; button:SetText(ns.T("setClearConfirm")); return end
        button.armed = nil; button:SetText(text)
        run()
    end, "quiet")
    button:SetHeight(20)
    button.disarm = function() button.armed = nil; button:SetText(text) end
    return button
end
function UI:New(parent)
    local K = ns.TradeKit
    local Store = ns.Store
    local view = setmetatable({}, self)
    local f = ns.NewFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    view.frame = f
    view.body = ns.NewFrame("Frame", nil, f)
    view.body:SetAllPoints(f)
    local body = view.body
    view.headings = {}
    for _, key in ipairs({"setStore", "setAuction", "setWindows", "setWindowTheme"}) do
        view.headings[key] = K.Label(body, ns.T(key), INSET, 0, WIDTH - INSET * 2, "title")
    end
    view.occupied = K.Label(body, "", INSET, 0, 150)
    view.shrink = K.Button(body, "", 150, function() view:ApplyLimit() end, "quiet")
    view.shrink:SetHeight(20)
    local L = Store.LIMIT
    view.limit = K.Slider(body, {min = L.min, max = L.max, step = L.step, red = L.red, label = ns.T("setLimit"),
        labelWidth = 50, valueWidth = 60, format = function(value) return ns.T("setLimitValue", value) end,
        commit = function(value) view:SetLimit(value) end})
    view.limit.frame:SetWidth(WIDTH - INSET * 2 - 170)
    K.Tooltip(view.limit.bar, ns.T("setLimit"), ns.T("setLimitTip"))
    view.history = labeledCheck(body, ns.T("setHistory"), function(on) view:SetHistory(on) end)
    K.Tooltip(view.history, ns.T("setHistory"), ns.T("setHistoryTip"))
    view.clearScans = armedButton(body, ns.T("setClearScans"), function() view:ClearScans() end)
    K.Tooltip(view.clearScans, ns.T("setClearScans"), ns.T("setClearScansTip"))
    view.clearHistory = armedButton(body, ns.T("setClearHistory"), function() view:ClearHistory() end)
    view.copy = K.Label(body, "", INSET, 0, 200, "secondary")
    view.forget = K.Button(body, ns.T("setForget"), 110, function() view:Forget() end, "quiet")
    view.restore = K.Button(body, ns.T("setRestore"), 70, function() view:Restore() end, "quiet")
    K.Tooltip(view.restore, ns.T("setRestore"), ns.T("setRestoreTip") .. "\n\n" .. ns.T("guardFile"))
    K.Tooltip(view.forget, ns.T("setForget"), ns.T("setForgetTip"))
    view.keys = K.Label(body, "", INSET, 0, WIDTH - INSET * 2)
    view.keys:SetTextColor(unpack(K.theme.negative))
    view.factionsLabel = K.Label(body, ns.T("setFactions"), INSET, 0, 130, "secondary")
    view.factions = K.Segment(body, {{key = "separate", label = ns.T("setFactionsSeparate")},
        {key = "shared", label = ns.T("setFactionsShared")}}, function(key) view:SetFactions(key == "shared") end,
        {ns.T("setFactions"), ns.T("setFactionsTip")})
    view.gap = K.Label(body, "", INSET, 0, 200, "secondary")
    view.resetPace = K.Button(body, ns.T("setResetPace"), 90, function() view:ResetPace() end, "quiet")
    view.resetPace:SetHeight(20)
    view.ledger = K.Button(body, ns.T("setLedger"), 110, function() UI.OpenLedger() end)
    view.ledgerMode = K.Segment(body, {{key = "character", label = ns.T("acMode_character")},
        {key = "account", label = ns.T("acMode_account")}}, function(key) ns.AccountingPool.SetMode(key); view:Render() end,
        {ns.T("acTitle"), ns.T("acModeTip")})
    view.mailPanel = ns.CollectUI.ShownCheck(body)
    view.mailPanel.label:ClearAllPoints(); view.mailPanel.label:SetPoint("LEFT", view.mailPanel, "RIGHT", 2, 0)
    view.mailPanel.label:SetJustifyH("LEFT")
    view.minimapCheck = labeledCheck(body, ns.T("setMinimap"), UI.SetMinimapShown)
    view.minimapFree = labeledCheck(body, ns.T("setMinimapFree"), UI.SetMinimapFree)
    view.trackAll = labeledCheck(body, ns.T("acTrackAll"), function(on) ns.Accounting.SetTrackAll(on) end)
    K.Tooltip(view.trackAll, ns.T("acTrackAll"), ns.T("acTrackAllTip"))
    view.themes = K.ThemeTiles(body)
    view.themesHeight = view.themes:Layout(WIDTH - INSET * 2)
    if ns.Perf then
        view.perf = K.Button(body, "", 150, function() ns.Perf.Toggle(); view:RenderPerf() end, "quiet")
        view.perf:SetHeight(20)
        K.Tooltip(view.perf, ns.T("setPerf"), ns.T("perfTip", ns.Perf.SECONDS))
    end
    view.height = 400
    return view
end
function UI:RenderPerf()
    local Perf = ns.Perf
    if not Perf or not self.perf then return end
    if Perf.active then self.perf:SetText(ns.T("perfRunning", Perf.Left()))
    else self.perf:SetText(ns.T("perfButton", Perf.SECONDS)) end
end
function UI:Height()
    return self.height
end
local function place(parent, region, y, x)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", x or INSET, y)
    region:Show()
end
function UI:Render()
    local K, Store = ns.TradeKit, ns.Store
    local body = self.body
    local y = 0
    local function at(region, top, x) place(body, region, top, x) end
    local function heading(key) at(self.headings[key], y); y = y - 22 end
    heading("setStore")
    local occupied = Store.Occupied(true)
    self.occupied:SetText(ns.T("setOccupied", ns.Decimal(occupied / MIB, 1)))
    self.occupied:SetTextColor(unpack(occupied > Store.Limit() * MIB and K.theme.negative or K.theme.text))
    if self.pendingLimit then
        self.occupied:Hide()
        self.shrink:SetText(ns.T("setLimitApply", self.pendingLimit)); K.FitButton(self.shrink, 20)
        at(self.shrink, y - 2)
    else
        self.shrink:Hide()
        at(self.occupied, y - 4)
        self.limit:SetValue(Store.Limit())
    end
    self.limit.frame:ClearAllPoints()
    self.limit.frame:SetPoint("TOPRIGHT", body, "TOPRIGHT", -INSET, y - 2)
    y = y - 26
    at(self.history, y)
    self.history:SetChecked(ns.Activity.On())
    self.clearScans:ClearAllPoints(); self.clearScans:SetPoint("TOPRIGHT", body, "TOPRIGHT", -INSET, y)
    if ns.Activity.On() then
        self.clearHistory:ClearAllPoints(); self.clearHistory:SetPoint("RIGHT", self.clearScans, "LEFT", -6, 0)
        self.clearHistory:Show()
    else self.clearHistory:Hide() end
    if ns.Scan.state.phase == "idle" then self.clearScans:Enable() else self.clearScans:Disable() end
    y = y - 26
    local status = ns.Guard.Status()
    if ns.Guard.state == "lost" then
        self.copy:SetText(ns.T("setCopyLost", status.copyAt or ""))
        at(self.copy, y - 4)
        self.forget:ClearAllPoints(); self.forget:SetPoint("TOPRIGHT", body, "TOPRIGHT", -INSET, y)
        self.restore:ClearAllPoints(); self.restore:SetPoint("RIGHT", self.forget, "LEFT", -6, 0)
        self.forget:Show(); self.restore:Show()
        y = y - 26
    else self.copy:Hide(); self.restore:Hide(); self.forget:Hide() end
    if Store.overKeys then
        self.keys:SetText(ns.T("setKeysOver", Store.overKeys, Store.LUA_KEYS))
        at(self.keys, y - 2)
        y = y - 20
    else self.keys:Hide() end
    y = y - 8
    heading("setAuction")
    at(self.factionsLabel, y - 4)
    self.factions.frame:ClearAllPoints(); self.factions.frame:SetPoint("TOPLEFT", body, "TOPLEFT", INSET + 130, y)
    self.factions:Select(ns.Markets.Shared() and "shared" or "separate")
    y = y - 28
    local gap = ns.Query.Gap()
    if gap > ns.Query.gap then
        self.gap:SetText(ns.T("setPaceSlow", ns.Decimal(gap, 1)))
        at(self.gap, y - 4)
        self.resetPace:ClearAllPoints(); self.resetPace:SetPoint("TOPLEFT", body, "TOPLEFT", INSET + 210, y)
        self.resetPace:Show()
        y = y - 26
    else self.gap:Hide(); self.resetPace:Hide() end
    y = y - 8
    heading("setWindows")
    at(self.ledger, y)
    self.ledgerMode.frame:ClearAllPoints(); self.ledgerMode.frame:SetPoint("LEFT", self.ledger, "RIGHT", 10, 0)
    self.ledgerMode:Select(ns.AccountingPool.Mode())
    y = y - 30
    self.mailPanel:SetChecked(ns.CollectUI.Shown())
    self.minimapCheck:SetChecked(UI.MinimapShown())
    self.minimapFree:SetChecked(UI.MinimapFree())
    self.trackAll:SetChecked(ns.Accounting.Book().trackAll == true)
    local x = INSET
    local checks = {self.mailPanel, self.minimapCheck, self.trackAll}
    if UI.MinimapShown() then table.insert(checks, 3, self.minimapFree) else self.minimapFree:Hide(); self.minimapFree.label:Hide() end
    for _, check in ipairs(checks) do
        at(check, y, x)
        local label = rawget(check, "label")
        if label then label:Show(); x = x + 22 + (label:GetWidth() or 100) + 14 else x = x + 140 end
    end
    y = y - 30
    heading("setWindowTheme")
    at(self.themes.frame, y)
    y = y - self.themesHeight - 8
    if self.perf then
        at(self.perf, y)
        self:RenderPerf()
        y = y - 26
    end
    self.height = -y + 6
    UI.Fit()
end
function UI:SetLimit(value)
    if value * MIB < ns.Store.Occupied(true) and value < ns.Store.Limit() then
        self.pendingLimit = value
    else
        self.pendingLimit = nil
        ns.Store.SetLimit(value)
    end
    self:Render()
end
function UI:ApplyLimit()
    local value = self.pendingLimit
    self.pendingLimit = nil
    if value then ns.Store.SetLimit(value) end
    self:Render()
    if ns.Trader and ns.Trader.frame then ns.Trader.Refresh() end
end
function UI:SetHistory(on)
    ns.Store.SetHistory(on)
    self:Render()
    if ns.MarketWindow then ns.MarketWindow.Refresh() end
end
function UI:ClearHistory()
    ns.Store.ClearHistory()
    self:Render()
    if ns.MarketWindow then ns.MarketWindow.Refresh() end
end
function UI:ClearScans()
    if not ns.Store.ClearScans() then ns.say(ns.T("setClearBusy"), "bad") end
    self:Render()
    if ns.Trader and ns.Trader.frame then ns.Trader.Refresh() end
    if ns.MarketWindow then ns.MarketWindow.Refresh() end
end
function UI:SetFactions(shared)
    ns.Markets.SetShared(shared)
    self:Render()
    if ns.Trader and ns.Trader.frame then ns.Trader.Refresh() end
    if ns.MarketWindow then ns.MarketWindow.Refresh() end
end
function UI:Restore()
    local done = ns.Guard.Restore()
    self:Render()
    if ns.Trader and ns.Trader.frame then ns.Trader.Refresh() end
    return done
end
function UI:Forget()
    local done = ns.Guard.Forget()
    self:Render()
    if ns.Trader and ns.Trader.frame then ns.Trader.Refresh() end
    return done
end
function UI:ResetPace()
    local done = ns.Scan.ResetPace()
    self:Render()
    return done
end
function UI.OpenLedger()
    if not ns.AccountingUI then ns.say(ns.T("tradeRestartRequired"), "bad"); return end
    if UI.window then UI.window:Hide() end
    ns.AccountingUI.Open()
end
local LINE = 26
local CHAR_NAME, CHAR_SOURCE = 170, 130
local CHAR_TOP = 28
function UI.SetAlts(on)
    ns.Inventory.SetAlts(on)
    if ns.Trader and ns.Trader.frame then ns.Trader.Refresh() end
end
UI.TABS = {"storage", "characters"}
local function buildCharacters(page)
    local K = ns.TradeKit
    page.alts = labeledCheck(page, ns.T("setCharAlts"), UI.SetAlts)
    page.alts:SetPoint("TOPLEFT", page, "TOPLEFT", INSET, -4)
    page.source = K.Label(page, "", INSET, -4 - CHAR_TOP, WIDTH - INSET * 2, "secondary")
    page.source:SetHeight(28); page.source:SetJustifyV("TOP")
    page.empty = K.Label(page, ns.T("setCharEmpty"), INSET, -40 - CHAR_TOP, WIDTH - INSET * 2, "secondary")
    page.rows = {}
end
local function characterRow(page, i)
    local K = ns.TradeKit
    local row = {}
    row.name = K.Label(page, "", INSET, 0, CHAR_NAME - 6)
    row.source = K.Label(page, "", INSET + CHAR_NAME, 0, CHAR_SOURCE - 6, "secondary")
    row.seen = K.Label(page, "", INSET + CHAR_NAME + CHAR_SOURCE, 0, WIDTH - INSET * 2 - CHAR_NAME - CHAR_SOURCE - 120, "secondary")
    row.forget = K.Button(page, ns.T("setCharForget"), 110, function()
        if not row.armed then row.armed = true; row.forget:SetText(ns.T("setCharConfirm")); return end
        ns.Inventory.Forget(row.charName)
        UI.RenderCharacters()
    end, "quiet")
    row.forget:SetHeight(20)
    K.Tooltip(row.forget, ns.T("setCharForget"), ns.T("setCharForgetTip"))
    page.rows[i] = row
    return row
end
function UI.RenderCharacters()
    local K, page = ns.TradeKit, UI.pages and UI.pages.characters
    if not page then return end
    local I = ns.Inventory
    page.alts:SetChecked(I.AltsOn())
    page.source:SetText(ns.T(I.Source() == "bagnon" and "setCharBagnon" or "setCharOwn"))
    local list, y, now = I.Characters(), -40 - CHAR_TOP, time()
    for i, entry in ipairs(list) do
        local row = page.rows[i] or characterRow(page, i)
        row.charName, row.armed = entry.name, nil
        row.name:SetText(entry.current and entry.name .. " " .. K.Colored(ns.T("setCharCurrent"), "secondary") or entry.name)
        local sources = {}
        if entry.bagnon then sources[#sources + 1] = "Bagnon" end
        if entry.own then sources[#sources + 1] = "ManaCode" end
        row.source:SetText(table.concat(sources, ", "))
        local seen = entry.seen and ns.T("setCharSeen", K.Ago(now - entry.seen)) or ns.T("setCharNever")
        row.seen:SetText(I.Stale(entry) and K.Colored(seen, "negative") or seen)
        row.forget:SetText(ns.T("setCharForget"))
        if entry.current then row.forget:Disable() else row.forget:Enable() end
        K.DisabledTip(row.forget, ns.T("setCharForget"), ns.T("setCharCurrentTip"))
        for _, region in ipairs({row.name, row.source, row.seen}) do
            region:ClearAllPoints()
        end
        row.name:SetPoint("TOPLEFT", page, "TOPLEFT", INSET, y - 4)
        row.source:SetPoint("TOPLEFT", page, "TOPLEFT", INSET + CHAR_NAME, y - 4)
        row.seen:SetPoint("TOPLEFT", page, "TOPLEFT", INSET + CHAR_NAME + CHAR_SOURCE, y - 4)
        row.forget:ClearAllPoints(); row.forget:SetPoint("TOPRIGHT", page, "TOPRIGHT", -INSET, y)
        for _, region in ipairs({row.name, row.source, row.seen, row.forget}) do region:Show() end
        y = y - LINE
    end
    for i = #list + 1, #page.rows do
        local row = page.rows[i]
        for _, region in ipairs({row.name, row.source, row.seen, row.forget}) do region:Hide() end
    end
    if #list == 0 then page.empty:Show(); y = y - LINE else page.empty:Hide() end
    UI.heights.characters = -y + 8
    UI.Fit()
end
function UI.Fit()
    if not UI.window then return end
    local tab = UI.tab or "storage"
    local height = tab == "storage" and UI.view and UI.view:Height() or (UI.heights and UI.heights[tab]) or 300
    UI.window:SetHeight(height + 50 + 30)
end
function UI.SetTab(key)
    if not UI.pages or not UI.pages[key] then key = "storage" end
    UI.tab = key
    for name, page in pairs(UI.pages) do if name == key then page:Show() else page:Hide() end end
    UI.tabs:Select(key)
    if key == "storage" then UI.view:Render()
    else UI.RenderCharacters() end
    UI.Fit()
end
function UI.Shown()
    return UI.window ~= nil and UI.window:IsShown()
end
function UI.Open(tab)
    local K = ns.TradeKit
    if not UI.window then
        local window = K.Window(UIParent, ns.T("setTitle"), WIDTH, 420)
        UI.window = window
        UI.tabs = K.Segment(window, {{key = "storage", label = ns.T("setStorage")},
            {key = "characters", label = ns.T("setCharacters")}}, UI.SetTab)
        UI.tabs.frame:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -36)
        UI.pages, UI.heights = {}, {}
        for _, key in ipairs(UI.TABS) do
            local page = ns.NewFrame("Frame", nil, window)
            page:SetPoint("TOPLEFT", window, "TOPLEFT", 0, -70)
            page:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", 0, 10)
            UI.pages[key] = page
        end
        UI.view = UI:New(UI.pages.storage)
        buildCharacters(UI.pages.characters)
    end
    UI.window:Show()
    UI.SetTab(tab or UI.tab or "storage")
end
function UI.Toggle()
    if UI.Shown() then UI.window:Hide() else UI.Open() end
end
local function minimapTip()
    return {title = ns.T("setTitle"), body = ns.T("setMinimapDrag"), keys = {
        {key = ns.T("scanKeyClick"), text = ns.T("setMinimapClick")},
        {key = ns.T("tipKeyRight"), text = ns.T("setMinimapRight")}}}
end
function UI.Install()
    if not UI.minimap then
        UI.minimap = ns.TradeKit.MinimapButton("ManaCodeAuctionScanMinimapButton", function(button)
            if button == "RightButton" then UI.OpenLedger() else UI.Toggle() end
        end, UI.MinimapAngle, minimapTip, {on = UI.MinimapFree, pos = UI.MinimapPos})
        if UI.minimap then UI.minimap:Reveal(UI.MinimapShown()) end
    end
    if not UI.page and ns.About and ns.TradeKit.FontRole then
        UI.page = ns.TradeKit.OptionsPage(ns.T("setPageTitle"), ns.T("setPageNote"), ns.T("setPageOpen"), UI.Open, {label = ns.T("setAbout"), open = function() ns.About.Open() end})
    end
end
local events = ns.NewFrame("Frame")
ns.Listen(events, "PLAYER_LOGIN")
events:SetScript("OnEvent", UI.Install)
