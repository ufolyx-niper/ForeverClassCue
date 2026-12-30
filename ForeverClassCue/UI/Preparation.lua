-- SPDX-License-Identifier: MIT
-- Shared preparation grid extracted from HunterCueForever. Coordinates are
-- in the centred design canvas until the user drags to a screen inset.
local _,ns=...
local C,D,api=ns.Consumables,ns.Visibility,ns.ReadAPI
local P={}
ns.Preparation=P
-- Item and spell icons from the Forever client. Fixed paths work before item cache warmup.
-- Shared Well Fed art, independent of item cache and aura recognition.
local wellFed=133943
local icons={
    carrot="inv_misc_food_54",empty="inv_jewelry_trinketpvp_01",oil="inv_potion_99",
    mongoose="inv_potion_32",xp=wellFed,food=wellFed,crit=wellFed,
    might="inv_misc_monsterscales_07",flask="inv_potion_97",scorp="inv_misc_dust_02",
    air="spell_nature_invisibilitytotem",kings="spell_magic_magearmor",
    pack="spell_nature_unyeildingstamina",wild="spell_nature_regeneration",
}
local function problem(key,text,color)
    return {key=key,text=text,color=color or "ffda65"}
end

P.problem=problem
function P.inRaid()
    local inside,kind=api.Pair(IsInInstance)
    return inside==true and kind=="raid" and api.Call(IsInRaid)==true
end
function P.food(d,a,stat,problems,unknown)
    local entry
    if stat and stat~="off" then
        local ok=C.fed(a,stat)
        if ok==nil then unknown[#unknown+1]="属性食物"
        elseif not ok then
            local label=stat=="either" and "食物增益" or (C.stat[stat] or "属性").."食物"
            entry=problem(stat=="crit" and "crit" or "food",label)
        end
    end
    local xp=D.food(d,a)
    if xp=="missing" then
        if entry then entry.text=entry.text.."（含 5% 经验）" else entry=problem("xp","5% 经验食物") end
    elseif xp=="unknown" then unknown[#unknown+1]="经验食物" end
    if entry then problems[#problems+1]=entry end
end
function P.flask(a,enabled,problems)
    if enabled and api.HasFlask(a)==false then problems[#problems+1]=problem("flask","合剂") end
end
local function geometry()
    if ns.cue then return ns.cue end
    if ns.active=="HUNTER" then return end
    local k=math.min(UIParent:GetWidth()/1920,UIParent:GetHeight()/1080)
    return {k=k,q=k*(ns.db.jointScale or 100)/100}
end
function P.build(anchor)
    local dragging
    local panel=CreateFrame("Frame",nil,anchor)
    panel:SetPoint("CENTER",anchor);panel:Hide()
    local hints={carrot="换回战斗饰品",empty="装备一件饰品",oil="为主手武器涂上法力之油",
        air="确认图腾已放置，并靠近图腾",kings="请圣骑士补上祝福",pack="靠近提供光环的德鲁伊",
        xp="食用提供击杀经验加成的食物，等到进食充分",flask="任一有效合剂均可",
        wild="请德鲁伊补上野性印记或野性赐福",food="食用相应属性食物并等待增益生效"}
    local function grid(parent,interactive)
        local cells={}
        for i=1,12 do
            local cell=CreateFrame("Frame",nil,parent)
            cell:SetMouseClickEnabled(false)
            if cell.SetMouseMotionEnabled then cell:SetMouseMotionEnabled(interactive)
            else cell:EnableMouseMotion(interactive) end
            local function layer(kind,margin)
                local t=cell:CreateTexture(nil,kind)
                t:SetPoint("TOPLEFT",cell,"TOPLEFT",margin,-margin)
                t:SetPoint("BOTTOMRIGHT",cell,"BOTTOMRIGHT",-margin,margin)
                return t
            end
            layer("BACKGROUND",0):SetColorTexture(.025,.035,.055,.96)
            cell.edge=layer("BORDER",1)
            cell.pic=layer("ARTWORK",2)
            cell.xp=cell:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
            cell.xp:SetPoint("BOTTOM",cell,"BOTTOM",0,1)
            cell.xp:SetText("5%");cell.xp:Hide()
            cell.pic:SetTexCoord(.07,.93,.07,.93)
            if interactive then
                local function leave(self)
                    if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
                end
                cell:SetScript("OnEnter",function(self)
                    if GameTooltip and self.label and not ns.LayoutLockedByCombat() then
                        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                        GameTooltip:SetText(self.label,1,.96,.84)
                        if GameTooltip.AddLine then
                            GameTooltip:AddLine(hints[self.art] or "使用对应消耗品",.8,.85,.9)
                        end
                        GameTooltip:Show()
                    end
                end)
                cell:SetScript("OnLeave",leave);cell:SetScript("OnHide",leave)
            end
            cell:Hide()
            cells[i]=cell
        end
        parent.cells=cells
        parent:SetScript("OnHide",function()
            for _,cell in ipairs(cells) do cell:Hide() end
        end)
    end
    local function draw(parent,entries)
        local cells=parent.cells
        local count=math.min(#cells,#entries)
        if count==0 then parent:Hide();return end
        local size=ns.db.prepSize
        local pad=geometry() and 3 or 4
        local step=size+pad
        local rows=math.ceil(count/6)
        parent:SetSize(math.min(count,6)*step-pad,rows*step-pad)
        for i,cell in ipairs(cells) do
            local v=entries[i]
            if not v then cell:Hide()
            else
                cell.xp:SetShown(v.key=="xp" or v.text:find("5%",1,true)~=nil)
                local row=math.floor((i-1)/6)
                local cols=math.min(count-row*6,6)
                local x=((i-1)%6-(cols-1)/2)*step
                local y=((rows-1)/2-row)*step
                if geometry() and rows==1 then y=(size+2)/2 end
                if cell.label~=v.text or cell.side~=size or cell.dx~=x or cell.dy~=y or cell.art~=v.key then
                    cell:Hide()
                    cell.label,cell.side,cell.dx,cell.dy,cell.art=v.text,size,x,y,v.key
                    cell:SetSize(size,size);cell:ClearAllPoints()
                    cell:SetPoint("CENTER",parent,"CENTER",x,y)
                    if v.color=="ff6868" then cell.edge:SetColorTexture(1,.32,.32,1)
                    elseif v.color=="65cafa" then cell.edge:SetColorTexture(.32,.75,1,1)
                    else cell.edge:SetColorTexture(1,.76,.29,1) end
                    local iconID=v.aura and ns.ReadAPI.SpellAPI("GetSpellTexture",v.aura)
                    local art=icons[v.key] or "inv_potion_32"
                    cell.pic:SetTexture(iconID or (type(art)=="number" and art or "Interface\\Icons\\"..art))
                end
                cell:Show()
            end
        end
        parent:Show()
    end
    grid(panel,true);ns.prepPanel=panel
    local preview=CreateFrame("Frame",nil,UIParent)
    ns.prepPreview=preview
    preview:SetMovable(true);preview:SetClampedToScreen(true);preview:SetUserPlaced(false)
    preview:SetFrameStrata("DIALOG");preview:RegisterForDrag("LeftButton");preview:Hide()
    grid(preview,false)
    local function place(frame)
        local w,h=UIParent:GetWidth(),UIParent:GetHeight()
        local p=geometry()
        frame:SetScale(p and p.q or 1)
        if p then
            local mx=(ns.db.prepSize*3+10)*p.q
            local my=(ns.db.prepSize+2)*p.q -- half of both rows including the gap
            -- The default follows the centred design canvas; manual drags
            -- and explicit imports keep actual top-left screen insets.
            local x,y=ns.db.prepX*p.k,ns.db.prepY*p.k
            if ns.db.prepAuto then
                x=x+(w-1920*p.k)/2
                y=y+(h-1080*p.k)/2
            end
            local left=math.max(mx+12*p.k,math.min(w-mx-12*p.k,x))
            local top=math.max(my+12*p.k,math.min(h-my-12*p.k,y+my/2))
            frame:ClearAllPoints()
            frame:SetPoint("CENTER",UIParent,"TOPLEFT",left/p.q,-top/p.q)
            return
        end
        local x=math.max(0,w/2-math.max(ns.db.airSize/2+12,ns.db.prepSize*3+10))
        local y=math.max(0,h/2-math.max(ns.db.airSize/2+12,ns.db.prepSize+2,ns.db.prepPanel and ns.db.airCombat and ns.db.prepSize/2+ns.db.airSize+22 or 0))
        frame:ClearAllPoints()
        frame:SetPoint("CENTER",UIParent,"CENTER",math.max(-x,math.min(x,ns.db.prepX)),math.max(-y,math.min(y,ns.db.prepY)))
    end
    function ns.StopPrepDrag(save)
        if not dragging then return end
        preview:StopMovingOrSizing();preview:SetUserPlaced(false);dragging=false
        if save and not ns.LayoutLockedByCombat() then
            local x,y=preview:GetCenter()
            local px,py=UIParent:GetCenter()
            if x and y and px and py then
                x,y=x*preview:GetEffectiveScale()/UIParent:GetEffectiveScale()-px,y*preview:GetEffectiveScale()/UIParent:GetEffectiveScale()-py
                local p=geometry()
                if p then
                    x=(x+UIParent:GetWidth()/2)/p.k
                    y=(UIParent:GetHeight()/2-y-(ns.db.prepSize+2)*p.q/2)/p.k
                end
                ns.db.prepAuto=false
                ns.db.prepX=math.max(-4000,math.min(4000,x))
                ns.db.prepY=math.max(-4000,math.min(4000,y))
            end
        end
        ns.ApplyPrep()
    end
    preview:SetScript("OnDragStart",function()
        if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then dragging=true;preview:StartMoving() end
    end)
    preview:SetScript("OnDragStop",function() ns.StopPrepDrag(true) end)
    return panel,preview,draw,place,function()return dragging end
end

function P.collect()
    local d,problems,unknown=ns.db,{},{}
    if not P.inRaid() or api.ExperienceFood({})~="cap" then
        P.food(d,nil,nil,problems,unknown)
        return problems,unknown
    end
    local a=api.PrepBuffs()
    if not a then return {},{"本人增益"} end
    local tree=api.PrepTree()
    local food,kit=C.resolve(ns.active,D.mode(d,"prepRole"),tree)
    local choice=D.mode(d,"raidFood")
    P.food(d,a,choice=="auto" and food or choice,problems,unknown)
    P.flask(a,D.mode(d,"raidFlask")=="on",problems)
    if D.mode(d,"raidExtras")=="on" then
        if not kit then unknown[#unknown+1]="职责" end
        C.extras(a,kit,tree,function(item,label,id)
            local p=problem(item,label);p.aura=id;problems[#problems+1]=p
        end)
    end
    return problems,unknown
end

-- The live host and preparation-only login use the same timer and preview.
function P.start()
    if ns.prepEvents then return end
    local f=CreateFrame("Frame")
    ns.prepEvents=f
    local anchor=CreateFrame("Frame",nil,UIParent)
    anchor:SetSize(1,1)
    local panel,preview,draw,place,dragging=P.build(anchor)
    local example={problem("xp","5% 经验食物"),problem("flask","合剂")}
    local function refresh()
        if ns.preview or ns.liveFault or not ns.db.cueEnabled or D.mode(ns.db,"prepBar")=="off"
            or ns.LayoutLockedByCombat() or api.Call(UnitAffectingCombat,"player")~=false
            or api.Call(UnitIsDeadOrGhost,"player")~=false then panel:Hide();return end
        draw(panel,P.collect())
    end
    local function update()
        if not pcall(refresh) then panel:Hide() end
    end
    function ns.ApplyPrep()
        if ns.LayoutLockedByCombat() then panel:Hide();preview:Hide();return end
        place(anchor)
        if not dragging() then place(preview) end
        preview:EnableMouse(ns.preview==true)
        if ns.preview then draw(preview,example) else preview:Hide() end
        update()
    end
    function ns.CheckPrep()
        if ns.LayoutLockedByCombat() or api.Call(UnitAffectingCombat,"player")~=false
            or api.Call(UnitIsDeadOrGhost,"player")~=false then return end
        local items,unknown=P.collect()
        local list={}
        for _,v in ipairs(items) do list[#list+1]=v.text end
        if #unknown>0 then list[#list+1]="未确认 "..table.concat(unknown,"、") end
        print("Forever Class Cue  "..(#list>0 and table.concat(list,"、") or "当前检查项无提醒"))
    end
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if elapsed>=1 then elapsed=0;update() end
    end)
    for _,event in ipairs({"PLAYER_LEVEL_UP","PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED","PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST","GROUP_ROSTER_UPDATE",
        "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}) do f:RegisterEvent(event) end
    f:SetScript("OnEvent",function(_,e,level)
        if e=="PLAYER_LEVEL_UP" then api.LevelUp(level) end
        if e=="PLAYER_REGEN_DISABLED" or e=="PLAYER_DEAD" then
            ns.StopPrepDrag(false);panel:Hide();preview:Hide()
        else ns.ApplyPrep() end
    end)
    ns.ApplyPrep()
end

function P.reset()
    for k,v in pairs(ns.Layout.prep) do ns.db[k]=v end
    ns.db.prepAuto=true
end
-- A known Forever class without a combat adapter owns no spellbook,
-- recommendations, recorders or combat event driver.
function P.standalone()
    local f=CreateFrame("Frame")
    ns.prepBoot=f
    function ns.LayoutLockedByCombat()
        return ns.enteringCombat or api.Call(InCombatLockdown)~=false
    end
    local function init()
        if ns.db or ns.LayoutLockedByCombat() then return end
        ns.layoutSchema={className="开怪准备"}
        ns.db=ns.Profiles.Load({class=ns.active,only=true,preserveExtras=true})
        ns.ApplyUI=function() ns.ApplyPrep() end
        function ns.SetOption(k,v)
            if k~="prepSize" or ns.LayoutLockedByCombat() or ns.preview
                or type(v)~="number" or v%1~=0 or v<20 or v>52 then return false end
            ns.db.prepSize=v;ns.Profiles.Save();ns.ApplyUI();ns.RefreshOptions();return true
        end
        local bar=ns.Skin.Panel(UIParent,nil,"window")
        bar:SetSize(420,50);bar:SetPoint("TOP",UIParent,"TOP",0,-80);bar:SetFrameStrata("DIALOG")
        bar:SetClampedToScreen(true);bar:Hide()
        local prior
        function ns.EditLive()
            if ns.preview or ns.LayoutLockedByCombat() then return end
            if ns.optionsWindow then ns.optionsWindow:Hide() end
            prior={ns.db.prepX,ns.db.prepY,ns.db.prepAuto,ns.db.prepSize}
            ns.preview=true;ns.db.locked=false;bar:Show();ns.ApplyUI()
        end
        function ns.FinishLive(save)
            if not prior then return end
            save=save and not ns.LayoutLockedByCombat()
            ns.ManaDisplay.finish(save);ns.StopPrepDrag(save)
            if not save then ns.db.prepX,ns.db.prepY,ns.db.prepAuto,ns.db.prepSize=unpack(prior) end
            prior=nil;ns.preview=nil;ns.db.locked=true;bar:Hide()
            if save then ns.Profiles.Save() end
            ns.ApplyUI()
        end
        for i,pair in ipairs({{"保存位置",true},{"取消",false},{"恢复布局"}}) do
            local action=pair[2]
            ns.Skin.Button(bar,pair[1],124,function()
                if action~=nil then ns.FinishLive(action)
                elseif not ns.LayoutLockedByCombat() then P.reset();ns.ApplyUI() end
            end):SetPoint("LEFT",12+(i-1)*134,0)
        end
        P.start()
        ns.BuildLiveSettings({})
    end
    function ns.Command(msg)
        if not ns.db or ns.LayoutLockedByCombat() then print("Forever Class Cue 请脱战后设置。");return end
        if msg=="buffs" then ns.CheckPrep(true)
        elseif msg=="edit" or msg=="preview" then
            if ns.preview then ns.FinishLive(false) else ns.EditLive() end
        else ns.OpenOptions() end
    end
    f:RegisterEvent("PLAYER_REGEN_ENABLED");f:RegisterEvent("PLAYER_REGEN_DISABLED");f:RegisterEvent("PLAYER_LOGOUT")
    f:SetScript("OnEvent",function(_,e)
        if e=="PLAYER_REGEN_ENABLED" then ns.enteringCombat=nil;init();if ns.ApplyPrep then ns.ApplyPrep() end
        else
            if e=="PLAYER_REGEN_DISABLED" then ns.enteringCombat=true end
            if ns.optionsWindow then ns.optionsWindow:Hide() end
            if ns.preview then ns.FinishLive(false) end
            if e=="PLAYER_LOGOUT" and ns.db then ns.Profiles.Save() end
        end
    end)
    init()
    return true
end
