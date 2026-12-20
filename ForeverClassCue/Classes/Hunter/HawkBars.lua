-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","HawkBars",function(...)
-- Hawk timers: one bar for each Summon Hawk guardian that is out, with the
-- seconds it has left. No hawk, no bar. The times come from the hawk tracker
-- (Hawks.lua); nothing here feeds the rotation.
local _, ns = ...
function ns.InitHawkBars()
if ns.hawkRoot then return end

local GAP, COUNT = 2, 2
local WHITE = "Interface\\Buttons\\WHITE8X8"
local COLOURS = {{1, 0.62, 0.1}, {0.25, 0.65, 1}}
local SAMPLE = {11.4, 16.8}

local root = CreateFrame("Frame", nil, UIParent)
ns.hawkRoot = root
root:SetMovable(true);root:SetClampedToScreen(true);root:SetUserPlaced(false)
root:RegisterForDrag("LeftButton");root:EnableMouse(false)
local dragging = false
local rows = {}
ns.hawkRows = rows

for i = 1, COUNT do
    local bar = CreateFrame("StatusBar", nil, root)
    bar:EnableMouse(false)
    bar:SetStatusBarTexture(WHITE)
    bar:SetStatusBarColor(COLOURS[i][1], COLOURS[i][2], COLOURS[i][3])
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(bar);back:SetColorTexture(0, 0, 0, 0.6)
    local name = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetTextColor(1, 1, 1);name:SetText("鹰 " .. i)
    local time = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    time:SetTextColor(1, 1, 1)
    bar:Hide()
    rows[i] = {bar = bar, name = name, time = time}
end

local function Geometry()
    local w, h, font = ns.db.hawkWidth, ns.db.hawkHeight, ns.FitFont(ns.db.hawkFont)
    local inside = ns.BarTextInside(h, font)
    local each = inside and h or h + font + 3
    root:SetSize(w, COUNT * each + (COUNT - 1) * GAP)
    for i, row in ipairs(rows) do
        row.bar:SetSize(w, h);row.bar:ClearAllPoints()
        row.bar:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -(i - 1) * (each + GAP))
        for _, text in ipairs({row.name, row.time}) do
            local path, _, flags = text:GetFont()
            if path then text:SetFont(path, font, flags) end
            text:ClearAllPoints()
        end
        if inside then
            row.name:SetPoint("LEFT", row.bar, "LEFT", 4, 0);row.time:SetPoint("RIGHT", row.bar, "RIGHT", -4, 0)
        else
            row.name:SetPoint("TOPLEFT", row.bar, "BOTTOMLEFT", 0, -2);row.time:SetPoint("TOPRIGHT", row.bar, "BOTTOMRIGHT", 0, -2)
        end
        -- Too narrow for both: the time stays, the colour tells the Hawks apart.
        row.name:SetShown(w >= font * 5.5 + 12)
    end
    local mx = math.max(0, (UIParent:GetWidth() - w) / 2)
    local my = math.max(0, (UIParent:GetHeight() - root:GetHeight()) / 2)
    root:ClearAllPoints()
    if ns.cue then
        local lane=ns.cue.lanes[3]
        local y=lane.y
        if not lane.free and lane.seat==3 then y=y+(lane.h-root:GetHeight())/2 end
        ns.CuePlace(root,lane.x,y,3)
        return
    end
    root:SetScale(1)
    root:SetPoint("CENTER", UIParent, "CENTER", math.max(-mx, math.min(mx, ns.db.hawkX)), math.max(-my, math.min(my, ns.db.hawkY)))
end
local function Paint(row, left, span, waiting)
    row.bar:SetMinMaxValues(0, span);row.bar:SetValue(left)
    row.time:SetText(waiting and "到场中" or string.format("%.1f", left))
    row.bar:Show()
end
function ns.UpdateHawkBars()
    if not ns.db then return end
    local editing = ns.preview == true and not ns.LayoutLockedByCombat()
    root:SetFrameStrata(editing and "DIALOG" or "MEDIUM")
    root:EnableMouse(editing and ns.db.hawkBars and not ns.db.locked)
    if not ns.db.hawkBars or not (editing or ns.db.enabled) then root:Hide();return end
    local now = GetTime()
    local places = not editing and ns.hawkState and ns.HawkTracker.Places(ns.hawkState) or {}
    local any = editing
    for i, row in ipairs(rows) do
        local h = places[i]
        if editing then Paint(row, SAMPLE[i], 18)
        elseif h and h.source == "pending" then Paint(row, 1, 1, true);any = true
        elseif h and h.expires > now then Paint(row, h.expires - now, math.max(18, h.expires - h.arrives));any = true
        else row.bar:Hide() end
    end
    root:SetShown(any)
end
function ns.ApplyHawkBars()
    if not dragging then Geometry() end
    ns.UpdateHawkBars()
end
function ns.StopHawkDrag(save)
    if not dragging then return end
    root:StopMovingOrSizing();root:SetUserPlaced(false);dragging = false
    if save and not ns.LayoutLockedByCombat() then
        local x, y = root:GetCenter();local px, py = UIParent:GetCenter()
        if x and y and px and py then
            x, y = ns.CenterToParent(x, y, root:GetEffectiveScale(), UIParent:GetEffectiveScale(), px, py)
            ns.db.hawkX = math.max(-4000, math.min(4000, x));ns.db.hawkY = math.max(-4000, math.min(4000, y))
        end
    end
    ns.ApplyHawkBars()
    if ns.RefreshOptions then ns.RefreshOptions() end
end
root:SetScript("OnDragStart", function()
    if ns.cue then return end
    if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then dragging = true;root:StartMoving() end
end)
root:SetScript("OnDragStop", function() ns.StopHawkDrag(true) end)

-- The bars hide with their frame, so a separate frame keeps the clock.
local driver, since = CreateFrame("Frame"), 0
ns.hawkDriver = driver
driver:SetScript("OnUpdate", function(_, elapsed)
    since = since + elapsed
    if since < 0.05 then return end
    since = 0
    if root:IsShown() or (ns.hawkState and #ns.hawkState.records > 0) then pcall(ns.UpdateHawkBars) end
end)
ns.ApplyHawkBars()
end

end)
