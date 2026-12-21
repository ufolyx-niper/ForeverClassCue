-- SPDX-License-Identifier: MIT
-- Adapted from the Skin.lua of ForeverRaidAlerts by the same author.
local _, ns = ...

-- The controls of the settings window and of the positioning toolbar. Everything is drawn from plain frames and flat colour
-- textures: no XML template, no texture file, no frame border API. Nothing at file level creates a frame or reads the saved
-- settings; the window code calls these when it builds. Only font objects the game ships are used.
local S = {}
ns.Skin = S

function S.AnchorEditBar(bar)
    bar:ClearAllPoints()
    bar:SetPoint("TOP",UIParent,"TOP",0,-28)
end

-- One fixed accent colour. Selected navigation bar, switch that is on, filled part of a slider and the edge of a hovered button use it.
S.C = {
    accent = { 0.20, 0.78, 0.72 },
    window = { 0.03, 0.03, 0.04, 0.94 },
    nav    = { 0.045, 0.045, 0.055, 0.97 },
    card   = { 0.085, 0.09, 0.105, 0.96 },
    field  = { 0.05, 0.05, 0.06, 1 },
    button = { 0.13, 0.135, 0.15, 1 },
    hover  = { 0.18, 0.19, 0.215, 1 },
    track  = { 0.02, 0.02, 0.025, 1 },
    edge   = { 0, 0, 0, 1 },
    text   = { 0.90, 0.91, 0.93 },
    dim    = { 0.62, 0.64, 0.68 },
    knob   = { 0.90, 0.92, 0.94, 1 },
    knobOff = { 0.50, 0.52, 0.56, 1 },
    warn   = { 0.95, 0.72, 0.30 },
}
local C = S.C

-- Called after a control changed a setting; the window code points it at its own refresh.
S.afterChange = function() end

local function colour(t, c, a)
    t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
end
S.Colour = colour

-- A texture of one flat colour.
local function flat(frame, layer, c, a, sub)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    colour(t, c, a)
    return t
end

-- Four 1 pixel textures along the inside of a frame. edge.Set(colour) repaints them.
function S.Edge(frame, c)
    local e = {}
    local function line(p1, p2, horizontal)
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetPoint(p1, frame, p1, 0, 0)
        t:SetPoint(p2, frame, p2, 0, 0)
        if horizontal then t:SetHeight(1) else t:SetWidth(1) end
        e[#e + 1] = t
    end
    line("TOPLEFT", "TOPRIGHT", true); line("BOTTOMLEFT", "BOTTOMRIGHT", true)
    line("TOPLEFT", "BOTTOMLEFT", false); line("TOPRIGHT", "BOTTOMRIGHT", false)
    e.Set = function(col)
        e.colour = col
        for _, t in ipairs(e) do colour(t, col) end
    end
    e.Set(c or C.edge)
    return e
end

-- Text. justify is "LEFT" (default), "CENTER" or "RIGHT".
function S.Text(parent, text, w, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    if w then fs:SetWidth(w) end
    fs:SetJustifyH(justify or "LEFT")
    fs:SetText(text or "")
    return fs
end

-- The plain text colour of the skin (the game font objects are white or gold by themselves).
function S.Paint(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

-- One line text: longer text is cut off at the edge of its width.
function S.OneLine(fs)
    pcall(fs.SetWordWrap, fs, false)
    pcall(fs.SetMaxLines, fs, 1)
end

-- A panel with a flat fill and a 1 pixel black edge. kind: "window", "nav", "card" or "field".
function S.Panel(parent, name, kind)
    local f = CreateFrame("Frame", name, parent)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    colour(f.bg, C[kind or "card"])
    f.edge = S.Edge(f, C.edge)
    return f
end

-- Section heading.
function S.Heading(parent, text, w)
    local fs = S.Text(parent, text, w, "GameFontNormal")
    S.Paint(fs, C.text)
    return fs
end

-- Every control can be switched off with S.SetEnabled(control, false): it is dimmed and its handlers do nothing (control.off).
function S.SetEnabled(c, on)
    on = on and true or false
    c.off = not on
    local k = c.skinKind
    if k == "slider" then
        local set = c.slider.SetEnabled
        if set then set(c.slider, on) end
        c.slider:EnableMouse(on)
    elseif k == "input" then
        c.eb:EnableMouse(on)
        local kb = c.eb.EnableKeyboard
        if kb then kb(c.eb, on) end
        if not on then c.eb:ClearFocus() end
    else
        if k == "dropdown" and not on and S.OpenDropdown() == c then S.CloseDropdowns() end
        c:SetEnabled(on)
    end
    c:SetAlpha(on and 1 or 0.45)
end

-- Button: flat fill, black edge, the edge turns accent while the mouse is over it. The text lives in b.label; b.text mirrors it.
function S.Button(parent, text, w, fn, h)
    local b = CreateFrame("Button", nil, parent)
    b.skinKind = "button"
    b.off = false
    b:SetSize(w or 120, h or 24)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    colour(b.bg, C.button)
    b.edge = S.Edge(b, C.edge)
    b.label = S.Text(b, "", nil, "GameFontHighlightSmall", "CENTER")
    b.label:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.label:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    S.OneLine(b.label)
    b.SetText = function(self, t) self.text = t; self.label:SetText(t) end
    b.GetText = function(self) return self.text end
    b:SetText(text or "")
    local over = false
    b:SetScript("OnEnter", function(self) over = true; self.edge.Set(C.accent); colour(self.bg, C.hover) end)
    b:SetScript("OnLeave", function(self) over = false; self.edge.Set(C.edge); colour(self.bg, C.button) end)
    b:SetScript("OnMouseDown", function(self) colour(self.bg, C.card) end)
    b:SetScript("OnMouseUp", function(self) colour(self.bg, over and C.hover or C.button) end)
    if fn then b:SetScript("OnClick", function(self)
        if self and self.off then return end
        fn(self)
    end) end
    return b
end

-- Row of a list (navigation, drop-down entries): text only, a bar in the accent colour on the left while selected.
function S.NavButton(parent, text, w, h, fn)
    local b = CreateFrame("Button", nil, parent)
    b.skinKind = "nav"
    b:SetSize(w, h)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    colour(b.bg, { 1, 1, 1 }, 0)
    b.bar = flat(b, "ARTWORK", C.accent)
    b.bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    b.bar:SetWidth(3)
    b.bar:Hide()
    b.label = S.Text(b, "", w - 20, "GameFontHighlightSmall")
    b.label:SetPoint("LEFT", b, "LEFT", 12, 0)
    S.OneLine(b.label)
    b.SetText = function(self, t) self.text = t; self.label:SetText(t) end
    b.GetText = function(self) return self.text end
    b:SetText(text or "")
    b.selected = false
    local function paint(self, over)
        if self.selected then
            colour(self.bg, { 1, 1, 1 }, 0.08)
            S.Paint(self.label, C.text)
        else
            colour(self.bg, { 1, 1, 1 }, over and 0.05 or 0)
            S.Paint(self.label, over and C.text or C.dim)
        end
    end
    b.SetSelected = function(self, on)
        self.selected = on and true or false
        if self.selected then self.bar:Show() else self.bar:Hide() end
        paint(self, false)
    end
    b:SetScript("OnEnter", function(self) paint(self, true) end)
    b:SetScript("OnLeave", function(self) paint(self, false) end)
    if fn then b:SetScript("OnClick", function(self) fn(self) end) end
    paint(b, false)
    return b
end

-- Close button: a multiplication sign, no frame.
function S.CloseButton(parent, fn)
    local b = CreateFrame("Button", nil, parent)
    b.skinKind = "close"
    b:SetSize(32, 32)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    colour(b.bg, { 1, 1, 1 }, 0)
    b.label = S.Text(b, "\195\151", nil, "GameFontNormalLarge", "CENTER")
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    S.Paint(b.label, C.dim)
    b:SetScript("OnEnter", function(self) colour(self.bg, { 1, 1, 1 }, 0.08); S.Paint(self.label, C.text) end)
    b:SetScript("OnLeave", function(self) colour(self.bg, { 1, 1, 1 }, 0); S.Paint(self.label, C.dim) end)
    if fn then b:SetScript("OnClick", function(self) fn(self) end) end
    return b
end

------------------------------------------------------------------ switch

local SW, SH = 32, 16      -- size of the switch

local function paintSwitch(b)
    local on = b.checked == true
    colour(b.track, on and C.accent or C.track)
    colour(b.knob, on and C.knob or C.knobOff)
    b.knob:ClearAllPoints()
    if on then b.knob:SetPoint("RIGHT", b.track, "RIGHT", -2, 0) else b.knob:SetPoint("LEFT", b.track, "LEFT", 2, 0) end
end

-- Switch with a text to its left. The whole button (w x h) is the click area, the text included. get() gives the current value,
-- set(v) is called with the new one. o.noLabel: only the switch, centred in the button. o.labelW: width of the text.
-- SetChecked only paints: the display code can call it (or b.Update) without anything being written.
function S.Toggle(parent, text, get, set, w, h, o)
    o = o or {}
    local b = CreateFrame("Button", nil, parent)
    b.skinKind = "toggle"
    b.off = false
    b:SetSize(w, h or 28)
    b.over = b:CreateTexture(nil, "BACKGROUND")
    b.over:SetAllPoints(b)
    colour(b.over, { 1, 1, 1 }, 0)
    b.rim = flat(b, "BORDER", C.edge)
    b.rim:SetSize(SW + 2, SH + 2)
    b.track = flat(b, "ARTWORK", C.track)
    b.track:SetSize(SW, SH)
    b.knob = b:CreateTexture(nil, "OVERLAY")
    b.knob:SetSize(SH - 4, SH - 4)
    if o.noLabel then
        b.track:SetPoint("CENTER", b, "CENTER", 0, 0)
    else
        b.track:SetPoint("RIGHT", b, "RIGHT", -12, 0)
        b.label = S.Text(b, text, o.labelW or (w - 24 - SW - 12), "GameFontHighlightSmall")
        b.label:SetPoint("LEFT", b, "LEFT", o.indent or 12, 0)
    end
    b.rim:SetPoint("CENTER", b.track, "CENTER", 0, 0)
    b.checked = false
    b.SetChecked = function(self, v) self.checked = v and true or false; paintSwitch(self) end
    b.GetChecked = function(self) return self.checked end
    paintSwitch(b)
    b:SetScript("OnClick", function(self)
        if self.off then return end
        self:SetChecked(not self.checked)
        if set then set(self.checked) end
        S.afterChange()
    end)
    b:SetScript("OnEnter", function(self) colour(self.over, { 1, 1, 1 }, 0.045) end)
    b:SetScript("OnLeave", function(self) colour(self.over, { 1, 1, 1 }, 0) end)
    b.Update = function() b:SetChecked(get and get() or false) end
    return b
end

------------------------------------------------------------------ slider

-- A value on the grid of step, inside lo..hi. The saved value is kept free of floating point residue (0.7, not 0.7000000000000001).
function S.Round(v, lo, hi, step)
    v = math.floor(v / step + 0.5) * step
    v = math.max(lo, math.min(hi, v))
    return tonumber(string.format("%.6g", v))
end

-- Scrolls a scroll frame by one wheel step (delta is +1 up, -1 down).
function S.WheelScroll(sf, delta)
    if not sf then return end
    local range = sf:GetVerticalScrollRange() or 0
    local cur = sf:GetVerticalScroll() or 0
    sf:SetVerticalScroll(math.max(0, math.min(range, cur - delta * 36)))
    if sf.UpdateBar then sf.UpdateBar() end
end

-- Slider with the value to its right. o = { lo, hi, step, w (track), fmt, get, set, scroll }. The frame returned holds the track
-- (c.slider) and the number (c.valueText). The value goes through S.Round before set() is called. A click on the track or a drag moves
-- the thumb; the wheel with Shift held changes the value by one step, without Shift it scrolls o.scroll (the page) as if the
-- slider were not there.
function S.Slider(parent, o)
    local c = CreateFrame("Frame", nil, parent)
    c.skinKind = "slider"
    c.off = false
    local vw = o.valueW or 46
    c:SetSize(o.w + 8 + vw, 20)
    local sl = CreateFrame("Slider", nil, c)
    sl:SetSize(o.w, 18)
    sl:SetPoint("LEFT", c, "LEFT", 0, 0)
    sl:EnableMouse(true)
    pcall(sl.SetOrientation, sl, "HORIZONTAL")
    sl:SetMinMaxValues(o.lo, o.hi)
    sl:SetValueStep(o.step)
    pcall(sl.SetObeyStepOnDrag, sl, true)
    sl.rim = flat(sl, "BORDER", C.edge)
    sl.rim:SetPoint("LEFT", sl, "LEFT", -1, 0)
    sl.rim:SetPoint("RIGHT", sl, "RIGHT", 1, 0)
    sl.rim:SetHeight(6)
    sl.track = flat(sl, "BACKGROUND", C.track)
    sl.track:SetPoint("LEFT", sl, "LEFT", 0, 0)
    sl.track:SetPoint("RIGHT", sl, "RIGHT", 0, 0)
    sl.track:SetHeight(4)
    sl.fill = flat(sl, "ARTWORK", C.accent)
    sl.fill:SetPoint("LEFT", sl, "LEFT", 0, 0)
    sl.fill:SetHeight(4)
    sl.fill:SetWidth(1)
    local thumb = sl:CreateTexture(nil, "OVERLAY")
    colour(thumb, C.knob)
    thumb:SetSize(8, 16)
    sl:SetThumbTexture(thumb)
    sl.thumb = thumb
    c.slider = sl
    c.valueText = S.Text(c, "", vw, "GameFontHighlightSmall", "RIGHT")
    c.valueText:SetPoint("LEFT", sl, "RIGHT", 8, 0)

    local guard = false          -- true while the display moves the thumb: SetValue then fires OnValueChanged, which must not write back
    local function paint(v)
        local frac = (v - o.lo) / (o.hi - o.lo)
        frac = math.max(0, math.min(1, frac))
        if frac > 0 then sl.fill:SetWidth(math.max(1, frac * o.w)); sl.fill:Show() else sl.fill:Hide() end
        c.valueText:SetText(string.format(o.fmt or "%g", v))
    end
    -- the display follows the saved value (the thumb sits on the nearest grid value, the number shows the saved value as it is)
    c.Update = function()
        local v = o.get()
        if type(v) ~= "number" then return end
        guard = true
        pcall(sl.SetValue, sl, v)
        guard = false
        paint(v)
    end
    -- a change from the user: onto the grid, inside the range, then to the setting function
    local function change(v)
        if not c.off then
            local r = S.Round(v, o.lo, o.hi, o.step)
            if r ~= o.get() then
                o.set(r)
                S.afterChange()
            end
        end
        c.Update()
    end
    c.change = change
    sl:SetScript("OnValueChanged", function(self, v)
        if guard then return end
        change(v)
    end)
    pcall(sl.EnableMouseWheel, sl, true)
    sl:SetScript("OnMouseWheel", function(self, delta)
        if not c.off and IsShiftKeyDown and IsShiftKeyDown() then
            local cur = o.get()
            if type(cur) == "number" then change(cur + delta * o.step) end
        else
            S.WheelScroll(o.scroll, delta)
        end
    end)
    return c
end

------------------------------------------------------------------ drop-down

local openDrop, catcher
local ENTRY_H = 22

local function closeDrop()
    local d = openDrop
    if not d then return end
    openDrop = nil
    d.opened = false
    d.popup:Hide()
    if catcher then catcher:Hide() end
end
S.CloseDropdowns = closeDrop
function S.OpenDropdown() return openDrop end

local function drawEntries(d)
    local list, o = d.list, d.o
    local n = #list
    local rows = math.min(n, d.maxRows)
    d.offset = math.max(0, math.min(n - rows, d.offset))
    d.popup:SetHeight(rows * ENTRY_H + 2)
    local current = o.get()
    for i = 1, rows do
        local e = d.entries[i]
        if not e then
            e = S.NavButton(d.popup, "", o.w - 2, ENTRY_H, nil)
            e:SetPoint("TOPLEFT", d.popup, "TOPLEFT", 1, -1 - (i - 1) * ENTRY_H)
            e:SetScript("OnClick", function(self)
                local v = self.value
                closeDrop()
                o.set(v)
                S.afterChange()
            end)
            d.entries[i] = e
        end
        local v = list[d.offset + i]
        e.value = v
        e:SetText(o.show(v))
        e:SetSelected(v == current)
        e:Show()
    end
    for i = rows + 1, #d.entries do d.entries[i]:Hide() end
    if n > rows then
        local th = rows * ENTRY_H
        d.popup.thumb:SetHeight(math.max(10, th * rows / n))
        d.popup.thumb:ClearAllPoints()
        d.popup.thumb:SetPoint("TOPRIGHT", d.popup, "TOPRIGHT", -1, -1 - (th - math.max(10, th * rows / n)) * d.offset / (n - rows))
        d.popup.thumb:Show()
    else
        d.popup.thumb:Hide()
    end
end

local function openDropdown(d)
    closeDrop()
    local o = d.o
    d.list = o.values()
    local current, at = o.get(), 1
    for i, v in ipairs(d.list) do if v == current then at = i end end
    d.offset = at - 1
    drawEntries(d)
    d.popup:ClearAllPoints()
    local okB, bottom = pcall(d.GetBottom, d)
    local up = okB and type(bottom) == "number" and bottom < d.popup:GetHeight() + 8
    if up then d.popup:SetPoint("BOTTOMLEFT", d, "TOPLEFT", 0, 2) else d.popup:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -2) end
    if not catcher then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        catcher:SetFrameLevel(10)
        catcher:EnableMouse(true)
        catcher:SetScript("OnClick", closeDrop)
        catcher:Hide()
    end
    catcher:Show()
    d.popup:Show()
    d.opened = true
    openDrop = d
end

-- Drop-down: a button showing the current choice; a click opens the list below it (above it when there is no room), a choice or
-- a click anywhere else closes it. o = { w, values (function: list of values), get, set, show (value to text), maxRows }.
-- The list lives on UIParent above every window, so no scroll frame clips it. More than maxRows values: the wheel scrolls.
function S.Dropdown(parent, o)
    local d = S.Button(parent, "", o.w or 180, nil, 24)
    d.skinKind = "dropdown"
    d.o = o
    d.maxRows = o.maxRows or 10
    d.entries, d.list, d.offset, d.opened = {}, {}, 0, false
    d.label:ClearAllPoints()
    d.label:SetPoint("LEFT", d, "LEFT", 8, 0)
    d.label:SetPoint("RIGHT", d, "RIGHT", -24, 0)
    d.label:SetJustifyH("LEFT")
    d.arrow = {}
    for i, w in ipairs({ 9, 7, 5, 3, 1 }) do
        local t = flat(d, "OVERLAY", C.dim)
        t:SetSize(w, 1)
        t:SetPoint("CENTER", d, "RIGHT", -14, 3 - i)
        d.arrow[i] = t
    end
    local pop = S.Panel(UIParent, nil, "field")
    pop:SetSize(o.w or 180, 40)
    pop:SetFrameStrata("FULLSCREEN_DIALOG")
    pop:SetFrameLevel(30)
    pop:SetClampedToScreen(true)
    pop:EnableMouse(true)
    pop:EnableMouseWheel(true)
    pop.thumb = flat(pop, "OVERLAY", C.accent, 0.7)
    pop.thumb:SetWidth(2)
    pop.thumb:Hide()
    pop:SetScript("OnMouseWheel", function(_, delta)
        d.offset = d.offset - delta
        drawEntries(d)
    end)
    pop:Hide()
    d.popup = pop
    d:SetScript("OnClick", function(self)
        if self.off then return end
        if openDrop == self then closeDrop() else openDropdown(self) end
    end)
    d:SetScript("OnHide", function(self) if openDrop == self then closeDrop() end end)
    d.Update = function() d:SetText(o.show(o.get())) end
    return d
end

------------------------------------------------------------------ scroll area

-- Scroll frame with the content frame as its scroll child (sf.content), the wheel and a slim bar at its right edge that shows where
-- the view is and can be dragged. w, h: the visible size; the content is cw wide (default w - 10).
function S.ScrollArea(parent, w, h, cw)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    sf:SetSize(w, h)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(cw or (w - 10), h)
    sf:SetScrollChild(content)
    sf.content = content
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta) S.WheelScroll(self, delta) end)

    local bar = CreateFrame("Frame", nil, sf)
    bar:SetSize(6, h)
    bar:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 0, 0)
    bar.track = flat(bar, "BACKGROUND", C.track, 0.6)
    bar.track:SetAllPoints(bar)
    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(6)
    thumb:EnableMouse(true)
    thumb.bg = flat(thumb, "ARTWORK", C.dim, 0.55)
    thumb.bg:SetAllPoints(thumb)
    sf.bar, sf.thumb = bar, thumb
    local thumbH = 24
    sf.UpdateBar = function()
        local range = sf:GetVerticalScrollRange() or 0
        if range <= 0 then bar:Hide(); return end
        bar:Show()
        thumbH = math.max(24, h * h / (h + range))
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -(h - thumbH) * (sf:GetVerticalScroll() or 0) / range)
    end
    sf:SetScript("OnVerticalScroll", function() sf.UpdateBar() end)
    sf:SetScript("OnScrollRangeChanged", function() sf.UpdateBar() end)
    local drag
    thumb:SetScript("OnMouseDown", function(self)
        if not GetCursorPosition then return end
        local _, y = GetCursorPosition()
        drag = { y = y / (self:GetEffectiveScale() or 1), s = sf:GetVerticalScroll() or 0 }
        self:SetScript("OnUpdate", function(me)
            if not drag then return end
            local _, cy = GetCursorPosition()
            local range = sf:GetVerticalScrollRange() or 0
            local room = h - thumbH
            if room > 0 and range > 0 then
                local want = drag.s + (drag.y - cy / (me:GetEffectiveScale() or 1)) / room * range
                sf:SetVerticalScroll(math.max(0, math.min(range, want)))
            end
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) drag = nil; self:SetScript("OnUpdate", nil) end)
    thumb:SetScript("OnHide", function(self) drag = nil; self:SetScript("OnUpdate", nil) end)
    bar:Hide()
    return sf
end

------------------------------------------------------------------ input

-- Single line input with a grey hint while it is empty. onChange(text) runs at every change of the text (typed or set).
-- onCommit(text) runs when Enter is pressed or the focus is lost after the user typed something (f.dirty); Escape drops what was
-- typed and calls onCancel(). f.SetValue(text) is for the display code: it never counts as typing, and it leaves the box alone
-- while the user is in the middle of typing. The frame returned holds the edit box as f.eb.
function S.Input(parent, w, h, hint, onChange, onCommit, onCancel)
    local f = S.Panel(parent, nil, "field")
    f.skinKind = "input"
    f.off = false
    f.focused = false
    f:SetSize(w, h or 24)
    local eb = CreateFrame("EditBox", nil, f)
    eb:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -2)
    eb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 2)
    eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal)
    pcall(eb.SetMaxLetters, eb, 40)
    f.eb = eb
    f.hint = S.Text(f, hint, w - 16, "GameFontDisableSmall")
    f.hint:SetPoint("LEFT", f, "LEFT", 8, 0)
    S.OneLine(f.hint)
    f.dirty = false
    local function sync()
        if (eb:GetText() or "") == "" and not f.focused then f.hint:Show() else f.hint:Hide() end
    end
    local function commit()
        if not f.dirty then return end
        f.dirty = false
        if onCommit and not f.off then onCommit(eb:GetText() or "") end
    end
    eb:SetScript("OnTextChanged", function(self, userInput)
        if userInput then f.dirty = true end
        sync()
        if onChange then onChange(self:GetText() or "") end
    end)
    eb:SetScript("OnEditFocusGained", function() f.focused = true; f.edge.Set(C.accent); sync() end)
    eb:SetScript("OnEditFocusLost", function() f.focused = false; f.edge.Set(C.edge); commit(); sync() end)
    eb:SetScript("OnEscapePressed", function(self)
        f.dirty = false
        if onCancel then onCancel() end
        self:ClearFocus()
    end)
    eb:SetScript("OnEnterPressed", function(self) commit(); self:ClearFocus() end)
    f.SetValue = function(text)
        if f.focused and f.dirty then return end
        eb:SetText(text)
        sync()
    end
    f.Sync = sync
    sync()
    return f
end
