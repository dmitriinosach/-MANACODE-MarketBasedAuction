local _, ns = ...
local K = ns.TradeKit
local QUARTERS = {
    ROUND = {true, true, true, true}, SQUARE = {false, false, false, false},
    ["CORNER-TOPRIGHT"] = {true, false, false, false}, ["CORNER-TOPLEFT"] = {false, true, false, false},
    ["CORNER-BOTTOMLEFT"] = {false, false, true, false}, ["CORNER-BOTTOMRIGHT"] = {false, false, false, true},
    ["SIDE-LEFT"] = {false, true, true, false}, ["SIDE-RIGHT"] = {true, false, false, true},
    ["SIDE-TOP"] = {true, true, false, false}, ["SIDE-BOTTOM"] = {false, false, true, true},
    ["TRICORNER-TOPRIGHT"] = {true, false, true, true}, ["TRICORNER-TOPLEFT"] = {false, true, true, true},
    ["TRICORNER-BOTTOMRIGHT"] = {true, true, false, true}, ["TRICORNER-BOTTOMLEFT"] = {true, true, true, false},
}
function K.MinimapButton(name, onClick, angle, tip, free)
    if not Minimap then return nil end
    local art = K.theme.minimap
    local mm = {angle = angle, free = free}
    local b = ns.NewFrame("Button", name, Minimap)
    mm.frame = b
    b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
    b:SetWidth(31); b:SetHeight(31)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture(art.lit)
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetWidth(53); ring:SetHeight(53)
    ring:SetTexture(art.ring)
    ring:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetWidth(20); icon:SetHeight(20)
    icon:SetTexture(art.icon[1]); icon:SetTexCoord(art.icon[2], art.icon[3], art.icon[4], art.icon[5])
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)
    b:SetClampedToScreen(true)
    local function center()
        local k = (b:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
        local x, y = b:GetCenter()
        if x then return x * k, y * k end
        local mx, my = Minimap:GetCenter()
        if not mx or not mm.offset then return nil end
        return (mx + mm.offset[1]) * k, (my + mm.offset[2]) * k
    end
    mm.Place = function(self)
        if self.free and self.free.on() then
            local x, y = self.free.pos()
            if not x then x, y = center(); if x then self.free.pos(x, y) end end
            self.frame:SetParent(UIParent)
            self.frame:SetFrameStrata("MEDIUM"); self.frame:SetFrameLevel(8)
            self.frame:ClearAllPoints()
            if x then self.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
            else self.frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
            return
        end
        self.frame:SetParent(Minimap)
        self.frame:SetFrameStrata("MEDIUM"); self.frame:SetFrameLevel(8)
        local radians = math.rad(self.angle())
        local cos, sin = math.cos(radians), math.sin(radians)
        local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
        local quarter = cos >= 0 and (sin >= 0 and 1 or 4) or (sin >= 0 and 2 or 3)
        local x, y
        if (QUARTERS[shape] or QUARTERS.ROUND)[quarter] then x, y = cos * 80, sin * 80
        else x, y = math.max(-82, math.min(110 * cos, 84)), math.max(-86, math.min(110 * sin, 82)) end
        self.offset = {x, y}
        self.frame:ClearAllPoints()
        self.frame:SetPoint("CENTER", Minimap, "CENTER", x, y)
    end
    mm.Reveal = function(self, on)
        if on then self.frame:Show() else self.frame:Hide() end
    end
    local function follow()
        local px, py = GetCursorPosition()
        if mm.free and mm.free.on() then
            local scale = UIParent:GetEffectiveScale()
            mm.free.pos(px / scale, py / scale)
            mm:Place()
            return
        end
        local cx, cy = Minimap:GetCenter()
        local scale = Minimap:GetEffectiveScale()
        mm.angle(math.deg(math.atan2(py / scale - cy, px / scale - cx)) % 360)
        mm:Place()
    end
    b:SetScript("OnClick", function(_, button) onClick(button) end)
    b:SetScript("OnDragStart", function(self)
        self.dragging = true
        GameTooltip:Hide()
        K.KeyTip.Hide(self)
        self:SetScript("OnUpdate", follow)
    end)
    b:SetScript("OnDragStop", function(self)
        self.dragging = false
        self:SetScript("OnUpdate", nil)
    end)
    K.Tooltip(b, "", "")
    b.tipKeys = function()
        if rawget(b, "dragging") then return nil end
        local content = tip()
        if content.title then return content end
        local body = {}
        for i = 2, #content do body[#body + 1] = content[i] end
        return {title = content[1], body = table.concat(body, "\n")}
    end
    mm:Place()
    return mm
end
function K.OptionsPage(title, note, label, open, extra)
    if not UIParent then return nil end
    local page = ns.NewFrame("Frame", nil, UIParent)
    page.name = title
    page:Hide()
    local heading = K.FontString(page, "large", "ARTWORK")
    heading:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    heading:SetText(title)
    local body = K.FontString(page, "small", "ARTWORK")
    body:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    body:SetWidth(520); body:SetJustifyH("LEFT")
    body:SetText(note)
    local function action(caption, fn)
        return K.Button(page, caption, 220, function()
            for _, frame in ipairs({InterfaceOptionsFrame, GameMenuFrame}) do
                if frame and frame:IsShown() then HideUIPanel(frame) end
            end
            fn()
        end)
    end
    page.open = action(label, open)
    page.open:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -16)
    if extra then
        page.extra = action(extra.label, extra.open)
        page.extra:SetPoint("TOPLEFT", page.open, "BOTTOMLEFT", 0, -8)
    end
    if not ns.Compat.AddOptions(page) then return nil end
    return page
end
