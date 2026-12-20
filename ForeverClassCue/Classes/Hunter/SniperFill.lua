-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("HUNTER","SniperFill",function(...)
local _,ns=...
local api=ns.ReadAPI
local Call,Pair,Field,Num,Spell=api.Call,api.Pair,api.Field,api.Num,api.SpellAPI
local LOW,HIGH=1310785,1310786
ns.fillID=LOW

-- An acknowledged cast is not required for a fresh positive native read.
-- In particular a missing ClockLeft entry is never evidence of readiness.
local function ready(now)
    if (ns.fences.sniperTwo or 0)>now then return false end
    local recent=ns.clock.last.sniperTwo
    if recent and now-recent<ns.ClockDuration("sniperTwo","sniperTwo") then return false end
    local cd=Spell("GetSpellCooldown",LOW)
    if Field(cd,"isEnabled")~=true or Field(cd,"isActive")~=false then return false end
    local own=Spell("GetSpellCooldownDuration",LOW,true)
    if own then
        local left=Num(Call(Field(own,"GetRemainingDuration"),own))
        if (left and left>0) or Call(Field(own,"IsZero"),own)==false then return false end
    end
    return true
end

local function known(id)
    local yes=Call(IsPlayerSpell,id)
    if type(yes)~="boolean" then yes=Call(C_SpellBook and C_SpellBook.IsSpellKnown,id) end
    return yes==true
end
-- Incomplete talent or gear reads must not enlarge the available window.
-- For predicted timers cap at the earliest plausible recovery after the cast.
local function queued(id)
    local fn=C_Spell and C_Spell.IsCurrentSpell or IsCurrentSpell
    return Call(fn,id)~=false
end
local function window(s,key)
    local p=s.spells[key]
    if not p or p.syncing or p.queued or p.unavailable or p.disproved or p.estimated
        or p.ownActive~=true or p.ownClear~=false or not p.remaining or p.remaining<=0 then return end
    if p.queued==nil and queued(p.id) then return end
    if not p.predicted then return p.remaining end
    local last=ns.clock.last
    local at,limit
    if key=="arcane" then
        at=math.max(last.arcane or -1,last.hawk or -1);limit=4.5
    elseif key=="aimed" or key=="multi" then
        at=math.max(last.aimed or -1,last.multi or -1,last.strider or -1)
        limit=at==last.strider and 7 or 5
    elseif key=="sniper" then at=last.sniper;limit=15
    else return end
    if not at or at<0 or at>s.now then return end
    return math.min(p.remaining,limit-(s.now-at))
end

-- Read only while all normal shots are waiting. Never modify the learned
-- rank, active cooldown clock, pin, or the ordinary priority list.
function ns.ReadFiller(s,feigning,cost)
    local d=ns.db
    if not d.enabled or not s.mmSniper or d.fillMode=="off" then return nil,"已关闭" end
    if s.spec~="mm" or ns.known.sniper~=HIGH then return nil,"需要射击专精和三级狙击" end
    if not s.inCombat or not s.target or not s.playerAlive or feigning~=false or s.scanBlocked
        or s.noAmmo or ns.preview or s.ranged~=true or ns.DistanceHint(s) then return nil,"战斗或目标条件未满足" end
    if s.casting or s.gcdKnown~=true or s.gcd or s.moving~=false
        or s.selectionBlockedUntil>s.now or s.now<(ns.fillPendingUntil or 0)
        or ns.ClockProvisional("multi") then return nil,"移动、施法或等待同步" end
    local a,m,h=window(s,"arcane"),window(s,"aimed"),window(s,"sniper")
    if not a or not m or not h then return nil,"主技能没有确认的空档" end
    if s.targets>=2 then
        local multi=window(s,"multi")
        if not multi then return nil,"多重射击没有确认的空档" end
        m=math.min(m,multi)
    end
    if a<d.fillArcane/10 or m<d.fillAimed/10 or h<1.5+d.fillExtra/10 then return nil,"空档过短" end
    if not known(LOW) or not known(HIGH) then return nil,"狙击等级待确认" end
    local info=Spell("GetSpellInfo",LOW)
    local resolved,read=Field(info,"spellID")
    if not read or resolved~=LOW then return nil,"二级技能编号待确认" end
    local ms=Num(Field(info,"castTime"))
    local cast=ms and ms>0 and ms/1000 or 4
    local usable,oom,ok=Pair(C_Spell and C_Spell.IsSpellUsable,LOW)
    if not ok or usable~=true or oom~=false or Spell("IsSpellInRange",LOW,"target")~=true
        or queued(LOW) or not ready(s.now) then return nil,"二级未确认就绪或不在射程" end
    if d.fillMana>0 and cost(LOW)~=0 then
        if not s.mana then return nil,"当前法力受限" end
        if s.mana<d.fillMana then return nil,"低于法力门槛" end
    end
    local v
    if s.targets>=3 and d.aoeVolley and s.spells.volley then
        v=window(s,"volley")
        if not v then return nil,"乱射没有确认的空档" end
    end
    return {arcane=a,aimed=m,sniper=h,volley=v,cast=cast,mode=d.fillMode,
        minArcane=d.fillArcane/10,minAimed=d.fillAimed/10,extra=d.fillExtra/10}
end

function ns.FillerFits(f)
    local span=math.max(1.5,f.cast)
    local floor=f.mode=="safe" and span or 0
    return f.arcane>=math.max(f.minArcane,floor) and f.aimed>=math.max(f.minAimed,floor)
        and f.sniper>=span+f.extra and (not f.volley or f.volley>=span)
end
end)
