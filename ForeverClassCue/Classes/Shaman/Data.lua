-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("SHAMAN","Data",function(_,ns)
local S={}
ns.Shaman=S
-- Forever 16001. Ascending active ranks only. Proc, aura and damage IDs
-- (including 408501, 408505 and the Nova child) never enter the cast map.
S.ranks={
    bolt={403,529,548,915,943,6041,10391,10392,15207,15208},
    chain={421,930,2860,10605},
    earth={8042,8044,8045,8046,10412,10413,10414},
    flame={8050,8052,8053,10447,10448,29228}, frost={8056,8058,10472,10473},
    nova={408341,408342,408343,408344,408345}, magma={8190,10585,10586,10587},
    storm={17364}, rage={425336}, mastery={16166},
    water={408510}, lightning={324,325,905,945,8134,10431,10432},
    riptide={408521,1239242,1239243}, tide={16190,17354,17359,1325256},
    heal={1064,10622,10623},
}
S.byID,S.rank={},{}
local shared={earth=true,flame=true,frost=true}
local rows={}
for key,ids in pairs(S.ranks) do
    for i,id in ipairs(ids) do
        assert(not S.byID[id])
        S.byID[id],S.rank[id]=key,i
    end
    -- Only the affected members are known. Never invent an unlock time.
    rows[#rows+1]={key,false,shared[key] and {"earth","flame","frost"} or {key},
        evidence=shared[key] and "16001 WoWSims 1e89edc category 19" or "16001 require fresh rank cooldown"}
end
S.cooldowns=ns.SharedCooldown(S.ranks,rows)
assert(not next(S.cooldowns.invalid))

local defaults={strategy="auto",main=true,single=false,flame=true,interrupt=true,
    reserve=false,lowRank=false,shield="auto",stacks=true,tide="low",limit=70,items=true,burst=true}
local choices={
    strategy={auto=true,basic=true,resto=true,enh=true,ele=true},
    shield={auto=true,water=true,lightning=true,off=true},
    tide={low=true,team=true,off=true},
}
local R=ns.ReadAPI
function S.integer(v)
    v=R.Num(ns.Clean(v))
    if v and v>=0 and v%1==0 then return v end
end
function S.options(raw)
    local result={}
    for key,default in pairs(defaults) do
        local value=R.Field(raw,key)
        result[key]=default
        if choices[key] then
            if type(value)=="string" and choices[key][value] then result[key]=value end
        elseif key=="limit" then
            if S.integer(value) and value>=30 and value<=95 then result[key]=value end
        elseif type(value)=="boolean" then result[key]=value end
    end
    return result
end
end)
