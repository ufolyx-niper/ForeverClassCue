-- SPDX-License-Identifier: GPL-2.0-only
-- Pure personal recovery decision. At most one action. Team cooldowns,
-- ownership, encounter eligibility and native-only displays stay outside.
local _,ns=...
local function finite(v) return type(v)=="number" and v>=0 and v<1e10 end
local function item(row,id,v)
    if not row or row.sample~=v or row.through~=v.serial or row.confirmed~=true
        or row.id~=id or not finite(row.count) or row.count%1~=0 then return end
    if row.count==0 then return false end
    if type(row.ready)~="boolean" or type(row.usable)~="boolean" then return end
    return row.ready and row.usable
end
function ns.Recovery(s,v,x,now)
    if type(x)~="table" or not s:current(v,now) or not v.free or not v.gcdClear or v.power.kind~=0
        or x.sample~=v or x.recovering~=false or x.combat~=true or x.urgent~=false then return end
    if s.settle and now<s.settle then return end
    local amount=v.power.limit-v.power.value
    if amount<=0 then return end
    if x.personal and finite(x.limit) and x.limit<=100 and v.power.value*100<x.limit*v.power.limit
        and x.eligible==true and s:available(v,x.personal,now,x.reserve) then
        return {kind="ability",id=x.personal,through=v.serial}
    end
    if x.boss~=true then return end
    if x.potion==true and amount>=2250 then
        local pot=item(x[13444],13444,v)
        if pot==nil then return end
        if pot then return {kind="potion",id=13444,through=v.serial} end
    end
    if x.rune~=true or amount<1500 then return end
    local hp,max,threshold=x.health,x.maxHealth,x.healthPercent or 80
    if not finite(hp) or not finite(max) or hp>max or not finite(threshold)
        or threshold<70 or threshold>100 or hp<math.max(2000,math.ceil(max*threshold/100)) then return end
    local demon,dark=item(x[12662],12662,v),item(x[20520],20520,v)
    if demon==nil or dark==nil then return end
    -- Both kinds share a cooldown. Conflicting positive inventories
    -- and cooldown reports require another read, not a second suggestion.
    if x[12662].count>0 and x[20520].count>0 and x[12662].ready~=x[20520].ready then return end
    if demon or dark then
        local id=dark and (not demon or x.darkFirst==true) and 20520 or 12662
        return {kind="rune",id=id,healthSafe=true,through=v.serial}
    end
end
