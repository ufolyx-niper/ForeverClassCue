-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Mana",function(...)
-- Raid consumables are independent of the shot, target and burst displays.
local _,ns=...
local POTION,DEMON,DARK=ns.Supply.potion,ns.Supply.demon,ns.Supply.dark
local driver,anchor,bottle,rune,health
local bottles={}
local encounter
local gate=ns.Supply
local state={}
local status="尚未检测"
local Read,Number=ns.ReadAPI.Call,ns.ReadAPI.SupplyNumber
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
        f.label:SetText(id~=DEMON and id~=DARK and "|cff80dfff蓝瓶|r" or id==DEMON and "|cffffbf70恶魔|r" or "|cffffbf70黑暗|r")
    end
    f.label:SetShown(ns.db.cueLabels)
    return true
end
local function Reset()
    gate.reset(state)
end
local function Create()
    anchor=CreateFrame("Frame",nil,UIParent);anchor:EnableMouse(false);anchor:SetClampedToScreen(true);anchor:Hide()
    bottle=Icon(anchor);health=Layer(anchor);rune=Icon(health)
    bottles[1]=bottle
    for i=2,#ns.SupplyData.potions do bottles[i]=Icon(anchor);bottles[i]:Hide() end
    for _,f in ipairs(bottles) do ns.Watch.edge(f,"mana") end
    ns.Watch.edge(rune,"mana")
    ns.manaAnchor=anchor;ns.manaBottle=bottle;ns.manaRune=rune;ns.manaHealth=health
    driver=CreateFrame("Frame",nil,UIParent)
    for _,name in ipairs({"ENCOUNTER_START","ENCOUNTER_END","PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD","BAG_UPDATE_DELAYED"}) do
        pcall(driver.RegisterEvent,driver,name)
    end
    driver:SetScript("OnEvent",function(_,event)
        if ns.Clean(event)=="BAG_UPDATE_DELAYED" then gate.inventoryChanged();return end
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
        for i=0,#bottles do
            local f=bottles[i] or rune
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
        for i=0,#bottles do
            local f=bottles[i] or rune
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
    for _,f in ipairs(bottles) do f:Hide() end
    health:Hide()
    if preview then
        health:SetAlpha(1);rune:SetAlpha(1);bottle:SetAlpha(1)
        bottle:SetShown(db.manaPotion and Paint(bottle,POTION))
        health:SetShown(not db.manaPotion and Paint(rune,first))
        anchor:Show();status="预览";return
    end
    if Read(UnitAffectingCombat,"player")~=true or Read(UnitIsDeadOrGhost,"player")~=false
        or Read(UnitIsFeignDeath,"player")==true or not db.allFights and not ns.ReadAPI.RaidBoss(encounter) then
        Reset();anchor:Hide();status="未确认处于团本首领战";return
    end
    local maximum=Number(Read(UnitPowerMax,"player",0))
    if not maximum or maximum<=0 or not C_Item then anchor:Hide();status="法力上限或物品接口不可用";return end
    local current=Number(Read(UnitPower,"player",0))
    if current and current>maximum then anchor:Hide();status="等待法力同步";return end
    local now=Number(Read(GetTime))
    if not now then anchor:Hide();status="时间不可读";return end
    local rows,why=gate.choose(state,now,maximum,{potion=db.manaPotion,rune=db.manaRune,
        first=first,floor=db.runeHealth})
    local count=0
    for _,row in ipairs(rows or {}) do
        if row.purpose=="potion" then
            count=count+1
            local f=bottles[count]
            if Paint(f,row.id) then
                ns.DrawManaBand(f,current,maximum,row.minimum,row.limit)
                f:Show()
            end
        elseif Paint(rune,row.id) then
            local ok,allowed=pcall(ns.DrawHealthGate,health,db.runeHealth)
            if ok and allowed then
                ns.DrawManaBand(rune,current,maximum,row.minimum,row.limit)
                health:Show()
            end
        end
    end
    anchor:SetShown(rows~=nil)
    status=why=="settle" and "等待物品和法力同步" or rows and "按缺蓝量和生命值显示" or "暂无可用补给"
end
function ns.RefreshMana()
    if not pcall(Update) then
        if anchor then anchor:Hide() end
        status="补蓝数据受限或接口不可用"
    end
end
function ns.ManaStatus() return status end

end)
