-- SPDX-License-Identifier: MIT
local _,ns=...

-- Class-neutral helpers. Inputs have already been checked by the game adapter.
-- The caller supplies ranks in order and returns true, false or nil (unknown).
local C={}
ns.CueCore=C

-- Inputs are validated by the class adapter. A route only selects the
-- existing policy. It never supplies an action, a target or a task.
function C.mode(strategy,formRoute,direction,fallback)
    if strategy and strategy~="auto" then return strategy,"manual" end
    if formRoute then return formRoute,"form" end
    if direction and direction~="unknown" then
        return direction,direction=="basic" and "basic" or "talent"
    end
    if fallback==true then return "basic","fallback" end
    return nil,"unknown"
end
-- Fallback is an eligibility filter, never a speculative role or an
-- executable action. All remaining gates still run in the class policy.
function C.basic(auto,unresolved,enemy,form,blocked,book,key)
    return auto==true and unresolved==true and enemy==true and form==true
        and blocked==false and book and book.known and book.known[key]~=nil
        and not (book.unknown and book.unknown[key])
end
function C.confirmed(ranks,read)
    local known,ids,unknown={},{},{}
    for key,list in pairs(ranks) do
        for i=#list,1,-1 do
            local id=list[i]
            local yes=read(id)
            if yes==true then known[key]=id;ids[id]=key;break end
            if yes~=false then unknown[key]=true;break end
        end
    end
    return known,ids,unknown
end

-- A bounded, memory-only pre-pull buffer. The adapter supplies public, already
-- de-duplicated action keys, never a unit name, GUID or combat log payload.
function C.buffer(window,capacity)
    local held={}
    local function purge(now)
        while held[1] and (now<held[1].at or now-held[1].at>window) do table.remove(held,1) end
    end
    return {
        push=function(now,kind,key)
            purge(now)
            if #held>=capacity then table.remove(held,1) end
            held[#held+1]={at=now,kind=kind,key=key}
        end,
        drain=function(now)
            purge(now)
            local ready=held
            held={}
            return ready
        end,
        clear=function() held={} end
    }
end

-- This is an intent, not proof that pixels reached the player.
function C.displayReason(enabled,preview,blocked,eligible,requested,reason)
    if preview then return "preview" end
    if not enabled then return "disabled" end
    if blocked then return "unconfirmed" end
    if not eligible then return "condition" end
    if requested then return "requested" end
    return reason or "empty"
end

-- Keep positive ranks across a partial retry, but never across a page change.
function C.retryRanks(ranks,read,prior,missing)
    if not prior or not next(prior) then return C.confirmed(ranks,read) end
    local retry={}
    for key in pairs(missing) do retry[key]=ranks[key] end
    local known,ids,unknown=C.confirmed(retry,read)
    for key,id in pairs(prior) do
        if not retry[key] then known[key]=id;ids[id]=key end
    end
    return known,ids,unknown
end

-- Stable lower bound for a range of target counts. Separate state per owner.
-- Restore neither target identity nor permission from a suspended count.
function C.targetWindow(levels,hold,confirm)
    local T={}
    local eps=.000001
    function T.New() return {effective=1,since={}} end
    function T.Category(count)
        for i=#levels,1,-1 do if count>=levels[i] then return levels[i] end end
        return 1
    end
    local function expire(t,now)
        if not t.last or now<t.last or now-t.last>hold+eps then
            t.effective,t.last,t.low=1,nil,nil
            t.since={}
        end
    end
    function T.Suspend(t,now)
        t.since={}
        expire(t,now)
        return t.effective
    end
    function T.Observe(t,now,count)
        expire(t,now)
        if t.last and now-t.last>2*confirm+.001 then t.since={} end
        t.last=now
        local n=T.Category(count)
        if n<t.effective then
            local low=t.low or {since=now,most=n}
            low.most=math.max(low.most,n)
            t.low=low
            if now-low.since>=confirm-eps then
                t.effective=low.most
                t.low=n<low.most and {since=now,most=n} or nil
            end
        else t.low=nil end
        for _,k in ipairs(levels) do
            if count<k then t.since[k]=nil
            else
                t.since[k]=t.since[k] or now
                if now-t.since[k]>=confirm-eps then t.effective=math.max(t.effective,k) end
            end
        end
        return t.effective
    end
    return T
end

-- A pair of public range probes may disagree. Never guess a direction.
function C.distance(ranged,melee,longShot,beyond,arc,auto)
    -- A single explicit failure still merits an alert if the other
    -- probe is unavailable. Never derive a direction from conflicting reads.
    if ranged~=false then
        if ranged~=nil or not ((arc and arc.range==false) or (auto and auto.range==false)) then return end
        if (arc and arc.range==true) or (auto and auto.range==true) then return "调距离" end
    end
    local far=longShot==true or beyond
    if melee==true then return far and "调距离" or "后退" end
    if longShot==true or (far and melee==false) then return "靠近" end
    return "调距离"
end
