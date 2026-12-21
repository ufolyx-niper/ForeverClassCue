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
