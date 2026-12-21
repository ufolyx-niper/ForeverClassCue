-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("HUNTER","Sting",function(...)
-- Modified 2026-11-26: target-scoped retry policy for the missing-Sting highlight.
-- Modified 2026-11-22 by ufolyx-niper: HunterCue integration and pure-icon monitoring.
-- Modified 2026-11-23: conditional native glow, padded mask and transition-only opening visibility.
-- Aura clipping after EverAuras, and health-curve projection after Last Breath Forever.
-- Adapted from SerpentStingHint 0.1.4. See THIRD_PARTY.txt and the accompanying licenses.
local addon, ns = ...
-- Retry pacing is per target selection, never a persistent immunity judgment.
-- Only a positively attributed player cast or a real aura observation feeds it.
local retry
local FLIGHT, RESULT_WINDOW, FAILURE_WINDOW = 2, 4, 10
local BACKOFF, RAPID_RETRY = 20, 8

function ns.ResetStingRetry()
    retry=nil
end

function ns.StingCastObserved(now)
    if retry and now>=retry.castAt and retry.pauseUntil and now<retry.pauseUntil then return end
    local previous=retry
    retry={castAt=now}
    if previous and not previous.pauseUntil and now>=previous.castAt then
        retry.rapid=now-previous.castAt<=RAPID_RETRY
        if previous.absentAt and now-previous.absentAt<=FAILURE_WINDOW then
            retry.previousAbsence=previous.absentAt
        end
    end
end

function ns.ObserveStingResult(now,active)
    if not retry then return end
    local age=now-retry.castAt
    if active==true or age<0 then retry=nil;return end
    if retry.pauseUntil then
        if now>=retry.pauseUntil then retry=nil end
        return
    end
    if age>RESULT_WINDOW then
        if age>FAILURE_WINDOW then retry=nil end
        return
    end
    if age<FLIGHT or retry.absentAt then return end
    if active==false then
        retry.absentAt=now
        if retry.previousAbsence and now-retry.previousAbsence<=FAILURE_WINDOW then
            retry.reason="重试后仍未观察到钉刺";retry.pauseUntil=now+BACKOFF
        end
    elseif retry.rapid then
        retry.reason="连续施放，效果暂不可读";retry.pauseUntil=retry.castAt+RAPID_RETRY
    end
end

function ns.StingQuietReason(now)
    if not retry or now<retry.castAt then return nil end
    if retry.pauseUntil and now<retry.pauseUntil then return retry.reason end
    if now-retry.castAt<FLIGHT then return "等待钉刺生效" end
end

-- Called only after the host validates hunter/Forever and loads its settings.
function ns.InitSting()
if ns.stingAnchor then return end

local ICON_SIZE = 44
local GLOW_PAD = 10 -- 1.4x native glow fits inside the 64px missing-aura mask.
local SPELL_ICON = "Interface\\Icons\\Ability_Hunter_Quickshot"
local STING_RANKS = {
    [1978] = true, [13549] = true, [13550] = true, [13551] = true, [13552] = true,
    [13553] = true, [13554] = true, [13555] = true, [25295] = true,
}
local FILTER = "HARMFUL|PLAYER"
local ELEMENTAL_TYPE = 4
local LAYOUT_TEMPLATE = "DisableUntrustedLayoutScriptsTemplate"
local MIN_TIME = 2
local MIN_HITS = 3
local MIN_LOSS = 0.05
local MAX_IDLE = 5
local OPENING_TIME = 6
local BOSS_FLOOR = 0.05
local BAND_COUNT = 40
local EPSILON = 0.0000001

local anchor = CreateFrame("Frame", nil, UIParent)
anchor:SetSize(1, 1)
anchor:SetPoint("CENTER", UIParent, "CENTER", 140, -100)
ns.stingAnchor = anchor
local root = CreateFrame("Frame", nil, anchor, LAYOUT_TEMPLATE)
root:SetSize(ICON_SIZE, ICON_SIZE)
root:SetPoint("CENTER", anchor)
root:Hide()
ns.stingRoot = root
local sampleGates = {}
local sampleTime, lastHit, hits
local estimatesVisible = false
local thresholdCurve, transparent, opaque
local elapsedUpdate = 0
local initialized, unsupported, estimatorReady
local timerContainer, missingContainer
local missingClip, targetCreatureType
local openingHighlight, openingEndsAt, targetMaxHealth
local openingShown=false
local highlights={}
local neutral
local function SetOpeningShown(shown)
    if openingHighlight and openingShown~=shown then openingShown=shown;openingHighlight:SetShown(shown) end
end

local function IsSecret(value)
    return issecretvalue and issecretvalue(value)
end

local function TargetIsAttackable()
    local attackable = UnitCanAttack("player", "target")
    local dead = UnitIsDeadOrGhost("target")
    return not IsSecret(attackable) and attackable == true
        and not IsSecret(dead) and dead == false
end

local function RefreshReminders()
    if not missingClip or not root:IsShown() then return end
    if ns.db.stingSkipElementals and type(UnitCreatureType) == "function" then
        local ok, _, creatureType = pcall(UnitCreatureType, "target")
        if ok and not IsSecret(creatureType) and type(creatureType) == "number" then
            targetCreatureType = creatureType
        end
    end
    missingClip:SetShown(not ns.StingQuietReason(GetTime()) and not (ns.db.stingSkipElementals and targetCreatureType == ELEMENTAL_TYPE))
end

local preview = CreateFrame("Frame", nil, UIParent)
ns.stingPreview = preview
preview:SetFrameStrata("DIALOG");preview:SetMovable(true);preview:SetClampedToScreen(true)
preview:SetUserPlaced(false);preview:RegisterForDrag("LeftButton");preview:Hide()
local dragging = false
local Initialize, RefreshTarget
local function LegacyLoaded()
    if not C_AddOns or type(C_AddOns.IsAddOnLoaded)~="function" then return false end
    local ok, loaded=pcall(C_AddOns.IsAddOnLoaded,"SerpentStingHint")
    return ok and not IsSecret(loaded) and loaded==true
end
local function CheckLegacy()
    ns.stingConflict=LegacyLoaded()
    if ns.stingConflict and not ns.stingConflictWarned then
        ns.stingConflictWarned=true
        print("Forever Class Cue：检测到 Serpent Sting Hint，已暂停内置毒蛇监控。请停用旧插件并 /reload。")
    end
end
local function Place(frame)
    if ns.cue then
        local c=ns.cue.items.sting
        ns.CuePlace(frame,c and c.x or ns.cue.sting,c and c.y or 0,c and c.lane)
        return
    end
    frame:SetScale(1)
    local size=ns.IconSide("sting",ns.db.stingSize)*1.4 -- Reserve glow overhang even when disabled; toggles do not nudge the anchor.
    local mx=math.max(0,(UIParent:GetWidth()-size)/2)
    local my=math.max(0,(UIParent:GetHeight()-size)/2)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER",UIParent,"CENTER",math.max(-mx,math.min(mx,ns.db.stingX)),math.max(-my,math.min(my,ns.db.stingY)))
end
function ns.UpdateStingPreview()
    local editing=ns.preview==true and not ns.LayoutLockedByCombat()
    preview:SetShown(editing and ns.db.stingEnabled and not ns.stingConflict)
    ns.SetGlow(preview,editing and ns.db.stingEnabled and not ns.stingConflict and ns.db.stingGlow,ns.IconSide("sting",ns.db.stingSize),"sting")
    preview:EnableMouse(editing and not ns.db.locked)
    anchor:SetShown(not editing)
    if not ns.LayoutLockedByCombat() and not dragging then
        preview:SetSize(ns.IconSide("sting",ns.db.stingSize),ns.IconSide("sting",ns.db.stingSize));Place(preview)
    end
end
function ns.StopStingDrag(save)
    if not dragging then return end
    preview:StopMovingOrSizing();preview:SetUserPlaced(false);dragging=false
    if save and not ns.LayoutLockedByCombat() then
        local x,y=preview:GetCenter();local px,py=UIParent:GetCenter()
        if x and y and px and py then
            x,y=ns.CenterToParent(x,y,preview:GetEffectiveScale(),UIParent:GetEffectiveScale(),px,py)
            ns.db.stingX=math.max(-4000,math.min(4000,x));ns.db.stingY=math.max(-4000,math.min(4000,y))
        end
    end
    ns.ApplySting()
    if ns.RefreshOptions then ns.RefreshOptions() end
end
preview:SetScript("OnDragStart",function()
    if ns.cue then return end
    if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then dragging=true;preview:StartMoving() end
end)
preview:SetScript("OnDragStop",function() ns.StopStingDrag(true) end)
local function ApplySettings()
    if not ns.LayoutLockedByCombat() then
        -- Keep the native 44/45/1 clipping geometry fixed; size is scale-only.
        root:SetScale(ns.IconSide("sting",ns.db.stingSize) / ICON_SIZE);Place(anchor)
        ns.stingLayoutPending=false
    else
        ns.stingLayoutPending=true
    end
    ns.UpdateStingPreview()
    if neutral then neutral:SetShown(ns.db.stingIdle) end
    for _,frame in ipairs(highlights) do ns.SetGlow(frame,ns.db.stingGlow,ICON_SIZE,"sting") end
    if RefreshTarget then RefreshTarget() end
end
function ns.ApplySting()
    local ok=pcall(function()
        if Initialize then Initialize() end
        ApplySettings()
    end)
    if not ok then root:Hide();ns.stingFault=true end
end

local function NewIcon(parent)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(parent)
    icon:SetTexture(SPELL_ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    return icon
end

NewIcon(preview)
ns.CreateGlow(preview,ns.IconSide("sting",ns.db.stingSize))

local function NewAuraContainer()
    local container = CreateFrame("AuraContainer", nil, root, "CustomAuraContainerTemplate")
    container:SetPoint("TOPLEFT", root, "TOPLEFT")
    return container
end

local function BuildAuraDisplay()
    neutral = NewIcon(root)
    neutral:SetDesaturated(true)
    neutral:SetVertexColor(0.55, 0.55, 0.55)

    local tracker = NewAuraContainer()
    tracker:SetFrameLevel(root:GetFrameLevel() + 4)
    local slot = tracker:AddAuraSlot("sting-timer", FILTER, {
        candidateFilters = { includeSpellIDs = STING_RANKS },
        initializeFrame = function(button)
            button:ClearAllPoints()
            button:SetAllPoints(root)
            button:SetMouseClickEnabled(false)
            button:EnableMouseMotion(false)
            local icon = NewIcon(button)
            icon:SetDesaturated(true)
            local sweep=CreateFrame("Cooldown",nil,button,"CooldownFrameTemplate")
            sweep:SetAllPoints(button);sweep:SetHideCountdownNumbers(true);sweep.noCooldownCount=true
            sweep:SetDrawEdge(false);sweep:SetDrawBling(false)
            button:SetIcon(icon)
            button:SetDurationCooldown(sweep)
        end,
    })
    assert(slot, "Aura slot unavailable")
    tracker:SetUnit("target")
    tracker:SetEnabled(true)

    local indicator = NewAuraContainer()
    indicator:ClearAllPoints();indicator:SetPoint("TOPLEFT",root,"TOPLEFT",-GLOW_PAD,GLOW_PAD)
    indicator:AddAuraGroup("sting-missing", FILTER, {
        candidateFilters = { includeSpellIDs = STING_RANKS },
        maxFrameCount = 1,
        layout = { elementWidth = ICON_SIZE + 2*GLOW_PAD + 1, elementHeight = ICON_SIZE + 2*GLOW_PAD },
        initializeFrame = function(button)
            button:SetSize(ICON_SIZE + 2*GLOW_PAD + 1, ICON_SIZE + 2*GLOW_PAD)
            button:SetMouseClickEnabled(false)
            button:EnableMouseMotion(false)
        end,
    })
    indicator:SetUnit("target")
    indicator:SetEnabled(true)

    -- Engine width: 1 empty, 65 occupied. Clip spans [-10,54] empty, width 0 occupied.
    local missingClip = CreateFrame("Frame", nil, root, LAYOUT_TEMPLATE)
    missingClip:SetFrameLevel(root:GetFrameLevel() + 1)
    missingClip:SetClipsChildren(true)
    missingClip:SetPoint("TOPLEFT", indicator, "TOPRIGHT", -1, 0)
    missingClip:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT",GLOW_PAD,-GLOW_PAD)
    timerContainer, missingContainer = tracker, indicator
    return missingClip
end

-- Field verification, built only while the recording option is on. A small
-- Hunter's Mark icon under the sting monitor, drawn by the game whenever ANY
-- player's Mark is on the target, and an invisible one-element group whose
-- width the recorder tries to read. Nothing here feeds a reminder.
-- For the recorder: what the monitor is doing, as short flags. No names.
local function Width(frame)
    if not frame then return "-" end
    local ok, w = pcall(frame.GetWidth, frame)
    if not ok or IsSecret(w) then return "s" end
    return type(w) == "number" and tostring(math.floor(w + 0.5)) or "?"
end
function ns.StingProbeState()
    local quiet = ns.StingQuietReason and ns.StingQuietReason(GetTime())
    return (root:IsShown() and "on" or "off"), (missingClip and missingClip:IsShown() and "ask" or "quiet"),
        (openingShown and "open" or "-"), (estimatesVisible and "est" or "-"), (targetMaxHealth and "max" or "nomax"),
        Width(missingContainer), (ns.MarkGateWidth and ns.MarkGateWidth() or "-"), (quiet and "q" or "-")
end

local function NewColorCurve()
    local curve = C_CurveUtil.CreateColorCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    return curve
end

local function NewHighlight(parent)
    local highlight = CreateFrame("Frame", nil, parent, LAYOUT_TEMPLATE)
    highlight:SetAllPoints(root)
    NewIcon(highlight)
    highlights[#highlights+1]=highlight
    ns.CreateGlow(highlight,ICON_SIZE)
    return highlight
end

local function BuildEstimateDisplay(missingClip)
    transparent = CreateColor(1, 1, 1, 0)
    opaque = CreateColor(1, 1, 1, 1)
    thresholdCurve = NewColorCurve()
    openingHighlight = NewHighlight(missingClip)
    openingHighlight:Hide()

    for index = 1, BAND_COUNT do
        local lower = (index - 1) / BAND_COUNT
        local upper = index / BAND_COUNT
        local band = NewColorCurve()
        band:AddPoint(0, index == 1 and opaque or transparent)
        if index > 1 then band:AddPoint(lower, opaque) end
        if index < BAND_COUNT then band:AddPoint(upper, transparent) end

        local sampleGate = CreateFrame("Frame", nil, missingClip, LAYOUT_TEMPLATE)
        sampleGate:SetAllPoints(root)
        sampleGate:Hide()
        sampleGates[index] = { band = band, upper = upper, frame = sampleGate, highlight = NewHighlight(sampleGate) }
    end
end

local function HideEstimates()
    if not estimatesVisible then return end
    for _, gate in ipairs(sampleGates) do gate.frame:Hide() end
    estimatesVisible = false
end

local function ResetSample()
    HideEstimates()
    SetOpeningShown(false)
    sampleTime, lastHit, hits = nil, nil, 0
end

local function ApplyHealthCurve(frame, curve)
    -- Alpha is used only by the engine. Its value is never inspected or compared in Lua.
    local color = UnitHealthPercent("target", false, curve)
    local _, _, _, alpha = color:GetRGBA()
    frame:SetAlpha(alpha)
end

local function StartSample(now)
    for _, gate in ipairs(sampleGates) do
        ApplyHealthCurve(gate.frame, gate.band)
    end
    sampleTime, lastHit, hits = now, now, 1
end

local function OpeningThreshold(now)
    if not openingEndsAt then
        local fighting = UnitAffectingCombat("target")
        if not IsSecret(fighting) and fighting == true then openingEndsAt = now + OPENING_TIME end
    end
    if not ns.db.stingOpening then return nil end
    -- Field 2026-12-15 (Onyxia): back on the boss after an add, its health
    -- sample started over and fell too slowly to judge; Sting stayed off for
    -- 15 s. A raid boss is worth a Sting for as long as nothing says otherwise.
    local late = openingEndsAt and now >= openingEndsAt
    local okKind, kind = pcall(UnitClassification, "target")
    if not okKind or IsSecret(kind) then kind = nil end
    if late and kind ~= "worldboss" then
        -- Field 2026-12-16: bosses of the ten-player raid read as plain elites
        -- of level -1 (the skull), not as "worldboss".
        if kind ~= "elite" and kind ~= "rareelite" then return nil end
        local okLevel, level = pcall(UnitLevel, "target")
        if not okLevel or IsSecret(level) or level ~= -1 then return nil end
    end

    local ok, maximum = pcall(UnitHealthMax, "target")
    if ok and not IsSecret(maximum) and type(maximum) == "number" then
        targetMaxHealth = maximum
    end
    local openingHealth = ns.db.stingOpeningHealth
    if targetMaxHealth and targetMaxHealth >= openingHealth then
        -- Put the float boundary between the two adjacent whole HP values.
        local share = (openingHealth - 0.5) / targetMaxHealth
        return late and math.max(share, BOSS_FLOOR) or share
    end
    -- Field 2026-12-14: the target's maximum health is protected in combat,
    -- in dungeons and outdoors alike, so the health floor can never be
    -- checked there. Its classification is readable: an elite or boss is
    -- taken as worth an opening sting; an ordinary creature is not guessed.
    if not targetMaxHealth then
        if late then return BOSS_FLOOR end
        if kind == "elite" or kind == "rareelite" or kind == "worldboss" then return EPSILON end
    end
end

local function UpdateEstimate(now)
    if not estimatorReady or not root:IsShown() then return end
    if sampleTime and now - lastHit >= MAX_IDLE then
        openingEndsAt = now
        ResetSample()
    end
    local openingThreshold = OpeningThreshold(now)
    local elapsed = sampleTime and now - sampleTime
    if not elapsed or hits < MIN_HITS or elapsed < MIN_TIME then
        SetOpeningShown(openingThreshold~=nil)
        if openingThreshold then
            thresholdCurve:ClearPoints()
            thresholdCurve:AddPoint(0, transparent)
            thresholdCurve:AddPoint(openingThreshold, opaque)
            ApplyHealthCurve(openingHighlight, thresholdCurve)
        end
        return
    end
    SetOpeningShown(false)

    local refreshTime = ns.db.stingRefreshTime
    for _, gate in ipairs(sampleGates) do
        -- Use the top of the sampled health band as the starting share. With a constant
        -- damage rate, time left exceeds 10 s only above this projected health share.
        local lower = refreshTime * gate.upper / (refreshTime + elapsed) + EPSILON
        local enoughLossBelow = gate.upper - MIN_LOSS
        local openingFrom = openingThreshold and math.max(openingThreshold, enoughLossBelow)
        thresholdCurve:ClearPoints()
        thresholdCurve:AddPoint(0, transparent)
        if lower < enoughLossBelow then
            thresholdCurve:AddPoint(lower, opaque)
            if openingFrom ~= enoughLossBelow then
                thresholdCurve:AddPoint(enoughLossBelow, transparent)
            end
        end
        -- Above the loss cutoff, this band still has insufficient data for a TTD estimate.
        if openingFrom and (lower >= enoughLossBelow or openingFrom > enoughLossBelow) then
            thresholdCurve:AddPoint(openingFrom, opaque)
        end
        ApplyHealthCurve(gate.highlight, thresholdCurve)
    end
    if not estimatesVisible then
        for _, gate in ipairs(sampleGates) do gate.frame:Show() end
        estimatesVisible = true
    end
end

RefreshTarget = function()
    local alive=UnitIsDeadOrGhost("player")
    local visible=ns.Visibility.open(ns.db,"sting",ns.Visibility.context())
    root:SetShown(initialized==true and not unsupported and not ns.stingConflict and ns.db.enabled
        and ns.db.stingEnabled and ns.known.sting~=nil and visible
        and not IsSecret(alive) and alive==false and TargetIsAttackable())
    if not root:IsShown() then ResetSample() end
    RefreshReminders()
end

Initialize = function()
    if initialized or unsupported or ns.LayoutLockedByCombat() or ns.stingConflict
        or not ns.db.stingEnabled or not ns.known.sting then return end
    local ok, clip = pcall(function()
        C_AddOns.LoadAddOn("Blizzard_AuraContainer")
        return BuildAuraDisplay()
    end)
    if not ok then
        unsupported = true
        ns.stingUnsupported=true;root:Hide()
        print("Forever Class Cue：此客户端无法初始化原生毒蛇监控，常规循环仍可使用。")
        return
    end
    missingClip = clip
    if type(UnitHealthPercent) == "function" then
        estimatorReady = pcall(BuildEstimateDisplay, missingClip)
    end
    initialized = true
    ns.stingInitialized=true;ns.stingEstimatorReady=estimatorReady==true
    ApplySettings()
    ResetSample()
    RefreshTarget()
end

local events = CreateFrame("Frame")
ns.stingEvents=events
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
events:RegisterEvent("UI_SCALE_CHANGED")
local registered = pcall(events.RegisterUnitEvent, events, "UNIT_COMBAT", "target")
if not registered then pcall(events.RegisterEvent, events, "UNIT_COMBAT") end
if not pcall(events.RegisterUnitEvent, events, "UNIT_MAXHEALTH", "target") then
    pcall(events.RegisterEvent, events, "UNIT_MAXHEALTH")
end
local function Event(_, event, unit, action)
    if event == "ADDON_LOADED" then
        if not IsSecret(unit) and unit=="SerpentStingHint" then CheckLegacy();ns.ApplySting() end
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        ns.EndPreview()
        return
    elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
        ns.ApplySting()
        return
    end
    if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
        targetCreatureType = nil
        openingEndsAt, targetMaxHealth = nil, nil
        ResetSample()
    end
    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" then
        Initialize()
        ApplySettings()
    end
    if not initialized or ns.stingConflict or not ns.db.stingEnabled then return end

    if event == "UNIT_MAXHEALTH" then
        if IsSecret(unit) or unit == "target" then targetMaxHealth = nil;ResetSample() end
        return
    end
    if event ~= "UNIT_COMBAT" then
        if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
            ns.ResetStingRetry()
            openingEndsAt, targetMaxHealth = nil, nil
        elseif event == "PLAYER_REGEN_ENABLED" then
            local fighting = UnitAffectingCombat("target")
            if not IsSecret(fighting) and fighting == false then
                openingEndsAt, targetMaxHealth = nil, nil
            end
        end
        ResetSample()
        RefreshTarget()
        if root:IsShown() then
            timerContainer:UpdateAllAuras()
            missingContainer:UpdateAllAuras()
        end
        return
    end
    if not estimatorReady or IsSecret(unit) or IsSecret(action) or unit ~= "target" or action ~= "WOUND" then return end
    RefreshTarget()
    if not root:IsShown() then return end
    local now = GetTime()
    openingEndsAt = openingEndsAt or now + OPENING_TIME
    if sampleTime and now - lastHit >= MAX_IDLE then openingEndsAt = now end
    if not sampleTime or now - lastHit >= MAX_IDLE then
        ResetSample()
        if not pcall(StartSample, now) then ResetSample() end
        UpdateEstimate(now) -- Restores the boss reminder in the same frame.
    else
        hits, lastHit = hits + 1, now
    end
end
events:SetScript("OnEvent",function(...)
    local ok=pcall(Event,...)
    if not ok then ResetSample();root:Hide();ns.stingFault=true end
end)

events:SetScript("OnUpdate", function(_, elapsed)
    if not initialized then return end
    elapsedUpdate = elapsedUpdate + elapsed
    if elapsedUpdate < 0.2 then return end
    elapsedUpdate = 0
    local ok=pcall(function()
        if ns.stingLayoutPending and not ns.LayoutLockedByCombat() then ApplySettings() end
        RefreshTarget();UpdateEstimate(GetTime())
    end)
    if not ok then ResetSample();root:Hide();ns.stingFault=true else ns.stingFault=false end
end)
CheckLegacy();ns.ApplySting()
end

end)
