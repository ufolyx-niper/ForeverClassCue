-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("DRUID","Live",function(_,ns)
local D,call,num=ns.Druid,ns.ReadAPI.Call,ns.ReadAPI.Num
local A={}
local groups={11328,11347,11340}
local roles={cat="猫输出",bear="熊坦克",balance="平衡",resto="恢复",basic="基础输出"}
local forms={human={1126,"人形"},moonkin={24858,"枭兽"},cat={768,"猎豹"},
    bear={5487,"熊形态"},dire={9634,"巨熊"},travel={783,"旅行"},aquatic={1066,"水栖"}}
local labels={Claw="爪击",Rake="扫击",Rip="撕扯",FerociousBite="撕咬",Lacerate="割伤",
    PrimalBite="原始撕咬",Barkskin="树皮术",Wrath="愤怒",Starfire="星火术",Moonfire="月火术",
    InsectSwarm="虫群",Regrowth="愈合",HealingTouch="治疗之触",Rejuvenation="回春术",
    Swiftmend="迅捷治愈",Innervate="激活",Rebirth="复生",ShiftingPower="变形之力",
    WildGrowth="野性成长",Hurricane="飓风",FrenziedRegeneration="狂暴回复"}
local mobile={Claw=true,Rake=true,Rip=true,FerociousBite=true,Lacerate=true,PrimalBite=true,
    Barkskin=true,Moonfire=true,InsectSwarm=true,Rejuvenation=true,Swiftmend=true,Innervate=true}
local slots={main="main",maintain="left",conditional="right",innervate="bottom1"}
-- Keep the frozen monitor keys. In caster form the second bleed slot tracks Swarm.
local secondary={Rake=true,InsectSwarm=true}
local function actionSlot(action)
    if action.key=="FerociousBite" then return "main" end
    if action.slot=="maintain" and secondary[action.key] then return "rake" end
    return slots[action.slot]
end
local function icon(id,label,kind,count)
    return {id=id,label=label,kind=kind,count=count}
end
A.options={
    {key="strategy",label="职业策略",default="auto",choices={{"auto","自动"},{"cat","猫输出"},
        {"bear","熊坦克"},{"balance","平衡"},{"resto","恢复"}}},
    {key="maintain",label="敌方持续效果",default="boss",choices={{"boss","仅首领"},{"all","所有敌人"},{"off","不维持"}}},
    {key="energy",label="保留能量",default=0,min=0,max=100,step=5},
    {key="rage",label="保留怒气",default=0,min=0,max=100,step=5},
    {key="mana",label="保留法力（%）",default=0,min=0,max=100,step=5},
    {key="hold",label="暂停常规动作",default=false},
    {key="reserveInnervate",label="为团队保留激活",default=true},
    {key="showInnervate",label="自用激活提醒",default=false},
    {key="lowMana",label="自用激活提醒阈值（%）",default=30,min=1,max=100},
    {key="status",label="显示职业状态",default=true},
}
A.preview={role="猫输出",top1=icon(768,"猎豹","present"),top2=icon(5221,"能量","present",65),
    top3=icon(9005,"连击点","present",3),main=icon(9850,"爪击","action"),
    left=icon(9896,"撕扯","present"),rake=icon(9904,"扫击","present"),bottom1=icon(29166,"激活","ready"),
    bottom2=icon(22812,"树皮术","cooldown"),bottom3=icon(20748,"复生","ready"),
    bottom4=icon(1322605,"变形之力","cooldown")}

local function options(cfg)
    if type(cfg)~="table" then return end
    local values={}
    for _,opt in ipairs(A.options) do
        local value=cfg[opt.key]
        if value==nil then value=opt.default end
        if opt.choices then
            local valid=false
            for _,choice in ipairs(opt.choices) do if value==choice[1] then valid=true end end
            if not valid then return end
        elseif opt.min then
            if not D.natural(value) or value<opt.min or value>opt.max then return end
        elseif type(value)~="boolean" then return end
        values[opt.key]=value
    end
    values.role=values.strategy
    return values
end
local function sameOptions(old,cfg)
    local current=options(cfg)
    if not current or not old then return false end
    for _,opt in ipairs(A.options) do if old[opt.key]~=current[opt.key] then return false end end
    return true
end

-- A manual cast invalidates a matching request. It is not evidence of its
-- target or of healing, even if the player's selection has not changed.
local matching={guard={Barkskin=true},hot={Rejuvenation=true},
    heal={Swiftmend=true,Regrowth=true,HealingTouch=true}}
function A.create()
    local actor=D.new()
    actor.requireDruid=true
    local state={actor=actor}
    local function accept(e)
        if e.kind~="success" then return false end
        if not actor:event{owner="player",kind=e.kind,id=e.id,ticket=e.request,serial=e.serial} then return false end
        state.pending,state.last=nil,nil
        if state.task and matching[state.task.cmd][D.byID[e.id]] then state.task=nil end
        if e.id==29166 then state.settle=e.now+0.8 end
        return true
    end
    return state,{class="DRUID",combo=D.combo,castFill={Wrath=true,Starfire=true},forecast=true,observeDuration=true,perSpell=true,allowedPower={[0]=true,[3]=true},ranks=D.ranks,timers=D.timers,recovery={[29166]=true},accept=accept}
end

local function points(reader)
    local p=call(reader,groups)
    if type(p)~="table" or p.committed~=true then return end
    local a,b,c=p[groups[1]],p[groups[2]],p[groups[3]]
    if D.natural(a) and D.natural(b) and D.natural(c) and a+b+c<=51 then
        return {balance=a,feral=b,resto=c}
    end
end
local function scan(state,config,revision)
    local learned={}
    local function known(id)
        local value=ns.ReadAPI.Learned(id)
        if type(value)=="boolean" then learned[id]=value;return value end
    end
    local book=D.book(config,revision,known)
    -- Check lower ranks as well: a player can queue a downrank manually.
    for _,id in ipairs(D.ranks.Maul) do if learned[id]==nil then known(id) end end
    if not state.book or state.book.config~=config then state.task=nil end
    state.book,state.learned=book,learned
    state.last,state.pending=nil,nil
    state.points=points(state.reader)
    state.needPoints=not state.points
    state.retries=0;state.retryAt=0
    return next(book.known)~=nil and not next(book.unknown)
end
function A.scan(state,config,revision,read)
    if read then state.reader=read.points end
    if not D.natural(config) or not D.natural(revision) or (state.book and
        (config<state.book.config or (config==state.book.config and revision<state.book.revision))) then return false end
    local complete=scan(state,config,revision)
    local r=D.read(0,0,0)
    return complete and r.form~=nil
end

local function identity()
    local guid=call(UnitGUID,"target")
    if type(guid)=="string" and guid~="" then return guid end
end
local function relation()
    local exists=call(UnitExists,"target")
    if exists==false then return "none" end
    if exists~=true or call(UnitIsDeadOrGhost,"target")~=false then return "none" end
    local enemy=call(UnitCanAttack,"player","target")
    if enemy==true then return "enemy" end
    if enemy==false and call(UnitCanAssist,"player","target")==true then return "ally" end
    return "none"
end
local function maintain(mode)
    if mode=="all" then return true end
    if mode=="off" then return false end
    local unknown=false
    for i=1,5 do
        local unit="boss"..i
        local exists=call(UnitExists,unit)
        if exists==true then
            local same=call(UnitIsUnit,"target",unit)
            if same==true then return true end
            if same~=false then unknown=true end
        elseif exists~=false then unknown=true end
    end
    if not unknown then return false end
end
local function aura(read,key,filter)
    local missing=true
    for _,id in ipairs(D.ranks[key]) do
        local yes,n,remaining=read.aura("target",id,filter)
        if yes==true then return true,id,D.natural(n) and n or nil,ns.ReadAPI.Num(ns.Clean(remaining)) end
        if yes~=false then missing=false end
    end
    if missing then return false end
end
local function rageClear(state)
    local current=C_Spell and C_Spell.IsCurrentSpell or IsCurrentSpell
    for _,id in ipairs(D.ranks.Maul) do
        local known=state.learned[id]
        if known==nil or (known and call(current,id)~=false) then return false end
    end
    return true
end
local function bear(form) return form=="bear" or form=="dire" end
local function activeTask(state,c,t)
    local a=state.task
    if not a then return end
    if a.target==t.target and a.shape==t.shape and a.config==t.config and a.form==c.r.form
        and t.now>=a.start and t.now<a.expires and a.role==c.role and c.alive then
        if a.cmd=="guard" and bear(c.r.form) then return a end
        if c.unit.kind=="ally" and a.guid and a.guid==c.guid then return a end
    end
    state.task=nil
end

local function facts(state,c,t,o,read)
    local r,u,d,b=c.r,c.unit,c.d,c.book
    local helpful,harmful="HELPFUL|PLAYER","HARMFUL|PLAYER"
    local function spell(key)
        local id=b.known[key]
        if not id or c.spells[id] then return end
        local raw=read.spell(t,o,id)
        if not raw or raw.id~=id then return end
        local range=raw.range
        if key=="Barkskin" then range=c.alive end
        if key=="Innervate" then range=c.selfCast==true end
        c.spells[id]={frame=t.frame,target=t.target,range=range,kind=raw.kind,cost=raw.cost,
            usable=raw.usable==true and raw.oom~=true,mobile=mobile[key]==true and raw.cast==0,
            observed=raw.ready,cast=raw.cast,affordable=raw.oom==false}
    end
    local function effect(key,filter)
        local yes,id,n,seconds=aura(read,key,filter)
        local slot=secondary[key] and "rake" or "effect"
        if yes and not c[slot] then
            c[slot]=icon(id,labels[key],"present",n)
            c[slot].seconds=seconds
        end
        return yes,n,seconds
    end
    if r.form=="cat" then
        c.focus="ShiftingPower"
        if u.kind=="enemy" and c.role=="cat" then
            u.stealth=call(IsStealthed)
            u.maintain=maintain(c.cfg.maintain)
            u.rip=effect("Rip",harmful)
            u.rake=effect("Rake",harmful)
            spell("Claw");spell("Rake");spell("Rip");spell("FerociousBite")
        end
    elseif bear(r.form) then
        c.focus="FrenziedRegeneration"
        if d.guard then spell("Barkskin") end
        if c.role=="bear" and u.kind=="enemy" then
            c.rageSettled=rageClear(state)
            if c.rageSettled then d.maulDue=0 end
            local present,stacks,seconds=effect("Lacerate",harmful)
            if present==true and stacks==5 then u.fullBleedLeft=seconds end
            u.lacerateDue=present==false or (present==true and stacks and stacks>=1 and stacks<5)
            spell("Lacerate");spell("PrimalBite")
        end
    elseif r.form=="human" or r.form=="moonkin" then
        if c.role=="resto" and r.form=="human" then
            c.focus="WildGrowth"
            if u.kind=="ally" then
                u.rejuvenation=effect("Rejuvenation",helpful)
                u.regrowth=effect("Regrowth",helpful)
                spell("Swiftmend");spell("Rejuvenation");spell("Regrowth");spell("HealingTouch")
            end
        elseif (c.role=="balance" or c.role=="basic") and u.kind=="enemy" then
            c.focus="Hurricane"
            u.maintain=maintain(c.cfg.maintain)
            local moon,_,moonLeft=effect("Moonfire",harmful)
            local swarm,_,swarmLeft=effect("InsectSwarm",harmful)
            u.moonfire,u.moonLeft=moon,moonLeft
            u.swarm,u.swarmLeft=swarm,swarmLeft
            local eclipse,stacks,left=read.aura("player",408255,"HELPFUL")
            c.eclipse,c.stacks,c.eclipseLeft=eclipse,num(ns.Clean(stacks)),num(ns.Clean(left))
            c.clearcasting=read.aura("player",16870,"HELPFUL")
            spell("Wrath");spell("Moonfire");spell("InsectSwarm");spell("Starfire")
        end
        if u.kind=="ally" and call(UnitIsUnit,"target","player")==true
            and call(UnitAffectingCombat,"player")==true and not c.task
            and (not state.settle or t.now>=state.settle) then
            c.selfCast=true
            c.innervated=read.aura("player",29166,"HELPFUL")
            spell("Innervate")
        end
    end
    if c.cfg.status then
        spell("Rebirth");spell("Barkskin");spell("Innervate")
        if c.focus then spell(c.focus) end
    end
end

function A.refreshTalents(state)
    state.points=nil;state.task=nil;state.last=nil;state.needPoints=true;state.retryAt=0
end
function A.collect(state,t,cfg,read)
    state.reader=read.points
    if state.book and state.book.config==t.config and state.book.revision<t.revision then
        scan(state,t.config,t.revision)
    end
    local b=state.book
    if b and (b.config~=t.config or b.revision~=t.revision) then b=nil end
    if b and state.needPoints and t.now>=state.retryAt then
        state.points=points(read.points)
        state.retries=state.retries+1
        state.retryAt=t.now+1
        state.needPoints=not state.points
    end
    state.last,state.pending=nil,nil
    local r=D.read(t.frame,t.shape,t.target)
    local expected=D.power[r.form]
    local o=read.base(t,expected or 0)
    local opt=options(cfg)
    local u={frame=t.frame,target=t.target,through=t.serial,kind=relation()}
    local c={ticket=t,r=r,unit=u,cfg=opt,book=b,spells={},moving=read.moving(),
        alive=o.alive==true,freeControl=o.controlled==false,guid=identity()}
    if opt and b and c.alive and expected then
        c.points=state.points
        local formRoute=r.form=="cat" and "cat" or bear(r.form) and "bear" or nil
        local direction,source=D.strategy(c,opt)
        local owl=r.form=="moonkin"
        local zero=owl and direction=="basic"
        if zero then direction=nil end
        local fallback=ns.CueCore.basic(opt.strategy=="auto",not state.points or source=="tie" or zero,
            u.kind=="enemy",r.form=="human" or owl and r.kind==0,
            state.task~=nil or opt.hold or opt.mana>0,b,"Wrath")
        c.role,c.modeSource=ns.CueCore.mode(opt.strategy,formRoute,direction,fallback)
        local floor=opt.energy
        if expected==1 then floor=opt.rage
        elseif expected==0 and r.limit then floor=math.ceil(r.limit*opt.mana/100) end
        local task=activeTask(state,c,t)
        c.task=task
        c.d={frame=t.frame,target=t.target,config=t.config,shape=t.shape,revision=t.revision,
            through=t.serial,hold=opt.hold,heldComplete=true,held={Innervate=opt.reserveInnervate},
            floor=floor,guard=task~=nil and task.cmd=="guard"}
        if task and not c.d.guard then u.task=task.cmd=="heal" and "urgent" or "maintain" end
        facts(state,c,t,o,read)
    else
        state.task=nil
    end
    -- Compare independent reads; never repair a missing receipt from the ticket.
    local last=D.read(t.frame,t.shape,t.target)
    local p=o.power
    if last.form~=r.form then r.form=nil end
    c.manaObserved=r.observedKind==0 and last.observedKind==0
    if last.combo~=r.combo then r.combo=nil end
    if o.limited then
        local safe=opt and b and not opt.hold and not c.task and not state.task and r.form
            and r.observedKind==expected and last.observedKind==expected and u.kind=="enemy"
            and call(UnitAffectingCombat,"player")==true and not r.value and not last.value
        if safe and expected==3 and r.form=="cat" and c.role=="cat" and opt.energy==0
            and r.observedCombo and r.observedCombo==last.observedCombo and r.observedCombo<D.combo.max then
            c.limitedCombo=r.observedCombo
        elseif not (safe and expected==0 and opt.mana==0 and (c.role=="balance" or c.role=="basic")) then
            o.limited=false
        end
    end
    if expected==D.combo.power then
        -- A restricted energy read does not invalidate independently visible
        -- points. Keep the pre-spend comparison even while actions are gated.
        o.pointsRead={value=r.form=="cat" and r.observedCombo==last.observedCombo and r.observedCombo or nil}
    end
    if not expected or not r.form or not p or r.kind~=expected or p.kind~=expected or last.kind~=expected
        or p.value~=r.value or p.limit~=r.limit or last.value~=r.value or last.limit~=r.limit then
        o.calibrated=false
    end
    if relation()~=u.kind or identity()~=c.guid then
        o.unit=nil;state.task=nil;c.effect=nil;c.rake=nil
    elseif expected==0 and r.form and r.kind==0 and last.kind==0
        and r.value==last.value and r.limit==last.limit then
        c.stableMana=true
    end
    -- A freshly observed debit may support a grey/next preview during
    -- reconciliation, but it is not a resource receipt for an action.
    c.paidBudget=o.paidSample and r.form and expected and p and r.kind==expected and last.kind==expected
        and p.kind==expected and p.value==r.value and p.limit==r.limit and last.value==r.value
        and last.limit==r.limit and p or nil
    state.pending=c
    return o,c
end

local function statuses(out,c,v,decision)
    local r=c.r
    local form=forms[r.form]
    if not form then return end
    out.top1=icon(form[1],form[2],"present")
    if not D.power[r.form] then return end
    if decision.power then
        if r.kind==3 then out.top2=icon(5221,"能量","present",decision.power)
        elseif r.kind==1 then out.top2=icon(5229,"怒气","present",decision.power)
        else out.top2=icon(16864,"法力%","present",math.floor(decision.power*100/decision.limit)) end
    end
    if decision.combo and v.targetFresh then out.top3=icon(9005,"连击点","present",decision.combo) end
    if not c.book then return end
    if v.targetFresh then
        out.left=out.left or c.effect
        out.rake=out.rake or c.rake
        -- The maintained aura may be a lower rank than the next cast.
        -- Keep generic action fields empty if Watch promotes it to main.
        local left,effect=out.left,c.effect
        if bear(r.form) and effect and D.byID[effect.id]=="Lacerate" and D.byID[left.id]=="Lacerate" then
            local stacks,seconds=effect.count,effect.seconds
            if D.natural(stacks) and stacks>=1 and stacks<=5 then left.lacerateStacks=stacks end
            if num(seconds) and seconds>0 then left.lacerateSeconds=seconds end
        end
    end
    local function timer(slot,key)
        local id=c.book.known[key]
        if not id or not c.spells[id] or out[slot] or (decision.action and decision.action.id==id) then return end
        local row=v.spells[id]
        local kind="native"
        if row and row.ready==true and c.spells[id].observed==true then kind="ready"
        elseif row and row.ready==false then kind="cooldown" end
        out[slot]=icon(id,labels[key],kind)
    end
    timer("bottom1","Innervate");timer("bottom2","Barkskin");timer("bottom3","Rebirth")
    if c.focus then timer("bottom4",c.focus) end
end

local reasons={role="当前形态无适用动作",form="当前形态",book="等待技能书",busy="施法占用",
    resource="等待资源",target="等待目标",sync="等待同步",guard="防护待确认",hold="暂停常规动作"}
local function fresh(v,t)
    return v and t and v.frame==t.frame and v.config==t.config and v.revision==t.revision
        and v.version==t.version and v.serial==t.serial and v.target==t.target and v.shape==t.shape
end
function A.draw(state,v,c,cfg)
    if not c or c~=state.pending then return {} end
    state.pending=nil
    local now=num(call(GetTime))
    local alive=c.alive and call(UnitIsDeadOrGhost,"player")==false
    if not fresh(v,c.ticket) or not sameOptions(c.cfg,cfg) or not now or now<v.now or now-v.now>0.5
        or not alive then
        if not alive then state.actor.form=nil end
        state.task,state.last=nil,nil
        return {}
    end
    local r=c.r
    local synced=v.synced and v.power and v.power.kind==r.kind
        and v.power.value==r.value and v.power.limit==r.limit
    local form=forms[r.form]
    local out={role=roles[c.role] or (form and form[2]) or "形态待确认"}
    local s={frame=v.frame,config=v.config,revision=v.revision,target=v.target,shape=v.shape,
        now=v.now,synced=synced,through=v.through,free=v.free and v.targetFresh,gcdClear=v.gcdClear,
        alive=c.alive,book=c.book,resource=r,unit=c.unit,spells=c.spells,druid=c.d,
        options=c.cfg,duty=c.role,points=c.points,moving=c.moving,eclipse=c.eclipse,
        rageSettled=c.rageSettled,single=true,selfCast=c.selfCast,innervated=c.innervated}
    s.view=v
    if v.castPreview~=nil then
        -- Only this frame's host proof can open the cast branch. Never
        -- fall through to a short request wait on an invalid proof.
        local p=v.castPreview
        s.free=false
        if type(p)=="table" and v.free==false and not v.limited and c.stableMana
            and not c.task and not state.task and c.unit.kind=="enemy"
            and p.value==r.value and p.limit==r.limit and D.natural(p.budget) and p.budget<=r.value
            and num(p.left) and p.left>0 and p.left==v.horizon and D.natural(p.id)
            and v.forecast and v.forecast[p.id] and v.forecast[p.id].kind=="wait" then
            s.advice,s.adviceOnly,s.through=true,true,v.serial
            s.castPreview=p
            s.eclipseLeft,s.eclipseStacks,s.clearcasting=c.eclipseLeft,c.stacks,c.clearcasting
        else
            s.unit=nil
        end
    elseif v.limited then
        s.limited=v.limited
        s.through=v.serial
        s.limitedCombo=c.limitedCombo
    elseif v.forecast and next(v.forecast) and not c.task and c.unit.kind=="enemy"
        and (synced or c.paidBudget) then
        s.advice=true
        if c.eclipse==true and v.gcdClear~=true then
            s.eclipse=num(v.horizon) and v.horizon>0 and c.eclipseLeft and c.eclipseLeft>v.horizon or false
        end
        if not synced then
            s.adviceOnly=true;s.through=v.serial;s.free=false
        end
    elseif not v.targetFresh then s.unit=nil end
    if c.selfCast and r.kind==0 and r.limit then s.lowMana=r.value*100<r.limit*c.cfg.lowMana end
    for id,a in pairs(s.spells) do
        local row=v.spells[id]
        if v.limited and v.limited[id] then
            a.through=v.serial
            a.ready=a.observed==true
        elseif row then
            a.through=row.through
            a.ready=row.ready==true and a.observed==true
        end
    end
    if c.task and (state.task~=c.task or now>=c.task.expires or not v.targetFresh) then
        state.task=nil;s.free=false
    end
    c.support=c.role=="resto" or c.unit.kind=="ally" and c.task~=nil and state.task==c.task
    local decision=state.actor:step(s)
    c.modeReason=decision.reason
    local action=decision.action
    if action then out[actionSlot(action)]=icon(action.id,labels[action.key],"action")
    elseif decision.reason=="form" and (r.form=="travel" or r.form=="aquatic") then
        out.reason=reasons.role
    else out.reason=reasons[decision.reason] end
    if c.cfg.status then statuses(out,c,v,decision) end
    ns.Supply.resource(state,v,cfg,out,c.cfg.status and c.freeControl and c.manaObserved
        and (r.form=="human" or r.form=="moonkin"))
    ns.Forecast.present(out,decision.preview)
    if v.targetFresh and c.book and r.form and synced then
        state.last={target=v.target,config=v.config,shape=v.shape,form=r.form,role=c.role,
            guid=c.guid,kind=c.unit.kind,now=v.now,cfg=c.cfg}
    end
    return out
end

function A.command(state,cmd,arg,cfg)
    if cmd~="druid" then return end
    if arg=="clear" then
        state.pending,state.task=nil,nil
        return "已撤销德鲁伊任务"
    end
    if not matching[arg] then return "德鲁伊任务可用 heal、hot、guard、clear" end
    local last=state.last
    local now=num(call(GetTime))
    state.task,state.pending=nil,nil
    if not last or not now or now<last.now or now-last.now>0.5 or not sameOptions(last.cfg,cfg)
        or call(UnitIsDeadOrGhost,"player")~=false then return "请等待状态确认" end
    if arg=="guard" then
        if not bear(last.form) then return "需要熊形态" end
    elseif last.role~="resto" or last.form~="human" or last.kind~="ally" or not last.guid
        or last.guid~=identity() or relation()~="ally" then return "需要恢复职责和已确认的友方目标" end
    state.task={cmd=arg,start=now,expires=now+5,config=last.config,target=last.target,
        shape=last.shape,form=last.form,role=last.role,guid=last.guid}
    return "已授权五秒"..({guard="防护",hot="回春",heal="急救"})[arg]
end
ns.ClassAdapter=A
end)
