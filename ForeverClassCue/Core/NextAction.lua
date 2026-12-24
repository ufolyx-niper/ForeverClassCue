-- SPDX-License-Identifier: MIT
-- Pure next-action selector extracted from HunterCue. No APIs, priority
-- tables or knowledge of individual abilities. Each owner supplies a memo.
local _,ns=...
local N={}
ns.NextAction=N
local TOL,GREY_STICK,EPS=0.1,0.3,0.000001
N.sync=0.5
-- The time until the player can act again, and what to draw for it.
function N.Horizon(s)
    local T,mask,start,duration=0,nil,nil,nil
    if s.casting then
        if not s.castRemaining or not s.castStartedAt then return nil end
        T=s.castRemaining;mask="cast";start=s.castStartedAt;duration=s.now+s.castRemaining-s.castStartedAt
    end
    if s.gcd then
        local g=s.gcdRemaining
        if not g and s.lastActionAt then
            g=1.5-(s.now-s.lastActionAt)
            if g<=0 or g>1.5 then g=nil end
        end
        if (g or 0)>T or not mask then
            T=math.max(T,g or 0);mask="gcd";start=g and s.now or nil;duration=g
        end
    end
    return T,mask,start,duration
end

function N.release(m,reason)
    m.pin,m.hold,m.grey,m.last=nil,nil,nil,nil
    m.reason=reason
end
function N.Begin(s,m,base,act,blockedSince)
    local now=s.now or 0
    m.reason=nil
    if m.base~=base then
        if m.base~=nil then N.release(m,"scope") else m.pin,m.hold=nil,nil end
        m.base=base;blockedSince=nil
    end
    if m.act~=act then
        local pin=m.pin
        if pin and pin.castKey and not s.casting and s.actionSerial==pin.serial then
            -- The cast bar is gone and its success event has not arrived yet.
        elseif pin and pin.castKey and not s.casting and s.lastActionKey==pin.castKey and s.actionSerial==pin.serial+1 then pin.castKey=nil
        else m.pin=nil end
        m.act=act;m.hold=nil
    end
    if s.gcd or s.casting then m.busySince=m.busySince or now else m.busySince=nil end
    return blockedSince
end

-- facts: time to own cooldown, or an unknown duration. The priority list
-- and the last chance to reject a held candidate belong to the caller.
function N.Pick(s,m,order,facts,casting,synced,syncing,T,mask,maskStart,maskDuration,filler,veto)
    local now=s.now or 0
    s.selectionReason=nil
    -- Hard evidence invalidates a suggestion even during a cast. A
    -- policy-only change (e.g. pack size) takes effect on the first
    -- free sample. Unknown busy observations never authorize a press.
    local function invalid(k)
        local row=s.spells[k]
        if veto then
            if veto(k) then return "veto" end
        elseif not row or row.unavailable or row.range==false or row.oom==true then
            return "invalid"
        end
        if T<=0 and not s.casting and not s.gcd then
            for _,key in ipairs(order) do if key==k then return end end
            return "departed"
        end
    end
    local reason=m.hold and invalid(m.hold.key) or m.pin and invalid(m.pin.key)
        or m.grey and invalid(m.grey) or m.last and invalid(m.last.key)
    if reason then N.release(m,reason);s.selectionReason=reason end
    local function Colour(k,pinned)
        local f=facts[k]
        if not f or casting[k] or synced[k] or f.estimated or not f.left then return false end
        -- A pinned spell keeps the tolerance through the last instant of the wait.
        return f.left<=EPS or ((T>0 or pinned) and f.left<=T+TOL)
    end
    local function Output(k)
        local p=s.spells[k]
        local out={key=k,mask=mask,maskStart=maskStart,maskDuration=maskDuration}
        -- Free to act but the spell itself has a sliver left: its own sweep, or grey.
        if not mask and facts[k].left>EPS then
            out.mask="own";out.needMask=true;out.maskStart=now;out.maskDuration=facts[k].left;return out
        end
        if not mask and not (s.gcdKnown and not s.gcd) and p.combinedActive~=false then
            -- The shared clock is unreadable: colour only with a native mask.
            out.mask="spell";out.needMask=true
        end
        if mask=="gcd" and not maskDuration and not s.gcdDuration then out.mask="spell";out.needMask=true end
        return out
    end
    local function Pick()
        -- While the player cannot act (global cooldown or a cast), what is
        -- shown does not change. Once free to act, the shown spell gives way
        -- only to one earlier in the priority list.
        -- During the busy window, retain the preview after hard vetoes.
        local hold=m.hold
        if T>0 and hold and s.spells[hold.key] and (hold.grey or (m.pin and m.pin.key==hold.key)) then
            if not hold.grey then
                if mask or facts[hold.key] then return Output(hold.key) end
                return {key=hold.key,grey=true}
            end
            local f=facts[hold.key]
            return {key=hold.key,grey=true,remaining=f and f.left and f.left>EPS and f.left or nil}
        end
        local pin=m.pin
        local held=pin and Colour(pin.key,true)
        local first
        for _,k in ipairs(order) do
            if (held and k==pin.key) or Colour(k) then first=k;break end
        end
        if held then
            local listed=false
            for _,k in ipairs(order) do if k==pin.key then listed=true end end
            -- One redirect per action, and only to an earlier spell.
            if not first or not listed or first==pin.key or pin.redirected then return Output(pin.key) end
        end
        if first then
            if not m.reason then m.reason=held and "priority" or "pick" end
            m.pin={key=first,castKey=s.casting and s.castKey or nil,serial=s.actionSerial or 0,redirected=held or nil};m.grey=nil
            return Output(first)
        end
        m.pin=nil
        -- Nothing is ready by then: the soonest one, grey.
        local best,bestLeft,unknown
        for _,k in ipairs(order) do
            local f=facts[k]
            if f and not casting[k] then
                if f.left and f.left>EPS then
                    if not bestLeft or f.left<bestLeft-0.000001 then best=k;bestLeft=f.left end
                elseif not f.left and not unknown then unknown=k end
            end
        end
        if best then
            local old=m.grey and facts[m.grey]
            if old and m.grey~=best and not casting[m.grey] and old.left and old.left>EPS and old.left<=bestLeft+GREY_STICK then
                best=m.grey;bestLeft=old.left
            end
            m.grey=best
            return {key=best,grey=true,remaining=bestLeft}
        end
        if unknown then m.grey=unknown;return {key=unknown,grey=true} end
    end
    local previous=m.hold or m.pin or m.last
    local out=Pick()
    if not s.selectionReason then
        if previous and out and previous.key==out.key then s.selectionReason="hold"
        elseif not out and syncing then s.selectionReason="sync"
        else s.selectionReason=m.reason or (out and "pick" or "empty") end
    end
    if out then
        m.last=out
        -- Replace only a timed grey wait. Never pin a filler or reuse it
        -- through a lost target, a synchronization fence or a new action.
        local replacement=out.grey and out.remaining and not syncing and T==0 and filler and filler(s)
        if replacement then
            m.hold=nil
            return replacement
        end
        if T>0 then m.hold=m.hold or {key=out.key,grey=out.grey==true} else m.hold=nil end
        return out
    end
    m.hold=nil
    m.grey=nil
    -- Right after a cast the cooldown read may lag and nothing can be judged.
    -- Keep the same spell on screen, grey: it is not known to be castable.
    if syncing and m.last and m.last.key and facts[m.last.key] then return {key=m.last.key,grey=true} end
    m.last=nil
end
