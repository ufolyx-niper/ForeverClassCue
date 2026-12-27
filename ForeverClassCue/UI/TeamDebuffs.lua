-- SPDX-License-Identifier: GPL-2.0-only
-- Native target presentation only. Never query a button, its contents or its visibility.
local _,n=...
local T={cells={},icons={major=11597,minor=9907,fire=9907,curse=11717,magic=1311680}}
n.TeamDebuffs=T
local A=n.ReadAPI
-- Forever SpellClassOptions + SpellEffect, player class families only.
local ids={
    major={7386,7405,8380,11596,11597,8647,8649,8650,11197,11198},
    fire={770,778,9749,9907},curse={704,7658,7659,11717},
    magic={440892,1311676,1311677,1311680},minor={}
}
for _,key in ipairs({"fire","curse"}) do
    for _,id in ipairs(ids[key]) do table.insert(ids.minor,id) end
end
local mergedVerified=false -- Only explicit local trials until native handover is confirmed.
local single={HUNTER="physical",WARRIOR="physical",ROGUE="physical",MAGE="spell",WARLOCK="spell"}
local trees={PALADIN={"off","mixed","mixed"},SHAMAN={"spell","mixed","off"},
    DRUID={"spell","physical","off"},PRIEST={"off","off","spell"}}
local modes={auto=true,off=true,physical=true,spell=true,mixed=true,custom=true}
local function tableOr(t) return type(t)=="table" and t or {} end
local function number(v,lo,hi,fallback)
    if type(v)=="number" and v>=lo and v<=hi then return v end
    return fallback
end
local function prefs()
    local saved=tableOr(ForeverClassCueCharacter.teamTarget)
    if saved.version==1 then return tableOr(saved[T.key]) end
    return {}
end
function T.settings(reset)
    local s=not reset and prefs() or {}
    local layout=not reset and tableOr(n.Profiles.teamLayout()) or {}
    if layout.version~=1 then layout={} end
    -- No preference means automatic, independently of position or layout.
    local remembered=modes[s.mode] and s.mode or "auto"
    local mode=remembered
    if T.key==0 and not reset then
        local saved=tableOr(ForeverClassCueCharacter.teamTarget)
        if saved.version==1 then
            for i=1,3 do
                if tableOr(saved[i]).mode=="off" then mode="off";break end
            end
        end
    end
    local v={version=1,mode=mode,priorMode=mode~=remembered and remembered or nil,
        scope=(s.scope=="raid" or s.scope=="all") and s.scope or "group",
        split=s.split==true,trial=s.trial==true,major=s.major~=false,minor=s.minor~=false,magic=s.magic~=false,
        size=number(layout.size,24,54,30),gap=number(layout.gap,0,16,4),scale=number(layout.scale,75,150,100)}
    v.x=number(layout.x,-4000,4000);v.y=number(layout.y,-4000,4000)
    if not v.x or not v.y then v.x,v.y=nil,nil end
    return v
end
local function save(v,onlyLayout)
    n.Profiles.teamLayout({version=1,size=v.size,gap=v.gap,scale=v.scale,x=v.x,y=v.y})
    if onlyLayout then return end
    local saved=tableOr(ForeverClassCueCharacter.teamTarget)
    if saved.version~=1 then saved={version=1} end
    -- A transient key-zero veto must not overwrite the previous preference.
    if T.key==0 and v.priorMode and v.mode=="off" and not v.modeEdited then
        v.mode=v.priorMode
    end
    saved[T.key]={mode=v.mode,scope=v.scope,split=v.split,trial=v.trial,
        major=v.major,minor=v.minor,magic=v.magic}
    ForeverClassCueCharacter.teamTarget=saved
end
function T.reset(all)
    if T.key and not n.LayoutLockedByCombat() then
        pcall(function()save(T.settings(true),not all)end)
    end
end
function T.list(v,preview)
    local mode=v.mode=="auto" and T.auto or v.mode
    if preview and mode=="off" then mode="mixed" end
    local custom=mode=="custom"
    local armor=mode=="mixed" or mode=="physical"
    local keys={}
    if armor or custom and v.major then keys[1]="major" end
    if armor or custom and v.minor then
        if v.split then
            keys[#keys+1]="fire";keys[#keys+1]="curse"
        else
            keys[#keys+1]=(mergedVerified or v.trial or preview) and "minor" or "fire"
        end
    end
    if mode=="mixed" or mode=="spell" or custom and v.magic then keys[#keys+1]="magic" end
    return keys
end

-- Measure configured rows, including fitted text, never the native aura frames.
local function formatNumber(fs,g,stack)
    fs:SetFont(STANDARD_TEXT_FONT,g.font,"OUTLINE")
    fs:SetWidth(g.h-2);fs:SetWordWrap(false)
    fs:SetJustifyH(stack and "RIGHT" or "CENTER")
    fs:SetShown(true)
end
-- Independent Hunter layout uses UIParent units, including the legacy
-- offsets. Work only from settings and existing layout functions, never
-- from an aura frame. Collect before placing so a move cannot uncover a
-- second collision with an earlier row.
local function hunterSpace(d,w,h,k,x,y,width,height,manual,limit)
    local boxes={}
    local function add(cx,cy,bw,bh)
        local left,right=(cx-bw/2)/k,(cx+bw/2)/k
        if left<x+width and right>x then
            boxes[#boxes+1]={(-cy-bh/2)/k,(-cy+bh/2)/k}
        end
    end
    local function bound(c,room)
        room=math.max(0,room)
        return math.max(-room,math.min(room,c))
    end
    local function fixed(cx,cy,bw,bh)
        add(bound(cx,(w-bw)/2),bound(cy,(h-bh)/2),bw,bh)
    end
    local mx,my,fit=n.LayoutGeometry(d,w,h,n.IconLayout(d,0))
    local side=d.mainSize*fit
    add(mx,my,side+6*fit,side+6*fit)
    if d.trackingReminder then
        local r=side/2+(d.trackingSize+4)*fit
        -- May flip near the screen edge.
        add(mx,my,r*2,math.max(side,d.trackingSize*1.4*fit))
    end
    if d.rangeAlert then
        add(mx,my,side+2*(d.trackingSize+110)*fit,side+112*fit)
    end
    if d.manaPotion or d.manaRune then
        local below=my+(d.mainSize/2+d.manaGap+d.manaSize)*fit>h/2
        local reach=side/2+math.max(d.manaGap,56*fit)+d.manaSize
        add(mx,my+(below and -1 or 1)*reach/2,d.manaSize,reach)
    end
    if d.stingEnabled then fixed(d.stingX,d.stingY,d.stingSize*1.4,d.stingSize*1.4) end
    if d.trueshotReminder then fixed(d.trueshotX,d.trueshotY,d.trueshotSize*1.4,d.trueshotSize*1.4) end
    local known=n.known or {}
    local slots=n.ReminderSlots(d,known)
    if #slots>0 then
        local row=n.GroupLayout(d,#slots,slots[#slots]=="mark")
        local gx,gy=n.GroupOrigin(d,known)
        local _,py,z,ax=n.GroupGeometry(gx,gy,w,h,row)
        add(ax*z,py,row.width*z,row.height*z)
    end
    if d.hawkBars then
        local each=d.hawkHeight+(n.BarTextInside(d.hawkHeight,d.hawkFont) and 0 or d.hawkFont+3)
        fixed(d.hawkX,d.hawkY,d.hawkWidth,2*each+2)
    end
    if d.swingBar or n.MainHandEnabled(d) then
        local _,step,total=n.AttackRows(d)
        fixed(d.swingX,d.swingY-step/2,d.swingWidth,total)
    end
    if d.prepPanel or d.airCombat then
        local rx=math.max(d.airSize/2+12,d.prepSize*3+10)
        local ry=math.max(d.airSize/2+12,d.prepSize+2,
            d.prepPanel and d.airCombat and d.prepSize/2+d.airSize+22 or 0)
        local px,py=bound(d.prepX,w/2-rx),bound(d.prepY,h/2-ry)
        if d.prepPanel then add(px,py,d.prepSize*6+20,2*d.prepSize+4) end
        if d.airCombat then add(px,py,d.airSize*1.4,d.airSize*1.4) end
    end
    table.sort(boxes,function(a,b)return a[1]<b[1] end)
    local conflict=false
    for _,b in ipairs(boxes) do
        if manual then
            if y<b[2] and y+height>b[1] then conflict=true end
        elseif y<b[2]+10 and y+height+10>b[1] then
            y=b[2]+10
        end
    end
    if not manual and y>limit then
        -- Try the smallest legal gap before reporting an impossible layout.
        y=66
        for _,b in ipairs(boxes) do
            if y<b[2]+1 and y+height+1>b[1] then y=b[2]+1 end
        end
    end
    return y,conflict
end

function T.geometry(v,count,major)
    local w,h=UIParent:GetWidth(),UIParent:GetHeight()
    local k=math.min(w/1920,h/1080)
    if k<=0 then return end
    local p,d=n.cue,n.db
    -- UIParent units are not physical pixels. Match the Hunter font conversion.
    local _,ph=A.Pair(GetPhysicalScreenSize)
    local ratio=type(ph)=="number" and ph>0 and ph<math.huge and ph/h or UIParent:GetEffectiveScale()
    if not (ratio>0 and ratio<math.huge) then return end
    local rows=major and 2 or 1
    local limit=math.floor((v.size-2)/rows)
    local requested=v.scale/100
    -- Keep both lines when space is tight. Only this row grows, never the saved value.
    local minimum=9/(k*ratio*limit)
    local s=math.max(requested,math.min(1.5,minimum))
    local font=math.min(limit,math.max(math.floor(v.size*.4),math.ceil(9/(k*s*ratio)-1e-7)))
    local width=(count*v.size+math.max(0,count-1)*v.gap)*s
    local height=v.size*s
    local x=v.x or 86
    local y=v.y or 66
    local halfW,halfH=w/(2*k)-12,h/(2*k)-12
    x=n.Layout.Limit(x,-halfW,halfW-width)
    local conflict=false
    local function avoid(cx,cy,r,bottom,top)
        if cx+r<=x or cx-r>=x+width then return end
        local edge=cy+bottom
        if v.y then
            if y<edge and y+height>cy-top then conflict=true end
        elseif cy-top<y+height or cy<=66 then y=math.max(y,edge+10) end
    end
    if p and p.k and p.q and p.bounds then
        local z=p.q/p.k
        local cx,cy=p.x/p.k,-p.y/p.k
        local b=p.bounds
        avoid(cx,cy,b.side*z,b.bottom*z,b.top*z)
        -- Reserve the complete standard stack even before a burst skill is learned.
        if d.hawkBars and n.FitFont then
            local font=n.FitFont(d.hawkFont)
            local each=d.hawkHeight+(n.BarTextInside(d.hawkHeight,font) and 0 or font+3)
            avoid(cx+15*z,cy,47*z,(68+2*each+2)*z,0)
        end
        for i,row in ipairs(p.lanes or {}) do
            if row.h>0 then
                local high=row.h
                if i==3 and d.hawkBars and n.FitFont then
                    local font=n.FitFont(d.hawkFont)
                    high=2*(d.hawkHeight+(n.BarTextInside(d.hawkHeight,font) and 0 or font+3))+2
                end
                avoid(cx+row.x*z,cy-row.y*z,row.w*z/2,(high-row.h/2)*z,row.h*z/2)
            end
        end
        if n.AttackRows and (d.swingBar or n.MainHandEnabled(d)) then
            local line,step=n.AttackRows(d)
            avoid(d.swingX,-d.swingY,d.swingWidth*z/2,(line/2+step)*z,line*z/2)
        elseif d.attackBar and d.attackX then
            local font=math.max(d.attackFont,math.ceil(9/(p.q*UIParent:GetEffectiveScale())))
            local line=n.AttackTimer.dimensions(d.attackHeight,font,d.attackHeight>=font+2,false)
            avoid(d.attackX,-d.attackY,d.attackWidth*z/2,line*z/2,line*z/2)
        end
    elseif n.active=="HUNTER" and d.joint==false then
        local moved,hit=hunterSpace(d,w,h,k,x,y,width,height,v.y~=nil,halfH-height)
        y=moved;conflict=conflict or hit
    end
    if y>halfH-height or y< -halfH or v.x and v.x~=x then conflict=true end
    if v.y then
        -- Independent placement must also avoid the shared reserved areas.
        for _,b in ipairs({{-80,-105,50,110},{95,-250,186,-114},{195,-232,431,-14},
            {479,-247,679,401},{-330,-186,83,-111},{-326,-102,-86,-26},{-240,-360,240,-272}}) do
            if x<b[3] and x+width>b[1] and y<b[4] and y+height>b[2] then conflict=true end
        end
    end
    y=n.Layout.Limit(y,-halfH,halfH-height)
    return {x=x,y=y,k=k,q=k*s,w=width/s,h=v.size,conflict=conflict,font=font,
        adjusted=s>requested+1e-7,small=font*k*s*ratio<9-1e-7,formatNumber=formatNumber}
end
local function anchor(frame,g)
    frame:SetScale(g.q);frame:SetSize(math.max(1,g.w),g.h)
    frame:ClearAllPoints();frame:SetPoint("TOPLEFT",UIParent,"CENTER",g.x*g.k/g.q,-g.y*g.k/g.q)
end
T.anchor=anchor
local function text(button,point,dx,dy)
    local fs=button:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    fs:SetPoint(point,button,point,dx,dy);fs:SetTextColor(1,1,1)
    return fs
end
local function build(cell,key)
    local container=CreateFrame("AuraContainer",nil,cell,"CustomAuraContainerTemplate")
    container:SetEnabled(false);container:SetAllPoints(cell)
    local map={}
    for _,id in ipairs(ids[key]) do map[id]=true end
    cell.timer=false;cell.count=false;cell.container=false
    local slot=container:AddAuraSlot("fcc-team-"..key,"HARMFUL",{
        candidateFilters={includeSpellIDs=map},
        initializeFrame=function(button)
            button:ClearAllPoints();button:SetAllPoints(container)
            button:SetMouseClickEnabled(false);button:EnableMouseMotion(false)
            local tex=button:CreateTexture(nil,"ARTWORK")
            tex:SetAllPoints(button);tex:SetTexCoord(.08,.92,.08,.92)
            button:SetIcon(tex)
            local time=text(button,"BOTTOM",0,1)
            if n.Watch.bindAura(button,button.SetDurationText,time,{}) then cell.timer=time else time:Hide() end
            if key=="major" then
                local count=text(button,"TOPRIGHT",-2,-1)
                if n.Watch.bindAura(button,button.SetApplicationCount,count,{}) then cell.count=count else count:Hide() end
            end
        end})
    assert(slot,"target slot unavailable")
    container:SetUnit("target");container:SetEnabled(true)
    cell.container=container
end
local function bind(key)
    local cell=T.cells[key]
    if cell and rawget(cell,"failed") and not rawget(cell,"retried") then
        cell.retried=true
        local retry=CreateFrame("Frame",nil,T.root)
        retry:Hide();retry:EnableMouse(false);retry.retried=true
        if pcall(build,retry,key) then T.cells[key]=retry;cell=retry end
    end
    if not cell then
        cell=CreateFrame("Frame",nil,T.root)
        cell:Hide();cell:EnableMouse(false)
        T.cells[key]=cell
        if not pcall(build,cell,key) then cell.failed=true end
    end
    return cell
end
local function arrange(v,keys)
    if #keys>0 then A.Call(C_AddOns and C_AddOns.LoadAddOn,"Blizzard_AuraContainer") end
    local g=T.geometry(v,#keys,keys[1]=="major")
    T.ready=false
    if not g then return end
    anchor(T.root,g)
    for _,cell in pairs(T.cells) do cell:Hide() end
    T.current={}
    for i,key in ipairs(keys) do
        local cell=bind(key)
        if not rawget(cell,"failed") and rawget(cell,"container") then
            cell:ClearAllPoints();cell:SetSize(v.size,v.size)
            cell:SetPoint("TOPLEFT",T.root,"TOPLEFT",(i-1)*(v.size+v.gap),0)
            for _,field in ipairs({"timer","count"}) do
                local fs=cell[field]
                if fs then
                    if not pcall(formatNumber,fs,g,field=="count") then fs:Hide() end
                end
            end
            T.current[#T.current+1]=cell
        end
    end
    T.scope=v.scope;T.ready=true
end
local function allowed()
    return T.ready and not T.edit and not n.preview and n.db and n.db.enabled~=false
        and n.db.cueEnabled~=false and #T.current>0 and A.teamTarget(T.scope)
end
local function show(force)
    if not allowed() then T.visible=false;T.root:Hide();return end
    if force or not T.visible then
        T.root:Hide()
        local any=false
        for _,cell in ipairs(T.current) do
            local ok=pcall(cell.container.UpdateAllAuras,cell.container)
            cell:SetShown(ok);any=any or ok
        end
        T.visible=any
        if any then T.root:Show() end
    end
end
function T.warning()
    if not T.key or not n.db then return end
    local v=T.settings()
    local keys=T.list(v)
    if #keys==0 then return end
    local g=T.geometry(v,#keys,keys[1]=="major")
    if g and g.conflict then return "目标团队减益" end
end
local function update(force)
    if not T.root or not n.db then return end
    if T.edit then T.root:Hide();T.visible=false;return end
    if n.LayoutLockedByCombat() then show(force);return end
    T.root:Hide();T.visible=false
    if not T.key or n.preview then return end
    local v=T.settings()
    arrange(v,T.list(v))
    show(true)
end
function T.refresh()
    if not pcall(update,false) and T.root then T.root:Hide();T.visible=false;T.ready=false end
end
local function event(_,e)
    if e=="PLAYER_LOGOUT" or e=="PLAYER_LEAVING_WORLD" or e=="PLAYER_REGEN_DISABLED" then
        if T.edit then T.finish(false) end
        if e~="PLAYER_REGEN_DISABLED" then T.root:Hide();T.visible=false;T.ready=false;return end
    end
    if e=="UNIT_HEALTH" or e=="UNIT_FLAGS" or e=="UNIT_FACTION" or e=="PLAYER_TARGET_CHANGED"
        or e=="PLAYER_DEAD" or e=="PLAYER_ALIVE" or e=="PLAYER_UNGHOST" or e=="GROUP_ROSTER_UPDATE"
        or e=="PLAYER_REGEN_DISABLED" then show(e~="UNIT_HEALTH");return end
    T.root:Hide();T.visible=false
    if T.edit then T.finish(false) end
    if n.LayoutLockedByCombat() then
        if e~="UI_SCALE_CHANGED" and e~="DISPLAY_SIZE_CHANGED" then T.ready=false end
        show(true);return
    end
    if not n.db then return end
    T.ready=false;T.key=nil
    local tree=A.teamTree()
    T.key=tree or 0
    T.auto=single[n.active] or (trees[n.active] or {})[tree] or "off"
    T.refresh()
end
function T.start()
    if T.frame then return end
    local f=CreateFrame("Frame")
    T.frame=f
    T.root=CreateFrame("Frame",nil,UIParent);T.root:Hide();T.root:EnableMouse(false)
    for _,e in ipairs({"PLAYER_TARGET_CHANGED","PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD",
        "PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_LOGOUT","GROUP_ROSTER_UPDATE",
        "PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST","UI_SCALE_CHANGED","DISPLAY_SIZE_CHANGED",
        "ACTIVE_TALENT_GROUP_CHANGED"}) do f:RegisterEvent(e) end
    pcall(f.RegisterEvent,f,"TRAIT_CONFIG_UPDATED")
    pcall(f.RegisterEvent,f,"PLAYER_TALENT_UPDATE")
    for _,e in ipairs({"UNIT_FLAGS","UNIT_FACTION","UNIT_HEALTH"}) do f:RegisterUnitEvent(e,"target","player") end
    f:SetScript("OnEvent",function(self,e)
        if not pcall(event,self,e) then T.root:Hide();T.ready=false;T.visible=false end
    end)
    event(f,"PLAYER_LOGIN")
end
T.save=save
