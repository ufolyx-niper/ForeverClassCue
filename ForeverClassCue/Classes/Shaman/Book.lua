-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("SHAMAN","Book",function(_,ns)
local S,R=ns.Shaman,ns.ReadAPI
local groups={[11326]="ele",[11363]="enh",[11362]="resto"}
local function leader(points,page)
    if not page or page==0 or R.Field(points,"committed")~=true then return "unknown" end
    local best,role,total=0,"basic",0
    for group,name in pairs(groups) do
        local n=S.integer(R.Field(points,group))
        if not n or n>51 then return "unknown" end
        total=total+n
        if total>51 then return "unknown" end
        if n>best then best,role=n,name
        elseif n==best and n>0 then role="tie" end
    end
    return role
end

S.leader=leader
function S.role(book,mode)
    if mode~="auto" then return mode end
    if book.role~="tie" then return book.role end
    for _,key in ipairs({"water","riptide","tide"}) do
        if book.known[key] or book.unknown[key] then return "unknown" end
    end
    return "basic"
end

function S.new()
    return {ticket=0,seq=0,paid={},pending={},lastRequest=0}
end
-- The caller coalesces notifications. An explicit page change invalidates
-- old decisions immediately, even when the new config ID is still unavailable.
function S.begin(state,page,changed)
    page=S.integer(page)
    state.ticket=state.ticket+1
    state.scanPage=page
    if ns.Clean(changed)==true or (page and page~=state.page) then
        state.book=nil
        state.pending={}
        state.page=page
    end
    return state.ticket
end
function S.learned(id)
    local value=R.Call(IsPlayerSpell,id)
    if type(value)~="boolean" then
        value=R.Call(C_SpellBook and C_SpellBook.IsSpellKnown,id)
    end
    if type(value)=="boolean" then return value end
end
function S.commit(state,ticket,points,reader)
    if ticket==0 or ticket~=state.ticket or (state.book and state.book.ticket==ticket) then return false end
    local learned={}
    for id in pairs(S.byID) do
        local value=R.Call(reader or S.learned,id)
        if type(value)=="boolean" then learned[id]=value end
    end
    local known,_,unknown=ns.CueCore.confirmed(S.ranks,function(id) return learned[id] end)
    local book={ticket=ticket,role=leader(points,state.scanPage),known=known,unknown=unknown,learned=learned}
    if ticket~=state.ticket then return false end
    state.book=book
    return true
end

-- A lower tool rank is an explicit choice, independent of the DPS rank.
-- An uncertain lower rank cannot be skipped to claim a verified minimum.
function S.interruptID(book,low,spells)
    if not low then
        local id=book.known.earth
        if id and R.Field(R.Field(spells,id),"interrupts")==true then return id end
        return
    end
    for _,id in ipairs(S.ranks.earth) do
        if book.learned[id]==nil then return end
        if book.learned[id] then
            local valid=R.Field(R.Field(spells,id),"interrupts")
            if valid==true then return id end
            if valid~=false then return end
        end
    end
end
end)
