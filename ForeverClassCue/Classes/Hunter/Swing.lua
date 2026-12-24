-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Swing",function(...)
-- Auto Shot bar: how far the ranged weapon is into its reload, and when the
-- player has to stand still for the next shot. The client reports each swing
-- (PLAYER_SWING); a finished Auto Shot cast is the fallback when that report is
-- missing or protected. Nothing here feeds the rotation.
local _, ns = ...

-- The half second of standing still and the restart on a main hand swing are
-- working assumptions; the action trace records how well they predict.
local AIM, GRACE, SAME_SHOT = 0.5, 0.25, 0.5
local M = {};ns.SwingModel = M
local function Good(v) return type(v) == "number" and v == v and v > 0.1 and v < 60 end

function M.New() return {} end
-- Reload time from a readable value. readable=false (protected) keeps the last one.
function M.Speed(st, v, readable)
    if not readable then return end
    if Good(v) then st.speed = v;return end
    st.speed = nil;st.start = nil;st.dur = nil;st.fromShot = nil;st.on = nil;st.onAt = nil
end
-- When the next shot is expected, or nil with nothing to go by.
function M.Shot(st, lag)
    lag = lag or 0
    local at = st.start and st.start + st.dur or nil
    if st.on == true then
        local function Later(v) if v and (not at or v > at) then at = v end end
        Later(st.stopAt and st.stopAt + AIM + lag);Later(st.onAt and st.onAt + AIM + lag)
    end
    return at
end
-- A shot left the bow. Returns what it was counted as and the error of the last prediction.
function M.Fired(st, now, dur, native, lag)
    if not native and st.nativeAt and now - st.nativeAt < SAME_SHOT then return nil end
    if native and Good(dur) then st.speed = dur end
    local same = native and st.castAt and now - st.castAt < SAME_SHOT
    local expected = not same and st.start and M.Shot(st, lag) or nil
    if native then st.nativeAt = now else st.castAt = now end
    st.lastAt = now
    if st.on == nil then st.on = true end
    if not st.speed then st.start = nil;return "unknown" end
    st.start = now;st.dur = st.speed;st.fromShot = true
    return same and "same" or "shot", expected and now - expected or nil
end
-- A main hand swing is taken to restart the ranged reload.
function M.Melee(st, now)
    if not st.speed or not (st.on == true or st.start) then return false end
    st.start = now;st.dur = st.speed;st.fromShot = false
    return true
end
function M.On(st, now) if st.on ~= true then st.on = true;st.onAt = now;st.lastAt = now end end
function M.Off(st) st.on = false;st.onAt = nil end
function M.Move(st,now) st.moving = true;st.moveAt=now end
function M.Stop(st, now) if st.moving then st.moving = false;st.stopAt = now end end
-- Drops what is over, so that a later step or stop cannot bring it back.
function M.Tick(st, now, combat)
    if st.on ~= true and st.start and now >= st.start + st.dur then st.start = nil;st.dur = nil;st.fromShot = nil end
    if not combat and st.on == true and now - (st.lastAt or now) > (st.speed or 3) + 3.5 then
        st.on = nil;st.onAt = nil;st.start = nil;st.dur = nil;st.fromShot = nil
    end
end
-- phase, fill 0..1, seconds left (nil when nobody can know)
function M.View(st, now, lag)
    lag = lag or 0
    local due = st.start and st.start + st.dur or nil
    local fill = due and math.max(0, math.min(1, (now - st.start) / st.dur)) or 1
    if st.on ~= true then
        if due and st.fromShot and now < due then return "move", fill, due - now end
        return nil
    end
    if not due and not st.speed then return nil end
    local aiming = not due or now >= due - AIM - lag
    if st.moving and aiming then return "held", fill end
    local shot = M.Shot(st, lag)
    if not shot then return "wait", 1 end
    if not aiming then return "move", fill, shot - now end
    if now <= shot + GRACE then return "still", fill, math.max(0, shot - now) end
    return "wait", fill
end
-- Where the bar should be when the player has to stand still, 0..1 or nil.
function M.Mark(st, lag)
    if not st.start then return nil end
    local at = (st.dur - AIM - (lag or 0)) / st.dur
    return at > 0 and at < 1 and at or nil
end

function ns.InitSwingBar()
if ns.swingRoot then return end
local WHITE = "Interface\\Buttons\\WHITE8X8"
local COLOURS = {move = {0.56, 0.72, 0.79}, still = {0.95, 0.70, 0.24}, held = {0.85, 0.34, 0.29}, wait = {0.5, 0.5, 0.5}}
local WORDS = {held = "停步", wait = "等待"}

local timer=ns.AttackTimer
local hand={}
local offset=0
local st = M.New()
ns.swingState = st
local root = CreateFrame("Frame", nil, UIParent)
ns.swingRoot = root
root:SetMovable(true);root:SetClampedToScreen(true);root:SetUserPlaced(false)
root:RegisterForDrag("LeftButton");root:EnableMouse(false);root:Hide()
local dragging = false
local bar = CreateFrame("StatusBar", nil, root)
bar:EnableMouse(false);bar:SetStatusBarTexture(WHITE);bar:SetMinMaxValues(0, 1)
local back = bar:CreateTexture(nil, "BACKGROUND")
back:SetAllPoints(bar);back:SetColorTexture(0, 0, 0, 0.65)
local line = bar:CreateTexture(nil, "OVERLAY")
line:SetColorTexture(1, 1, 1, 0.95);line:Hide()
local text = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
text:SetTextColor(1, 1, 1)
ns.swingBar, ns.swingLine, ns.swingLabel = bar, line, text
local shownText, shownColour, shownMark = nil, nil, false

local handRow=ns.MainHandRow(root)
local melee=handRow.bar
ns.mainHandBar,ns.mainHandLabel=melee,handRow.label

local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    return ns.Clean(v)
end
local lagValue, lagAt = 0, nil
local function Lag(now)
    if not lagAt or now - lagAt >= 5 or now < lagAt then
        lagAt = now
        local ok, _, _, _, world = pcall(GetNetStats)
        world = ok and ns.Clean(world) or nil
        lagValue = type(world) == "number" and world == world and math.max(0, math.min(0.3, world / 1000)) or 0
    end
    return lagValue
end
local function ReadSpeed()
    if type(UnitAttackSpeed) ~= "function" then return end
    local ok, main, _, ranged = pcall(UnitAttackSpeed, "player")
    timer.speedChanged(hand,ok and ns.Clean(main) or nil)
    if not ok or (issecretvalue and issecretvalue(ranged)) then return end
    M.Speed(st, ranged, true)
end
local function ReadMoving()
    local speed = Try(GetUnitSpeed, "player")
    if type(speed) == "number" then st.moving = speed > 0 end
end
local function Clear()
    timer.clear(hand)
    for k in pairs(st) do st[k] = nil end
    ReadSpeed();ReadMoving()
end
local function Restart()
    Clear()
    if Try(C_Spell and C_Spell.IsAutoRepeatSpell, ns.spells.auto[1]) == true then M.On(st, GetTime()) end
end

local function Geometry()
    if not ns.MainHandEnabled(ns.db) then timer.clear(hand) end
    local w, h, font = ns.db.swingWidth, ns.db.swingHeight, ns.FitFont(ns.db.swingFont)
    local path, _, flags = text:GetFont()
    if path then text:SetFont(path, font, flags) end
    local inside = ns.BarTextInside(h, font)
    local _,step,total=ns.AttackRows(ns.db)
    offset=step/2
    root:SetSize(w,total)
    handRow.layout(w,h,font,inside,step)
    bar:SetSize(w, h);bar:ClearAllPoints();bar:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
    text:ClearAllPoints()
    if inside then text:SetPoint("CENTER", bar, "CENTER", 0, 0) else text:SetPoint("TOP", bar, "BOTTOM", 0, -2) end
    line:SetSize(2, h);shownMark = false
    local mx = math.max(0, (UIParent:GetWidth() - w) / 2)
    local my = math.max(0, (UIParent:GetHeight() - root:GetHeight()) / 2)
    root:ClearAllPoints()
    root:SetScale(ns.cue and ns.cue.q or 1)
    if ns.cue then
        local p=ns.cue
        mx=math.max(0,(UIParent:GetWidth()/2-12*p.k)/p.q-w/2)
        my=math.max(0,(UIParent:GetHeight()/2-12*p.k)/p.q-root:GetHeight()/2)
        root:SetPoint("CENTER",UIParent,"CENTER",math.max(-mx,math.min(mx,ns.db.swingX*p.k/p.q)),math.max(-my,math.min(my,ns.db.swingY*p.k/p.q-offset)))
    else
    root:SetPoint("CENTER", UIParent, "CENTER", math.max(-mx, math.min(mx, ns.db.swingX)), math.max(-my, math.min(my, ns.db.swingY-offset)))
    end
end
local function Paint(phase, fill, left, mark)
    local cue = ns.db.swingStill
    local colour = cue and phase or "move"
    if colour ~= shownColour then
        shownColour = colour
        local c = COLOURS[colour];bar:SetStatusBarColor(c[1], c[2], c[3])
    end
    bar:SetValue(fill)
    if not cue then mark = nil end
    if mark ~= shownMark then
        shownMark = mark
        if mark then line:ClearAllPoints();line:SetPoint("LEFT", bar, "LEFT", mark * ns.db.swingWidth - 1, 0);line:Show() else line:Hide() end
    end
    local words = ""
    if left then words = ns.db.swingText and string.format("%.1f", left) or ""
    elseif cue and ns.db.swingText then words = WORDS[phase] or "" end
    if words ~= shownText then shownText = words;text:SetText(words) end
end

local rangeAt, faded, inRange
function M.DelayCue(s,now,lag,range)
    if not (s.moving and s.on==true and s.fromShot and s.start and range==true) then return false end
    if s.onAt and s.onAt>s.start then return false end
    local due=M.Shot(s,lag)
    return s.moveAt~=nil and s.moveAt<=due and now>=due+.1 and now<=due+.6 and s.warned~=s.start
end
local function Fade(now, force)
    if not force and rangeAt and now - rangeAt < 0.2 and now >= rangeAt then return end
    rangeAt = now
    inRange = Try(C_Spell and C_Spell.IsSpellInRange, ns.known and ns.known.arcane or ns.spells.auto[1], "target")
    local far = inRange == false
    if far ~= faded then faded = far;bar:SetAlpha(far and 0.4 or 1) end
end
function ns.UpdateSwingBar()
    if not ns.db then return end
    -- The clock runs on while the bar is off or a sample is shown.
    local now = GetTime()
    M.Tick(st, now, Try(InCombatLockdown) == true)
    local editing = ns.preview == true and not ns.LayoutLockedByCombat()
    root:SetFrameStrata(editing and "DIALOG" or "MEDIUM")
    local ranged,main=ns.db.swingBar,ns.MainHandEnabled(ns.db)
    root:EnableMouse(editing and (ranged or main) and not ns.db.locked)
    local progress,remaining=timer.view(hand,now)
    if not editing and (not ns.db.enabled or (ns.db.swingCombat and Try(InCombatLockdown)~=true)) then
        root:Hide();return
    end
    if editing then progress,remaining=.35,1.6 end
    local showHand=main and progress~=nil
    if showHand then handRow.paint(progress,remaining,ns.db.swingText)
    elseif melee:IsShown() then melee:Hide() end
    if editing and ranged then
        if faded ~= false then faded = false;bar:SetAlpha(1) end
        Paint("move",0.6,1.1,0.8);bar:Show();root:Show();return
    end
    local lag,phase,fill,left
    if ranged then lag=Lag(now);phase,fill,left=M.View(st,now,lag) end
    if not phase then
        if bar:IsShown() then bar:Hide() end
        root:SetShown(showHand)
        return
    end
    Fade(now,not root:IsShown() or not bar:IsShown())
    if not bar:IsShown() then bar:Show() end
    if phase=="held" and ns.db.swingSound and ns.db.swingStill and M.DelayCue(st,now,lag,inRange)
        and Try(InCombatLockdown)==true and Try(UnitIsDeadOrGhost,"player")==false
        and Try(UnitCanAttack,"player","target")==true and Try(UnitIsDeadOrGhost,"target")==false
        and Try(C_Spell and C_Spell.IsSpellInRange,ns.known.arcane or 75,"target")==true then
        st.warned=st.start
        pcall(PlaySound,8959,"SFX")
    end
    Paint(phase, fill, left, st.on == true and M.Mark(st, lag) or nil)
    root:Show()
end
-- A failure hides this bar and leaves everything else running.
local function Refresh()
    if not pcall(ns.UpdateSwingBar) then ns.swingError = true;pcall(root.Hide, root) end
end
ns.RefreshSwingBar = Refresh
function ns.ApplySwingBar()
    if not dragging and not pcall(Geometry) then ns.swingError = true end
    Refresh()
end
function ns.StopSwingDrag(save)
    if not dragging then return end
    root:StopMovingOrSizing();root:SetUserPlaced(false);dragging = false
    if save and not ns.LayoutLockedByCombat() then
        local x, y = root:GetCenter();local px, py = UIParent:GetCenter()
        if x and y and px and py then
            x, y = ns.CenterToParent(x, y, root:GetEffectiveScale(), UIParent:GetEffectiveScale(), px, py)
            -- Store the first row's centre, even when dragging a two-row group.
            y=y+offset*root:GetEffectiveScale()/UIParent:GetEffectiveScale()
            if ns.cue then x,y=x/ns.cue.k,y/ns.cue.k end
            ns.db.swingX = math.max(-4000, math.min(4000, x));ns.db.swingY = math.max(-4000, math.min(4000, y))
        end
    end
    ns.ApplySwingBar()
    if ns.RefreshOptions then ns.RefreshOptions() end
end
root:SetScript("OnDragStart", function()
    if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then dragging = true;root:StartMoving() end
end)
root:SetScript("OnDragStop", function() ns.StopSwingDrag(true) end)

-- "shot" lines in the action trace: source, reload, error of the prediction.
local function Trace(how, readable, err, now)
    if not ns.db or not ns.db.probe or not ns.TraceEvent then return end
    pcall(ns.TraceEvent, "shot", string.format("%s|%s|%s|%s", how, readable and "read" or "hidden",
        st.speed and string.format("%.2f", st.speed) or "?", err and string.format("%.2f", err) or "-"), now)
end
local function OnEvent(event, a, b, c)
    event = ns.Clean(event)
    if not event or not ns.db then return end
    local now = GetTime()
    if event == "PLAYER_SWING" then
        local kind,dur=timer.event(a,b)
        if kind=="ranged" then
            local how, err = M.Fired(st, now, dur, true, Lag(now))
            Trace("swing-" .. how, type(dur) == "number", err, now)
        elseif kind=="main" then
            if ns.MainHandEnabled(ns.db) then
                timer.begin(hand,now,dur,Try(UnitAttackSpeed,"player"))
            end
            if M.Melee(st, now) then Trace("melee", true, nil, now) end
        elseif kind == nil then timer.clear(hand);Trace("type", false, nil, now) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local id = ns.Clean(c)
        if type(id) ~= "number" or ns.byID[id] ~= "auto" then return end
        local how, err = M.Fired(st, now, nil, false, Lag(now))
        if how then Trace("cast-" .. how, true, err, now) end
    elseif event == "START_AUTOREPEAT_SPELL" then M.On(st, now);Trace("on", true, nil, now)
    elseif event == "STOP_AUTOREPEAT_SPELL" then M.Off(st);Trace("off", true, nil, now)
    elseif event == "PLAYER_STARTED_MOVING" then M.Move(st,now)
    elseif event == "PLAYER_STOPPED_MOVING" then M.Stop(st, now)
    elseif event == "UNIT_ATTACK_SPEED" then ReadSpeed()
    elseif event == "PLAYER_TARGET_CHANGED" then rangeAt = nil;timer.clear(hand)
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        local slot=ns.Clean(a)
        if slot==nil or slot==16 then timer.clear(hand) end
    elseif event == "PLAYER_DEAD" then Clear()
    elseif event == "PLAYER_ENTERING_WORLD" then Restart() end
    Refresh()
end
local driver = CreateFrame("Frame")
ns.swingDriver = driver
for _, event in ipairs({"PLAYER_SWING", "START_AUTOREPEAT_SPELL", "STOP_AUTOREPEAT_SPELL", "PLAYER_STARTED_MOVING",
    "PLAYER_STOPPED_MOVING", "PLAYER_TARGET_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_DEAD", "PLAYER_ENTERING_WORLD"}) do
    pcall(driver.RegisterEvent, driver, event)
end
pcall(driver.RegisterUnitEvent, driver, "UNIT_ATTACK_SPEED", "player")
pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_SUCCEEDED", "player")
driver:SetScript("OnEvent", function(_, ...)
    if not pcall(OnEvent, ...) then ns.swingError = true end
end)
-- The bar hides with its frame, so a separate frame keeps the clock.
driver:SetScript("OnUpdate", function() if root:IsShown() or st.on == true or st.start or hand.start then Refresh() end end)
pcall(Restart)
ns.ApplySwingBar()
end

end)
