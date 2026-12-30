-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Settings",function(...)
local _,ns=...
function ns.Settings(raw)
    local out = {}
    if type(raw) ~= "table" then raw = {} end
    for k,v in pairs(ns.defaults) do
        if type(raw[k])==type(v) then out[k]=raw[k] else out[k]=v end
    end
    if out.foodKind~="agi" and out.foodKind~="crit" then out.foodKind="either" end
    if raw.airCombat==nil and raw.checkAir==false then out.airCombat=false end
    if raw.prepPanel==nil and raw.prepCheck==false then out.prepPanel=false end
    if out.rangeStyle~="frame" and out.rangeStyle~="words" then out.rangeStyle="arrows" end
    if out.runeFirst~="dark" then out.runeFirst="demon" end
    if not ns.specNames[out.spec] then out.spec="auto" end
    if (raw.targets~=nil and type(raw.targets)~="number")
        or (out.targets~=0 and out.targets~=1 and out.targets~=3 and out.targets~=6) then out.targets=1 end
    if out.markReminder~="off" and out.markReminder~="priority" and out.markReminder~="all" then out.markReminder="priority" end
    -- Old priority profiles saved false even when the option had never been touched.
    if raw.markCombatDefaultApplied~=true then
        out.markInCombat=out.markReminder=="priority" or raw.markInCombat==true
    end
    out.markCombatDefaultApplied=true
    if out.trackingSide~="left" then out.trackingSide="right" end
    if out.burstDirection~="left" and out.burstDirection~="right" then out.burstDirection="right" end
    out.groupLayoutVersion=raw.groupLayoutVersion==1 and 1 or 0
    local function Number(v,fallback)
        if type(v)~="number" or v~=v or math.abs(v)==math.huge then return fallback end
        return v
    end
    local legacy=raw.iconLayoutVersion~=1 and (raw.scale~=nil or raw.x~=nil or raw.y~=nil or raw.layoutVersion~=nil or raw.displayVersion~=nil)
    if legacy then
        local scale=math.max(.6,math.min(2,Number(raw.scale,1)))
        local x=math.max(-4000,math.min(4000,Number(raw.x,180)))
        local y=math.max(-4000,math.min(4000,Number(raw.y,-130)))
        local w,h,left,top,m,b,gap=370,222,12,61,52,30,12
        if raw.displayVersion==2 then w,h,left,top,m,b,gap=360,raw.showDetails==true and 276 or 172,8,8,56,32,26
        elseif raw.layoutVersion==2 then w,h,left,top,m,b=400,270,12,66,56,32 end
        if raw.layoutVersion~=2 and raw.displayVersion~=2 then x=x*scale;y=y*scale end
        -- Translate with the old unrounded dimensions before rounding new sizes.
        out.x=x+(left+m/2-w/2)*scale;out.y=y+(h/2-top-m/2)*scale
        out.mainSize=m*scale;out.burstSize=b*scale;out.burstSpacing=8*scale;out.rowGap=gap*scale
    end
    out.iconLayoutVersion=1
    for k,bounds in pairs(ns.optionBounds) do
        out[k]=Number(out[k],ns.defaults[k])
        out[k]=math.max(bounds[1],math.min(bounds[2],out[k]))
        if not ns.positionKeys[k] then out[k]=math.floor(out[k]+0.5) end
    end
    -- Before 2.1.0 the text size of the Hawk bars followed their height.
    if type(raw.hawkFont)~="number" and type(raw.hawkHeight)=="number" then
        out.hawkFont=math.max(8,math.min(20,math.floor(out.hawkHeight*0.65+0.5)))
    end
    out.layoutVersion=2
    if raw.displayVersion~=2 and out.visibility=="always" then out.visibility="target" end
    out.displayVersion=2
    if out.visibility~="always" and out.visibility~="target" and out.visibility~="combat" then out.visibility="target" end
    if type(raw.beforeJoint)=="table" then
        out.beforeJoint={}
        for k,v in pairs(raw.beforeJoint) do
            if ns.defaults[k]~=nil and type(ns.defaults[k])==type(v) then out.beforeJoint[k]=v end
        end
    end
    -- Apply the new display defaults once. Existing feature switches, including
    -- explicitly saved Mark conditions and diagnostics, are independent.
    if raw.displayPolicy==nil then
        for _,key in ipairs({"visibility","burstVisibility","trackVisibility","stingVisibility","trueshotVisibility","swingCombat"}) do
            out[key]=ns.defaults[key]
        end
    end
    if out.burstVisibility~="always" and out.burstVisibility~="target" then out.burstVisibility="combat" end
    if out.stingVisibility~="combat" then out.stingVisibility="target" end
    if out.trackVisibility~="combat" then out.trackVisibility="target" end
    if out.trueshotVisibility~="combat" and out.trueshotVisibility~="rest" then out.trueshotVisibility="both" end
    return out
end
local enums={foodKind={"either","agi","crit"},rangeStyle={"arrows","frame","words"},runeFirst={"demon","dark"},spec={"auto","bm","mm","sv"},targets={0,1,3,6},visibility={"always","target","combat"},
    markReminder={"off","priority","all"},trackingSide={"right","left"},burstDirection={"right","left"}}
enums.burstVisibility={"always","target","combat"}
enums.stingVisibility={"target","combat"}
enums.trackVisibility={"target","combat"}
enums.trueshotVisibility={"both","combat","rest"}
local layoutFields={airGlow=true,trueshotGlow=true,joint=true,jointScale=true,cueSpacing=true,prepSize=true,airSize=true,hawkWidth=true,hawkHeight=true,hawkFont=true,swingWidth=true,swingHeight=true,swingFont=true,trueshotSize=true,trueshotX=true,trueshotY=true,manaSize=true,manaGap=true,trackingSide=true,trackingSize=true,x=true,y=true,mainSize=true,burstSize=true,burstSpacing=true,rowGap=true,locked=true,stingSize=true,stingX=true,stingY=true,burstDirection=true,previewFontSize=true}
for key in pairs(ns.positionKeys) do layoutFields[key]=true end
local groupedFields={cooldowns=true,burstRapid=true,burstWrath=true,burstRacial=true,markReminder=true,
    trueshotReminder=true,trackingReminder=true,airCombat=true,manaPotion=true,manaRune=true,stingEnabled=true,hawkBars=true}
local internalKeys={displayPolicy=true,layoutVersion=true,displayVersion=true,iconLayoutVersion=true,auxiliaryLayoutVersion=true,groupLayoutVersion=true}

local function ValidNumber(v) return type(v)=="number" and v==v and math.abs(v)<1e10 end
local function Combat() return ns.LayoutLockedByCombat~=nil and ns.LayoutLockedByCombat()==true end
local function Refresh()
    if ns.ApplyUI then ns.ApplyUI() end
    ns.RefreshOptions()
end

------------------------------------------------------------------ setting functions

function ns.SetPosition(x,y)
    if Combat() or not ValidNumber(x) or not ValidNumber(y) or math.abs(x)>4000 or math.abs(y)>4000 then return false end
    if not ns.SavePosition then return false end
    ns.SavePosition(x,y);ns.resetArmed=false;Refresh();return true
end
-- Apply the same positioning lock in the widget and write path.
local reminderFields={enabled=true,cooldowns=true,visibility=true,cueLabels=true,joint=true,
    burstGlow=true,hawkBars=true,swingBar=true,mainHandLook=true,swingCombat=true,prepPanel=true,
    manaPotion=true,manaRune=true,allFights=true,stingIdle=true}
function ns.IsReminderField(key)
    if not key then return false end
    if reminderFields[key] then return true end
    for _,entry in ipairs(ns.Watch.list()) do
        if key==entry[4] or key==entry[5] then return true end
    end
    return false
end
function ns.ReminderLocked(key)
    if not ns.positioning then return false end
    -- Independent mana preview lets the player choose a potion or rune
    -- while sizing it. Neither preference belongs to the layout snapshot.
    if not ns.db.joint and (key=="manaPotion" or key=="manaRune") then return false end
    return ns.IsReminderField(key)
end
function ns.SetOption(key,value)
    if ns.ReminderLocked(key) then return false end
    ns.layoutArmed=nil
    if key==nil or ns.defaults[key]==nil or internalKeys[key] then return false end
    if (layoutFields[key] or (ns.db.joint and groupedFields[key])) and Combat() then return false end
    if type(value)~=type(ns.defaults[key]) then return false end
    if ns.optionBounds[key] then local b=ns.optionBounds[key];if not ValidNumber(value) or value<b[1] or value>b[2] then return false end end
    if enums[key] then local found=false;for _,v in ipairs(enums[key]) do if v==value then found=true end end;if not found then return false end end
    if ns.optionBounds[key] and not ns.positionKeys[key] then value=math.floor(value+0.5) end
    if (key=="burstX" or key=="burstY") and ns.db.groupLayoutVersion~=1 then
        ns.db.burstX,ns.db.burstY=ns.GroupOrigin(ns.db,ns.known or {});ns.db.groupLayoutVersion=1
    end
    if key=="prepX" or key=="prepY" then ns.db.prepAuto=false end
    if key=="joint" then
        if ns.preview then return false end
        if ns.db.joint~=value then
            if ns.Profiles.current then
                if not ns.Profiles.Layout(value) then return false end
            else ns.SelectJoint(ns.db,value) end
        end
    else ns.db[key]=value end
    ns.resetArmed=false
    if key=="targets" and ns.ResetTargets then ns.singleLock=nil;ns.ResetTargets();if ns.ClearRotation then ns.ClearRotation() end end
    if key=="mmSniper" then ns.refreshShot=true end
    if key=="probe" and ns.ResetOpening then ns.ResetOpening() end
    if key=="spec" and ns.ResetTracking then ns.ResetTracking() end
    Refresh();return true
end
function ns.ResetLayout()
    if Combat() then return false end
    if ns.Profiles.current then
        if ns.preview then return false end
        ns.ManaDisplay.resetSettings(true)
        if ns.TeamDebuffs then ns.TeamDebuffs.reset(false) end
        local d=ns.DefaultProfile(ns.db.joint)
        for _,key in ipairs(ns.layoutKeys) do ns.db[key]=d[key] end
        ns.db.prepAuto=d.prepAuto
        if ns.db.joint then ns.db.modules=ns.Layout.New(ns.layoutSchema);ns.Watch.resetPlacement(ns.db) end
        ns.resetArmed=false;Refresh();return true
    end
    if ns.db.joint then ns.db.modules=ns.Layout.New(ns.layoutSchema);ns.SelectJoint(ns.db,true);ns.resetArmed=false;Refresh();return true end
    for _,k in ipairs(ns.layoutKeys) do ns.db[k]=ns.defaults[k] end
    ns.db.auxiliaryLayoutVersion=0;ns.db.groupLayoutVersion=0
    ns.resetArmed=false;Refresh();return true
end
function ns.ArrangeSmallIcons()
    if Combat() then return false end
    if ns.db.joint then return false end
    local slots=ns.ReminderSlots(ns.db,ns.known or {})
    local l=ns.GroupLayout(ns.db,#slots,slots[#slots]=="mark")
    ns.db.burstX=ns.db.x+l.firstOffset
    ns.db.burstY=ns.db.y-ns.db.mainSize/2-ns.db.rowGap-ns.db.burstSize/2
    ns.db.groupLayoutVersion=1;Refresh();return true
end
function ns.ResetAll()
    if not ns.resetArmed or Combat() then return false end
    ns.singleLock=nil;if ns.ClearRotation then ns.ClearRotation() end
    if ns.preview and ns.EndPreview then ns.EndPreview() end
    ns.ManaDisplay.resetSettings(false)
    if ns.TeamDebuffs then ns.TeamDebuffs.reset(true) end
    local unified=ns.db.joint
    local probe=ns.db.probe
    ns.db=ns.DefaultProfile(unified);ns.db.probe=probe;ns.resetArmed=false
    if ns.ResetOpening then ns.ResetOpening() end
    if ns.EndPreview then ns.EndPreview() end
    if ns.ResetTracking then ns.ResetTracking() end
    if ns.ResetTargets then ns.ResetTargets() end
    Refresh();return true
end

ns.OptionRules={enums=enums,groupedFields=groupedFields,Combat=Combat,Refresh=Refresh}

end)
