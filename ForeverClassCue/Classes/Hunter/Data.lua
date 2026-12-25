-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Data",function(...)
local _, ns = ...
ns.version = "1.5.4"
-- Rank order is explicit. Spell IDs are facts checked against WoWSims Forever
-- 00fecd9c spell_data_auto_gen.go; never sort by ID or localized rank text.
ns.spells = {
    auto = {75}, mark = {1130,14323,14324,14325},
    sting = {1978,13549,13550,13551,13552,13553,13554,13555,25295},
    arcane = {3044,14281,14282,14283,14284,14285,14286,14287},
    aimed = {19434,20900,20901,20902,20903,20904},
    sniper = {1310687,1310785,1310786}, multi = {2643}, volley = {1510,14294,14295},
    hawk = {1293241,1293525,1293526,1293527}, wrath = {19574}, rapid = {3045},
    -- Learned-only compatibility alias; prefer Forever's canonical 20554.
    berserking = {26297,20554},
    raptor = {2973,14260,14261,14262,14263,14264,14265,14266},
    mongoose = {1495,14269,14270,14271}, strider = {1317257},
    immolation = {13795,14302,14303,14304,14305}, explosive = {13813,14316,14317},
}
ns.global=ns.GlobalCooldown(ns.spells,{
    {seconds=0,anchor="none",evidence="Forever 784897e, 0ms / 0",
        keys={
            "auto","rapid","raptor",
        }},
    {seconds=1.5,anchor="success",evidence="Forever 784897e, 1500ms / 133",
        keys={
            "mark","sting","arcane","hawk",
            "mongoose","strider","immolation","explosive",
        }},
    {seconds=1.5,anchor="start",evidence="Forever 784897e, 1500ms / 133",
        keys={
            "aimed","sniper","multi","volley",
        }},
    {seconds=nil,anchor="native",evidence="Forever 784897e, 0ms / 133",
        keys={
            "wrath",
        }},
    {seconds=nil,anchor="native",evidence="Forever 784897e, missing ranks",
        keys={
            "berserking",
        }},
})
ns.byID = {}
for key, ranks in pairs(ns.spells) do for _, id in ipairs(ranks) do ns.byID[id] = key end end
ns.castTime = {aimed=true, sniper=true, multi=true, volley=true}
ns.selfSpell = {berserking=true,rapid=true, wrath=true, immolation=true, explosive=true}
ns.burstOrder={"berserking","rapid","wrath"}
ns.reminderOrder={"berserking","rapid","wrath","mark"}
ns.burstOption={berserking="burstRacial",rapid="burstRapid",wrath="burstWrath"}
ns.futureKeys={"hawk","arcane","aimed","sniper","multi","volley"}
-- Rows: casting key, base seconds (false = unknown), direct timers.
-- Forever 16001. Set 2101 (5pc, spell 1301252) modifies these sources.
local shots={"aimed","multi","strider"}
ns.cooldowns=ns.SharedCooldown(ns.spells,{
    {"aimed",6,shots,modifier="wildstalker",evidence="field + category 2"},
    {"multi",6,shots,modifier="wildstalker",evidence="field + category 2"},
    {"strider",8,shots,modifier="wildstalker",evidence="1317257 category 2 estimate"},
    {"arcane",6,{"arcane","hawk"},modifier={arcane="improvedArcane"},evidence="field"},
    {"hawk",6,{"hawk","arcane"},evidence="field"},
    {"immolation",false,{"immolation","explosive"},evidence="shared traps"},
    {"explosive",false,{"explosive","immolation"},evidence="shared traps"},
    {"sniperTwo",15,{"sniperTwo"},evidence="1310785 separate from 1310786"},
},{sniper={[1310785]="sniperTwo"}})
ns.family=ns.cooldowns.family
ns.castTime.sniperTwo=true
-- The ordinary timer is rank 3. Unverified rank 1 stays on the selected
-- timer. A manual rank 2 must not restart the rank 3 timer (or vice versa).
function ns.TimerKey(key,id)
    if key=="sniper" and id==1310687 then id=ns.known.sniper end
    return ns.cooldowns.key(key,id)
end
ns.defaults = {rangeAlert=true,rangeStyle="arrows",rangeSound=false,swingSound=false,prepCheck=true,
    prepPanel=true,airCombat=true,airGlow=true,prepX=-245,prepY=-70,airSize=40,prepSize=34,
    checkCarrot=true,checkEmpty=true,checkOil=true,checkFlask=true,checkScorp=false,
    checkKings=true,checkWild=true,checkPack=true,foodKind="either",checkMongoose=true,checkFood=true,checkMight=true,checkAir=true,
    aoeVolley=false,probe=false,manaPotion=true,manaRune=true,allFights=false,runeFirst="demon",runeHealth=80,manaSize=36,manaGap=10,spec="auto", targets=0, cooldowns=true,
    trackingReminder=true,trackingSize=28,trackingSide="right",previewNumbers=true,previewFontSize=22,
    mmSniper=true, enabled=true, locked=false, x=36, y=-80,
    mainSize=56,burstSize=32,burstSpacing=8,rowGap=12,iconLayoutVersion=1,
    burstX=-24,burstY=-136,burstDirection="right",groupLayoutVersion=0,burstGlow=true,stingGlow=true,
    visibility="target",layoutVersion=2,displayVersion=2,
    burstRacial=true,burstRapid=true,burstWrath=true,
    markReminder="priority",markInCombat=true,markOnce=true,markLead=5,markGlow=true,cueLabels=true,
    stingEnabled=true,stingIdle=false,stingX=140,stingY=-100,stingSize=44,
    trueshotReminder=true,trueshotX=210,trueshotY=-100,trueshotSize=44,
    hawkBars=true,hawkX=36,hawkY=-190,hawkWidth=160,hawkHeight=18,hawkFont=12,
    swingBar=true,swingText=true,swingStill=true,swingX=36,swingY=-235,swingWidth=200,swingHeight=7,swingFont=12,
    stingRefreshTime=10,stingOpening=true,stingOpeningHealth=5000,stingSkipElementals=false,auxiliaryLayoutVersion=0}
-- Stored in tenths of seconds; the UI shows seconds.
ns.fillKeys={"fillMode","fillArcane","fillAimed","fillExtra","fillMana"}
ns.defaults.fillMode="off"
ns.defaults.fillArcane=15;ns.defaults.fillAimed=15;ns.defaults.fillExtra=0;ns.defaults.fillMana=1000
ns.optionBounds={fillArcane={1,40},fillAimed={1,40},fillExtra={0,20},fillMana={0,10000},mainSize={24,160},burstSize={12,96},burstSpacing={0,40},rowGap={0,80},x={-4000,4000},y={-4000,4000}}
ns.optionBounds.stingX={-4000,4000};ns.optionBounds.stingY={-4000,4000};ns.optionBounds.stingSize={16,128}
ns.optionBounds.prepX={-4000,4000};ns.optionBounds.prepY={-4000,4000}
ns.optionBounds.airSize={20,80};ns.optionBounds.prepSize={20,52}
ns.optionBounds.trueshotX={-4000,4000};ns.optionBounds.trueshotY={-4000,4000};ns.optionBounds.trueshotSize={16,128}
ns.optionBounds.hawkX={-4000,4000};ns.optionBounds.hawkY={-4000,4000};ns.optionBounds.hawkWidth={80,400};ns.optionBounds.hawkHeight={3,40};ns.optionBounds.hawkFont={8,24}
ns.optionBounds.swingX={-4000,4000};ns.optionBounds.swingY={-4000,4000};ns.optionBounds.swingWidth={80,400};ns.optionBounds.swingHeight={3,40};ns.optionBounds.swingFont={8,24}
ns.optionBounds.stingRefreshTime={1,60};ns.optionBounds.stingOpeningHealth={1,10000000}
ns.optionBounds.burstX={-4000,4000};ns.optionBounds.burstY={-4000,4000}
ns.optionBounds.manaSize={24,72};ns.optionBounds.manaGap={0,80};ns.optionBounds.runeHealth={70,100}
ns.optionBounds.markLead={0,15}
ns.optionBounds.trackingSize={16,64}
ns.optionBounds.previewFontSize={10,48}
ns.layoutKeys={"prepX","prepY","prepSize","airSize","manaSize","manaGap","x","y","mainSize","burstSize","burstSpacing","rowGap","stingX","stingY","stingSize","burstX","burstY","burstDirection","previewFontSize","trackingSize","trackingSide","trueshotX","trueshotY","trueshotSize","hawkX","hawkY","hawkWidth","hawkHeight","hawkFont","swingX","swingY","swingWidth","swingHeight","swingFont"}
ns.positionKeys={prepX=true,prepY=true,x=true,y=true,stingX=true,stingY=true,trueshotX=true,trueshotY=true,hawkX=true,hawkY=true,swingX=true,swingY=true,burstX=true,burstY=true}
for i,key in ipairs(ns.reminderOrder) do
    for _,axis in ipairs({"X","Y"}) do
        local field=key..axis
        ns.defaults[field]=axis=="X" and ns.defaults.x+(i-2.5)*(ns.defaults.burstSize+ns.defaults.burstSpacing)
            or ns.defaults.y-ns.defaults.mainSize/2-ns.defaults.rowGap-ns.defaults.burstSize/2
        ns.optionBounds[field]={-4000,4000};ns.positionKeys[field]=true
        ns.layoutKeys[#ns.layoutKeys+1]=field
    end
end
ns.defaults.displayPolicy=1
ns.defaults.burstVisibility="combat"
ns.defaults.stingVisibility="target"
ns.defaults.trackVisibility="target"
ns.defaults.markOut=true
ns.defaults.trueshotVisibility="both"
ns.defaults.trueshotGlow=true
ns.defaults.swingCombat=true
ns.defaults.joint=false
ns.defaults.jointScale=100
ns.defaults.cueSpacing=6
ns.optionBounds.jointScale={70,140}
ns.optionBounds.cueSpacing={4,12}
ns.layoutKeys[#ns.layoutKeys+1]="jointScale"
ns.layoutKeys[#ns.layoutKeys+1]="cueSpacing"
ns.specNames = {auto="自动", bm="兽王", mm="射击", sv="生存"}
-- Timer bars: the text goes inside a bar that is tall enough for it, else below.
function ns.BarTextInside(height,font) return height>=font+2 end
-- x/y locate the main icon centre, not the bounding box centre.
function ns.IconLayout(db,count)
    count=count or 0
    local rowWidth=count>0 and count*db.burstSize+(count-1)*db.burstSpacing or 0
    local w=math.max(db.mainSize,rowWidth)
    local h=db.mainSize+(count>0 and db.rowGap+db.burstSize or 0)
    return {width=w,height=h,mainX=(w-db.mainSize)/2,burstX=(w-rowWidth)/2,
        burstY=-(db.mainSize+db.rowGap),mainOffset=(h-db.mainSize)/2,count=count}
end
function ns.ReminderSlots(db,known)
    local slots={}
    for _,key in ipairs(ns.reminderOrder) do
        local enabled
        if key=="mark" then enabled=db.markReminder~="off"
        else enabled=db.cooldowns and db[ns.burstOption[key]] end
        if enabled and known[key] then slots[#slots+1]=key end
    end
    return slots
end
-- One-time migration and explicit user-requested arrangement share the old row geometry.
function ns.ArrangeAuxiliary(db,known,includeMissing)
    local active=ns.ReminderSlots(db,known);local order={};local included={}
    for _,key in ipairs(active) do order[#order+1]=key;included[key]=true end
    if includeMissing then
        for _,key in ipairs(ns.reminderOrder) do if not included[key] then order[#order+1]=key end end
    end
    local count=#active>0 and #active or #order
    local pitch=db.burstSize+db.burstSpacing
    for i,key in ipairs(order) do
        db[key.."X"]=math.max(-4000,math.min(4000,db.x+(i-(count+1)/2)*pitch))
        db[key.."Y"]=math.max(-4000,math.min(4000,db.y-db.mainSize/2-db.rowGap-db.burstSize/2))
    end
end
function ns.MigrateAuxiliary()
    if ns.db.auxiliaryLayoutVersion==1 then return end
    if not ns.scanComplete or ns.scanPending or ns.LayoutLockedByCombat() then return end
    ns.ArrangeAuxiliary(ns.db,ns.known,true);ns.db.auxiliaryLayoutVersion=1
end
function ns.GroupLayout(db,count,hasMark)
    local size=db.burstSize;local pitch=size+db.burstSpacing
    local span=count>0 and count*size+(count-1)*db.burstSpacing or size
    local dir=db.burstDirection=="left" and -1 or 1
    local extra=hasMark and math.max(0,math.min(16,math.max(40-size,math.floor(size*.25)))) or 0
    local shift=count>1 and extra/2 or 0
    return {width=span+extra+(size+extra)*.4,height=(size+extra)*1.4,firstOffset=-dir*((span-size)/2+shift),
        markShift=shift,markSize=size+extra,
        dir=dir,pitch=pitch,size=size,count=count}
end
function ns.GroupOrigin(db,known)
    if db.groupLayoutVersion==1 then return db.burstX,db.burstY end
    local slots=ns.ReminderSlots(db,known)
    if db.auxiliaryLayoutVersion==1 and slots[1] then return db[slots[1].."X"],db[slots[1].."Y"] end
    local offset=math.max(0,#slots-1)*(db.burstSize+db.burstSpacing)/2
    return db.x-offset,db.y-db.mainSize/2-db.rowGap-db.burstSize/2
end
function ns.MigrateGroup()
    if ns.db.groupLayoutVersion==1 then return end
    if not ns.scanComplete or ns.scanPending or ns.LayoutLockedByCombat() then return end
    ns.MigrateAuxiliary()
    ns.db.burstX,ns.db.burstY=ns.GroupOrigin(ns.db,ns.known)
    ns.db.groupLayoutVersion=1
end
function ns.GroupGeometry(x,y,width,height,l)
    local fit=math.max(.001,math.min(1,(width-24)/l.width,(height-24)/l.height))
    local lo=-width/2+12+(l.width/2+l.firstOffset)*fit
    local hi=width/2-12-(l.width/2-l.firstOffset)*fit
    x=lo<=hi and math.max(lo,math.min(hi,x)) or l.firstOffset*fit
    local my=math.max(0,(height-l.height*fit)/2-12)
    y=math.max(-my,math.min(my,y))
    return x,y,fit,x/fit-l.firstOffset,y/fit
end
function ns.LayoutGeometry(db,width,height,layout)
    layout=layout or ns.IconLayout(db,0)
    local w,h=layout.width,layout.height
    local scale=math.max(.001,math.min(1,(width-24)/w,(height-24)/h))
    local mx=(width-w*scale)/2-12
    local lo=-height/2+(h-db.mainSize/2)*scale+12
    local hi=height/2-db.mainSize*scale/2-12
    local x=mx>=0 and math.max(-mx,math.min(mx,db.x)) or 0
    local y=lo<=hi and math.max(lo,math.min(hi,db.y)) or layout.mainOffset*scale
    return x,y,scale,x/scale,y/scale-layout.mainOffset
end
function ns.CenterToParent(x,y,effectiveScale,parentScale,px,py)
    return x*effectiveScale/parentScale-px,y*effectiveScale/parentScale-py
end
function ns.ShouldShow(db,state,preview)
    if preview then return true end
    if not db.enabled then return false end
    return ns.Visibility.open(db,"default",state or {})
end
function ns.BurstVisible(d,s,key)
    if not d.enabled or not d.cooldowns then return false end
    if key then return d[ns.burstOption[key]] and ns.Visibility.open(d,key,s) end
    for _,k in ipairs(ns.burstOrder) do
        if ns.BurstVisible(d,s,k) then return true end
    end
    return false
end
function ns.TrackVisible(d,s)
    return d.enabled and d.trackingReminder and s.target==true and ns.Visibility.open(d,"track",s)
end
function ns.SelectRank(ranks, learned)
    for i=#ranks,1,-1 do if learned[ranks[i]] then return ranks[i] end end
end

-- Positions use unscaled design offsets in the joint preset only. Legacy coordinates are untouched.
local preset=ns.HunterPreset
function ns.SelectJoint(d,on)
    if on then
        if not d.joint then
            d.beforeJoint={iconLayoutVersion=1,displayVersion=2,layoutVersion=2}
            for _,k in ipairs(ns.layoutKeys) do d.beforeJoint[k]=d[k] end
            d.beforeJoint.groupLayoutVersion=d.groupLayoutVersion
            d.beforeJoint.auxiliaryLayoutVersion=d.auxiliaryLayoutVersion
        end
        for k,v in pairs(preset) do d[k]=v end
        d.joint=true;d.prepAuto=true
    elseif d.joint then
        local restored=ns.Settings(d.beforeJoint or {})
        for _,k in ipairs(ns.layoutKeys) do d[k]=restored[k] end
        d.groupLayoutVersion=restored.groupLayoutVersion
        d.auxiliaryLayoutVersion=restored.auxiliaryLayoutVersion
        d.joint=false;d.prepAuto=false;d.beforeJoint=nil
    end
end
ns.trueshotRanks={1299346,1299348,19506,20905,20906}
function ns.CueGeometry(d,w,h,slots)
    local k=math.min(w/1920,h/1080)
    if k<=0 then return end
    local q=k*d.jointScale/100
    local gap=d.cueSpacing
    local track=d.trackingReminder
    local mana=d.manaPotion or d.manaRune
    local air=d.airCombat
    local top=math.max(mana and d.manaSize or 0,track and d.trackingSize or 0,air and d.airSize or 0)
    local nx=(track and 1 or 0)+(mana and 1 or 0)+(air and 1 or 0)
    local start=-(nx-1)*(top+gap)/2
    local n=0
    for _,key in ipairs(slots) do if key~="mark" then n=n+1 end end
    local hasAura=d.trueshotReminder and ns.KnowsTrueshot and ns.KnowsTrueshot()
    local sub=(n>0 or hasAura) and ns.Layout.burstSize or 0
    local dy=d.mainSize/2+top/2+gap+1
    local by=d.mainSize/2+sub/2+gap+(sub>0 and 5 or 4)
    local count=n+(hasAura and 1 or 0)
    local pitch=sub+ns.Layout.burstGap
    local side=d.stingSize
    local hasMark=slots[#slots]=="mark"
    local sideReach=(hasMark or (d.stingEnabled and ns.known and ns.known.sting)) and side or 0
    local hw=math.max(98,(count*pitch-ns.Layout.burstGap)/2,(nx*(top+gap)-gap)/2,d.mainSize/2+gap+sideReach,d.hawkBars and d.hawkWidth-62 or 0)
    local high=math.max(106,dy+top/2,sideReach/2)
    local low=math.max(sideReach/2,by+sub/2+(d.hawkBars and 12+2*(d.hawkHeight+d.hawkFont+3) or 0))
    local pad=12*k
    q=math.min(q,(w-2*pad)/(2*hw),(h-2*pad)/(high+low))
    local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
    local x=clamp(d.x*k,-w/2+pad+hw*q,w/2-pad-hw*q)
    local y=clamp(d.y*k,-h/2+pad+low*q,h/2-pad-high*q)
    local function snap(v,vertical)
        if not GetPhysicalScreenSize then return v end
        local pw,ph=GetPhysicalScreenSize()
        if vertical then pw=ph end
        local extent=vertical and h or w
        if type(pw)=="number" and pw>0 then return math.floor(v*pw/extent+.5)*extent/pw end
        return v
    end
    local geometry={x=snap(x),y=snap(y,true),k=k,q=q,slots=count,side=sideReach,nx=nx,topSize=top,subSize=sub,top=dy,track=start,mana=start+(track and top+gap or 0),
        air=-start,sting=-d.mainSize/2-gap-d.stingSize/2,mark=d.mainSize/2+gap+side/2,
        burst=-by,first=-(count-1)*pitch/2,pitch=pitch,trueshot=(count-1)*pitch/2,
        hawkY=-by-sub/2-(sub>0 and 10 or 9),hawkX=62-d.hawkWidth/2}
    return ns.HunterLayout(geometry,d,w,h,slots,hasAura)
end
function ns.CuePlace(frame,dx,dy,lane)
    local p=ns.cue
    if not p then frame:SetScale(1);return false end
    frame:SetScale(p.q);frame:ClearAllPoints()
    local follow=frame==ns.stingPreview or frame==ns.trueshotPreview or frame==ns.hawkRoot
    ns.JointPoint(frame,p,lane or 0,dx,dy,follow)
    return true
end

-- The skin is measured in design pixels. Keep font minima in physical pixels.
function ns.UpdateFontScale()
    ns.glyphScale=nil
    if ns.cue then
        local h=UIParent:GetHeight()
        local _,height
        if GetPhysicalScreenSize then _,height=GetPhysicalScreenSize() end
        ns.glyphScale=ns.cue.q*((type(height)=="number" and height>0) and height/h or 1)
    end
end
function ns.FitFont(size,relative)
    local scale=(ns.glyphScale or 0)*(relative or 1)
    if not (scale>0 and scale<math.huge) then return size end
    return math.max(size,math.ceil(9/scale))
end
-- Compare design rectangles with the shared preset, never read another addon's frames.
function ns.LayoutAlert(d,p)
    if not d.joint or not p then return "" end
    if p.custom then return ns.Layout.Warn(d,p) end
    local z=p.q/p.k
    local x,y=960+p.x/p.k,540-p.y/p.k
    local top=y-math.max(p.nx>0 and p.top+p.topSize/2 or 0,d.mainSize/2,p.side/2)*z
    local wide=math.max(d.mainSize/2+d.cueSpacing+p.side,(p.nx*(p.topSize+d.cueSpacing)-d.cueSpacing)/2,
        (p.slots*p.pitch-ns.Layout.burstGap)/2)*z
    local low=y+math.max(p.slots>0 and -p.burst+p.subSize/2 or 0,d.mainSize/2,p.side/2)*z
    local issues={}
    if top<430 and low>290 and x+wide>1056 and x-wide<1146 then issues[#issues+1]="本人减益" end
    if x+wide>1151 and x-wide<1391 and top<528 and low>308 then issues[#issues+1]="普通计时条" end
    if x+wide>826 and x-wide<1043 and top<375 and low>349 then issues[#issues+1]="首领读条" end
    if x+wide>632 and x-wide<818 and top<420 and low>355 then issues[#issues+1]="强调条" end
    if x-wide<1010 and x+wide>880 and low>435 and top<650 then issues[#issues+1]="人物区域" end
    if d.hawkBars then
        local hh=d.hawkHeight
        local hf=ns.FitFont(d.hawkFont)
        if not ns.BarTextInside(hh,hf) then hh=hh+hf+3 end
        local l=x+(62-d.hawkWidth)*z
        local t=y-p.hawkY*z
        local b=t+(2*hh+2)*z
        if d.swingBar or ns.MainHandEnabled(d) then
            local sw=d.swingWidth*z/2
            local sh,step=ns.AttackRows(d)
            local sx,sy=960+d.swingX,540-d.swingY
            if l<sx+sw+3 and x+62*z>sx-sw-3 and b>sy-sh*z/2-3 and t<sy+(sh/2+step)*z+3 then
                issues[#issues+1]=ns.MainHandEnabled(d) and "雄鹰与攻击计时" or "雄鹰与自动射击条"
            end
        end
    end
    if #issues>0 then return "可能重叠："..table.concat(issues,"、").."。建议缩放 100%、间距 6，或恢复默认布局。" end
    return "按团本预设估算。其他插件位置有改动时，请解锁预览核对。"
end

end)
