-- SPDX-License-Identifier: MIT
-- Each consumer owns a clock. A cycle processes at most one snapshot per
-- update; the eligibility and prioritisation of spells live in the policy.
local _,n=...
function n.ActionFrame(steps,clock)
    steps.prepare()
    local snapshot,context,options=steps.sample()
    -- A live adapter can deliberately skip an incomplete or superseded frame.
    if steps.allowSkip and not snapshot then return end
    local output=steps.choose(snapshot,context,options)
    if steps.allowSkip and not output then return end
    if clock and steps.deadline then
        local due=steps.deadline(snapshot,output)
        if due and due>snapshot.now then clock.due=due end
    elseif clock and output.grey and output.remaining and output.remaining>0 then
        clock.due=snapshot.now+output.remaining
    end
    steps.present(snapshot,output,context)
    if steps.observe then steps.observe(snapshot,output,context) end
end

function n.ActionCycle(steps)
    local elapsed,clock=0,{}
    return function(_,dt)
        if not steps.enabled() then clock.due=nil;return end
        elapsed=elapsed+dt
        local interval,urgent=steps.schedule()
        local due=clock.due and steps.now()>=clock.due
        if elapsed<interval and not urgent and not due then return end
        elapsed,clock.due=0,nil
        -- Consume before calling out. A skill-book change during collection
        -- can request another urgent update, including on the recovery path.
        steps.consume(due)
        if not pcall(n.ActionFrame,steps,clock) then steps.fault() end
    end
end

-- Presentation only. Remember a public spell key, never a painted state,
-- target identity or permission to act. One loss cannot extend its own TTL.
function n.RangeFeedback(memory,now,generation,serial,key,miss)
    if not now or not generation or not serial then
        memory.key=nil
        return false
    end
    if key then
        memory.key,memory.at,memory.generation,memory.serial=key,now,generation,serial
        memory.since=nil
    elseif miss and memory.key and generation==memory.generation and serial==memory.serial
        and now>=memory.at and now-memory.at<=.35 then
        memory.since=memory.since or now
        if now>=memory.since and now-memory.since<.30 then return true end
        memory.key=nil
    else
        memory.key=nil
    end
    return false
end

function n.DistancePulse()
    local since,generation,lastBad,pulseAt,sounded,combatSince
    return function(s,visible,enabled,audio,getHint)
        local now=s.now
        if not visible or not enabled or not now or not s.target or not s.playerAlive
            or s.scanBlocked or generation~=s.generation or (lastBad and now<lastBad) then
            since,lastBad,pulseAt,sounded,combatSince=nil,nil,nil,nil,nil
            generation=s.generation
        end
        if not visible or not enabled or not now then return end
        local hint=getHint(s)
        if not hint then since=nil;combatSince=nil;return end
        if not since and lastBad and now-lastBad>.4 then pulseAt=nil;sounded=nil end
        lastBad=now
        since=since or now
        if not s.inCombat then sounded=nil end
        if s.inCombat and audio then combatSince=combatSince or now else combatSince=nil end
        if now-since<.15 then return end
        pulseAt=pulseAt or now
        local play=false
        if combatSince and not sounded and now-combatSince>=1 then
            sounded=true
            play=true
        end
        local age=now-pulseAt
        return hint,age<.16 or (age>=.32 and age<.48),play
    end
end
