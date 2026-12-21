-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("DRUID","Sense",function(_,ns)
local D,call=ns.Druid,ns.ReadAPI.Call
local function form()
    local slot=call(GetShapeshiftForm)
    local id,readable=call(GetShapeshiftFormID)
    if not readable or not D.natural(slot) then return end
    if slot==0 then
        if id==nil or id==0 then return "human" end
    elseif D.natural(id) and id>0 then
        return D.forms[id]
    end
end

-- The caller invalidates generations on notifications, including A -> B -> A.
-- Polling the same numeric power type twice alone cannot identify such a switch.
function D.read(frame,shape,target)
    local r={frame=frame,shape=shape,target=target}
    local first=form()
    if not first then return r end
    local kind=D.power[first]
    if not kind then
        if first==form() then r.form=first end
        return r
    end
    local before=call(UnitPowerType,"player")
    local value=call(UnitPower,"player",kind)
    local limit=call(UnitPowerMax,"player",kind)
    local points
    if first=="cat" then points=ns.ReadAPI.ComboPoints(D.combo) end
    local after=call(UnitPowerType,"player")
    if first~=form() then return r end
    r.form=first
    if before==kind and after==kind then
        r.observedKind=kind
        if points~=nil then r.observedCombo=points end
    end
    if before~=kind or after~=kind or not D.natural(value) or not D.natural(limit)
        or limit==0 or value>limit then return r end
    r.kind,r.value,r.limit=kind,value,limit
    if points~=nil then r.combo=points end
    return r
end

-- Only scan on demand. The caller supplies an authoritative per-id reader.
function D.book(config,revision,reader)
    local known,_,unknown=ns.CueCore.confirmed(D.ranks,function(id)
        local yes=call(reader,id)
        if type(yes)=="boolean" then return yes end
    end)
    return {config=config,revision=revision,known=known,unknown=unknown}
end
end)
