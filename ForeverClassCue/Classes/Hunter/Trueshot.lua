-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Trueshot",function(...)
-- Trueshot Aura reminder. With the talent learned, in and out of combat (so it
-- can be put up before a pull) but not while resting in a city or inn, a
-- glowing icon is shown while the aura is missing from the player. Whether it is missing is
-- decided by the game's own aura container (the same mechanism as the sting
-- monitor): the addon never reads the player's buffs.
local _, ns = ...
function ns.KnowsTrueshot()
    for _,id in ipairs(ns.trueshotRanks) do
        local ok,v=pcall(IsPlayerSpell,id)
        if ok and ns.Clean(v)==true then return true end
    end
    return false
end
function ns.BuildMissingAura(root, key, ids, ICON_SIZE, GLOW_PAD)
    local ask
    -- One invisible element: 1 px wide while the aura is missing, the full
    -- padded width while it is present. The clip frame hangs off its right
    -- edge, so the reminder inside is visible only while the aura is missing.
    local indicator = CreateFrame("AuraContainer", nil, root, "CustomAuraContainerTemplate")
    indicator:SetPoint("TOPLEFT", root, "TOPLEFT", -GLOW_PAD, GLOW_PAD)
    indicator:AddAuraGroup(key, "HELPFUL", {
        candidateFilters = { includeSpellIDs = ids },
        maxFrameCount = 1,
        layout = { elementWidth = ICON_SIZE + 2 * GLOW_PAD + 1, elementHeight = ICON_SIZE + 2 * GLOW_PAD },
        initializeFrame = function(button)
            button:SetSize(ICON_SIZE + 2 * GLOW_PAD + 1, ICON_SIZE + 2 * GLOW_PAD)
            button:SetMouseClickEnabled(false)
            if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) else button:EnableMouseMotion(false) end
        end,
    })
    indicator:SetUnit("player")
    indicator:SetEnabled(true)
    local clip = CreateFrame("Frame", nil, root, "DisableUntrustedLayoutScriptsTemplate")
    clip:SetFrameLevel(root:GetFrameLevel() + 1)
    clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT", indicator, "TOPRIGHT", -1, 0)
    clip:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", GLOW_PAD, -GLOW_PAD)
    ask = CreateFrame("Frame", nil, clip, "DisableUntrustedLayoutScriptsTemplate")
    ask:SetAllPoints(root)
    return ask, indicator
end
function ns.InitTrueshot()
if ns.trueshotAnchor then return end

local ICON_SIZE = 44
local GLOW_PAD = 10
local SPELL_ICON = "Interface\\Icons\\Ability_TrueShot"
-- Ranks from WoWSims Forever 5bb3c72 sim/hunter/spell_data_auto_gen.go.
local RANKS = ns.trueshotRanks
local RANK_SET = {}
for _, id in ipairs(RANKS) do RANK_SET[id] = true end
local LAYOUT_TEMPLATE = "DisableUntrustedLayoutScriptsTemplate"

local function IsSecret(value) return issecretvalue and issecretvalue(value) end

local anchor = CreateFrame("Frame", nil, UIParent)
anchor:SetSize(1, 1)
ns.trueshotAnchor = anchor
local root = CreateFrame("Frame", nil, anchor, LAYOUT_TEMPLATE)
root:SetSize(ICON_SIZE, ICON_SIZE)
root:SetPoint("CENTER", anchor)
root:Hide()
ns.trueshotRoot = root
local initialized, unsupported, known, combat, container, ask
local dragging = false

local function NewIcon(parent)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(parent)
    icon:SetTexture(SPELL_ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    return icon
end
local function Place(frame)
    if ns.cue then
        local c=ns.cue.items.trueshot
        ns.CuePlace(frame,c and c.x or ns.cue.trueshot,c and c.y or ns.cue.burst,c and c.lane or 2)
        return
    end
    frame:SetScale(1)
    local size = ns.IconSide("trueshot",ns.db.trueshotSize) * 1.4
    local mx = math.max(0, (UIParent:GetWidth() - size) / 2)
    local my = math.max(0, (UIParent:GetHeight() - size) / 2)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", math.max(-mx, math.min(mx, ns.db.trueshotX)), math.max(-my, math.min(my, ns.db.trueshotY)))
end

local preview = CreateFrame("Frame", nil, UIParent)
ns.trueshotPreview = preview
preview:SetFrameStrata("DIALOG");preview:SetMovable(true);preview:SetClampedToScreen(true)
preview:SetUserPlaced(false);preview:RegisterForDrag("LeftButton");preview:Hide()
NewIcon(preview)
ns.CreateGlow(preview, ns.IconSide("trueshot",ns.db.trueshotSize))

local function Build()
    ask, container = ns.BuildMissingAura(root, "trueshot-missing", RANK_SET, ICON_SIZE, GLOW_PAD)
    NewIcon(ask)
    ns.CreateGlow(ask, ICON_SIZE)
end

local Known=ns.KnowsTrueshot
local lastTarget
local function Refresh()
    local dead = UnitIsDeadOrGhost("player")
    local okRest, resting = pcall(IsResting)
    resting = okRest and not IsSecret(resting) and resting == true
    local context=ns.Visibility.context()
    lastTarget=context.target
    context.inCombat=combat
    local permitted=ns.Visibility.open(ns.db,"trueshot",context)
    root:SetShown(permitted and initialized == true and not unsupported and ns.db.enabled and ns.db.trueshotReminder
        and known == true and (combat == true or not resting) and not IsSecret(dead) and dead == false)
end
ns.RefreshTrueshotVisibility=Refresh
-- Reuse the periodic hunter sample. A dead target may remain selected
-- without a target-change event. Do not rebind the native container.
function ns.SyncTrueshotTarget(target)
    if target~=lastTarget and ns.db.trueshotReminder then
        local mode=ns.Visibility.mode(ns.db,"trueshot")
        if mode=="target" or mode=="follow" then
            if not pcall(Refresh) then root:Hide();lastTarget=nil end
        end
    end
end
function ns.UpdateTrueshotPreview()
    local editing = ns.preview == true and not ns.LayoutLockedByCombat()
    local on = editing and ns.db.trueshotReminder and (not ns.cue or known==true)
    preview:SetShown(on)
    ns.SetGlow(preview, on and ns.db.trueshotGlow, ns.IconSide("trueshot",ns.db.trueshotSize),"trueshot")
    preview:EnableMouse(editing and not ns.db.locked)
    anchor:SetShown(not editing)
    if not ns.LayoutLockedByCombat() and not dragging then
        preview:SetSize(ns.IconSide("trueshot",ns.db.trueshotSize), ns.IconSide("trueshot",ns.db.trueshotSize));Place(preview)
    end
end
function ns.StopTrueshotDrag(save)
    if not dragging then return end
    preview:StopMovingOrSizing();preview:SetUserPlaced(false);dragging = false
    if save and not ns.LayoutLockedByCombat() then
        local x, y = preview:GetCenter();local px, py = UIParent:GetCenter()
        if x and y and px and py then
            x, y = ns.CenterToParent(x, y, preview:GetEffectiveScale(), UIParent:GetEffectiveScale(), px, py)
            ns.db.trueshotX = math.max(-4000, math.min(4000, x));ns.db.trueshotY = math.max(-4000, math.min(4000, y))
        end
    end
    ns.ApplyTrueshot()
    if ns.RefreshOptions then ns.RefreshOptions() end
end
preview:SetScript("OnDragStart", function()
    if ns.cue then return end
    if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then dragging = true;preview:StartMoving() end
end)
preview:SetScript("OnDragStop", function() ns.StopTrueshotDrag(true) end)

function ns.ApplyTrueshot()
    local ok = pcall(function()
        if not ns.LayoutLockedByCombat() then
            known = Known()
            if not initialized and not unsupported and ns.db.trueshotReminder and known then
                local built = pcall(function()
                    C_AddOns.LoadAddOn("Blizzard_AuraContainer")
                    Build()
                end)
                if built then initialized = true else unsupported = true;ns.trueshotUnsupported = true end
            end
            -- Fixed clip geometry; the size setting is scale only.
            root:SetScale(ns.IconSide("trueshot",ns.db.trueshotSize) / ICON_SIZE);Place(anchor)
        end
        if ask then ns.SetGlow(ask, ns.db.trueshotGlow, ICON_SIZE,"trueshot") end
        ns.UpdateTrueshotPreview()
        Refresh()
    end)
    if not ok then root:Hide() end
end
-- For the recorder: shown or not, and whether the container width is readable.
function ns.TrueshotProbeState()
    local width = "-"
    if container then
        local ok, w = pcall(container.GetWidth, container)
        width = (not ok or IsSecret(w)) and "s" or type(w) == "number" and tostring(math.floor(w + 0.5)) or "?"
    end
    return (root:IsShown() and "on" or "off"), (known and "known" or "unknown"), width
end

local events = CreateFrame("Frame")
ns.trueshotEvents = events
for _, event in ipairs({"PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
    "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "CHARACTER_POINTS_CHANGED", "PLAYER_DEAD", "PLAYER_ALIVE",
    "PLAYER_UNGHOST", "PLAYER_UPDATE_RESTING", "PLAYER_TARGET_CHANGED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED"}) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    if event=="PLAYER_TARGET_CHANGED" then
        if not pcall(Refresh) then root:Hide() end
        return
    end
    pcall(function()
        if event == "PLAYER_REGEN_DISABLED" then combat = true;Refresh();return end
        if event == "PLAYER_REGEN_ENABLED" then combat = false end
        if event == "PLAYER_ENTERING_WORLD" then
            local fighting = UnitAffectingCombat("player")
            combat = not IsSecret(fighting) and fighting == true
        end
        ns.ApplyTrueshot()
    end)
end)
do
    local fighting = UnitAffectingCombat("player")
    combat = not IsSecret(fighting) and fighting == true
end
ns.ApplyTrueshot()
end

end)
