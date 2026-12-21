-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("SHAMAN","Live",function(_,ns)
local S,R=ns.Shaman,ns.ReadAPI
local call,field,num=R.Call,R.Field,R.Num
local A={}
ns.ClassAdapter=A

A.options={
    {key="strategy",label="策略",default="auto",choices={{"auto","自动"},{"basic","基础输出"},
        {"ele","元素"},{"enh","增强"},{"resto","恢复"}}},
    {key="main",label="主技能",default=true},
    {key="single",label="锁定单体",default=false},
    {key="flame",label="维持烈焰震击",default=true},
    {key="interrupt",label="打断机会",default=true},
    {key="reserve",label="保留震击用于打断",default=false},
    {key="lowRank",label="打断使用最低已学等级",default=false},
    {key="shield",label="护盾",default="auto",choices={{"auto","自动"},{"water","水之护盾"},
        {"lightning","闪电之盾"},{"off","关闭"}}},
    {key="stacks",label="漩涡武器层数",default=true},
    {key="tide",label="法力之潮图腾",default="low",choices={{"low","个人低蓝"},{"team","团队预留"},{"off","关闭"}}},
    {key="limit",label="法潮提示法力百分比",default=70,min=30,max=95,step=1},
    {key="items",label="药水与符文（需消费确认）",default=true},
    {key="burst",label="爆发状态",default=true},
}
A.preview={
    role="增强",main={id=17364,label="风暴",kind="action"},
    left={id=10448,label="烈焰",kind="present"},right={id=8042,label="可断",kind="opportunity",rank=1},
    top1={id=408510,label="水盾",kind="present",count=2},
    top2={id=408505,label="漩涡",kind="present",count=4},
    top3={id=1325256,label="法潮",kind="action"},bottom1={id=425336,label="先知",kind="ready"},
}
local roles={basic="基础输出",resto="恢复",ele="元素",enh="增强",unknown="待确认"}
local labels={storm="风暴",bolt="闪电箭",chain="闪电链",flame="烈焰",earth="地震",
    nova="新星",water="水盾",lightning="电盾",riptide="激流",tide="法潮",rage="先知",mastery="掌握"}
local ignore={[408501]=true,[408505]=true,[1238931]=true,[408423]=true,[408424]=true,
    [408426]=true,[408427]=true,[408428]=true}
local tideIDs={}
for _,id in ipairs(S.ranks.tide) do tideIDs[id]=true end

function A.create()
    local state=S.new()
    state.itemPending={}
    local function accept(e)
        local accepted=S.event(state,{kind=e.kind,player=true,id=e.id,item=e.item,
            request=e.request,seq=e.serial,now=e.now})
        if accepted and (e.item or tideIDs[e.id]) then state.settle=e.now+.8 end
        if accepted and e.item=="rune" then
            -- Both share a cooldown even when the last copy of one disappears.
            state.itemPending[12662],state.itemPending[20520]=e.serial,e.serial
        elseif accepted and e.item then
            state.itemPending[e.id]=e.serial
        end
        return accepted
    end
    return state,{class="SHAMAN",fixedMana=true,castFill={bolt=true},forecast=true,
        observeDuration=true,perSpell=true,allowedPower={[0]=true},ranks=S.ranks,
        timers=S.cooldowns,ignore=ignore,recovery=tideIDs,accept=accept}
end

-- The first scan can precede the first host read table. Config is the
-- driver's generation, never the client's actual talent configuration ID.
local groups={11326,11363,11362}
local function points(state)
    return call(state.points or R.TalentPoints,groups)
end
function A.scan(state,config,revision,read)
    if read then state.points=read.points end
    if not S.integer(config) or config==0 or not S.integer(revision) or revision==0 then return false end
    if state.config and (config<state.config or revision<state.revision) then return false end
    local changed=state.config~=config
    if call(InCombatLockdown)~=false then
        if changed then state.book=nil end
        return false
    end
    local ticket=S.begin(state,config,changed)
    local tree=points(state) -- discard ReadAPI readability flag before optional reader
    if not S.commit(state,ticket,tree) then return false end
    state.config,state.revision=config,revision
    local b=state.book
    return next(b.known)~=nil and next(b.unknown)==nil and b.role~="unknown"
end

-- Native Water Shield presence only. Never read a button or infer absence
-- from geometry. The host owns the visibility of the top1 anchor.
local function bind(w)
    local box=CreateFrame("AuraContainer",nil,w.anchor,"CustomAuraContainerTemplate")
    w.box=box
    box:Hide()
    box:SetAlpha(0)
    box:SetPoint("CENTER",w.anchor,"CENTER",0,0)
    local size=28
    box:SetScale(w.size/size)
    box:AddAuraGroup("fcc-water","HELPFUL",{
        candidateFilters={includeSpellIDs={[408510]=true}},maxFrameCount=1,
        layout={elementWidth=size,elementHeight=size},
        initializeFrame=function(button)
            button:SetSize(size,size)
            button:SetMouseClickEnabled(false)
            button:EnableMouseMotion(false)
            local icon=button:CreateTexture(nil,"ARTWORK")
            icon:SetAllPoints(button)
            icon:SetTexCoord(.08,.92,.08,.92)
            button:SetIcon(icon)
            if w.high then ns.Watch.outline(button,size) end
            local text=button:CreateFontString(nil,"OVERLAY","GameFontNormal")
            text:SetPoint("BOTTOMRIGHT",button,"BOTTOMRIGHT",-1,1)
            local options={}
            pcall(function()
                local fmt=C_StringUtil.CreateNumericRuleFormatter()
                fmt:SetBreakpoints({{threshold=0,format="%d",step=1,rounding=Enum.NumericRuleFormatRounding.Down}})
                options.formatter=fmt
            end)
            pcall(function() button:SetApplicationCount(text,options) end)
        end,
    })
    box:SetUnit("player")
    box:SetEnabled(true)
    box:Show()
end
function A.unmount(state)
    if call(InCombatLockdown)~=false then return false end
    local w=state.water
    if w and w.box then
        pcall(w.box.Hide,w.box)
        pcall(w.box.SetEnabled,w.box,false)
        if w.bound then
            state.waterCache=state.waterCache or {}
            state.waterCache[w.high]=w
        end
    end
    state.water=nil
    return true
end
function A.mount(state,anchors)
    if call(InCombatLockdown)~=false then return false end
    local anchor=anchors and anchors.top1
    if not anchor then A.unmount(state);return false end
    local size=num(call(anchor.GetWidth,anchor))
    if not size or size<=0 then return false end
    local w=state.water
    local high=ns.Watch and ns.Watch.highlight("top1") or false
    if w and w.high==high and w.anchor==anchor and w.size==size then return true end
    A.unmount(state)
    local spare=state.waterCache and state.waterCache[high]
    if spare and spare.anchor==anchor then
        state.waterCache[high]=nil
        state.water=spare
        local ok=pcall(function()
            spare.size=size
            spare.box:SetScale(size/28)
            spare.box:SetAlpha(0)
            spare.box:SetEnabled(true)
            spare.box:Show()
        end)
        if not ok then A.unmount(state) end
        return ok
    end
    call(C_AddOns and C_AddOns.LoadAddOn,"Blizzard_AuraContainer")
    w={anchor=anchor,size=size,high=high}
    state.water=w
    if not pcall(bind,w) then A.unmount(state);return false end
    w.bound=true
    return true
end

local function aura(read,unit,id,filter)
    local ok,up,count,left=pcall(read.aura,unit,id,filter)
    if not ok then return end
    up=ns.Clean(up)
    if type(up)=="boolean" then return up,S.integer(count),num(ns.Clean(left)) end
end
local function familyAura(read,unit,key,filter)
    local unknown=false
    for _,id in ipairs(S.ranks[key]) do
        local up,count,left=aura(read,unit,id,filter)
        if up==true then return true,count,left,id end
        if up~=false then unknown=true end
    end
    if not unknown then return false end
end
local function shield(state,read)
    local water,n=aura(read,"player",408510,"HELPFUL")
    local lightning,m,_,id=familyAura(read,"player","lightning","HELPFUL")
    if water and lightning then return end
    if water then return {active="water",count=n} end
    if lightning then return {active="lightning",count=m,id=id} end
    if water==nil and state.water then return {active="native",presentBinding=true} end
    if water==false and lightning==false and aura(read,"player",408514,"HELPFUL")==false then
        return {active="none"}
    end
end

-- Only a recognized non-Tide occupant proves that the water slot is clear
-- of Mana Tide. Some builds expose a localized name but no spell ID.
local otherWater={8170,8166,8184,10537,10538,5394,6375,6377,10462,10463,5675,10495,10496,10497}
local function recovering(state,t)
    if state.settle and t.now<state.settle then return true end
    local ok,have,name,_,_,_,_,id=pcall(GetTotemInfo,3)
    if not ok then return end
    have=ns.Clean(have)
    if have==false then return false end
    if have~=true then return end
    id=S.integer(id)
    if id and tideIDs[id] then return true end
    for _,spell in ipairs(otherWater) do if spell==id then return false end end
    if id and id>0 then return end
    name=ns.Clean(name)
    if type(name)~="string" or name=="" then return end
    for _,spell in ipairs(S.ranks.tide) do
        local title=R.SpellAPI("GetSpellName",spell)
        if type(title)~="string" or title=="" then return end
        if name==title then return true end
    end
    for _,spell in ipairs(otherWater) do
        if R.SpellAPI("GetSpellName",spell)==name then return false end
    end
    -- A localized name may include a rank suffix. Unknown is not absence.
end

local function castWindow(t)
    local ok,name,_,_,_,finish,_,_,locked=pcall(UnitCastingInfo,"target")
    if not ok then return end
    local public
    name,public=ns.Clean(name)
    if not public then return end
    if name==nil then
        ok,name,_,_,_,finish,_,locked=pcall(UnitChannelInfo,"target")
        if not ok then return end
        name=ns.Clean(name)
    end
    finish=num(ns.Clean(finish))
    if type(name)~="string" or name=="" or ns.Clean(locked)~=false or not finish then return end
    local valid,_,_,_,world=pcall(GetNetStats)
    if not valid then return end
    world=num(ns.Clean(world))
    if not world or world<0 then return end
    return finish/1000-t.now,world/1000+.25
end

-- Only take this snapshot for the grouped damage path. The two unit IDs
-- are compared inside collect and never reach a frame, profile or log.
local function groupThreat(raid)
    local mob=call(UnitGUID,"target")
    local ally=call(UnitGUID,"targettarget")
    if type(mob)~="string" or mob=="" or type(ally)~="string" or ally=="" or mob==ally
        or call(UnitExists,"target")~=true or call(UnitIsPlayer,"target")~=false
        or call(UnitCanAttack,"player","target")~=true or call(UnitIsDeadOrGhost,"target")~=false
        or call(UnitAffectingCombat,"target")~=true or call(UnitExists,"targettarget")~=true
        or call(UnitIsPlayer,"targettarget")~=true or call(UnitIsDeadOrGhost,"targettarget")~=false
        or call(UnitIsUnit,"targettarget","player")~=false then return end
    local member
    if raid then
        member=S.integer(call(UnitInRaid,"targettarget"))
        if not member or member<1 or member>40 then return end
    else
        member=call(UnitInParty,"targettarget")
        if member~=true then return end
    end
    -- 0 and 3 describe the current situation, not the threat of the next hit.
    if call(UnitThreatSituation,"player","target")~=0 or call(UnitThreatSituation,"targettarget","target")~=3
        or call(UnitGUID,"target")~=mob or call(UnitGUID,"targettarget")~=ally then return end
    return mob,ally,member
end

local function enemy(t,read,f)
    if call(UnitExists,"target")~=true or call(UnitCanAttack,"player","target")~=true
        or call(UnitIsDeadOrGhost,"target")~=false then return end
    local foe={target=t.target,attackable=true}
    foe.castLeft,f.delay=castWindow(t)
    foe.interruptible=foe.castLeft~=nil
    local storm=f.spells[17364]
    if storm then foe.melee=storm.range end
    local up,_,left,id=familyAura(read,"target","flame","HARMFUL|PLAYER")
    if up then
        foe.flame="present";foe.flameID=id;foe.flameLeft=left
        -- Cover the unmodified six seconds plus a safety margin.
        foe.coversShock=left and left>7
    elseif up==false then foe.flame="absent" end
    local classification=call(UnitClassification,"target")
    foe.ordinary=classification=="normal" and call(UnitIsPlayer,"target")==false
    foe.flameDeferred=classification=="normal" or classification=="elite" or classification=="rare"
        or classification=="rareelite" or classification=="trivial" or classification=="minus"
    if classification=="worldboss" and call(UnitIsPlayer,"target")==false then
        local hp,limit=num(call(UnitHealth,"target")),num(call(UnitHealthMax,"target"))
        if hp and limit and hp<=limit and limit>0 and hp>limit*.5 then foe.life="long" end
        foe.flameDeferred=hp and hp>0 and limit and hp<=limit*.5
    end
    return foe
end

local function items(state,t)
    if state.itemReceipts~=true or not state.session then return end
    local inside,kind=R.Pair(IsInInstance)
    local query=C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress or IsEncounterInProgress
    if inside~=true or kind~="raid" or call(query)~=true then return end
    local data={health=num(call(UnitHealth,"player")),maxHealth=num(call(UnitHealthMax,"player"))}
    for _,id in ipairs({13444,12662,20520}) do
        local row=call(ns.CombatDriver.item,id)
        if row and (row.count==0 or (row.ready==true and row.usable==true)) then
            data[id]=row
        elseif row and row.count>0 then
            -- D.item collapses unavailable and unknown to false. A missing
            -- cooldown must not cause a fallback to another consumable.
            local ok,start,duration,enabled=pcall(C_Item.GetItemCooldown,id)
            if ok and ns.Clean(enabled)==true and num(ns.Clean(start)) and num(ns.Clean(duration))
                and start>0 and duration>0 and start+duration>t.now then data[id]=row end
        end
    end
    return data
end
local function personalItem(state,v,c,now)
    if not c.items or state.itemReceipts~=true or not state.session then return end
    -- A receipt confirms the spend, not the freshness of inventory data.
    -- items() only forwards a positive-count negative row after observing
    -- the actual cooldown. Never unlock by time or mana alone.
    for id,serial in pairs(state.itemPending) do
        local row=c.items[id]
        if not row or v.through<serial or (row.count~=0 and row.ready~=false) then return end
    end
    -- Confirm the entire affected set in one view, not across partial frames.
    if next(state.itemPending) then state.itemPending={} end
    local x={sample=v,combat=true,boss=true,urgent=false,recovering=false,potion=true,rune=true,
        health=c.items.health,maxHealth=c.items.maxHealth}
    for _,id in ipairs({13444,12662,20520}) do
        local row=c.items[id]
        if row then
            x[id]={id=id,ready=row.ready,usable=row.usable,count=row.count,
                sample=v,confirmed=true,through=v.through}
        end
    end
    return ns.Recovery(state.session,v,x,now)
end

local function spell(read,t,o,f,id)
    if not id or f.spells[id] then return end
    local raw=call(read.spell,t,o,id)
    if field(raw,"id")~=id then return end
    local key=S.byID[id]
    local p={range=field(raw,"range"),cast=num(field(raw,"cast")),cost=num(field(raw,"cost")),
        usable=field(raw,"usable")==true and field(raw,"oom")~=true and field(raw,"kind")==0,
        interrupts=key=="earth",observed=field(raw,"ready")}
    f.spells[id]=p
end
local active={"bolt","storm","flame","earth","water","lightning","tide","riptide","rage","mastery"}
function A.refreshTalents(state)
    if state.book then state.book.role="unknown" end
    state.checkedRevision=nil
end
function A.collect(state,t,cfg,read)
    local o=read.base(t,0)
    local c={t=t,book=state.book,observation=o}
    state.latest=c
    if type(read.points)=="function" then state.points=read.points end
    if not state.book or state.config~=t.config or t.revision<state.revision then return o,c end
    local opt=S.options(cfg)
    local book=state.book
    if book.role=="unknown" and type(read.points)=="function" then
        -- The host debounces acquisition; no new page can pass the guard above.
        book.role=S.leader(call(read.points,groups),state.scanPage)
    end
    local f={ticket=book.ticket,spells={},alive=o.alive==true,combat=call(UnitAffectingCombat,"player"),
        resting=call(IsResting),moving=call(read.moving),target=t.target}
    c.frame=f
    if type(GetShapeshiftForm)=="function" then
        f.humanoid=call(GetShapeshiftForm)==0
    else
        f.humanoid=aura(read,"player",2645,"HELPFUL")==false
    end
    local grouped,raid=call(IsInGroup),call(IsInRaid)
    local mob,ally,member
    local role=S.role(book,opt.strategy)
    if grouped==true and type(raid)=="boolean" and f.combat==true and book.known.earth
        and o.calibrated==true and o.power and f.humanoid
        and opt.main and not opt.reserve and (role=="enh" or (role=="ele" and f.moving==true)) then
        mob,ally,member=groupThreat(raid)
    end
    for _,key in ipairs(active) do spell(read,t,o,f,book.known[key]) end
    if opt.lowRank and opt.interrupt then
        for _,id in ipairs(S.ranks.earth) do
            if book.learned[id]==nil then break end
            if book.learned[id] then spell(read,t,o,f,id);break end
        end
    end
    f.shield=shield(state,read)
    f.foe=enemy(t,read,f)
    local up,count=aura(read,"player",408505,"HELPFUL")
    if up==true then f.maelstrom=true;f.stacks=count end
    local bolt=f.spells[book.known.bolt]
    if o.casting==true and bolt and bolt.cast and bolt.cast>0 then
        -- Temporary discounts or instant effects may disappear with this cast.
        f.plainBolt=up==false and aura(read,"player",16246,"HELPFUL")==false
            and aura(read,"player",16188,"HELPFUL")==false
    end
    if bolt and bolt.cast==0 and count==5 and up==true and S.role(book,opt.strategy)=="enh"
        and aura(read,"player",16188,"HELPFUL")==false then bolt.instantAllowed=true end
    if f.combat==true then
        f.recovering=recovering(state,t)
        if opt.items and f.recovering==false then c.items=items(state,t) end
    end
    -- Do not clear a same-page book on ordinary SPELLS_CHANGED. Recheck
    -- the involved families once per changed revision until the next scan.
    if t.revision~=state.revision then
        if state.checkedRevision~=t.revision or state.checkedBook~=book then
            local dirty={}
            for _,key in ipairs(active) do
                for _,id in ipairs(S.ranks[key]) do
                    if S.learned(id)~=book.learned[id] then dirty[key]=true;break end
                end
            end
            state.checkedRevision,state.checkedBook,state.dirty=t.revision,book,dirty
        end
        for id in pairs(f.spells) do
            if state.dirty[S.byID[id]] then f.spells[id]=nil end
        end
        -- Later notifications may briefly read the old unlearned rank set.
        -- Only a new committed book may release this reservation.
        if state.dirty.earth then state.pendingEarthTicket=book.ticket end
        f.earthPending=state.pendingEarthTicket==book.ticket
        if state.dirty.water or state.dirty.lightning then f.shield=nil end
        f.flamePending=state.dirty.flame==true
        if f.flamePending and f.foe then f.foe.flame=nil end
    end
    if f.foe and grouped==call(IsInGroup) and raid==call(IsInRaid) then
        f.foe.threatSafe=grouped==false and raid==false
        if mob and call(UnitAffectingCombat,"player")==true then
            local current,other,slot=groupThreat(raid)
            f.foe.groupThreat=mob==current and ally==other and member==slot
        end
    end
    return o,c
end

local function slot(cue)
    if not cue then return end
    local id=cue.id
    local kind=cue.kind
    return {id=id,kind=kind,label=labels[S.byID[id]],count=cue.count}
end
local function display(out,f)
    local slots={role=roles[out.role],main=slot(out.main),left=slot(out.flame),
        top1=slot(out.shield),top3=slot(out.mana),bottom1=slot(out.burst),bottom2=slot(out.team)}
    if slots.left then slots.left.id=f.foe.flameID end
    if slots.top1 and f.shield.id then slots.top1.id=f.shield.id end
    if out.stacks then slots.top2={id=408505,label="漩涡",kind="present",count=out.stacks.count} end
    if slots.bottom2 then slots.bottom2.label="预留" end
    if out.interrupt then
        local assigned=out.interrupt.kind=="assigned"
        slots.right={id=out.interrupt.id,kind=assigned and "action" or "opportunity",
            label=assigned and "打断" or "可断",rank=out.interrupt.rank}
    elseif out.main and out.main.opportunity then
        local rank=out.main.interruptRank
        slots.main.rank=out.main.rank
        if rank==out.main.rank then slots.main.label="地震可断"
        else slots.right={id=S.ranks.earth[rank],kind="opportunity",label="可断",rank=rank} end
    end
    return slots
end
local function valid(state,v,c)
    if not c or c~=state.latest or not c.frame or not v or not c.book or state.book~=c.book or not c.frame.alive then return false end
    local t=c.t
    return c.observation.alive==true and v.config==state.config and v.config==t.config and v.revision==t.revision
        and v.frame==t.frame and v.version==t.version and v.shape==t.shape and v.target==t.target
        and v.serial==t.serial and v.serial==state.seq
end
local function applyClocks(v,f)
    local first,conflict
    for id,p in pairs(f.spells) do
        local row=v.spells[id]
        if row then p.ready,p.seq=row.ready,row.through end
        local key=S.byID[id]
        if key=="earth" or key=="flame" then
            local ready=p.ready
            if ready==nil then ready=p.observed end
            if type(ready)=="boolean" then
                if first~=nil and first~=ready then conflict=true end
                first=ready
            end
        end
    end
    f.shockConflict=conflict
    if conflict then
        for id,p in pairs(f.spells) do
            if S.byID[id]=="earth" or S.byID[id]=="flame" then p.ready=nil end
        end
    end
end
function A.draw(state,v,c,cfg)
    local empty={role="待确认"}
    local box=state.water and state.water.box
    if box then pcall(box.SetAlpha,box,0) end
    if not valid(state,v,c) then return empty end
    state.latest=nil
    local f=c.frame
    c.frame=nil -- never reuse a frame or its previously applied clocks
    local now=num(call(GetTime))
    if not now or now<v.now or now-c.t.now>.5 or (state.session and not state.session:current(v,now)) then
        return empty
    end
    f.now,f.seq,f.gcdReady=now,v.through,v.gcdClear
    f.castOnly=v.castPreview~=nil
    f.idle=not f.castOnly and v.free==true and v.targetFresh==true and v.synced==true and f.humanoid
    if v.power and v.power.kind==0 then f.mana,f.maxMana=v.power.value,v.power.limit end
    if not f.castOnly and v.limited and f.combat and f.humanoid and v.serial==state.seq then
        f.limited=v.limited
        f.seq=v.serial
        for id,p in pairs(f.spells) do
            if f.limited[id] then p.ready=true;p.seq=v.serial end
        end
    end
    f.view=v
    local budget=v.power or (c.observation.paidSample and c.observation.power)
    if not f.castOnly and v.forecast and next(v.forecast) and not f.limited and f.humanoid and budget and budget.kind==0
        and (v.synced or c.observation.paidSample) then f.adviceMana=budget.value end
    if not v.targetFresh and not f.limited and not f.adviceMana and not f.castOnly then f.foe=nil end
    if f.foe and f.foe.castLeft then f.foe.castLeft=f.foe.castLeft-(now-c.t.now) end
    applyClocks(v,f)
    local opt=S.options(cfg)
    local book=state.book
    local direction=S.role(book,opt.strategy)
    local noStorm=not book.known.storm and not book.unknown.storm
        and not (state.checkedBook==book and state.checkedRevision==v.revision
            and state.dirty and state.dirty.storm)
    local reserved=S.reservesShock(book,opt,f)
    -- Keep the existing opt-out for an unresolved role. Only the automatic
    -- Enhancement filler borrows the effective reservation here.
    local blockFallback=reserved or (direction=="unknown" and opt.reserve)
    local leveling=direction=="enh" and noStorm and f.foe and f.foe.ordinary and not f.maelstrom
    local fallback=ns.CueCore.basic(opt.strategy=="auto",direction=="unknown" or leveling,
        f.foe~=nil,f.humanoid,blockFallback or not opt.main or not (f.combat or (f.combat==false
            and cfg.combatOnly==false and call(IsMounted)==false and call(UnitOnTaxi,"player")==false)),book,"bolt")
    c.role,c.modeSource=ns.CueCore.mode(opt.strategy,nil,direction,fallback)
    -- Borrow only the last damage candidate. Keep Enhancement's shield,
    -- utility, shock priorities and reservation intact.
    f.basicOnly=c.modeSource=="fallback"
    local bolt=f.spells[book.known.bolt]
    f.levelBolt=fallback and c.role=="enh" and bolt and bolt.cast and bolt.cast>0 and f.moving==false
    if f.castOnly and c.observation.casting==true and c.observation.controlled==false
        and c.observation.channeling==false and not reserved then
        f.adviceMana=S.boltBudget(book,opt,direction,f,now-c.t.now)
    end
    local out=S.decide(state,f,opt)
    c.support=out.role=="resto"
    -- Forecast can retain the target through a payment fence; do not
    -- promote that into a new target-status observation.
    if not v.targetFresh and not f.limited then out.flame=nil end
    local slots=display(out,f)
    if slots.top1 and slots.top1.kind=="native" then
        if not box or not pcall(box.SetAlpha,box,1) then slots.top1=nil end
    end
    local urgent=out.interrupt and out.interrupt.kind=="assigned"
    if opt.items and not slots.top3 and not urgent and f.idle and f.combat and f.recovering==false then
        local pick=personalItem(state,v,c,now)
        if pick then slots.top3={id=pick.id,label=pick.kind=="potion" and "大蓝" or "符文",kind="action"} end
    end
    ns.Forecast.present(slots,out.preview)
    c.usedLevelBolt=f.levelBolt and slots.main and slots.main.id==book.known.bolt
    if not slots.main and direction=="enh" and opt.strategy=="auto" then
        if reserved then c.modeReason="reserve"
        elseif not f.foe then c.modeReason="target"
        elseif book.unknown.storm or (not book.known.storm and not noStorm) then c.modeReason="book"
        elseif noStorm and not f.foe.ordinary then c.modeReason="targetType"
        elseif noStorm and f.moving~=false then c.modeReason="movement"
        else c.modeReason="noAction" end
    end
    return slots
end
end)
