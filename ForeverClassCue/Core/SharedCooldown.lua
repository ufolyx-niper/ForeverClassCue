-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...
-- A directed row describes one paid action. No transitive closure.
-- The same skill may have several uses and several physical timers.
function ns.SharedCooldown(spells,rows,split)
    local c={family={},edges={},invalid={},timers={}}
    local function bad(key) c.invalid[key]=true end
    for key,byID in pairs(split or {}) do
        local ids={}
        for _,id in ipairs(spells[key] or {}) do ids[id]=true end
        for id,timer in pairs(byID) do
            if not ids[id] or type(timer)~="string" or spells[timer] or c.timers[timer] then bad(key)
            else c.timers[timer]=key end
        end
    end
    function c.key(action,id)
        local map=split and split[action]
        return (map and map[id]) or action
    end
    for _,row in ipairs(rows) do
        local source,seconds=row[1],row[2]
        local list,edges={},{}
        if not (spells[source] or c.timers[source]) or c.edges[source] or type(row.evidence)~="string"
            or not (seconds==false or (type(seconds)=="number" and seconds>0 and seconds<=3600)) then bad(source) end
        for _,member in ipairs(row[3]) do
            if edges[member] or not (spells[member] or c.timers[member]) then bad(source) end
            list[#list+1]=member
            local modifier=row.modifier
            if type(modifier)=="table" then modifier=modifier[member] end
            if modifier and type(modifier)~="string" then bad(source) end
            edges[member]={seconds=seconds,modifier=modifier,evidence=row.evidence}
        end
        if type(row.modifier)=="table" then
            for key in pairs(row.modifier) do if not edges[key] then bad(source) end end
        end
        if not edges[source] then bad(source) end
        c.family[source],c.edges[source]=list,edges
    end
    function c.duration(source,member,modifiers)
        local edge=c.edges[source] and c.edges[source][member]
        if not edge or not edge.seconds or c.invalid[source] then return nil end
        local cut=modifiers and modifiers[edge.modifier] or 0
        if cut>=0 and cut<edge.seconds then return edge.seconds-cut end
    end
    return c
end
