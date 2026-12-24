-- SPDX-License-Identifier: MIT
-- Stateless observations. Callers own all history, policy and action eligibility.
local _,n=...
local api=n.ReadAPI
local Call,Field,Num,Now,SpellAPI=api.Call,api.Field,api.Num,api.Now,api.SpellAPI
local F={}
n.SpellFacts=F

function F.cooldown(id,strictRate)
    local info,ok=SpellAPI("GetSpellCooldown",id)
    if not ok or type(info)~="table" then return {} end
    local rate,readable=Field(info,"modRate")
    if not strictRate and readable and rate==nil then rate=1 end -- compatibility for APIs without this field
    return {active=Field(info,"isActive"),enabled=Field(info,"isEnabled"),rate=Num(rate),
        start=Num(Field(info,"startTime")),duration=Num(Field(info,"duration"))}
end
function F.remaining(cd,now)
    if cd.enabled~=true then return nil end
    if cd.active==false then return 0 end
    if cd.active==true and cd.start and cd.duration and cd.rate==1 then return math.max(0,cd.start+cd.duration-now) end
end

-- Only from SPELL_UPDATE_COOLDOWN. Never retain the raw object.
function F.eventGCD(id)
    local info=SpellAPI("GetSpellCooldown",id)
    return Field(info,"isOnGCD")
end

local function zeroOf(obj) return obj:IsZero() end
local function remainingOf(obj) return obj:GetRemainingDuration() end
function F.duration(id,ignoreGCD)
    local object=SpellAPI("GetSpellCooldownDuration",id,ignoreGCD)
    if not object then return nil,nil,nil end
    local zero=Call(zeroOf,object)
    local remaining=Num(Call(remainingOf,object))
    if remaining and remaining<0 then remaining=nil end
    if type(zero)~="boolean" then zero=nil end
    return object,zero,remaining
end

-- Compatibility quote for a single resource. Do not budget a future cast
-- or infer conditional costs from this. LiveReader owns multi-cost arbitration.
function F.firstCost(id,power)
    local costs=SpellAPI("GetSpellPowerCost",id)
    if type(costs)~="table" then return nil end
    for i=1,8 do
        local row=Field(costs,i)
        if not row then break end
        if Field(row,"type")==power then return Num(Field(row,"cost")) end
    end
end

function F.range(id,unit,allowName)
    local range,readable=SpellAPI("IsSpellInRange",id,unit)
    if readable and range==nil and allowName then
        local name=SpellAPI("GetSpellName",id)
        if type(name)=="string" then return SpellAPI("IsSpellInRange",name,unit),"name" end
    end
    return range
end

-- Bounded, first matching rank. A complete public enumeration can prove
-- absence, but truncation or unreadable IDs cannot. Unlike a full aura index,
-- this can return early on a positive match and preserves the caller's limit.
function F.effect(source,byID)
    if Call(C_Secrets and C_Secrets.ShouldAurasBeSecret)==true then return nil end
    local unknown=false
    for i=1,source.limit do
        local a,ok=Call(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex,source.unit,i,source.filter)
        if not ok then return nil end
        if a==nil then if unknown then return nil end;return false end
        local id,readable=Field(a,"spellId")
        if not readable then unknown=true
        elseif id and byID[id]==source.family then
            local expires=Num(Field(a,"expirationTime"))
            return true,expires and expires>0 and math.max(0,expires-Now()) or nil
        end
    end
    return nil -- bounded/partial enumeration cannot prove absence.
end

-- Only supplement a missing event clock with positive busy evidence.
-- A fresh instance owns one character's short observation window.
function F.supplementClock(reference,window)
    local busySince,referenceStart
    local function reset() busySince,referenceStart=nil,nil end
    return function(gcd,now)
        local ref=F.cooldown(reference)
        if ref.enabled~=true or ref.active~=true then reset();return end
        if not busySince or now<busySince then busySince=now;referenceStart=nil end
        -- Adjacent GCDs may leave no idle sample. Only a fresh, strictly newer
        -- public start permits another window. An unchanged flag cannot renew it.
        if ref.start and ref.start>0 and ref.start<=now and now-ref.start<window
            and (not referenceStart or ref.start>referenceStart) then
            referenceStart=ref.start;busySince=ref.start
        end
        if gcd.active or now-busySince>=window then return end
        local obj,zero,left=F.duration(reference,false)
        left=left or F.remaining(ref,now)
        if zero==true or left and (left<=0 or left>window+.1) then return end
        gcd.active=true
        gcd.source=reference
        gcd.start=ref.start or busySince
        gcd.remaining=left or (window-(now-busySince))
        gcd.estimated=not left
        return obj
    end,reset
end
