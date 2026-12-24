-- SPDX-License-Identifier: GPL-2.0-only
-- A display clock. This module never grants a cast, changes a cooldown
-- receipt, or learns a shorter future cooldown from an early reset.
local _,n=...
local F={}
n.Forecast=F

-- An approach is a display window, never a server queue or a cast grant.
-- Derive deadlines only from this frame's selected, verified rows.
F.approach=.2
function F.wakeAt(view,out,session,parallel,timers)
    local due
    local function consider(at)
        if at and at>view.now+.000001 and (not due or at<due) then due=at end
    end
    local function visit(slot)
        if not slot or (slot.kind~="wait" and slot.kind~="next") then return end
        local row=view.forecast and view.forecast[slot.id]
        if not row or row.kind~=slot.kind then return end
        consider(row.untilTime)
        if not row.pending and not row.bridge and row.seconds and row.seconds>0 then
            local at=view.now+row.seconds
            -- A frozen tiny remainder must not arm a new wake every frame.
            -- Keep the earlier deadline within this short continuous run.
            local key=slot.id
            local prev=timers[key]
            if prev and prev.serial==view.serial and prev.frame+1==view.frame and prev.target==view.target
                and prev.shape==view.shape and prev.revision==view.revision and prev.config==view.config
                and row.seconds<=F.approach+.1 and view.now>=prev.now then
                at=math.min(prev.at,at)
            end
            timers[key]={at=at,now=view.now,frame=view.frame,serial=view.serial,target=view.target,
                shape=view.shape,config=view.config,revision=view.revision}
            if session.cadence[session.byID[key]] then consider(at-F.approach) end
            consider(at)
        end
    end
    visit(out.main)
    if parallel then visit(out[parallel.key]);visit(out.conditional) end
    return due
end

function F.new(timers,observeDuration)
    local rows={}
    local clock={}
    function clock.reset() rows={} end
    function clock.start(source,receipt,mods)
        if not source then return end
        local own
        for _,member in ipairs(timers.family[source] or {}) do
            local length=timers.duration(source,member,mods)
            if member==source then own=length end
            rows[member]=(length or observeDuration) and {at=receipt.now,serial=receipt.serial,seconds=length,
                source=source,kind="model"} or nil
        end
        return own
    end
    function clock.sample(key,t,cd,ready)
        local r=rows[key]
        if r and (ready==true or t.now<(r.lastAt or r.at) or t.serial<r.serial) then
            rows[key]=nil;r=nil
        end
        if r then r.lastAt=t.now end
        if cd.remaining and cd.remaining>0 then
            if r then
                r.seconds=t.now-r.at+cd.remaining
                r.kind="last";r.seen=true
            end
            return cd.remaining,"read"
        end
        if not r then return end
        -- Only a personal cooldown with the same start can correct this
        -- cast. Reject merged GCDs, stale clocks and nonstandard rates.
        if cd.active==true and cd.start and math.abs(cd.start-r.at)<.4 and cd.rate==1
            and cd.duration and cd.duration>2 and cd.duration<=60 and r.kind~="last" then
            r.seconds=cd.start-r.at+cd.duration;r.kind="native"
        end
        -- An unknown base is never synthesized. Only this confirmed cast's
        -- readable personal duration or remaining time can start a countdown.
        if not r.seconds then return end
        local left=r.at+r.seconds-t.now
        -- Match NextAction's tolerance at the exact zero crossing.
        if math.abs(left)<=.000001 then left=0 end
        if left>0 then r.seen=true;return left,r.kind end
        -- A clock we observed running just ended. This is neither a
        -- remaining time nor proof of readiness. Never slide the deadline.
        if r.seen and left> -1.5 and cd.ready==nil and ready==nil then
            return nil,nil,true
        end
        rows[key]=nil
    end
    return clock
end

-- If one of several waits has no clock, do not automatically prefer a
-- just-spent, long predicted wait. Keep the untimed alternative visible.
function F.rank(order,facts,rows)
    if not rows then return end
    local unknown,timed=false,0
    local due,earlier,hint
    for _,k in ipairs(order) do
        local f=facts[k]
        if not f.estimated or (f.left and f.left<=1) then earlier=true
        elseif not f.left and rows[k] and rows[k].elapsed then due=due or k end
        if f.estimated and not f.left and rows[k] and rows[k].clearHint then hint=hint or k end
        if f.estimated and not f.left then unknown=true
        elseif f.estimated and f.left and f.left>0 then timed=timed+1 end
    end
    -- Unlike a wholly unknown third spell, this one had a real running
    -- clock. Keep it grey, without fabricating a zero or a countdown.
    due=due or hint
    if due and not earlier then
        for i=#order,2,-1 do order[i]=nil end
        order[1]=due
        return due
    end
    -- Pick compares remaining seconds, so moving a row to the end would
    -- not debounce it. Only filter the competing list, never the clocks.
    if #order>1 then
        local stable,unstable=false,false
        for _,id in ipairs(order) do
            local r=rows[id]
            local f=facts[id]
            if not r or r.kind~="wait" or r.pending or r.bridge or r.elapsed
                or (not f.estimated and not r.availableSoon)
                or (f.left and f.left>0 and f.left<=.25) then
                unstable=false
                break
            end
            if r.returning then unstable=true else stable=true end
        end
        if stable and unstable then
            for i=#order,1,-1 do
                if rows[order[i]].returning then
                    local removed=table.remove(order,i)
                    -- The selector's veto also checks the prior pin/hold.
                    facts[removed]=nil
                end
            end
            -- At least one stable row remains. Recompute the timed/unknown
            -- mix once for that subset, which has no returning rows.
            return F.rank(order,facts,rows)
        end
    end
    -- A third untimed spell cannot reverse an order already established
    -- by two comparable clocks.
    if not unknown then return end
    if timed>=2 then return end
    local delayed={}
    for i=#order,1,-1 do
        local k=order[i]
        local f,r=facts[k],rows[order[i]]
        if f.estimated and r and (r.recent or r.spent) and (not f.left or f.left>1) then
            f.left=nil
            delayed[#delayed+1]=table.remove(order,i)
        end
    end
    for i=#delayed,1,-1 do order[#order+1]=delayed[i] end
end


-- A newly selected or withdrawn expiry invalidates only this owner's
-- old wait. Both conditional and ordinary choices use the same transition.
function F.reselect(m,due)
    if m.due~=due then
        m.hold,m.pin,m.grey,m.last=nil,nil,nil,nil
        m.due=due
    end
end

-- Both candidates must already be independently usable. With a reliable
-- balance keep the joint-cost guard. A class may instead supply this frame's
-- restricted per-spell proofs: each can go FIRST, never promise both casts.
-- Missing, stale or malformed numbers are not proof of restricted power.
function F.parallel(main,side,compatible,balance,primaryCost,sideCost,preferSide,limited)
    if not main or not side then return main,side end
    local num=n.ReadAPI.Num
    local reason="conflict"
    if main~=side and compatible==true and num(primaryCost) and num(sideCost)
        and primaryCost>=0 and sideCost>=0 then
        reason="unknown"
        if num(balance) and balance>=0 then
            if balance>=primaryCost+sideCost then return main,side,"covered" end
            reason="short"
        elseif balance==nil and type(limited)=="table"
            and limited[main]==true and limited[side]==true then
            return main,side,"single"
        end
    end
    if preferSide==true then return nil,side,reason end
    return main,nil,reason
end

-- One ordered list per frame. Class policy owns eligibility, resource
-- reservations and the slot of an immediate action. A clock never pays for it.
local N=n.NextAction
function F.begin(owner,view,scope,independent)
    local serial=view.serial
    local previous=owner.selection
    if independent and previous and previous.serial and (previous.serial==serial or
        previous.serial+1==serial and independent[view.lastReceipt] and previous.lastPick~=view.lastReceipt) then
        serial=previous.scopeSerial
    end
    local base=table.concat({view.config,view.revision,view.shape,view.target,serial,scope},"/")
    local memo=owner.selection
    if not memo or memo.base~=base or view.now<memo.at or view.now-memo.at>.65 or memo.frame+1~=view.frame then
        memo={}
    end
    if independent then memo.serial,memo.scopeSerial=view.serial,serial end
    owner.selection=memo
    memo.frame=view.frame;memo.at=view.now
    return {view=view,base=base,memo=memo,order={},facts={},scope=scope,owner=owner,independent=independent}
end

-- One candidate from this view. Return true for a current action,
-- false + its proof for advice, nil for no evidence. No implicit resource
-- exemption: the caller declares the power type and any additional reserve.
local function payable(v,id,r,power,casting,reserve)
    local row=v.spells[id]
    if not casting and v.free and v.synced and v.targetFresh and v.gcdClear and row and row.ready
        and row.through==v.serial and v.power and v.power.kind==power
        and v.power.value>=r.cost+(reserve or 0) then return true end
    if not casting and v.limited and v.limited[id] and (not reserve or reserve==0) then return true end
end

-- A position hint is never a targeted action or a forecast. The caller
-- must provide independent evidence for the requested placement.
function F.position(v,r,power,position)
    if not (position=="self" or position=="ground" or position=="front")
        or not r or r.range==false or r.usable~=true or r.oom~=false
        or r.kind~=power or not r.cost or not r.cast or r.conditional~=false then return end
    if payable(v,r.id,r,power,false) then
        return {id=r.id,kind="opportunity",position=position,
            label=position=="ground" and "选点" or position=="front" and "正面" or "近身"}
    end
end

function F.candidate(q,id,r,power,casting,reserve)
    if not id or not r or r.id~=id or type(power)~="number" or r.range~=true or r.usable~=true or r.oom~=false
        or r.kind~=power or not r.cost or not r.cast then return end
    if reserve~=nil and (type(reserve)~="number" or not (reserve>=0)) then return end
    local v=q.view
    if payable(v,id,r,power,casting,reserve) then return true end
    local proof=v.forecast and v.forecast[id]
    if not proof then return end
    if v.castIntent then
        if not proof.intent then return end
    elseif v.castPreview then
        if v.castPreview.id~=id then return end
    elseif casting then return end
    return false,proof
end

-- A projected opening is bounded by the earliest possible recovery.
-- Unknown observations must not lengthen it. The owner controls queue reads.
function F.opening(row,now,queued,anchor,minimum)
    if not row or row.syncing or row.queued or row.unavailable or row.disproved or row.estimated
        or row.ownActive~=true or row.ownClear~=false or not row.remaining or row.remaining<=0 then return end
    if row.queued==nil and queued(row.id) then return end
    if not row.predicted then return row.remaining end
    if not anchor or anchor<0 or anchor>now or not minimum then return end
    return math.min(row.remaining,minimum-(now-anchor))
end

-- Opt-in routes for an observed proc. Default is display only. Even
-- urgent replacements need current action proof and explicit consent
-- from the class. A trigger is never a payment or an off-GCD exception.
function F.trigger(q,mode,active,r,power,casting,reserve)
    if not q or active~=true or not r or (mode~="next" and mode~="urgent") then return false end
    if F.candidate(q,r.id,r,power,casting,reserve)~=true then return false end
    if mode=="urgent" then
        q.order,q.facts,q.winner={},{},nil
        N.release(q.memo,"urgent")
        q.view.selectionReason="urgent"
    end
    F.offer(q,r.id,true)
    return q.winner==r.id
end

function F.offer(q,id,direct,soon)
    if not q or not id or q.winner or q.facts[id] then return end
    local proof=q.view.forecast and q.view.forecast[id]
    if not direct and (not proof or (proof.bridge and q.memo.lastPick~=id)) then return end
    if direct then
        -- Immediate actions win even when a side monitor is hidden.
        q.order={};q.facts={};q.winner=id
    end
    q.order[#q.order+1]=id
    -- Intents compete at the upcoming input window, but the result is
    -- always painted with its original wait proof, never as actionable.
    local nextUp=not direct and (proof.kind=="next" or proof.intent or soon)
    q.facts[id]={left=direct and 0 or nextUp and (proof.seconds or 0) or proof.seconds,
        estimated=not direct and not nextUp}
end

-- Only a newly qualified intent may compete with a continuing intent.
-- Never store a permission, forecast, texture, spell row or resource value.
local function stable(q,id,advice)
    local owner=q.owner
    if not owner then return id,advice end
    local v,old=q.view,owner.intentChoice
    local rows=v.forecast
    local row=advice and rows and rows[advice.id]
    owner.intentChoice=nil
    if id or not row or not row.intent or row.kind~="wait" then return id,advice end
    local prev=old and rows[old.id]
    local keep=prev and prev.kind=="wait" and prev.intent and q.facts[old.id]
        and old.target==v.target and old.shape==v.shape and old.config==v.config
        and old.revision==v.revision and old.scope==q.scope and old.frame+1==v.frame
        and v.now>=old.at and v.now-old.at<=.45
        and (v.serial==old.serial or (v.serial==old.serial+1 and v.lastReceipt==old.id))
    local since
    if keep and old.id~=advice.id then
        since=old.since or v.now
        if v.now-since<.2 then
            advice={id=old.id,kind=prev.kind,seconds=prev.seconds}
            v.selectionReason="steady"
            q.memo.lastPick=old.id
        else since=nil end
    end
    owner.intentChoice={id=advice.id,target=v.target,shape=v.shape,config=v.config,
        revision=v.revision,scope=q.scope,frame=v.frame,serial=v.serial,at=v.now,since=since}
    return nil,advice
end


function F.reset(owner)
    owner.selection,owner.intentChoice=nil,nil
end

-- The caller supplies eligibility and priorities. Memory is per branch;
-- the same settlement and veto rules apply to conditional display paths.
function F.select(q)
    local v,m=q.view,q.memo
    local facts,order=q.facts,q.order
    local s={now=v.now,spells=facts,actionSerial=v.serial,gcdKnown=true,
        gcd=v.horizon~=nil,gcdRemaining=v.horizon}
    local held=m.hold and m.hold.key
    local row=held and v.forecast and v.forecast[held]
    local first=held and order[1]~=held and v.forecast and v.forecast[order[1]]
    if first and first.intent or m.settling and not (row and row.settling) or held and facts[held] and
        ((m.hold.grey==true)~=facts[held].estimated or q.winner==held) then
        N.release(m,"refresh")
        v.selectionReason="refresh"
    end
    -- New evidence can turn a provisional wait into the next GCD action.
    if m.hold and m.hold.grey then
        for _,id in ipairs(order) do
            if not facts[id].estimated then m.hold=nil;break end
        end
    end
    F.reselect(m,F.rank(order,facts,v.forecast))
    -- A registered independent success may preserve an instant display
    -- choice, never the old facts, an in-flight cast or an expired hold.
    if q.independent and q.independent[v.lastReceipt] and m.base==q.base
        and m.act and v.serial==m.act+1 and not (m.pin and m.pin.castKey)
        and m.lastPick and facts[m.lastPick] and m.lastPick~=v.lastReceipt then
        m.act=v.serial
    end
    N.Begin(s,m,q.base,v.serial)
    local t,mask,start,duration=N.Horizon(s)
    local pick=N.Pick(s,m,order,facts,{},{},false,t,mask,start,duration,nil,
        function(id)return not facts[id] end)
    local id=pick and pick.key
    -- Report a real veto first, then the transition that caused the pick.
    -- Generic pick/hold/empty must not obscure an authoritative refresh.
    local reason=s.selectionReason
    if reason=="veto" or reason=="invalid" or reason=="departed" then v.selectionReason=reason
    else v.selectionReason=v.selectionReason or reason or m.reason end
    local proof=id and v.forecast and v.forecast[id]
    m.lastPick=id
    m.settling=proof and proof.settling==true
    return id,proof
end

function F.choose(q)
    local id,proof=F.select(q)
    if id and q.winner==id then return stable(q,id,nil) end
    local advice=proof and {id=id,kind=proof.kind,seconds=proof.seconds} or nil
    return stable(q,nil,advice)
end

-- Every slot competes with the preview, including a disabled maintenance
-- monitor whose action must be returned to the main icon by Watch.keepAction.
function F.present(out,advice)
    if not advice or out.main then return end
    for _,slot in pairs(out) do
        if type(slot)=="table" and slot.kind=="action" then return end
    end
    advice.label=advice.kind=="next" and "下个" or "等待"
    out.main=advice
end

-- The caller has already accepted and de-duplicated the player's cast.
-- Observe only the source here; the display clock updates all affected members.
function F.receipt(clock,watching,spec,session,event)
    if not clock or event.config~=session.config or event.shape~=session.shape then return end
    local k=session.byID[event.id]
    local mods=spec.modifiers and spec.modifiers(session.revision)
    local timer=k and session.timers.key(k,event.id)
    local length=clock.start(timer,event,mods)
    if timer and (spec.observeDuration or length) then
        watching[timer]={id=event.id,serial=event.serial,at=event.now,config=event.config,shape=event.shape,
            version=session.version,rev=session.revision,length=length and length<=60 and length or nil}
    end
end
