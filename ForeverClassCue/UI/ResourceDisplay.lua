-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local T=n.ManaDisplay
if not T then return end
local call=n.ReadAPI.Call
local S=n.Skin
local driver
local bar,editing,old,dragging
local modes={"自动","开启","关闭"}
local function combat() return call(InCombatLockdown)~=false or n.enteringCombat end
local function copy(a)
    local b={}
    for k,v in pairs(a) do b[k]=v end
    return b
end
-- Fixed order and canonical integers keep the FCC8 layer independent of earlier formats.
local fields={"mode","combat","full","seconds","scale","barX","barY"}
local priest={"pom","pomCombat","name","pomScale","pomX","pomY"}
local function keys()
    local result=copy(fields)
    if T.class=="PRIEST" then for _,k in ipairs(priest) do result[#result+1]=k end end
    return result
end
function T.encode(cfg)
    local a={}
    for _,k in ipairs(keys()) do
        local v=cfg[k]
        if k=="scale" or k=="pomScale" then v=math.floor(v*100+.5) end
        a[#a+1]=v==nil and "_" or v==true and "1" or v==false and "0" or tostring(math.floor(v+.5))
    end
    return table.concat(a,",")
end
function T.decode(text)
    if type(text)~="string" or #text>120 then return end
    local a=T.defaults()
    local order,i=keys(),0
    for v in (text..","):gmatch("([^,]*),") do
        i=i+1
        local k=order[i]
        if not k then return end
        local x=tonumber(v)
        if type(a[k])=="boolean" then
            if v~="0" and v~="1" then return end
            a[k]=v=="1"
        elseif k=="mode" then
            if not x or x<1 or x>3 or x%1~=0 then return end
            a[k]=x
        elseif k=="scale" or k=="pomScale" then
            if not x or x<75 or x>150 or x%5~=0 then return end
            a[k]=x/100
        elseif v~="_" then
            if not x or x%1~=0 or math.abs(x)>4000 then return end
            a[k]=x
        end
    end
    if i~=#order or (a.barX==nil)~=(a.barY==nil) or (a.pomX==nil)~=(a.pomY==nil) then return end
    if text==T.encode(a) then return a end
end
function T.export()
    T.refreshRole()
    local code=T.encode(T.cfg)
    if code~=T.encode(T.defaults()) then return code end
end
local function persist()
    if T.key then n.Profiles.displayValue(T.key,T.encode(T.cfg)) end
end
local function linked()
    return T.class=="HUNTER" and n.db.hawkBars and n.hawkRoot and n.hawkRows
end
local function clear()
    if bar then bar:Hide() end
    if T.pom then T.pom:Hide() end
end
local colours={
    { .133,.545,.878 },{ .129,.616,.922 },{ .125,.710,.937 },
    { .137,.784,.957 },{ .259,.867,.925 },
}
local function newBar()
    bar=CreateFrame("Frame",nil,UIParent)
    T.bar=bar
    bar:SetSize(94,15);bar:Hide()
    local function paintLayer(layer,order,r,g,b,a)
        local t=bar:CreateTexture(nil,layer,nil,order)
        t:SetColorTexture(r,g,b,a or 1)
        return t
    end
    bar.edge=paintLayer("BACKGROUND",0,.008,.031,.067)
    bar.rail=paintLayer("BACKGROUND",1,.141,.22,.29)
    bar.parts={}
    for i,c in ipairs(colours) do
        bar.parts[i]=paintLayer("ARTWORK",0,c[1],c[2],c[3])
    end
    bar.shine=paintLayer("ARTWORK",1,1,1,1,.33)
    bar.ticks={}
    for i=1,4 do bar.ticks[i]=paintLayer("ARTWORK",2,.02,.067,.11) end
    bar.tip=paintLayer("ARTWORK",3,.843,.988,1)
    bar.plate=paintLayer("BACKGROUND",0,.024,.063,.11,.96)
    bar.time=S.Text(bar,"",nil,"GameFontHighlightSmall","CENTER")
    bar.time:SetTextColor(1,1,1)
    bar.time:SetShadowColor(0,0,0,1);bar.time:SetShadowOffset(0,0)
    pcall(bar.time.SetFont,bar.time,"Fonts/ARIALN.TTF",12,"OUTLINE")
    S.OneLine(bar.time)
end

local function anchor(t,x,y,w,h)
    t:ClearAllPoints()
    t:SetPoint("LEFT",bar,"LEFT",x,y)
    t:SetSize(w,h)
end
local function meter(left)
    local w,h=bar:GetWidth(),bar:GetHeight()
    local seconds=T.cfg.seconds and w>=52 and h>=15
    local track=w-(seconds and 25 or 0)
    local thick=math.min(9,h)
    local inner=track-2
    local fill=inner*math.min(1,math.max(0,left/5))
    -- Keep the digits clear of the track. Only re-anchor on layout changes.
    if bar.trackWidth~=track or bar.outerHeight~=h or bar.withDigits~=seconds then
        bar.trackWidth,bar.outerHeight,bar.withDigits=track,h,seconds
        anchor(bar.edge,0,0,track,thick)
        anchor(bar.rail,1,0,inner,thick-2)
        for i,t in ipairs(bar.parts) do anchor(t,1+(i-1)*inner/5,0,inner/5,thick-2) end
        for i,t in ipairs(bar.ticks) do anchor(t,.5+i*inner/5,0,1,thick-2) end
        anchor(bar.shine,1,(thick-3)/2,inner,1)
        bar.plate:SetShown(seconds);bar.time:SetShown(seconds)
        if seconds then
            anchor(bar.plate,w-22,0,22,15)
            bar.time:ClearAllPoints()
            bar.time:SetPoint("CENTER",bar,"RIGHT",-11,0)
        else
            bar.time:SetText("");bar.lastDigits=nil
        end
    end
    for i,t in ipairs(bar.parts) do
        local amount=math.min(inner/5,fill-(i-1)*inner/5)
        t:SetShown(amount>0)
        if amount>0 then t:SetWidth(amount) end
    end
    bar.shine:SetShown(thick>=6 and fill>0)
    if fill>0 then bar.shine:SetWidth(fill) end
    bar.tip:SetShown(fill>0)
    if fill>0 then anchor(bar.tip,1+math.max(0,fill-1.2),0,math.min(fill,1.2),thick-2) end
    if seconds then
        local digits=string.format("%.1f",math.max(.1,math.min(5,left)))
        if bar.lastDigits~=digits then
            bar.lastDigits=digits
            bar.time:SetText(digits)
            if bar.time.SetTextScale then
                bar.time:SetTextScale(1)
                local width=bar.time:GetStringWidth()
                if width>19 then bar.time:SetTextScale(19/width) end
            end
        end
    end
end
local function canvas()
    local w,h=UIParent:GetWidth(),UIParent:GetHeight()
    local k=math.min(w/1920,h/1080)
    local p=n.cue
    if p and p.q and p.q>0 and p.x and p.y then return k,p.q,p.x,p.y end
    return k,k,118*k,44*k
end
local function drop()
    local f=dragging
    if not f then return end
    dragging=nil;f:StopMovingOrSizing();f:SetUserPlaced(false);f.loc=nil
    if combat() then return end
    local k=canvas()
    local cx,cy=UIParent:GetCenter()
    local x,y=f:GetCenter()
    local r=f:GetEffectiveScale()/UIParent:GetEffectiveScale()
    if x and y and k>0 then
        T.cfg[f.key.."X"]=n.Layout.Limit((x*r-cx)/k,-4000,4000)
        T.cfg[f.key.."Y"]=n.Layout.Limit((y*r-cy)/k,-4000,4000)
    end
end
local function movable(f,key)
    f.key=key;f:SetMovable(true);f:SetClampedToScreen(true);f:SetUserPlaced(false)
    f:EnableMouse(false);f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function()
        if editing==key and not combat() and not dragging then dragging=f;f:StartMoving() end
    end)
    f:SetScript("OnDragStop",drop)
end
local function point(f,k,q,x,y)
    if dragging==f then return end
    if T.cfg[f.key.."X"] and not (f==bar and linked()) then x,y=T.cfg[f.key.."X"]*k,T.cfg[f.key.."Y"]*k end
    q=q*(f==T.pom and T.cfg.pomScale or T.cfg.scale)
    if q<=0 then return end
    local loc=f.loc
    if type(loc)~="table" or loc[1]~=x or loc[2]~=y or loc[3]~=q then
        f:SetScale(q);f:ClearAllPoints();f:SetPoint("CENTER",UIParent,"CENTER",x/q,y/q)
        f.loc={x,y,q}
    end
end
local function hawkRow(now)
    local used={}
    for _,h in ipairs(n.hawkState and n.hawkState.records or {}) do
        if h.source=="pending" or (h.expires and h.expires>now) then
            if not h.place then return end
            used[h.place]=true
        end
    end
    if not used[2] then return 2 elseif not used[1] then return 1 end
end
T.hawkRow=hawkRow
local function position(now)
    local k,q,x,y=canvas()
    if T.pom and not combat() then point(T.pom,k,q,x,y) end
    if dragging==bar then return true end
    local d=n.db
    if linked() then
        local i=hawkRow(now)
        if not i then return false end
        do
            local target=n.hawkRows[i].bar
            local r=target:GetEffectiveScale()/UIParent:GetEffectiveScale()
            bar.loc=nil;bar:SetScale(r);bar:SetSize(target:GetWidth(),target:GetHeight())
            bar:ClearAllPoints();bar:SetPoint("CENTER",target,"CENTER")
            return true
        end
    end
    bar:SetSize(94,15)
    local bottom=68
    for _,v in pairs(n.cue and n.cue.items or {}) do
        if v.x and v.y and v.size and v.x+v.size/2>=-32 and v.x-v.size/2<=62 then
            bottom=math.max(bottom,-v.y+v.size/2+10)
        end
    end
    point(bar,k,q,x+15*q,y-bottom*q-7.5*q*T.cfg.scale)
    return true
end
local function finish(save)
    if not editing then return end
    if save and not combat() then drop() end
    if dragging then dragging:StopMovingOrSizing();dragging:SetUserPlaced(false);dragging.loc=nil;dragging=nil end
    bar:EnableMouse(false)
    if T.pom then T.pom:EnableMouse(false) end
    editing=nil
    if save and not combat() and old.key==T.key and old.profile==T.profile then persist()
    else T.cfg=old.values end
    old=nil;clear()
end
T.finish=finish
function T.cancel() finish(false) end
function T.resetSettings(layout)
    if not T.ready or combat() then return end
    T.refreshRole()
    local a=T.cfg
    if layout then
        a.barX,a.barY,a.pomX,a.pomY=nil,nil,nil,nil
        a.scale,a.pomScale=1,1
    else T.cfg=T.defaults();T.reset() end
    if not editing then persist() end
end
local function paint(now)
    if not n.db or n.liveFault or n.liveSuspended then clear();return end
    if editing and (not n.preview or combat()) then finish(false) end
    if not editing and (n.preview or n.positioning or n.db.enabled==false or n.db.cueEnabled==false
        or call(UnitIsDeadOrGhost,"player")~=false) then clear();return end
    local inFight=call(UnitAffectingCombat,"player")==true
    local left
    if editing then
        if editing=="bar" then left=2.4 end
    elseif not T.cfg.combat or inFight then left=T.left(now) end
    local prayer=T.holy and (editing=="pom" or not editing and (not T.cfg.pomCombat or inFight))
    if not (left or prayer) then clear();return end
    local space=position(now)
    if T.drawPrayer and not pcall(T.drawPrayer,prayer,editing=="pom") then
        T.coverFailed=true;T.pom:Hide()
    end
    if not space or not left then bar:Hide();return end
    meter(left);bar:Show()
end
local function refresh()
    T.refreshRole()
    local changed=T.roleChanged
    T.roleChanged=nil
    if T.pom and not combat() then
        local k,q,x,y=canvas()
        point(T.pom,k,q,x,y)
    end
    if T.prayerRefresh and not pcall(T.prayerRefresh) then T.coverFailed=true;T.rank=nil end
    if changed and n.optionsWindow and n.optionsWindow:IsShown() and not combat() then n.RefreshOptions() end
    if T.update and n.optionsWindow and n.optionsWindow:IsShown() then T.update() end
end
function T.reload()
    finish(false);T.cfg=nil;refresh()
end
local function preview(key)
    if combat() or n.preview or editing then return end
    if n.TeamDebuffs and n.TeamDebuffs.edit then n.TeamDebuffs.finish(false) end
    if n.EditLive then n.EditLive() else n.StartPositioning() end
    if not n.preview then return end
    old={values=copy(T.cfg),key=T.key,profile=T.profile}
    editing=key
    bar:EnableMouse(key=="bar" and not linked())
    if T.pom then T.pom:EnableMouse(key=="pom") end
    paint(GetTime())
end
local function status(pom)
    local a=T.cfg
    if T.failed or not a then return "暂不可用" end
    if pom and not a.pom or not pom and a.mode==3 then return "已关闭" end
    if not pom and a.mode==1 and not T.healer then
        if T.class=="MAGE" or T.class=="HUNTER" or T.class=="WARLOCK" then return "当前关闭 · 输出职责" end
        if not T.tree and (not T.strategy or T.strategy=="auto") then return "当前关闭 · 职责未识别，可手动开启" end
        return "当前关闭 · 非治疗天赋"
    end
    if n.db.enabled==false or n.db.cueEnabled==false then return "已暂停 · 职业提示已关闭" end
    if n.liveFault or n.liveSuspended then return "已暂停 · 职业提示暂不可用" end
    local dead=call(UnitIsDeadOrGhost,"player")
    if dead==true then return "已暂停 · 角色死亡" elseif dead~=false then return "当前状态未确认" end
    if pom then
        if not T.pom then return "祷言图标暂不可用" end
        if not T.rank then return T.unlearned and "未学会愈合祷言" or "技能未确认" end
        if T.coverFailed then return T.bigBound and "仅显示冷却" or "祷言增益暂不可用" end
        if a.name and T.nameFailed then return "姓名暂不可用" end
    elseif T.class=="DRUID" then
        local power=n.ReadAPI.Num(call(UnitPowerType,"player"))
        if not power then return "当前形态未确认" elseif power~=0 then return "已暂停 · 当前形态不使用法力" end
    end
    if (pom and a.pomCombat or not pom and a.combat) and call(UnitAffectingCombat,"player")~=true then
        return "已开启 · 仅战斗中显示"
    end
    if pom then return "已开启" end
    if a.full and T.full then return "已开启 · 满蓝时隐藏" end
    if T.deadline and T.deadline>GetTime() then
        if linked() and not hawkRow(GetTime()) then return "计时中 · 雄鹰计时条已占满" end
        if linked() and a.seconds and bar.withDigits==false then return "空间不足，仅显示进度条" end
        return "倒计时显示中"
    end
    return "已开启 · 等待耗蓝施法"
end
function T.menu(pg,updates)
    if not T.class then return end
    if T.ensure then T.ensure() end
    if not T.ready then
        local c=pg.section("资源计时")
        S.Text(c.row(36),"资源监控暂不可用",510):SetPoint("LEFT",12,0);return
    end
    local ui,up={},{}
    T.controls=ui
    local function button(row,k,x,w,title,action)
        local b=S.Button(row,title,w,function()
            if combat() or editing or n.preview or T.failed then return end
            if n.TeamDebuffs and n.TeamDebuffs.edit then n.TeamDebuffs.finish(false) end
            local before=T.cfg
            T.refreshRole()
            if before==T.cfg then action() end
            n.RefreshOptions()
        end)
        b:SetPoint("LEFT",row,"LEFT",x,0)
        ui[k]=b
        return b
    end
    local function label(r,x,w,title)
        local f=S.Text(r,title,w,"GameFontHighlightSmall")
        f:SetPoint("LEFT",r,"LEFT",x,0);return f
    end
    local function change(k,value)
        local a=T.cfg
        if a[k]==value then return end
        a[k]=value
        if k=="mode" then T.reset() end
        persist();refresh()
    end
    local function section(pom)
        local key=pom and "pom" or "bar"
        local expanded=false
        local function visible()return not pom or T.holy end
        local function detail()return visible() and expanded end
        local c=pg.section(pom and "图标监控" or "资源计时")
        local row=c.row(38,visible)
        label(row,12,133,pom and "愈合祷言" or "五秒回蓝")
        if pom then
            button(row,key,152,100,"",function()change(key,not T.cfg.pom)end)
        else
            for i,name in ipairs(modes) do
                button(row,"mode"..i,150+(i-1)*91,86,name,function()change("mode",i)end)
            end
        end
        local more=button(row,key.."More",476,96,"调整",function()expanded=not expanded end)
        row=c.row(30,visible)
        local state=label(row,12,348,"")
        ui[key.."Status"]=state
        local move=button(row,key.."Preview",434,138,"预览并移动",function()preview(key)end)
        local hint=label(c.row(28,visible),12,565,"")
        local timing=pom and "pomCombat" or "combat"
        local scale=pom and "pomScale" or "scale"
        local extra={}
        local function choice(k,title)
            local r=c.row(34,detail)
            label(r,12,304,title)
            local b=button(r,k,383,189,"",function()change(k,not T.cfg[k])end)
            extra[k]=b
        end
        choice(timing,"显示时机")
        if pom then choice("name","显示持有者姓名")
        else choice("full","满蓝时隐藏");choice("seconds","显示剩余秒数") end
        row=c.row(38,detail)
        label(row,12,207,pom and "祷言图标大小" or "回蓝条大小")
        local size=label(row,239,186,"")
        local minus=button(row,scale.."Down",420,72,"减小",function()change(scale,math.max(75,math.floor(T.cfg[scale]*100+.5)-5)/100)end)
        local plus=button(row,scale.."Up",500,72,"增大",function()change(scale,math.min(150,math.floor(T.cfg[scale]*100+.5)+5)/100)end)
        row=c.row(40,detail)
        local restore=button(row,key.."Place",12,162,"恢复默认位置",function()
            T.cfg[key.."X"],T.cfg[key.."Y"]=nil,nil;persist();refresh()
        end)
        button(row,key.."Reset",334,238,pom and "恢复祷言设置" or "恢复回蓝条设置",function()
            local defaults=T.defaults()
            for _,v in ipairs(pom and {"pom","name","pomScale","pomCombat"} or {"mode","combat","full","seconds","scale"}) do
                T.cfg[v]=defaults[v]
            end
            if not pom then T.reset() end
            persist();refresh()
        end)
        if not pom then
            label(c.row(30,detail),12,560,"自动模式按治疗天赋开启。输出和坦克默认关闭。")
            if T.class=="HUNTER" then
                row=c.row(36,detail)
                label(row,12,415,"与雄鹰共用空行。两行占满时只计时，暂不显示。")
                button(row,"hawk",427,145,"雄鹰计时条",function()
                    local v=n.optionsView
                    v.showPage(3)
                    local page=v.pages[3]
                    if page.hawkHeading then page.scroll:SetVerticalScroll(math.max(0,-page.hawkHeading.y-6));page.scroll.UpdateBar() end
                end)
            end
        end
        up[#up+1]=function()
            if not visible() then return end
            local a=T.cfg
            local borrowed=not pom and linked()
            local active=not T.failed and (pom and a.pom or not pom and a.mode~=3)
            if pom then ui.pom:SetText(a.pom and "开启" or "关闭")
            else
                for i,name in ipairs(modes) do ui["mode"..i]:SetText((a.mode==i and "● " or "")..name) end
            end
            more:SetText(expanded and "收起" or "调整")
            state:SetText(status(pom))
            hint:SetText(pom and "显示自己的祷言冷却、剩余次数和剩余时间。" or
                "耗蓝施法后显示五秒倒计时。时间为估计值。"..(not T.key and " 天赋未确认，本次选择暂不保存。" or ""))
            for k,b in pairs(extra) do
                b:SetText(k==timing and (a[k] and "仅战斗中" or "战斗内外") or a[k] and "开启" or "关闭")
                S.SetEnabled(b,active and (not pom or T.rank~=nil))
            end
            size:SetText(borrowed and "跟随雄鹰计时条" or math.floor(a[scale]*100+.5).."%")
            S.SetEnabled(minus,active and not borrowed and a[scale]>.75)
            S.SetEnabled(plus,active and not borrowed and a[scale]<1.5)
            S.SetEnabled(restore,not borrowed and a[key.."X"]~=nil)
            S.SetEnabled(move,not T.failed and (not pom or T.pom and T.rank))
        end
    end
    section(false)
    if T.class=="PRIEST" then section(true) end
    function T.update()
        if not combat() and T.cfg then for _,fn in ipairs(up) do fn() end end
    end
    updates[#updates+1]=T.update
end
local function start()
    if T.ready or T.failed then return end
    if not n.started or not n.db or n.active~=T.class or combat() then return end
    newBar();movable(bar,"bar")
    if T.newPrayer then
        if pcall(T.newPrayer,UIParent) then movable(T.pom,"pom")
        else T.drawPrayer=nil;T.prayerRefresh=nil;T.names=nil;T.coverFailed=true end
    end
    refresh();T.ready=true
end
local function handle(ev,u,...)
    if not T.ready then return end
    if ev=="PLAYER_REGEN_DISABLED" then finish(false);clear()
    elseif ev=="PLAYER_REGEN_ENABLED" or ev=="SPELLS_CHANGED" or ev=="PLAYER_TALENT_UPDATE"
        or ev=="ACTIVE_TALENT_GROUP_CHANGED" or ev=="ACTIVE_COMBAT_CONFIG_CHANGED"
        or ev=="PLAYER_SPECIALIZATION_CHANGED" or ev=="TRAIT_CONFIG_UPDATED" then refresh()
    elseif ev=="GROUP_ROSTER_UPDATE" or ev=="UNIT_PET" then
        if T.names and not pcall(T.names) then T.nameFailed=true end
    elseif ev=="SPELL_UPDATE_COOLDOWN" then T.coolDirty=true
    elseif ev=="UPDATE_SHAPESHIFT_FORM" then refresh()
    else
        T.event(ev,u,...)
        if ev=="PLAYER_ENTERING_WORLD" then refresh()
        elseif ev=="PLAYER_DEAD" or ev=="PLAYER_LEAVING_WORLD" then clear() end
    end
end
local function fail()
    clear();driver:UnregisterAllEvents();driver:SetScript("OnUpdate",nil)
    T.failed=true
    print("FCC 资源监控已暂停。")
end
local tick,slow=0,0
local function update(dt)
    if not T.ready then start();return end
    tick=tick+dt;slow=slow+dt
    if slow>=1 then
        slow=0
        if not combat() then refresh() end
    end
    if tick>=.05 then tick=0;paint(GetTime()) end
end
function T.ensure()
    if not T.ready and not T.failed and not pcall(start) then fail() end
end
function T.start(token)
if driver or not T.supports(token) then return end
T.initialize(token)
if token=="PRIEST" then T.bindPrayer() end
driver=CreateFrame("Frame")
SLASH_FCCMANA1="/fccmana"
SlashCmdList.FCCMANA=function()
    if combat() or not n.db or not n.OpenOptions then return end
    if n.OpenOptions() and n.optionsView then n.optionsView.showPage(2) end
end
driver:SetScript("OnEvent",function(_,...) if not pcall(handle,...) then fail() end end)
driver:SetScript("OnUpdate",function(_,dt) if not pcall(update,dt) then fail() end end)
for _,ev in ipairs({"PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED","PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD",
    "PLAYER_ALIVE","PLAYER_DEAD","ACTIVE_TALENT_GROUP_CHANGED","ACTIVE_COMBAT_CONFIG_CHANGED","TRAIT_CONFIG_UPDATED",
    "PLAYER_SPECIALIZATION_CHANGED","PLAYER_TALENT_UPDATE","SPELLS_CHANGED","UPDATE_SHAPESHIFT_FORM","UNIT_PET",
    "GROUP_ROSTER_UPDATE","SPELL_UPDATE_COOLDOWN"}) do pcall(driver.RegisterEvent,driver,ev) end
for _,ev in ipairs({"UNIT_POWER_UPDATE","UNIT_MAXPOWER","UNIT_DISPLAYPOWER","UNIT_SPELLCAST_SENT",
    "UNIT_SPELLCAST_START","UNIT_SPELLCAST_SUCCEEDED","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_FAILED_QUIET",
    "UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_CHANNEL_START","UNIT_SPELLCAST_CHANNEL_STOP"}) do pcall(driver.RegisterUnitEvent,driver,ev,"player") end
T.driver=driver

T.ensure()
end
