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
        or threshold<70 or threshold>100 or hp<ns.Supply.healthFloor(max,threshold) then return end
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

-- Presentation inputs only. This path never creates an action receipt.
local supply={potion=13444,demon=12662,dark=20520,minimum=1500,large=2250}
ns.Supply=supply
function supply.reset(s)
    s.potion,s.rune,s.untilTime=nil,nil,nil
end
function supply.options(maximum,potions,runes,first,item)
    local pot=potions and maximum>=supply.large and item(supply.potion)
    local selected
    if runes then
        local other=first==supply.dark and supply.demon or supply.dark
        local a,blockedA=item(first)
        local b,blockedB=item(other)
        if not blockedA and not blockedB then selected=a and first or b and other or nil end
    end
    return pot,selected
end
function supply.settling(s,now,pot,rune)
    if (s.potion and not pot) or (s.rune and rune~=s.rune) then s.untilTime=now+.8 end
    s.potion,s.rune=pot,rune
    return s.untilTime and now<s.untilTime
end
function supply.healthFloor(maximum,percent)
    return math.max(2000,math.ceil(maximum*percent/100))
end

-- Resolve an entire cooldown category before honoring its priority.
-- Unknown inventory/cooldown or a reserved usable sibling vetoes this
-- group only. Ordering and allowed purposes belong to the caller.
function supply.group(members,allowed,item)
    local pick
    for _,row in ipairs(members) do
        local ready,blocked=item(row[1],true)
        if blocked then return nil,"blocked" end
        if ready and allowed[row[2]] then
            if row[2]=="reserve" then return nil,"held" end
            if not pick and row[3]~=false then
                pick={id=row[1],purpose=row[2],minimum=row[3] or supply.minimum}
            end
        end
    end
    return pick,pick and pick.purpose or "none"
end

-- Two mutually exclusive deficit intervals, usable with native curves.
-- Selection never inspects an alpha or changes the spendable balance.
function supply.bands(maximum,first,second)
    if first and first.minimum>maximum then first=nil end
    if second and second.minimum>maximum then second=nil end
    if not first then return second and {second} end
    if not second or second.minimum>=first.minimum then return {first} end
    second.limit=first.minimum
    return {first,second}
end
