-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Engine",function(...)
-- Reminder predicates that sit beside the main icon. The rotation itself is in Rotation.lua.
local _,ns=...
function ns.HawkCoverage(s,at)
    local count,earliest=0,nil
    for _,h in ipairs(s.hawks or {}) do
        if at and h.arrives<=at and h.expires>at then count=count+1;earliest=math.min(earliest or h.expires,h.expires) end
    end
    return count==2,earliest,count -- diagnostics only, never cadence eligibility
end
function ns.BurstReady(s)
    local ready={}
    if s.scanBlocked or not s.cooldowns or s.playerAlive~=true then return ready end
    for _,key in ipairs(ns.burstOrder) do
        local p=s.spells and s.spells[key]
        if s[ns.burstOption[key]]~=false and p and p.burstReady==true and (key~="wrath" or s.pet==true) then ready[key]=true end
    end
    return ready
end
-- Target coverage and the ability to cast are separate facts.
function ns.MarkCue(s)
    local p=s.spells and s.spells.mark
    if not p or not s.target or not s.playerAlive or s.markPending or s.scanBlocked then return end
    -- Both parties must be positively out of combat for a pre-pull cue.
    if s.inCombat==false and s.targetInCombat==false then
        if s.markOut==false then return end
    elseif not s.markInCombat then return end
    if s.markReminder=="priority" then
        local c=s.classification
        if c~="elite" and c~="rareelite" and c~="worldboss" and not s.bossTarget then return end
    elseif s.markReminder~="all" then return end
    -- This player's Mark is on another target and still running: one Mark per
    -- fight is enough unless the player asks otherwise (owner, 2026-12-15).
    if s.markElsewhere then return end
    -- nil: neither the debuff nor the target identity is readable. Say nothing.
    if s.mark==nil then return end
    if s.mark then
        local left=s.markRemaining
        if left and left>0 and left<=(s.markLead or 5) then return "soon",false end
        return
    end
    -- No personal record (including an expired one) cannot rule out another
    -- hunter's Mark. Only the native clip can suppress that estimated reminder.
    if s.markEstimated and not ns.markHolder then return end
    return "missing",p.burstReady==true and p.range==true and not s.markBackoff and not s.gcd and s.gcdKnown~=false and not s.casting
end
function ns.MarkReminderReady(s)
    local _,ready=ns.MarkCue(s)
    return ready==true
end

end)
