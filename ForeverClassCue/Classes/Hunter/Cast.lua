-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Cast",function(...)
local _,ns=...
local Num=ns.ReadAPI.Num
local function CastInfo(now)
    if type(UnitCastingInfo)~="function" then return nil,false end
    local ok,name,_,_,started,ends,_,castID,_,spellID=pcall(UnitCastingInfo,"player")
    if not ok then return nil,false end
    local readable;name,readable=ns.Clean(name)
    if not readable then return nil,false end
    started=Num(ns.Clean(started));ends=Num(ns.Clean(ends));spellID=Num(ns.Clean(spellID))
    castID=ns.Clean(castID)
    if type(castID)~="string" and type(castID)~="number" then castID=nil end
    local key=spellID and ns.byID[spellID]
    if type(name)=="string" and started and ends and started<=ends and started/1000<=now
        and ends/1000>now and ends/1000-now<=6 and key and ns.castTime[key] then
        if ns.TimerKey(key,spellID)~=ns.TimerKey(key,ns.known[key]) then key="otherRank" end
        return name,true,key,ends/1000-now,started/1000,castID
    end
    return name,true,nil,nil,nil,nil,key
end
ns.CastInfo=CastInfo

end)
