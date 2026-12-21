-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("SHAMAN","Policy",function(_,ns)
local S,R=ns.Shaman,ns.ReadAPI
local field,num=R.Field,R.Num
local function yes(t,k) return field(t,k)==true end
local function action(id)
    return {id=id,rank=S.rank[id],kind="action"}
end
local function status(ctx,id)
    if not id then return end
    local row=field(ctx.spells,id)
    if S.fresh(ctx.state,row,S.byID[id]) then
        local ready=field(row,"ready")
        if type(ready)=="boolean" then
            return {id=id,kind=ready and "ready" or "cooldown"}
        end
    end
    if yes(row,"native") then return {id=id,kind="native"} end
end

-- All costs and cast times belong to the selected rank. Availability
-- includes control, equipment, form and target eligibility. Instant casts
-- of normally cast-time spells also need permission to consume the proc.
local function can(ctx,id,enemy,forecast)
    if not id or (not forecast and not ctx.free) then return false end
    local p=field(ctx.spells,id)
    if not yes(p,"usable") then return false end
    if not forecast and (not yes(p,"ready") or not S.fresh(ctx.state,p,S.byID[id])) then return false end
    if enemy and (not ctx.foe or not yes(p,"range")) then return false end
    local cost,cast=num(field(p,"cost")),num(field(p,"cast"))
    if not cost or cost<0 or not cast or cast<0 then return false end
    if forecast then
        if not ctx.frame.adviceMana or cost>ctx.frame.adviceMana then return false end
    elseif ctx.limited then
        local key=S.byID[id]
        if not ctx.limited[id] or not enemy then return false end
        if key=="bolt" then
            if ctx.role=="enh" then
                if cast>0 then
                    if not yes(ctx.frame,"levelBolt") then return false end
                elseif ctx.stacks~=5 then return false end
            elseif (ctx.role~="basic" and ctx.role~="ele") or cast==0 then return false end
        elseif key~="storm" or ctx.role~="enh" or cast~=0 then return false end
    elseif not ctx.mana or cost>ctx.mana then return false end
    if cast>0 then return field(ctx.frame,"moving")==false end
    local key=S.byID[id]
    return (key~="bolt" and key~="chain") or yes(p,"instantAllowed")
end

local function shield(ctx,out)
    local opt,f=ctx.opt,ctx.frame
    if opt.shield=="off" or (not ctx.combat and yes(f,"resting")) then return end
    local shield=field(f,"shield")
    local active=field(shield,"active")
    local known=ctx.book.known
    if active=="water" or active=="lightning" then
        if known[active] then
            out.shield={id=known[active],kind="present",count=S.integer(field(shield,"count"))}
        end
        return
    end
    if active~="none" then
        -- Native bindings are independent display requests. No read-back.
        if active=="native" and known.water and opt.shield~="lightning" then
            -- Missing must exclude other shields and respect the selected family.
            local waterPreferred=opt.shield=="water" or ctx.role~="enh"
                or (not known.lightning and not ctx.book.unknown.lightning)
            local present=yes(shield,"presentBinding")
            local missing=waterPreferred and not ctx.urgent and yes(shield,"missingBinding")
                and yes(shield,"exclusive")
            if present or missing then
                out.shield={id=known.water,kind="native",present=present,missing=missing}
            end
        end
        return
    end
    local key=opt.shield
    if key=="auto" then
        key=ctx.role=="enh" and "lightning" or "water"
        if not known[key] and not ctx.book.unknown[key] then
            key=key=="water" and "lightning" or "water"
        end
    end
    if not ctx.urgent and can(ctx,known[key]) then out.shield=action(known[key]) end
end

local function resources(ctx,out)
    if not ctx.combat then return end
    local f,opt=ctx.frame,ctx.opt
    local tide=ctx.book.known.tide
    local separate=opt.tide=="team" or yes(f,"nativeTideSlot")
    if separate and opt.tide~="off" then out.team=status(ctx,tide) end
    if ctx.limited or ctx.urgent or not ctx.free or field(f,"recovering")~=false then return end
    local max=num(field(f,"maxMana"))
    if not max or max<=0 or ctx.mana>=max then return end
    if not separate and opt.tide=="low" and ctx.mana*100<opt.limit*max and can(ctx,tide) then
        out.mana=action(tide)
    elseif opt.items then
        -- Item eligibility includes actual deficit, inventory and independent
        -- lockouts. Never apply the class spell threshold to consumables.
        for _,key in ipairs({"potion","rune"}) do
            local item=field(f,key)
            local id=S.integer(field(item,"id"))
            if id and id>0 and yes(item,"eligible") and S.fresh(ctx.state,item)
                and (key~="rune" or yes(item,"healthSafe")) then
                out.mana={item=key,id=id,kind="action"}
                return
            end
        end
    end
end

-- The stored preference survives unlearning. Only a fully excluded Earth
-- Shock family releases the shared timer; a pending scan is not absence.
function S.reservesShock(book,opt,f)
    return opt.reserve and (book.known.earth~=nil or book.unknown.earth==true or yes(f,"earthPending"))
end

local function interrupt(ctx)
    if not ctx.foe or not ctx.opt.interrupt or not yes(ctx.foe,"interruptible") then return end
    local left=num(field(ctx.foe,"castLeft"))
    local delay=num(field(ctx.frame,"delay"))
    local id=S.interruptID(ctx.book,ctx.opt.lowRank,ctx.spells)
    if left and delay and delay>=0 and left>delay and can(ctx,id,true)
        and field(field(ctx.spells,id),"cast")==0 then
        local cue=action(id)
        cue.kind=ctx.reserve and "assigned" or "opportunity"
        return cue
    end
end

-- The host proves one START and deducts the in-flight cost. A wait row
-- for that spell says nothing about higher priority spells without rows.
function S.boltBudget(book,opt,role,f,elapsed)
    local v,foe,id=f.view,f.foe,book.known.bolt
    if not opt.main or not id or (role~="ele" and role~="basic") or f.basicOnly
        or (opt.strategy=="auto" and book.role=="tie")
        or not f.humanoid or f.moving~=false or not f.plainBolt or f.shockConflict
        or not foe or foe.target~=f.target or foe.attackable~=true
        or v.free~=false or v.limited then return end
    local a=v.castPreview
    local proof=field(v.forecast,id)
    local left=num(field(a,"left"))
    if field(a,"id")~=id or field(proof,"kind")~="wait" or not left
        or left<=elapsed or v.horizon~=left then return end
    local bolt=f.spells[id]
    local budget,value,limit=num(field(a,"budget")),num(field(a,"value")),num(field(a,"limit"))
    if not bolt or not bolt.usable or bolt.range~=true or not bolt.cast or bolt.cast<=0
        or not bolt.cost or bolt.cost<=0 or not budget or not value or not limit
        or budget<bolt.cost or budget>=value or value>limit then return end

    if opt.flame then
        if book.unknown.flame or f.flamePending then return end
        if book.known.flame then
            if foe.flame=="present" then
                if not foe.flameLeft or foe.flameLeft<=left+bolt.cast then return end
            elseif foe.flame~="absent" or not foe.flameDeferred then return end
        end
    end
    -- Basic gives Earth Shock precedence. Never infer an opening from
    -- its missing forecast or assume a cooling shock will still be busy.
    if role=="basic" and (book.known.earth or book.unknown.earth or f.earthPending)
        and (not opt.flame or not book.known.flame or foe.coversShock) then return end
    return budget
end

-- Only damage candidates enter the selector. Utility and reservations
-- never receive authorization from a display forecast.
local function offer(ctx,id)
    if ctx.frame.castOnly and id~=ctx.book.known.bolt then return false end
    local now=can(ctx,id,true)
    local q=ctx.queue
    if q and id then
        local key=S.byID[id]
        local denied=ctx.frame.shockConflict and (key=="earth" or key=="flame")
        if not denied and (now or (q.view.forecast and q.view.forecast[id] and can(ctx,id,true,true))) then
            ns.Forecast.offer(q,id,now)
        end
    end
    return now
end

local function damage(ctx,out)
    local foe,opt,role=ctx.foe,ctx.opt,ctx.role
    if not foe then return end
    local known=ctx.book.known
    -- 'flame' is the player's own aura on this target generation.
    local flame=field(foe,"flame")
    local life=field(foe,"life")
    if opt.flame and known.flame and flame=="present" then
        out.flame={id=known.flame,kind="present"}
    end
    if not opt.main or ctx.urgent or not (ctx.free or ctx.frame.adviceMana) then return end
    local melee=field(foe,"melee")
    local group=not opt.single and yes(foe,"multiple") and yes(foe,"safe")
        and yes(ctx.frame,"areaBudget")
    if group and (role=="ele" or role=="enh") then
        if (role=="ele" or melee==false or yes(ctx.frame,"swingWindow")) and offer(ctx,known.chain) then
            return action(known.chain)
        end
        if yes(ctx.frame,"ownFire") and yes(foe,"novaCovered") and offer(ctx,known.nova) then
            return action(known.nova)
        end
    end
    if not ctx.reserve and opt.flame and life=="long" and flame=="absent" and offer(ctx,known.flame) then
        return action(known.flame)
    end
    if role=="enh" and melee==true and offer(ctx,known.storm) then return action(known.storm) end
    if role=="enh" and known.bolt and field(field(ctx.spells,known.bolt),"cast")==0 and offer(ctx,known.bolt) then
        local cue=action(known.bolt)
        cue.five=ctx.stacks==5
        return cue
    end
    if role=="ele" and offer(ctx,known.bolt) then return action(known.bolt) end
    local earthOK=not opt.flame or (not known.flame and not ctx.book.unknown.flame)
        or life=="short" or (flame=="present" and yes(foe,"coversShock"))
    if not ctx.reserve and earthOK and (yes(foe,"threatSafe") or ctx.groupEarth)
        and (role~="ele" or life=="short" or yes(ctx.frame,"moving"))
        and offer(ctx,known.earth) then return action(known.earth) end
    local filler=role=="enh" and (melee==false or yes(ctx.frame,"levelBolt"))
        and field(field(ctx.spells,known.bolt),"cast")~=0
    if (role=="basic" or filler) and offer(ctx,known.bolt) then return action(known.bolt) end
end

-- An empty primary slot can mean a restricted read, not a spare GCD.
-- For a melee bolt we can also rule out a confirmed hard cast.
local function ruledOut(ctx,key)
    local book=ctx.book
    if book.unknown[key] then return false end
    local id=book.known[key]
    if not id then return true end
    local p=field(ctx.spells,id)
    if not S.fresh(ctx.state,p,key) then return false end
    local ready=field(p,"ready")
    if ready==false then return true end
    local cast=num(field(p,"cast"))
    return key=="bolt" and ready==true and cast and cast>0
end

-- A conflicting member cannot prove that the next shock is unavailable.
-- This only vetoes the optional filler. It never marks a rank ready.
local function shockConflict(ctx)
    local seen
    for _,key in ipairs(S.cooldowns.family.earth) do
        for _,id in ipairs(S.ranks[key]) do
            if ctx.book.learned[id] then
                local ready=field(field(ctx.spells,id),"ready")
                if type(ready)=="boolean" then
                    if seen~=nil and seen~=ready then return true end
                    seen=ready
                end
            end
        end
    end
    return false
end

local function fits(ctx,w,id)
    if not can(ctx,id,true) then return false end
    local p=field(ctx.spells,id)
    local cost,cast=num(field(p,"cost")),num(field(p,"cast"))
    local floor,max=num(field(w,"floor")),num(field(ctx.frame,"maxMana"))
    if not cost or not cast or not floor or floor<0 or not max or max<=0 or ctx.mana>max
        or ctx.mana-cost<floor then return false end
    local gcd,margin,span=num(field(w,"gcd")),num(field(w,"margin")),num(field(w,"freeFor"))
    if not gcd or gcd<=0 or not margin or margin<=0 or not span then return false end
    local need=math.max(gcd,cast)+margin
    -- An opportunity has no assignment. Only explicit reservations constrain DPS.
    return need<span
end

-- Optional research input. No inferred time, mana, coverage or target count.
local function extra(ctx,out,w)
    local f,foe=ctx.frame,ctx.foe
    if not foe or not ctx.free or not ctx.combat or ctx.reserve or not ctx.opt.main or ctx.opt.single
        or out.mana or (out.shield and out.shield.kind=="action") or field(f,"recovering")~=false
        or field(w,"ticket")~=ctx.book.ticket or field(w,"seq")~=ctx.state.seq
        or field(w,"target")~=field(f,"target") or field(w,"now")~=field(f,"now")
        or not yes(w,"singleConfirmed") or field(foe,"multiple")~=false or not yes(foe,"safe")
        or not yes(w,"sustainable") then return end
    if ctx.opt.flame and field(foe,"flame")~="present" and not ruledOut(ctx,"flame") then return end
    local known=ctx.book.known
    if ctx.role=="enh" and not out.main and yes(foe,"melee") then
        if not yes(f,"ownFire") or not yes(foe,"novaCovered")
            or not ruledOut(ctx,"storm") or not ruledOut(ctx,"earth") or not ruledOut(ctx,"bolt")
            or shockConflict(ctx) then return end
        if field(f,"maelstrom")~=false and (not ctx.stacks or ctx.stacks>=5) then return end
        if field(field(ctx.spells,known.nova),"cast")==0 and fits(ctx,w,known.nova) then
            return action(known.nova)
        end
    elseif ctx.role=="ele" and out.main and out.main.id==known.bolt and field(f,"moving")==false
        and field(foe,"life")=="long" and field(w,"masteryActive")==false then
        local bolt=field(ctx.spells,known.bolt)
        local cast,cost=num(field(bolt,"cast")),num(field(bolt,"cost"))
        local chainCast=num(field(field(ctx.spells,known.chain),"cast"))
        if cast and cast>0 and cost and cost>0 and chainCast and chainCast>0 and fits(ctx,w,known.chain) then
            return action(known.chain)
        end
    end
end

local function decide(state,f,options,window)
    local book=state.book
    if not book or field(f,"ticket")~=book.ticket or not yes(f,"alive") then return {} end
    local opt=S.options(options)
    local role=f.basicOnly and "basic" or S.role(book,opt.strategy)
    local ctx={book=book,state=state,frame=f,opt=opt,role=role,spells=field(f,"spells"),combat=yes(f,"combat")}
    local out={role=role}
    local target=S.integer(field(f,"target"))
    local foe=field(f,"foe")
    if target and target>0 and field(foe,"target")==target and yes(foe,"attackable") then ctx.foe=foe end
    local now=num(field(f,"now"))
    ctx.mana=num(field(f,"mana"))
    ctx.free=now and ctx.mana and ctx.mana>=0 and S.fresh(state,f)
        and yes(f,"idle") and yes(f,"gcdReady") and not S.waiting(state,now)
    ctx.reserve=S.reservesShock(book,opt,f)
    -- Group evidence only extends ordinary Earth Shock. An interrupt, a
    -- per-spell affordability hint or an unsynced forecast cannot grant it.
    ctx.groupEarth=ctx.foe~=nil and yes(ctx.foe,"groupThreat") and ctx.combat and not ctx.reserve
        and (role=="enh" or (role=="ele" and yes(f,"moving")))
        and ctx.mana~=nil and yes(f.view,"synced") and yes(f.view,"targetFresh")
    if f.limited and not ctx.mana and now and ctx.foe and S.fresh(state,f)
        and not S.waiting(state,now) and not ctx.reserve then
        ctx.limited=f.limited
        ctx.free=true
    end
    out.interrupt=interrupt(ctx)
    ctx.urgent=ctx.reserve and out.interrupt~=nil
    shield(ctx,out)
    resources(ctx,out)
    if role=="enh" and yes(f,"maelstrom") then
        local stacks=S.integer(field(f,"stacks"))
        if stacks and stacks<=5 then
            ctx.stacks=stacks
            if opt.stacks and stacks>0 then out.stacks={kind="present",count=stacks} end
        elseif opt.stacks and yes(f,"nativeStacks") then out.stacks={kind="native"} end
    end
    if f.view and not window and role~="resto" and role~="unknown" then
        -- A newly missing DoT changes intent even during an active GCD.
        -- Re-evaluate on that transition, not on every change in seconds.
        local flameDue=ctx.foe and opt.flame and not ctx.reserve and field(ctx.foe,"life")=="long"
            and field(ctx.foe,"flame")=="absent"
        ctx.queue=ns.Forecast.begin(state,f.view,table.concat({role,book.ticket,
            tostring(ctx.reserve),tostring(ctx.groupEarth),tostring(f.castOnly==true),tostring(ctx.stacks),tostring(opt.flame),tostring(flameDue)},"/"))
    end
    if f.basicOnly then
        if opt.main and ctx.foe and not ctx.urgent and offer(ctx,book.known.bolt) then
            out.main=action(book.known.bolt)
        end
        if opt.main then out.burst=status(ctx,book.known.riptide) end
    elseif role=="resto" or role=="unknown" then
        if opt.main and ctx.combat then out.main=status(ctx,book.known.riptide) end
    else
        out.main=damage(ctx,out)
        if window then out.main=extra(ctx,out,window) or out.main end
        if out.main and out.interrupt and S.byID[out.main.id]=="earth" then
            out.main.opportunity=true
            out.main.interruptRank=out.interrupt.rank
            out.interrupt=nil
        end
        if opt.burst and ctx.combat then
            local key=role=="enh" and "rage" or (role=="ele" and "mastery")
            if key then out.burst=status(ctx,book.known[key]) end
        end
    end
    if ctx.queue then
        local id,preview=ns.Forecast.choose(ctx.queue)
        if not id or not out.main or id~=out.main.id then out.main=nil end
        if not out.main then out.preview=preview end
    end
    return out
end

function S.decide(state,f,options)
    return decide(state,f,options)
end

function S.trial(state,f,options,window)
    return decide(state,f,options,ns.Clean(window))
end
end)
