-- SPDX-License-Identifier: GPL-2.0-only
-- A display clock. This module never grants a cast, changes a cooldown
-- receipt, or learns a shorter future cooldown from an early reset.
local _,n=...
local F={}
n.Forecast=F

function F.new(timers,observeDuration)
    local rows={}
    local clock={}
    function clock.reset() rows={} end
    function clock.start(source,receipt,mods)
        if not source then return end
        for _,member in ipairs(timers.family[source] or {}) do
            local length=timers.duration(source,member,mods)
            rows[member]=(length or observeDuration) and {at=receipt.now,serial=receipt.serial,seconds=length,
                source=source,kind="model"} or nil
        end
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

-- One ordered list per frame. Class policy owns eligibility, resource
-- reservations and the slot of an immediate action. A clock never pays for it.
local N=n.NextAction
function F.begin(owner,view,scope)
    local serial=view.serial
    local base=table.concat({view.config,view.revision,view.shape,view.target,serial,scope},"/")
    local memo=owner.selection
    if not memo or memo.base~=base or view.now<memo.at or view.now-memo.at>.65 or memo.frame+1~=view.frame then
        memo={}
    end
    owner.selection=memo
    memo.frame=view.frame;memo.at=view.now
    return {view=view,base=base,memo=memo,order={},facts={}}
end

function F.offer(q,id,direct)
    if not q or not id or q.winner or q.facts[id] then return end
    local proof=q.view.forecast and q.view.forecast[id]
    if not direct and (not proof or (proof.bridge and q.memo.lastPick~=id)) then return end
    if direct then
        -- Immediate actions win even when a side monitor is hidden.
        q.order={};q.facts={};q.winner=id
    end
    q.order[#q.order+1]=id
    local nextUp=not direct and proof.kind=="next"
    q.facts[id]={left=direct and 0 or nextUp and (proof.seconds or 0) or proof.seconds,
        estimated=not direct and not nextUp}
end

function F.choose(q)
    local v,m=q.view,q.memo
    local facts,order=q.facts,q.order
    local s={now=v.now,spells=facts,actionSerial=v.serial,gcdKnown=true,
        gcd=v.horizon~=nil,gcdRemaining=v.horizon}
    local held=m.hold and m.hold.key
    local row=held and v.forecast and v.forecast[held]
    if m.settling and not (row and row.settling) or held and facts[held] and
        ((m.hold.grey==true)~=facts[held].estimated or q.winner==held) then
        m.hold,m.pin,m.grey,m.last=nil,nil,nil,nil
    end
    -- New evidence can turn a provisional wait into the next GCD action.
    if m.hold and m.hold.grey then
        for _,id in ipairs(order) do
            if not facts[id].estimated then m.hold=nil;break end
        end
    end
    F.reselect(m,F.rank(order,facts,v.forecast))
    N.Begin(s,m,q.base,v.serial)
    local t,mask,start,duration=N.Horizon(s)
    local pick=N.Pick(s,m,order,facts,{},{},false,t,mask,start,duration,nil,
        function(id)return not facts[id] end)
    local id=pick and pick.key
    local proof=id and v.forecast and v.forecast[id]
    m.lastPick=id
    m.settling=proof and proof.settling==true
    if id and q.winner==id then return id end
    if proof then return nil,{id=id,kind=proof.kind,seconds=proof.seconds} end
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
