-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Mana",function(...)
-- Raid consumables are independent of the shot, target and burst displays.
local _,ns=...
local POTION,DEMON,DARK=13444,12662,20520
local driver,anchor,bottle,rune,health
local encounter,previousPotion,previousRune,settleUntil
local status="尚未检测"
local function Read(fn,...)
    if type(fn)~="function" then return nil end
    local ok,v=pcall(fn,...)
    if ok then return (ns.Clean(v)) end
end
local function Number(v)
    return type(v)=="number" and v>=0 and v<1e10 and v or nil
end
local function Boss()
    local ok,inside,kind=pcall(IsInInstance)
    if not ok or ns.Clean(inside)~=true or ns.Clean(kind)~="raid" then return false end
    local query=C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress or IsEncounterInProgress
    if type(query)=="function" then return Read(query)==true end
    return encounter==true
end
local function Item(id)
    local count=Number(Read(C_Item.GetItemCount,id,false,false,false,false))
    if count==0 then return false,false end
    if not count then return false,true end
    local ok,start,duration,enabled=pcall(C_Item.GetItemCooldown,id)
    if not ok or ns.Clean(enabled)~=true or ns.Clean(start)~=0 or ns.Clean(duration)~=0 then return false,true end
    return Read(C_Item.IsUsableItem,id)==true,false
end
local function Layer(parent)
    local f=CreateFrame("Frame",nil,parent)
    f.band=false;f:SetAllPoints(parent);f:EnableMouse(false)
    return f
end
local function Icon(parent)
    local f=Layer(parent)
    f.art=f:CreateTexture(nil,"ARTWORK");f.art:SetAllPoints(f);f.art:SetTexCoord(.07,.93,.07,.93)
    f.label=f:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local font=f.label:GetFont()
    if font then f.label:SetFont(font,12,"OUTLINE") end
    f.label:SetPoint("BOTTOM",0,1)
    return f
end
local function Paint(f,id)
    if f.item~=id then
        local texture=Read(C_Item and C_Item.GetItemIconByID,id)
        if not texture then return false end
        f.art:SetTexture(texture);f.item=id
        f.label:SetText(id==POTION and "|cff80dfff大蓝|r" or id==DEMON and "|cffffbf70恶魔|r" or "|cffffbf70黑暗|r")
    end
    f.label:SetShown(ns.db.cueLabels)
    return true
end
local function Reset()
    previousPotion=nil;previousRune=nil;settleUntil=nil
end
local function Create()
    anchor=CreateFrame("Frame",nil,UIParent);anchor:EnableMouse(false);anchor:SetClampedToScreen(true);anchor:Hide()
    bottle=Icon(anchor);health=Layer(anchor);rune=Icon(health)
    ns.Watch.edge(bottle,"mana");ns.Watch.edge(rune,"mana")
    ns.manaAnchor=anchor;ns.manaBottle=bottle;ns.manaRune=rune;ns.manaHealth=health
    driver=CreateFrame("Frame",nil,UIParent)
    for _,name in ipairs({"ENCOUNTER_START","ENCOUNTER_END","PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD"}) do
        pcall(driver.RegisterEvent,driver,name)
    end
    driver:SetScript("OnEvent",function(_,event)
        encounter=ns.Clean(event)=="ENCOUNTER_START"
        Reset();anchor:Hide()
    end)
    -- Keep the reminder alive even when a shot update failed or has no target.
    driver:SetScript("OnUpdate",function(_,elapsed)
        driver.since=driver.since+elapsed
        if driver.since>=.12 then ns.RefreshMana() end
    end)
    driver.since=0;ns.manaDriver=driver
end
local function Layout(db,preview)
    if ns.cue then
        if anchor.cueLayout==ns.cue and anchor.cuePreview==preview then return end
        anchor.cueLayout=ns.cue;anchor.cuePreview=preview
        for _,f in ipairs({bottle,rune}) do
            local font=f.label:GetFont()
            if font then f.label:SetFont(font,ns.FitFont(12),"OUTLINE") end
        end
        local cell=ns.cue.items.mana
        local size=ns.IconSide("mana",db.manaSize)
        anchor:SetSize(size,size);anchor:ClearAllPoints()
        anchor:SetScale(ns.cue.q)
        if cell and ns.cue.lanes[cell.lane] and ns.cue.lanes[cell.lane].free then ns.JointPoint(anchor,ns.cue,cell.lane,cell.x,cell.y,false)
        else anchor:SetPoint("CENTER",ns.mainButton,"CENTER",cell and cell.x or ns.cue.mana,cell and cell.y or ns.cue.top) end
        anchor.size=nil;anchor:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
        return
    end
    if anchor.cueLayout then
        for _,f in ipairs({bottle,rune}) do
            local font=f.label:GetFont()
            if font then f.label:SetFont(font,12,"OUTLINE") end
        end
        anchor.cueLayout=nil
    end
    anchor:SetScale(1)
    local dy=ns.appliedY or db.y
    local below=dy+(db.mainSize/2+db.manaGap+db.manaSize)*(ns.appliedScale or 1)>UIParent:GetHeight()/2
    local gap=(ns.shownDistance or (preview and db.rangeAlert)) and ns.rangeManaGap or db.manaGap
    if anchor.size~=db.manaSize or anchor.gap~=gap or anchor.below~=below then
        anchor.size=db.manaSize;anchor.gap=gap;anchor.below=below
        anchor:SetSize(db.manaSize,db.manaSize);anchor:ClearAllPoints()
        anchor:SetPoint(below and "TOP" or "BOTTOM",ns.mainButton,below and "BOTTOM" or "TOP",0,below and -gap or gap)
    end
    anchor:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
end
-- Public thresholds only. The engine maps hidden resource percentages to
-- opacity. Never inspect the result or use it to drive a Lua decision.
local function Band(f,lower,upper)
    if not f.band then
        f.band=C_CurveUtil.CreateColorCurve();f.band:SetType(Enum.LuaCurveType.Step)
        f.off=CreateColor(1,1,1,0);f.on=CreateColor(1,1,1,1)
    end
    if f.lower~=lower or f.upper~=upper then
        f.band:ClearPoints()
        f.band:AddPoint(0,lower>0 and f.off or f.on)
        if lower>0 then f.band:AddPoint(lower,f.on) end
        if upper then f.band:AddPoint(upper,f.off) end
        f.lower=lower;f.upper=upper
    end
    return f.band
end
local function Opacity(f,color)
    local _,_,_,alpha=color:GetRGBA()
    f:SetAlpha(alpha)
end
local function ManaBand(f,current,maximum,minimum,limit)
    if current then
        local missing=maximum-current
        f:SetAlpha((missing>=minimum and (not limit or missing<limit)) and 1 or 0)
    else
        local low=limit and (maximum-limit+.5)/maximum or 0
        local high=(maximum-minimum+.5)/maximum
        Opacity(f,UnitPowerPercent("player",0,false,Band(f,low,high)))
    end
end
local function HealthGate(db)
    local maximum=Number(Read(UnitHealthMax,"player"))
    if not maximum or maximum<2000 then return false end
    local minimum=math.max(2000,math.ceil(maximum*db.runeHealth/100))
    local hp=Number(Read(UnitHealth,"player",false))
    if hp then health:SetAlpha(hp>=minimum and 1 or 0)
    else Opacity(health,UnitHealthPercent("player",false,Band(health,(minimum-.5)/maximum))) end
    return true
end
local function Update()
    local db=ns.db
    if not db or not ns.mainButton then return end
    if not driver then Create() end
    driver.since=0
    local preview=ns.preview==true and not ns.LayoutLockedByCombat()
    if not (db.manaRune or db.manaPotion) or (not db.enabled and not preview) then
        Reset();anchor:Hide();status="已关闭";return
    end
    Layout(db,preview)
    local first=db.runeFirst=="dark" and DARK or DEMON
    if preview then
        health:SetAlpha(1);rune:SetAlpha(1);bottle:SetAlpha(1)
        bottle:SetShown(db.manaPotion and Paint(bottle,POTION))
        health:SetShown(not db.manaPotion and Paint(rune,first))
        anchor:Show();status="预览";return
    end
    if Read(UnitAffectingCombat,"player")~=true or Read(UnitIsDeadOrGhost,"player")~=false
        or Read(UnitIsFeignDeath,"player")==true or not Boss() then
        Reset();anchor:Hide();status="未确认处于团本首领战";return
    end
    local maximum=Number(Read(UnitPowerMax,"player",0))
    if not maximum or maximum<1500 or not C_Item then anchor:Hide();status="法力上限或物品接口不可用";return end
    local current=Number(Read(UnitPower,"player",0))
    if current and current>maximum then anchor:Hide();status="等待法力同步";return end
    local pot=db.manaPotion and maximum>=2250 and Item(POTION)
    local selected
    if db.manaRune then
        local other=first==DARK and DEMON or DARK
        local a,blockedA=Item(first)
        local b,blockedB=Item(other)
        if not blockedA and not blockedB then selected=a and first or b and other or nil end
    end
    local now=Number(Read(GetTime))
    if not now then anchor:Hide();status="时间不可读";return end
    if (previousPotion and not pot) or (previousRune and selected~=previousRune) then settleUntil=now+.8 end
    previousPotion=pot;previousRune=selected
    if settleUntil and now<settleUntil then anchor:Hide();status="等待物品和法力同步";return end
    pot=pot and Paint(bottle,POTION)
    if pot then ManaBand(bottle,current,maximum,2250) end
    bottle:SetShown(pot==true)
    local canRune=false
    if selected and Paint(rune,selected) then
        local ok,gate=pcall(HealthGate,db)
        if ok and gate then
            ManaBand(rune,current,maximum,1500,pot and 2250 or nil)
            canRune=true
        end
    end
    health:SetShown(canRune)
    anchor:SetShown(pot==true or canRune)
    status=(pot and "大蓝可用" or "大蓝未就绪或不可读").." / "..(canRune and "符文按血量筛选" or "符文未就绪或不可读")
        ..(current and " / 按缺蓝量显示" or " / 原生法力筛选")
end
function ns.RefreshMana()
    if not pcall(Update) then
        if anchor then anchor:Hide() end
        status="补蓝数据受限或接口不可用"
    end
end
function ns.ManaStatus() return status end

end)
