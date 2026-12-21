-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("SHAMAN","Ledger",function(_,ns)
local S,R=ns.Shaman,ns.ReadAPI
-- Adapter supplies public, positive, session-local identities. A cast's
-- success serial is independent of the request order and of new talent pages.
function S.event(state,event)
    if R.Field(event,"player")~=true then return false end
    local kind=R.Field(event,"kind")
    local id=S.integer(R.Field(event,"id"))
    local key=S.byID[id]
    if kind=="item" then
        key=R.Field(event,"item")
        if not id or id==0 or (key~="potion" and key~="rune") then return false end
    elseif not key then return false end
    local request=S.integer(R.Field(event,"request"))
    local pending=state.pending
    if kind=="success" or kind=="item" then
        local seq=S.integer(R.Field(event,"seq"))
        if not seq or seq<=state.seq then return false end
        state.seq=seq
        if request then
            state.lastRequest=math.max(state.lastRequest,request)
            if pending[request] and pending[request].id==id then pending[request]=nil end
        end
        for _,member in ipairs(S.cooldowns.family[key] or {key}) do state.paid[member]=seq end
        state.last={key=key,id=id,seq=seq}
        return true
    end
    if not request or request==0 or not state.book then return false end
    -- A same-page rescan can complete between send and failure. Request
    -- identities survive that scan, whereas a hard switch clears pending.
    if kind=="failed" or kind=="interrupted" then
        if not pending[request] or pending[request].id~=id then return false end
        pending[request]=nil
        return true
    end
    if R.Field(event,"ticket")~=state.book.ticket then return false end
    if kind~="sent" and kind~="start" then return false end
    local now=R.Num(R.Field(event,"now"))
    local expires=R.Num(R.Field(event,"expires"))
    if not now or not expires or expires<=now or expires-now>10 then return false end
    S.waiting(state,now)
    -- Never recreate a finished request from late sent/start notifications.
    local prev=pending[request]
    if prev then
        if prev.id~=id or kind~="start" or prev.started then return false end
    elseif request<=state.lastRequest then return false end
    state.lastRequest=math.max(state.lastRequest,request)
    pending[request]={id=id,expires=expires,started=kind=="start"}
    return true
end
function S.waiting(state,now)
    local busy=false
    for request,row in pairs(state.pending) do
        if now and now>=row.expires then state.pending[request]=nil else busy=true end
    end
    return busy
end
function S.fresh(state,reading,key)
    local seq=S.integer(R.Field(reading,"seq"))
    local required=key and (state.paid[key] or 0) or state.seq
    return seq~=nil and seq>=required and seq<=state.seq
end
end)
