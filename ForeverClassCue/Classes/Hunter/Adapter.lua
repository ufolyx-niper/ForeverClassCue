-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Adapter",function(...)
local _,ns=...
local api=ns.ReadAPI
local Call,Pair,Field,Num,Now,CastInfo,SpellAPI=api.Call,api.Pair,api.Field,api.Num,api.Now,ns.CastInfo,api.SpellAPI
ns.known={};ns.cooldownCache={};ns.fences={};ns.pending={};ns.inferred={};ns.attempts={};ns.generation=0
ns.successAt={};ns.markSeen={};ns.sentCasts={}
ns.hawks={};ns.seenSuccess={}
local function TrimRecords(records,now)
    local count,oldest,oldestAt=0,nil,nil
    for k,v in pairs(records) do
        local at=type(v)=="table" and v.at or v
        if now-at>10 then records[k]=nil
        else
            count=count+1
            if not oldestAt or at<oldestAt then oldest=k;oldestAt=at end
        end
    end
    if count>32 and oldest then records[oldest]=nil end
end
function ns.ResetHawks(phase)
    ns.hawkState=ns.HawkTracker and ns.HawkTracker.New(Now(),phase) or nil
    ns.hawks=ns.hawkState and ns.hawkState.records or {}
end
function ns.PruneHawks(now)
    if ns.hawkState then ns.HawkTracker.Tick(ns.hawkState,now);ns.hawks=ns.hawkState.records end
end
function ns.SaveHawks()
    if ns.hawkState then FCCHawkState=ns.HawkTracker.Export(ns.hawkState,Now(),Num(Call(GetServerTime))) end
end
function ns.ResetTracking(full)
    ns.ResetStingRetry()
    ns.successAt={};ns.lastPaid=nil
    if full then ns.markSeen={};ns.markHeld=nil end
    ns.cooldownCache={};ns.fences={};ns.pending={};ns.inferred={};ns.attempts={}
    if full then ns.ResetHawks(0);ns.seenSuccess={} end
    ns.lastAuto=nil;ns.meleeSince=nil;ns.lastError=nil;ns.generation=ns.generation+1
    ns.actionSerial=(ns.actionSerial or 0)+1;ns.lastActionAt=nil;ns.lastActionKey=nil;ns.lastBurstAt=nil
    if ns.ClearRotation then ns.ClearRotation() end
end
-- Totem identities do not enter the cast-success byID map.
local hawkIdentity={[1293248]=true,[1312639]=true}
for _,id in ipairs(ns.spells.hawk) do hawkIdentity[id]=true end
function ns.ReadHawkSlots(changedSlot,force)
    if not ns.hawkState then return end
    local now=Now()
    if not force and ns.nextHawkScan and now<ns.nextHawkScan then ns.PruneHawks(now);return end
    ns.nextHawkScan=now+.25
    local count=Num(Call(GetNumTotemSlots));local complete=true
    if not count or count<1 or count>16 or count%1~=0 then
        count=Num(ns.Clean(MAX_TOTEMS))
        if not count or count<1 or count>16 or count%1~=0 then count=4;complete=false end
    end
    local names,icons={},{}
    for _,id in ipairs(ns.spells.hawk) do
        local name=SpellAPI("GetSpellName",id);local icon=Num(SpellAPI("GetSpellTexture",id))
        if type(name)=="string" then names[name]=true end
        if icon and icon~=134400 then icons[icon]=true end
    end
    names.Hawk=true;names["雄鹰"]=true;names["鹰"]=true
    local rows={}
    for slot=1,count do
        local row={kind="unknown"};rows[slot]=row
        if type(GetTotemInfo)=="function" then
            local ok,have,name,start,duration,icon,rate,id=pcall(GetTotemInfo,slot)
            if ok then
                have=ns.Clean(have);name=ns.Clean(name);start=Num(ns.Clean(start));duration=Num(ns.Clean(duration))
                icon=Num(ns.Clean(icon));local rateOK;rate,rateOK=ns.Clean(rate);id=Num(ns.Clean(id))
                if have==false then row.kind="empty"
                elseif have==true and ((id and hawkIdentity[id]) or (type(name)=="string" and names[name]) or (icon and icons[icon])) then
                    row.kind="hawk"
                    if start and start>=0 and start<=now+1 then row.start=start end
                    if duration and duration>0 and duration<=120 then row.duration=duration end
                    if row.start and row.duration and rateOK and (rate==nil or rate==1) then row.expires=start+duration end
                elseif have==true and id and (ns.byID[id]=="immolation" or ns.byID[id]=="explosive") then row.kind="other"
                elseif have==true then
                    -- Readably occupied. By something that is not a hawk, where its identity is readable too.
                    row.occupied=true;row.foreign=name~=nil or id~=nil or nil
                end
            end
        end
        if row.kind=="unknown" then complete=false end
    end
    local changed=Num(ns.Clean(changedSlot))
    if changedSlot~=nil and ns.db and ns.db.probe and ns.TraceEvent then
        local row=changed and rows[changed]
        pcall(ns.TraceEvent,"totem",(changed or "s").."|"..(not row and "-" or row.kind=="unknown" and (row.foreign and "foreign" or "hidden") or row.kind),now)
    end
    ns.HawkTracker.Observe(ns.hawkState,rows,complete,changed,now)
    ns.hawks=ns.hawkState.records
end
local function Cooldown(id)
    local info,ok=SpellAPI("GetSpellCooldown",id)
    if not ok or type(info)~="table" then return {} end
    local rate,readable=Field(info,"modRate")
    if readable and rate==nil then rate=1 end -- compatibility for APIs without this field
    return {active=Field(info,"isActive"),enabled=Field(info,"isEnabled"),rate=Num(rate),
        start=Num(Field(info,"startTime")),duration=Num(Field(info,"duration"))}
end
local function Remaining(cd,now)
    if cd.enabled~=true then return nil end
    if cd.active==false then return 0 end
    if cd.active==true and cd.start and cd.duration and cd.rate==1 then return math.max(0,cd.start+cd.duration-now) end
end
-- The isOnGCD flag is sampled only from its documented event context.
function ns.CooldownEvent()
    local now=Now()
    for key,id in pairs(ns.known) do
        local info=SpellAPI("GetSpellCooldown",id)
        ns.cooldownCache[ns.TimerKey(key,id)]={id=id,stamp=now,gcd=Field(info,"isOnGCD")}
    end
end
-- Bounded fallback only after an observed player cast. Static cooldowns may
-- differ from talented cooldowns; estimates never establish readiness.
local estimatedEnds={}
local estimatedGCD
local timedShots={arcane=true,aimed=true,multi=true,sniper=true,sniperTwo=true,hawk=true,strider=true}
local function RecordShotTimer(key,id,now)
    if not timedShots[key] then return end
    local base,gcd=Pair(GetSpellBaseCooldown,id)
    base=Num(base);gcd=Num(gcd)
    for _,member in ipairs(ns.family[key] or {key}) do
        local seconds
        if base and base>0 and base<=60000 then
            if ns.family[key] then seconds=ns.ClockDuration(key,member) else seconds=base/1000 end
        end
        local target=member==key and id or ns.known[member]
        estimatedEnds[member]=seconds and {ends=now+seconds,id=target} or nil
    end
    if gcd and gcd>0 and gcd<=2000 and not ns.castTime[key] then estimatedGCD=now+gcd/1000 end
end
local function Duration(id,ignoreGCD)
    local object=SpellAPI("GetSpellCooldownDuration",id,ignoreGCD)
    if not object then return nil,nil,nil end
    local zero=Call(function() return object:IsZero() end)
    local remaining=Num(Call(function() return object:GetRemainingDuration() end))
    if remaining and remaining<0 then remaining=nil end
    if type(zero)~="boolean" then zero=nil end
    return object,zero,remaining
end
-- Preserve the event clock (including its personal-CD inference).
-- A positive Forever reference can cover a missed event. A missing,
-- idle or stuck reference never cancels an observed cast.
local busySince,referenceStart
local function supplement(gcd,now)
    local ref=Cooldown(29515)
    if ref.enabled~=true or ref.active~=true then busySince=nil;referenceStart=nil;return end
    if not busySince or now<busySince then busySince=now;referenceStart=nil end
    -- Adjacent GCDs may leave no idle sample. Only a fresh, strictly newer
    -- public start permits another window. An unchanged flag cannot renew it.
    if ref.start and ref.start>0 and ref.start<=now and now-ref.start<1.5
        and (not referenceStart or ref.start>referenceStart) then
        referenceStart=ref.start;busySince=ref.start
    end
    if gcd.active or now-busySince>=1.5 then return end
    local obj,zero,left=Duration(29515,false)
    left=left or Remaining(ref,now)
    if zero==true or left and (left<=0 or left>1.6) then return end
    gcd.active=true
    gcd.source=29515
    gcd.start=ref.start or busySince
    gcd.remaining=left or (1.5-(now-busySince))
    gcd.estimated=not left
    return obj
end
local function Availability(key,id,gcd,now,sample)
    local usable,oom,ok=Pair(C_Spell and C_Spell.IsSpellUsable,id)
    local cd=sample or Cooldown(id);local remaining=Remaining(cd,now)
    local timer=ns.TimerKey(key,id)
    local main=key=="strider";for _,k in ipairs(ns.futureKeys) do if k==key then main=true end end
    local object,zero,ownRemaining
    if main then object,zero,ownRemaining=Duration(id,true) end
    local gcdOnly=false
    if gcd.active==true then
        if cd.start and cd.duration and cd.rate and gcd.start and gcd.duration and gcd.rate then
            gcdOnly=cd.start==gcd.start and cd.duration==gcd.duration and cd.rate==gcd.rate
        else
            local cache=ns.cooldownCache[timer]
            gcdOnly=cache and cache.id==id and now-cache.stamp<=2 and cache.gcd==true or false
        end
    end
    local combined=cd.active
    if main and gcd.active==nil then
        local _,clear,seconds=Duration(id,false)
        if clear==false or (seconds and seconds>0) then combined=true
        elseif clear==true and combined==nil then combined=false end
    end
    local facts={combinedActive=combined,sampledAt=now,observedCD=cd.active and not gcdOnly and cd.rate==1 and cd.duration or nil,ownDuration=object,syncing=ns.fences[timer]~=nil and now<ns.fences[timer]}
    if cd.active==false then ns.ClockAgree(timer) end
    -- One precedence for every combination: a positive spell-only remainder
    -- means the spell is cooling down, whatever the other reads say.
    if ownRemaining and ownRemaining>0 then
        remaining=ownRemaining;gcdOnly=false;facts.ownClear=false;facts.ownActive=true
    elseif zero==true then remaining=0;gcdOnly=gcd.active==true;facts.ownClear=true;facts.ownActive=false
    elseif zero==false then
        facts.ownClear=false;facts.ownActive=true
        -- The ordinary timer may be reporting only GCD. A native nonzero
        -- own cooldown outranks that classification, including stale flags.
        remaining=ownRemaining or (not gcdOnly and remaining or nil);gcdOnly=false
        -- A running cooldown cannot have zero left: the two clocks disagree.
        if remaining and remaining<=0 then remaining=nil end
    else
        if ownRemaining then remaining=ownRemaining end
        if main and remaining and remaining>0 and cd.active and cd.duration and cd.duration>2 then
            -- A running full spell timer cannot be just the global cooldown.
            gcdOnly=false;facts.ownClear=false;facts.ownActive=true
        elseif gcdOnly or combined==false then facts.ownClear=true;facts.ownActive=false
        elseif main and gcd.clock and cd.active~=false then
            -- Nothing about this spell's own cooldown is readable except,
            -- perhaps, an "active" flag that is also true during the global
            -- cooldown. Time it from the player's own casts: a prediction.
            local left,known=ns.ClockLeft(timer,now)
            if cd.active==nil or ns.ClockFuzzy(now,timer) or (known and left>0) then
                if known then
                    facts.predicted=true
                    if left>0 then facts.ownClear=false;facts.ownActive=true;remaining=left
                    else facts.ownClear=true;facts.ownActive=false;remaining=0 end
                elseif cd.active==true then facts.ownClear=false;facts.ownActive=true end
            elseif ns.ClockContradict(timer,now) then
                -- Ready by the clock, cooling down by the game, no global
                -- cooldown known: an untimed spell started one just now.
                facts.predicted=true;facts.ownClear=true;facts.ownActive=false;remaining=0
            else
                -- The flag outlasted a global cooldown: the prediction is disproved.
                facts.ownClear=false;facts.ownActive=true;facts.disproved=true
            end
        elseif cd.active==true then facts.ownClear=false;facts.ownActive=true end
    end
    if main and not facts.predicted and not facts.syncing then
        -- "Finished" corrects the clock only on direct evidence: the spell's own
        -- flag or its own duration. A classification inferred from other reads does not.
        if facts.ownClear==true then if cd.active==false or zero==true then ns.ClockCorrect(timer,now,nil) end
        elseif facts.ownActive and remaining and remaining>0 and (ownRemaining or (cd.duration and cd.duration>2)) then ns.ClockCorrect(timer,now,remaining) end
    end
    local estimate=estimatedEnds[timer]
    if facts.predicted then estimatedEnds[timer]=nil
    elseif (facts.ownClear and not facts.syncing) or (estimate and (estimate.id~=id or estimate.ends<=now)) then
        estimatedEnds[timer]=nil
    elseif estimate and facts.ownActive and remaining==nil then
        remaining=estimate.ends-now;facts.estimated=true
    end
    -- Two separate reasons: the read itself failed or the spell is disabled,
    -- and the short fence after a cast. Rotation.lua treats them differently.
    facts.unavailable=not ok or cd.enabled~=true
    facts.blocked=facts.unavailable or facts.syncing
    if not ok then return nil,remaining,oom,usable,nil,facts end
    if usable~=true or oom==true or facts.syncing or cd.enabled==false then return false,remaining,oom,usable,false,facts end
    if cd.enabled~=true then return nil,remaining,oom,usable,nil,facts end
    if facts.ownClear then return true,0,oom,usable,true,facts end
    if cd.active~=true and facts.ownActive~=true then return nil,remaining,oom,usable,nil,facts end
    local gcdRemaining=gcd.remaining or Remaining(gcd,now)
    local future=gcd.active==true and remaining and gcdRemaining and remaining<=gcdRemaining+0.001 and not facts.estimated and not gcd.estimated
    return gcdOnly or future or false,remaining,oom,usable,gcdOnly,facts
end
-- Burst reminders describe OWN cooldown readiness, not the next main action.
-- A readable native ignore-GCD result outranks timing/cache heuristics.
local function BurstAvailability(key,id,gcd,now,usable,oom,cd)
    if ns.fences[key] and now<ns.fences[key] then return false,"施放后同步" end
    if type(usable)~="boolean" or type(oom)~="boolean" then return nil,"可用性或资源未知" end
    if oom then return false,"资源不足" end
    if cd.enabled==false then return false,"技能未启用" end
    if cd.enabled~=true then return nil,"冷却启用状态未知" end
    local duration=SpellAPI("GetSpellCooldownDuration",id,true)
    local clear=duration and Call(function() return duration:IsZero() end)
    local source
    if type(clear)=="boolean" then
        source=clear and "原生：自身冷却就绪" or "原生：自身冷却中"
    elseif cd.active==false then
        clear=true;source="备用：无冷却"
    elseif cd.active==true and gcd.active==true then
        if cd.start and cd.duration and cd.rate and gcd.start and gcd.duration and gcd.rate then
            clear=cd.start==gcd.start and cd.duration==gcd.duration and cd.rate==gcd.rate
            source=clear and "备用：仅公共CD" or "备用：自身冷却中"
        else
            local cache=ns.cooldownCache[key]
            clear=cache and cache.id==id and now-cache.stamp<=2 and cache.gcd==true or false
            source=clear and "备用：公共CD事件" or "自身冷却无法确认"
        end
    else
        clear=false;source="自身冷却未就绪或未知"
    end
    if not clear then return false,source end
    if usable then return true,source end
    if gcd.active==true then return true,source.." / 公共CD保留" end
    return false,"非公共CD期间不可用"
end
local function Cost(id)
    local costs=SpellAPI("GetSpellPowerCost",id)
    if type(costs)~="table" then return nil end
    for i=1,8 do
        local row=Field(costs,i)
        if not row then break end
        if Field(row,"type")==0 then return Num(Field(row,"cost")) end
    end
end
local function Aura(key)
    if Call(C_Secrets and C_Secrets.ShouldAurasBeSecret)==true then return nil end
    local unknown=false
    for i=1,40 do
        local a,ok=Call(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex,"target",i,
            key=="mark" and "HARMFUL" or "HARMFUL|PLAYER")
        if not ok then return nil end
        if a==nil then if unknown then return nil end;return false end
        local id,readable=Field(a,"spellId")
        if not readable then unknown=true
        elseif id and ns.byID[id]==key then
            local expires=Num(Field(a,"expirationTime"))
            return true,expires and expires>0 and math.max(0,expires-Now()) or nil
        end
    end
    return nil -- bounded/partial enumeration cannot prove absence.
end
local RecordMark
local function TargetIdentity()
    local guid=Call(UnitGUID,"target")
    local name,realm=Pair(UnitName,"target")
    if type(guid)~="string" or type(name)~="string" then return nil end
    return {guid=guid,name=name,full=type(realm)=="string" and realm~="" and name.."-"..realm or name}
end
-- Hunter's Mark lasts two minutes. Records are keyed by target GUID and
-- survive target switches. They are written by this player's paired casts,
-- and by a readable debuff whose remaining time is also readable (any
-- hunter's). A Mark seen without a readable end writes nothing.
local MARK_DURATION=120
local MARK_REST=8
function RecordMark(guid,expires,now)
    ns.markSeen[guid]=expires
    local count,oldest,oldestAt=0,nil,nil
    for k,v in pairs(ns.markSeen) do
        if v<=now then ns.markSeen[k]=nil
        else
            count=count+1
            if not oldestAt or v<oldestAt then oldest=k;oldestAt=v end
        end
    end
    if count>32 and oldest then ns.markSeen[oldest]=nil end
end
function ns.TargetChanged()
    if ns.TraceTarget then pcall(ns.TraceTarget,Now()) end
    ns.ResetStingRetry()
    ns.generation=ns.generation+1;ns.inferred={};ns.pending={};ns.attempts={};ns.meleeSince=nil;ns.lastAuto=nil
    if ns.ClearRotation then ns.ClearRotation() end
end
-- Until a provisional press is settled the game may still report the spell and
-- its family as ready: do not offer them meanwhile.
local function FenceProvisional(key)
    local untilTime=ns.ClockProvisional(key) and ns.ClockProvisionalEnd() or nil
    for _,member in ipairs(ns.family[key] or {key}) do ns.cooldownCache[member]=nil;ns.fences[member]=untilTime end
end
function ns.Sent(unit,targetName,guid,id)
    unit=ns.Clean(unit);targetName=ns.Clean(targetName);guid=ns.Clean(guid);id=ns.Clean(id)
    if unit=="player" and type(id)=="number" then
        local k=ns.byID[id]
        if k and k~="auto" then ns.fillPendingUntil=Now()+.6 end
    end
    if unit~="player" or type(guid)~="string" or type(id)~="number" then return end
    local key=ns.byID[id]
    if key and key~="auto" and not ns.burstOption[key] then
        local at=Now()
        if ns.ClockSent(key,at,ns.family[key],guid) then
            -- No cast bar will announce this one: the press itself is the action.
            ns.actionSerial=(ns.actionSerial or 0)+1;ns.lastActionAt=at;ns.lastActionKey=key
            FenceProvisional(key)
        end
        -- A request aimed at a differently named unit is not for the current target.
        local current=Call(UnitName,"target")
        local elsewhere=type(targetName)=="string" and type(current)=="string" and targetName~=current
        ns.sentCasts[guid]={key=key,at=at,generation=ns.generation,name=targetName,elsewhere=elsewhere}
        local n=0;for k,v in pairs(ns.sentCasts) do n=n+1;if at-v.at>10 or n>16 then ns.sentCasts[k]=nil end end
        if ns.TraceEvent then pcall(ns.TraceEvent,"sent",key,at) end
    end
    if key~="mark" and key~="sting" then return end
    local target=TargetIdentity()
    if not target or not targetName then return end
    if targetName~=target.name and targetName~=target.full then return end
    local retrySafe=true
    for _,token in ipairs({"mouseover","focus"}) do
        local otherName=Call(UnitName,token);local otherGUID=Call(UnitGUID,token)
        if otherName==target.name and otherGUID and otherGUID~=target.guid then return end
        if key=="sting" and Call(UnitExists,token)~=false and otherGUID~=target.guid
            and (not otherName or otherName==target.name) then retrySafe=false end
    end
    ns.pending[guid]={key=key,retrySafe=retrySafe,target=target.guid,generation=ns.generation,at=Now()}
    local n=0;for k,v in pairs(ns.pending) do
        n=n+1;if Now()-v.at>10 or n>16 then ns.pending[k]=nil end
    end
end
function ns.Succeeded(unit,guid,id)
    unit=ns.Clean(unit);guid=ns.Clean(guid);id=ns.Clean(id)
    if unit~="player" or type(id)~="number" then return end
    local key=ns.byID[id]
    if not key then
        ns.ClockOther(Now())
        if ns.TraceEvent then pcall(ns.TraceEvent,"other",id,Now()) end;return
    end
    local now=Now()
    if key~="auto" and type(guid)=="string" then
        if ns.seenSuccess[guid] and now-ns.seenSuccess[guid]<=10 then return end
        ns.seenSuccess[guid]=now;TrimRecords(ns.seenSuccess,now)
    end
    if (key=="hawk" or key=="arcane") and ns.hawkState and ns.hawkState.lastSuccess
        and now>=ns.hawkState.lastSuccess and now-ns.hawkState.lastSuccess<.15 then return end
    if key~="auto" and ns.TraceCast then pcall(ns.TraceCast,key,now) end
    local timer=ns.TimerKey(key,id)
    RecordShotTimer(timer,id,now)
    local isBurst=ns.burstOption[key]~=nil
    local provisional=ns.ClockProvisional(key)
    if not isBurst and key~="auto" then
        ns.ClockCast(timer,now,ns.family[timer])
        ns.lastPaid={key=key,id=id,timer=timer,at=now}
    end
    for _,k in ipairs(ns.family[timer] or {timer}) do
        ns.cooldownCache[k]=nil;ns.fences[k]=now+(isBurst and 1 or 0.25)
        if not isBurst and key~="auto" then ns.successAt[k]=now end
    end
    if isBurst then ns.lastBurstAt=now
    elseif key~="auto" then
        -- A provisional press was already counted as the action when it was sent.
        if not provisional then ns.actionSerial=(ns.actionSerial or 0)+1 end
        ns.lastActionAt=now
        ns.lastActionKey=(key~="mark" and key~="sting") and key or nil
        if key=="sniper" and timer~=ns.TimerKey(key,ns.known[key]) then ns.lastActionKey="otherRank" end
    end
    if key=="hawk" or key=="arcane" then
        if ns.hawkState then ns.HawkTracker.Success(ns.hawkState,key,now);ns.hawks=ns.hawkState.records;ns.SaveHawks() end
    elseif key=="auto" then ns.lastAuto=now end
    if type(guid)~="string" then return end
    if key=="mark" then
        -- Where this player's own Mark went: the target selection it was sent
        -- in, and the target's identity where that is readable.
        local out,sent=ns.sentCasts[guid],ns.pending[guid]
        -- Sent at a differently named unit (focus, mouseover): held, but not by this target.
        local away=out and out.elsewhere
        ns.markHeld={at=now,expires=now+MARK_DURATION,generation=away and -1 or (out and out.generation or ns.generation),
            guid=not away and sent and sent.key=="mark" and sent.target or nil}
    end
    if key=="mark" and type(Call(UnitGUID,"target"))~="string" then
        -- No target identity (instances): remember the Mark for this target
        -- selection only, and only for a cast that was sent during it.
        local out=ns.sentCasts[guid]
        local name=Call(UnitName,"target")
        if out and out.key=="mark" and not out.elsewhere and out.generation==ns.generation and now-out.at<=10
            and not (type(out.name)=="string" and type(name)=="string" and out.name~=name) then
            ns.markSelection={generation=ns.generation,expires=now+MARK_DURATION}
        end
    end
    ns.sentCasts[guid]=nil
    local sent=ns.pending[guid];ns.pending[guid]=nil
    if not sent or sent.key~=key or sent.generation~=ns.generation or now-sent.at>10 then return end
    local target=TargetIdentity()
    if target and target.guid==sent.target then
        if key=="sting" then
            ns.inferred[key]={expires=now+15,target=target.guid,generation=ns.generation}
            if sent.retrySafe and ns.db.stingEnabled and not ns.stingConflict then ns.StingCastObserved(now) end
            return
        end
        local previous=ns.attempts[key]
        ns.attempts[key]={at=now,failures=previous and previous.failures or 0,
            pauseUntil=previous and previous.pauseUntil or 0,checked=false}
        if key=="mark" then RecordMark(target.guid,now+MARK_DURATION,now) end
    end
end
local function AuraState(key,now,observe)
    local active,remaining=Aura(key)
    if key=="sting" and observe then ns.ObserveStingResult(now,active) end
    local attempt=ns.attempts[key]
    if key=="mark" then
        -- A readable debuff list is the truth and also seeds the record used
        -- while it is hidden in combat.
        local guid=Call(UnitGUID,"target")
        if type(guid)~="string" then guid=nil end
        if active==true then
            if guid and remaining then RecordMark(guid,now+remaining,now) end
        elseif active==false then
            if guid then ns.markSeen[guid]=nil end
            -- Readably gone from the target it was cast on: nothing is held any more.
            local held=ns.markHeld
            if held and ((guid and held.guid==guid) or (not held.guid and held.generation==ns.generation)) then ns.markHeld=nil end
        else
            if not guid then
                local record=ns.markSelection
                if record and record.generation==ns.generation and record.expires>now then return true,true,false,record.expires-now end
                return false,true,false
            end
            local expires=ns.markSeen[guid]
            if expires and expires>now then return true,true,false,expires-now end
            ns.markSeen[guid]=nil
            return false,true,false
        end
    end
    if active==true then ns.attempts[key]=nil;return true,false,false,remaining end
    if active==false and attempt then
        if not attempt.checked and now-attempt.at>=2 then
            attempt.checked=true;attempt.failures=math.min(2,attempt.failures+1)
            if attempt.failures>=2 then attempt.pauseUntil=now+20 end
        end
        return false,false,now<attempt.pauseUntil
    end
    if active~=nil then return active,false,false end
    local estimate=ns.inferred[key];local target=TargetIdentity()
    if estimate and target and target.guid==estimate.target and estimate.generation==ns.generation then
        return now<estimate.expires,true
    end
    return nil,false
end
local function ProbeRange(spells,keys)
    local yes,no,unknown,any=false,false,false,false
    for _,key in ipairs(keys) do
        local p=spells[key]
        if p then
            any=true
            if p.range==true then yes=true elseif p.range==false then no=true else unknown=true end
        end
    end
    if yes and not no then return true end
    if any and no and not yes and not unknown then return false end
    return nil -- Conflicting explicit probes and unknown-only evidence are not a distance proof.
end
-- Creature type ID -> hunter tracking spell ID. Read the active build independently
-- of the rotation profile, since MM and BM hunters can purchase Survival talents.
local trackingSpells={[1]=1494,[2]=19879,[3]=19878,[4]=19880,[5]=19882,[6]=19884,[7]=19883}
local trackingCache={}
ns.trackingCache=trackingCache
local function TalentConfig()
    local spec=C_SpecializationInfo
    local config
    if spec and spec.GetActiveSpecGroup and spec.GetCombatConfigIDForSpecGroup then
        local group,ok=Call(spec.GetActiveSpecGroup)
        if not ok then return false end
        if type(group)=="number" then
            config,ok=Call(spec.GetCombatConfigIDForSpecGroup,group)
            if not ok then return false end
        end
    end
    if config==nil then config=Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID) end
    if not Num(config) or config<=0 then return false end
    return config
end
-- Only a complete, committed three-way read can establish a point leader.
local treesByGroup={[11372]="bm",[11371]="mm",[11370]="sv"}
function ns.ReadTree()
    local config=TalentConfig()
    local t=C_Traits
    if not config or not t then return end
    if t.ConfigHasStagedChanges and Call(t.ConfigHasStagedChanges,config)~=false then return ns.pointSpec end
    local tree=Num(Field(Field(Call(t.GetConfigInfo,config),"treeIDs"),1))
    if not tree then return end
    local groups=Call(t.GetGroupDisplayInfoByTreeID,tree)
    local ids,seen={},{}
    for i=1,16 do
        local row=Field(groups,i)
        if not row then break end
        local id=Num(Field(row,"groupID"))
        if treesByGroup[id] and not seen[id] then ids[#ids+1]=id;seen[id]=true end
    end
    if #ids~=3 then return end
    local spend=Call(t.GetGroupCurrencyInfo,config,ids)
    local best,lead=0,"generic"
    for i=1,3 do
        local row=Field(spend,i)
        local id=Num(Field(row,"traitNodeGroupID"))
        local points=Num(Field(Field(Field(row,"currencyInfos"),1),"spent"))
        if not seen[id] or not points or points<0 or points%1~=0 then return end
        seen[id]=nil
        if points>best then best,lead=points,treesByGroup[id]
        elseif points==best then lead="generic" end
    end
    return lead
end
local function ImprovedTracking()
    local config=TalentConfig();if not config then return false end
    local node=Call(C_Traits and C_Traits.GetNodeInfo,config,104996)
    local rank=Num(Field(node,"activeRank"))
    return Field(node,"ID")==104996 and Field(Field(node,"activeEntry"),"entryID")==129660
        and rank~=nil and rank>=1 and rank<=5 and rank==math.floor(rank)
end
-- Improved Arcane Shot (talent spell 19454): 0.3 s off Arcane Shot per rank.
-- Read out of combat by walking the active talent tree; nil when unreadable.
local ARCANE_TALENT=19454
local function ArcaneCut()
    local config=TalentConfig();if not config then return nil end
    local traits=C_Traits;if not traits then return nil end
    local info=Call(traits.GetConfigInfo,config)
    local trees=Field(info,"treeIDs");if type(trees)~="table" then return nil end
    local seen=0
    for _,tree in ipairs(trees) do
        local nodes=Call(traits.GetTreeNodes,tree)
        if type(nodes)=="table" then
            for _,node in ipairs(nodes) do
                seen=seen+1;if seen>400 then return nil end
                local data=Call(traits.GetNodeInfo,config,node)
                local entry=Field(Field(data,"activeEntry"),"entryID")
                local rank=Num(Field(data,"activeRank"))
                if entry and rank and rank>0 then
                    local definition=Field(Call(traits.GetEntryInfo,config,entry),"definitionID")
                    local spell=definition and Field(Call(traits.GetDefinitionInfo,definition),"spellID")
                    if spell==ARCANE_TALENT then return math.min(1.5,rank*0.3) end
                end
            end
        end
    end
    return seen>0 and 0 or nil
end
-- C_Item.GetItemInfo returns the set ID at position 16.
local function SetID(item) return (select(16,C_Item.GetItemInfo(item))) end
local function FivePieces()
    if not (C_Item and C_Item.GetItemInfo and GetInventoryItemID) then return false end
    local count=0
    for _,slot in ipairs({1,3,5,7,8,10}) do
        local item=Num(Call(GetInventoryItemID,"player",slot))
        if item and Call(SetID,item)==2101 then count=count+1 end
    end
    return count>=5
end
local clockConfigAt
-- Out of combat only: talent and base cooldowns for the player's own clock.
local function RefreshClockConfig(now,combat)
    if combat or (clockConfigAt and now-clockConfigAt<5) then return end
    clockConfigAt=now
    ns.ClockEquipment(FivePieces())
    local cut=ArcaneCut()
    ns.clockTalent=cut
    ns.ClockConfig(cut and cut>0 and cut or nil)
    for _,key in ipairs({"sniper","volley"}) do
        local id=ns.known[key]
        local base=id and Num((Pair(GetSpellBaseCooldown,id)))
        if base and base>=1000 and base<=600000 then ns.ClockBase(ns.TimerKey(key,id),base/1000) end
    end
end
local creatureBySpell={}
for kind,spell in ipairs(trackingSpells) do creatureBySpell[spell]=kind end

-- Only public menu data enters this table. An active/ambiguous category has
-- no image. Missing spellID on a normal non-spell filter is valid.
local function InactiveTrackingIcons()
    local map=C_Minimap
    local count=Num(Call(map and map.GetNumTrackingTypes))
    if not count or count<1 or count>128 or count~=math.floor(count) then return nil end
    local icons,seen={},{}
    for i=1,count do
        local row=Call(map.GetTrackingInfo,i)
        if type(row)~="table" then return nil end
        local id,ok=Field(row,"spellID")
        if not ok then return nil end
        local kind=creatureBySpell[id]
        if kind then
            local texture=Num(Field(row,"texture"))
            if not seen[kind] and Field(row,"active")==false and texture and texture>0 then
                icons[kind]=texture
            else
                icons[kind]=nil
            end
            seen[kind]=true
        end
    end
    return icons
end
function ns.InvalidateTracking(talent)
    trackingCache.nextScan=nil;trackingCache.icons=nil
    if talent then trackingCache.nextTalent=nil end
    if ns.HideTracking then ns.HideTracking() end
end
function ns.TrackingIcon(s)
    trackingCache.spell=nil
    if not ns.db.trackingReminder or not s.target or s.scanBlocked then return nil end
    local now=s.now
    if not trackingCache.nextTalent or now>=trackingCache.nextTalent then
        trackingCache.talented=ImprovedTracking()
        trackingCache.nextTalent=now+2
    end
    if not trackingCache.talented then return nil end
    if not trackingCache.nextScan or now>=trackingCache.nextScan then
        trackingCache.icons=InactiveTrackingIcons()
        trackingCache.nextScan=now+.25
    end
    local icons=trackingCache.icons
    if not icons or not next(icons) then return nil end
    local ok,_,kind=pcall(UnitCreatureType,"target")
    if not ok then return nil end
    if issecretvalue and issecretvalue(kind) then
        -- Display sink only: do not store or inspect this value or the
        -- resulting layout. The snapshot contains only public menu images.
        if ns.SetTrackingDisplayValue and ns.SetTrackingDisplayValue(kind) then
            s.nativeTrackingIcons=icons
        end
        return nil
    end
    trackingCache.spell=trackingSpells[kind]
    return icons[kind]
end
local trackingTalentEvents={PLAYER_ENTERING_WORLD=true,PLAYER_TALENT_UPDATE=true,ACTIVE_TALENT_GROUP_CHANGED=true,
    CHARACTER_POINTS_CHANGED=true,SPELLS_CHANGED=true,TRAIT_CONFIG_UPDATED=true,TRAIT_CONFIG_LIST_UPDATED=true}
local nextIdleSample
function ns.Snapshot(observeSting,periodic)
    local now=Now();local db=ns.db
    ns.ResolvePendingScan()
    ns.ReadHawkSlots()
    local s={now=now,spells={},spec=ns.Profile(),targets=db.targets,targetsManual=ns.singleLock and 1 or db.targets,aoeVolley=db.aoeVolley,
        cooldowns=db.cooldowns,hawks={},readiness=false,stingEnabled=db.stingEnabled}
    for _,h in ipairs(ns.hawks) do s.hawks[#s.hawks+1]={arrives=h.arrives,expires=h.expires} end
    s.hawkPhase=ns.hawkState and ns.hawkState.phase
    s.hawkUnknown=not ns.known.hawk and ns.unknownSpells and ns.unknownSpells.hawk
    s.arcaneUnknown=not ns.known.arcane and ns.unknownSpells and ns.unknownSpells.arcane
    s.scanBlocked=ns.talentSwitchPending==true or (ns.retryBook~=nil and not next(ns.known));s.mmSniper=db.mmSniper
    s.basicHawk=s.spec=="generic" and ns.known.hawk~=nil
    s.generation=ns.generation;s.actionSerial=ns.actionSerial or 0
    s.lastActionAt=ns.lastActionAt;s.lastActionKey=ns.lastActionKey;s.lastBurstAt=ns.lastBurstAt
    s.selectionBlockedUntil=now
    for key,untilTime in pairs(ns.fences) do
        if key~="auto" and not ns.burstOption[key] and ns.known[key] and untilTime>s.selectionBlockedUntil then
            s.selectionBlockedUntil=untilTime
        end
    end
    s.burstRacial=db.burstRacial;s.burstRapid=db.burstRapid;s.burstWrath=db.burstWrath
    s.markReminder=db.markReminder
    -- A timing override replaces the old pair of phase filters. Target type,
    -- coverage, backoff and the decision to suggest Mark stay in MarkCue.
    s.classification=Call(UnitClassification,"target");s.targetInCombat=Call(UnitAffectingCombat,"target")
    if s.classification~="worldboss" and db.markReminder=="priority" then
        for i=1,5 do
            if Call(UnitIsUnit,"target","boss"..i)==true then s.bossTarget=true;break end
        end
    end
    s.inCombat=ns.enteringCombat==true or Call(InCombatLockdown)==true
    RefreshClockConfig(now,s.inCombat)
    local dead=Call(UnitIsDeadOrGhost,"player")
    local feigning=Call(UnitIsFeignDeath,"player")
    s.playerAlive=dead==false and feigning~=true
    -- Ammunition slot. An empty slot reads as "no item" (its count then reads
    -- 1), so an ID must have been seen before that is taken as "ran out".
    local ammoID,ammoRead=Call(GetInventoryItemID,"player",0)
    if type(ammoID)=="number" then ns.ammoSeen=true;s.noAmmo=Call(GetInventoryItemCount,"player",0)==0
    elseif ammoRead and ammoID==nil then s.noAmmo=ns.ammoSeen==true end
    -- PLAYER_DEAD is authoritative. A snapshot cannot distinguish Feign Death
    -- when the dedicated predicate is missing or protected, so retain history.
    if dead==true and feigning==false then ns.ResetHawks(0);s.hawks={};s.hawkPhase=0 end
    local exists=Call(UnitExists,"target")
    local down=Call(UnitIsDeadOrGhost,"target")
    local human=Call(UnitIsPlayer,"target")
    local attack=Call(UnitCanAttack,"player","target")
    if not s.playerAlive then s.targetReason="玩家未存活或假死"
    elseif exists~=true then s.targetReason=exists==false and "未选目标" or "目标存在状态未知"
    elseif down~=false then s.targetReason=down and "目标已死亡" or "目标生死未知"
    elseif human~=false then s.targetReason=human and "目标是玩家" or "目标类型未知"
    elseif attack~=true then s.targetReason=attack==false and "目标不可攻击" or "攻击资格未知" end
    s.target=s.targetReason==nil
    local permitted=ns.Visibility.open(db,"mark",s)
    s.markInCombat=permitted;s.markOut=permitted
    if ns.TrackVisible(db,s) then s.trackingIcon=ns.TrackingIcon(s) end
    local cast,castOK,castKey,castRemaining,castStartedAt,castID,castHint=CastInfo(now)
    local channel,channelOK=Call(UnitChannelInfo,"player")
    s.casting=not castOK or not channelOK or cast~=nil or channel~=nil
    if channelOK and channel==nil and castOK then
        s.castHint=castHint;s.castKey=castKey;s.castRemaining=castRemaining;s.castStartedAt=castStartedAt;s.castID=castID
    end
    local speed=Num(Call(GetUnitSpeed,"player"));if speed then s.moving=speed>0
    else
        local moving=Call(IsPlayerMoving)
        if type(moving)=="boolean" then s.moving=moving end
    end
    ns.ClockTick(now,s.casting)
    s.mana=Num(Call(UnitPower,"player",0));s.maxMana=Num(Call(UnitPowerMax,"player",0))
    local _,regen=Pair(GetManaRegen);s.regen=Num(regen)
    s.pet=Call(UnitExists,"pet")==true and Call(UnitIsDeadOrGhost,"pet")==false
    local gcd=Cooldown(61304)
    local gcdObject,gcdZero,gcdTime=Duration(61304,false)
    -- Supplement missing GCD flags only with consistent, readable native facts.
    if gcd.active==nil and gcd.enabled~=false then
        if gcdTime~=nil and (gcdZero==nil or gcdZero==(gcdTime==0)) then
            gcd.active=gcdTime>0
        elseif gcdTime==nil and gcdZero~=nil then
            gcd.active=not gcdZero
        end
    end
    gcd.remaining=gcdTime or Remaining(gcd,now)
    if gcd.active==false then estimatedGCD=nil end
    if gcd.active==true and not gcd.remaining and estimatedGCD and estimatedGCD>now then
        gcd.remaining=estimatedGCD-now;gcd.estimated=true
    end
    if gcd.active==nil and gcd.enabled~=false then
        -- The shared cooldown is not readable on this client: time it ourselves.
        local due,running=ns.ClockOtherDue(now),ns.ClockOtherRunning(now)
        if due or running then
            local flags={}
            for _,key in ipairs(ns.futureKeys) do
                if ns.known[key] then flags[ns.TimerKey(key,ns.known[key])]=Cooldown(ns.known[key]).active end
            end
            if due then ns.ClockOtherJudge(now,flags)
            else for _,active in pairs(flags) do if active==false then ns.ClockOtherOver(now);break end end end
        end
        local left,started=ns.ClockGCD(now)
        gcd.clock=true;gcd.active=left>0;gcd.remaining=left>0 and left or nil;gcd.start=started
    end
    -- Whatever the game reports, a global cooldown the addon timed itself has a
    -- known start and end: use them for the sweep.
    if gcd.active==true and not gcd.remaining then
        local left,started=ns.ClockGCD(now)
        if left>0 then gcd.remaining=left;gcd.start=started end
    end
    if gcd.clock then
        local extra=supplement(gcd,now)
        if gcd.source then gcdObject=extra end
    else busySince=nil;referenceStart=nil end
    s.gcdSource=gcd.source or (gcd.clock and "clock" or 61304)
    s.gcdClock=gcd.clock
    s.gcdEstimated=gcd.estimated
    s.gcd=gcd.active==true;s.gcdKnown=gcd.active~=nil;s.gcdStart=gcd.start;s.gcdRemaining=gcd.remaining;s.gcdDuration=gcdObject
    local showBurst=ns.BurstVisible(db,s) and s.playerAlive and not s.scanBlocked
    -- Keep GCD, cast, target, aura and resource history live. Recheck the
    -- full book once per second for cooldown corrections while resting.
    local resting=periodic and exists==false and not s.inCombat and not s.casting
        and not db.probe and not ns.preview and not showBurst
    local skip=resting and nextIdleSample and now<nextIdleSample and now>=nextIdleSample-1
    if not resting then nextIdleSample=nil
    elseif not skip then nextIdleSample=now+1 end
    for key,id in pairs(skip and {} or ns.known) do
        local toggle=ns.burstOption[key]
        if toggle and not (showBurst and ns.BurstVisible(db,s,key)) then
            s.spells[key]={id=id,burstReason="当前显示条件未满足"}
        else
            local sample=toggle and Cooldown(id) or nil
            local ready,remaining,oom,usable,burstReady,facts=Availability(key,id,gcd,now,sample)
            local burstReason
            if ns.burstOption[key] then burstReady,burstReason=BurstAvailability(key,id,gcd,now,usable,oom,sample) end
            local range,rangeReadable=SpellAPI("IsSpellInRange",id,"target")
            if rangeReadable and range==nil and (key=="sniper" or key=="aimed" or key=="arcane" or key=="mark") then
                local name=SpellAPI("GetSpellName",id)
                if type(name)=="string" then range=SpellAPI("IsSpellInRange",name,"target") end
            end
            if s.spec=="mm" and (key=="aimed" or key=="sniper") then
                facts.castMS=Num(Field(SpellAPI("GetSpellInfo",id),"castTime"))
                facts.instant=facts.castMS==0
            end
            -- Base cooldown ignores talented reductions. Do not sort MM by it.
            if s.spec=="mm" and facts.estimated and not gcd.clock then remaining=nil;facts.estimated=nil end
            s.spells[key]={id=id,ready=ready,remaining=remaining,oom=oom,range=range,usable=usable,burstReady=burstReady,burstReason=burstReason,
                queued=Call(IsCurrentSpell,id),cost=Cost(id),succeededAt=ns.successAt[ns.TimerKey(key,id)]}
            for k,v in pairs(facts or {}) do s.spells[key][k]=v end
            if key=="mark" and range==false and db.rangeAlert then
                local info=SpellAPI("GetSpellInfo",id)
                local min,max=Num(Field(info,"minRange")),Num(Field(info,"maxRange"))
                s.spells.mark.wideProbe=min==0 and max and max>=35
            end
            if key~="auto" and ready~=nil then s.readiness=true end
        end
    end
    s.melee=ProbeRange(s.spells,{"raptor","mongoose","strider"})
    s.ranged=ProbeRange(s.spells,{"arcane","auto"})
    -- Read the actual spell ranges, not the recommendation or its cooldown.
    local arc,sni=s.spells.arcane,s.spells.sniper
    if db.rangeAlert and s.target and s.spec=="mm" and arc and arc.range==false and sni and sni.range==true then
        local a,b=SpellAPI("GetSpellInfo",arc.id),SpellAPI("GetSpellInfo",sni.id)
        local amin,amax=Num(Field(a,"minRange")),Num(Field(a,"maxRange"))
        local bmin,bmax=Num(Field(b,"minRange")),Num(Field(b,"maxRange"))
        s.longShot=amin and amin>0 and bmin==amin and amax and amax>amin and bmax and bmax>amax or false
    end
    s.targets=ns.EffectiveTargets(s)
    if s.melee==true then ns.meleeSince=ns.meleeSince or now;s.meleeDwell=now-ns.meleeSince
    else ns.meleeSince=nil end
    s.sinceAuto=ns.lastAuto and now-ns.lastAuto
    s.markLead=db.markLead
    s.mark,s.markEstimated,s.markBackoff,s.markRemaining=AuraState("mark",now)
    local held=ns.markHeld
    if held and (held.expires<=now or (ns.markRestAt and held.at<=ns.markRestAt and now-ns.markRestAt>=MARK_REST)) then
        -- Only a Mark from the fight that ended; one cast since is for the next pull.
        ns.markHeld=nil;held=nil
    end
    s.markElsewhere=false
    if held and db.markOnce and s.mark~=true then
        local guid=Call(UnitGUID,"target")
        if type(guid)=="string" and held.guid then s.markElsewhere=guid~=held.guid
        else s.markElsewhere=held.generation~=ns.generation end
    end
    local stingActive,stingEstimated,unused,stingRemaining=AuraState("sting",now,observeSting)
    s.sting,s.stingEstimated,s.stingRemaining=stingActive,stingEstimated,stingRemaining
    s.markPending=ns.attempts.mark~=nil and now-ns.attempts.mark.at<2
    s.stingQuietReason=ns.StingQuietReason(now)
    if db.fillMode~="off" and db.mmSniper and s.spec=="mm" and ns.known.sniper==1310786 then
        local ok,candidate,why=pcall(ns.ReadFiller,s,feigning,Cost)
        if ok then s.filler=candidate;s.fillReason=why else s.fillReason="读取二级状态失败" end
    end
    return s
end
local events=CreateFrame("Frame")
ns.events=events
ns.missingEvents={}
local function Register(method,event,...)
    local ok=pcall(method,events,event,...)
    if not ok then ns.missingEvents[#ns.missingEvents+1]=event end
end
for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_TARGET_CHANGED","PLAYER_DEAD",
    "PLAYER_EQUIPMENT_CHANGED","SPELLS_CHANGED","PLAYER_TALENT_UPDATE","CHARACTER_POINTS_CHANGED","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED",
    "UI_SCALE_CHANGED","DISPLAY_SIZE_CHANGED","SPELL_UPDATE_COOLDOWN","PLAYER_TOTEM_UPDATE","PLAYER_LOGOUT","ACTIVE_TALENT_GROUP_CHANGED",
    "GROUP_ROSTER_UPDATE","UNIT_PET","MINIMAP_UPDATE_TRACKING","TRAIT_CONFIG_UPDATED","TRAIT_CONFIG_LIST_UPDATED"}) do Register(events.RegisterEvent,event) end
for _,event in ipairs({"UNIT_SPELLCAST_START","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_FAILED_QUIET"}) do
    Register(events.RegisterUnitEvent,event,"player")
end
Register(events.RegisterUnitEvent,"UNIT_SPELLCAST_SENT","player")
Register(events.RegisterUnitEvent,"UNIT_SPELLCAST_SUCCEEDED","player")
local function Event(_,event,...)
    -- Event name is also sanitized before use, just like event payloads.
    event=ns.Clean(event);if not event then return end
    if event=="PLAYER_LOGIN" then
        local _,class=Pair(UnitClass,"player")
        local ok,_,_,_,interface=pcall(GetBuildInfo)
        interface=ns.Clean(interface)
        if not ok or class~="HUNTER" or type(interface)~="number" or interface<16000 or interface>=20000 then return end
        ns.db=ns.LoadProfile()
        ns.ResetHawks(nil)
        if ns.HawkTracker then ns.hawkState=ns.HawkTracker.Restore(FCCHawkState,Now(),Num(Call(GetServerTime))) or ns.hawkState end
        ns.hawks=ns.hawkState and ns.hawkState.records or {};ns.ScanSpells();ns.ReadHawkSlots(nil,true)
        if ns.CreateUI then ns.CreateUI() end
        if ns.InitSting then ns.InitSting() end
        if ns.InitPrep then pcall(ns.InitPrep) end
        if ns.InitTrueshot then pcall(ns.InitTrueshot) end
        if ns.InitHawkBars then pcall(ns.InitHawkBars) end
        if ns.InitSwingBar then pcall(ns.InitSwingBar) end
        if ns.InitOptions then ns.InitOptions() end
        ns.started=true
        return
    end
    if not ns.db then return end
    if event=="PLAYER_LOGOUT" or event=="PLAYER_REGEN_DISABLED" then
        if ns.RollbackPosition then ns.RollbackPosition() end
        if event=="PLAYER_LOGOUT" then ns.Profiles.Save() end
    end
    if ns.TraceBoundary and ns.db.probe and (event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_ENTERING_WORLD"
        or event=="PLAYER_LOGOUT" or event=="ACTIVE_TALENT_GROUP_CHANGED" or event=="PLAYER_DEAD") then
        pcall(ns.TraceBoundary,event,Now())
    end
    if event=="PLAYER_REGEN_DISABLED" or event=="PLAYER_REGEN_ENABLED" then ns.refreshShot=true end
    if event=="PLAYER_TARGET_CHANGED" or event=="UNIT_SPELLCAST_SUCCEEDED" or event=="UNIT_SPELLCAST_START"
        or event=="UNIT_SPELLCAST_STOP" or event=="UNIT_SPELLCAST_INTERRUPTED" then ns.refreshShot=true end
    if event=="ACTIVE_TALENT_GROUP_CHANGED" then
        ns.pointSpec=nil;ns.ClockSwitch(Now())
    elseif event=="PLAYER_DEAD" or event=="PLAYER_ENTERING_WORLD" then
        estimatedEnds={};estimatedGCD=nil;ns.ClockReset()
    end
    if event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_FAILED_QUIET" then
        local _,guid,id=...
        guid=ns.Clean(guid);id=ns.Clean(id);local key=type(id)=="number" and ns.byID[id] or nil
        if key then
            if ns.ClockProvisional(key) then ns.ClockFailed(key,Now(),guid);FenceProvisional(key) end
            ns.refreshShot=true
        end
    end
    if event=="UNIT_SPELLCAST_START" or event=="UNIT_SPELLCAST_INTERRUPTED" then
        local _,guid,id=...
        guid=ns.Clean(guid);id=ns.Clean(id);local key=type(id)=="number" and ns.byID[id] or nil
        local at=Now()
        if event=="UNIT_SPELLCAST_START" then
            if key and key~="auto" and not ns.burstOption[key] then ns.ClockStart(ns.TimerKey(key,id),at) end
        else
            if key and ns.ClockProvisional(key) then ns.ClockFailed(key,at,guid);FenceProvisional(key)
            else ns.ClockInterrupt(key and ns.TimerKey(key,id),at) end
        end
        if ns.TraceEvent then pcall(ns.TraceEvent,event=="UNIT_SPELLCAST_START" and "start" or "fail",key or "other",at) end
    end
    if trackingTalentEvents[event] or event=="PLAYER_EQUIPMENT_CHANGED" then clockConfigAt=nil end
    if event=="PLAYER_EQUIPMENT_CHANGED" then
        ns.ClockEquipment(false)
        RefreshClockConfig(Now(),ns.LayoutLockedByCombat())
    end
    if event=="PLAYER_REGEN_ENABLED" then clockConfigAt=nil end
    if trackingTalentEvents[event] or event=="PLAYER_TARGET_CHANGED" or event=="MINIMAP_UPDATE_TRACKING" then
        ns.InvalidateTracking(trackingTalentEvents[event])
    end
    if event=="GROUP_ROSTER_UPDATE" or event=="UNIT_PET" then ns.ResetTargets(false);return end
    if event=="PLAYER_TARGET_CHANGED" then
        ns.ResetTargets(false)
    elseif event=="PLAYER_DEAD" or event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_REGEN_DISABLED" then ns.ResetTargets() end
    if event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_ENTERING_WORLD" then ns.enteringCombat=nil end
    -- The fight is over: the next pull gets its own Mark reminder. Field
    -- 2026-12-15: Feign Death drops combat for a second or two in the middle of
    -- a fight, so leaving combat only counts once it has lasted MARK_REST seconds.
    if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_DEAD" then ns.markHeld=nil;ns.markRestAt=nil
    elseif event=="PLAYER_REGEN_ENABLED" then ns.markRestAt=Now()
    elseif event=="PLAYER_REGEN_DISABLED" then ns.markRestAt=nil end
    if event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_REGEN_DISABLED" then ns.layoutRefreshPending=true end
    if event=="PLAYER_REGEN_DISABLED" then
        ns.enteringCombat=true -- Lockdown can still be false inside this event callback.
        ns.ResolvePendingScan()
        if ns.EndPreview then ns.EndPreview() end
        if ns.RefreshOptions then ns.RefreshOptions() end
    elseif event=="UI_SCALE_CHANGED" or event=="DISPLAY_SIZE_CHANGED" then
        if ns.ApplyUI then ns.ApplyUI() end
        if ns.RefreshOptions then ns.RefreshOptions() end
    elseif event=="UNIT_SPELLCAST_SENT" then ns.Sent(...)
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" then ns.Succeeded(...)
    elseif event=="SPELL_UPDATE_COOLDOWN" then ns.CooldownEvent();ns.refreshCooldown=true
    elseif event=="PLAYER_TARGET_CHANGED" then ns.TargetChanged()
    elseif event=="PLAYER_LOGOUT" then
        ns.SaveHawks()
    elseif event=="PLAYER_TOTEM_UPDATE" then local slot=...;ns.ReadHawkSlots(slot,true)
    elseif event=="PLAYER_DEAD" then ns.ResetTracking(true);ns.SaveHawks()
    elseif event=="PLAYER_ENTERING_WORLD" then
        ns.markSeen={}
        local initial,reloading=...;initial=ns.Clean(initial);reloading=ns.Clean(reloading)
        if initial==true and reloading~=true then ns.ResetHawks(0) end
        ns.ResetTracking();ns.ScanSpells();ns.ReadHawkSlots(nil,true)
    elseif event=="ACTIVE_TALENT_GROUP_CHANGED" then ns.ScanSpells(true,true)
    elseif event=="TRAIT_CONFIG_UPDATED" or event=="TRAIT_CONFIG_LIST_UPDATED" then
        if not ns.LayoutLockedByCombat() then ns.pointSpec=ns.ReadTree() else ns.scanPending=true end
    elseif event=="SPELLS_CHANGED" or event=="PLAYER_TALENT_UPDATE" or event=="CHARACTER_POINTS_CHANGED"
        or (event=="PLAYER_REGEN_ENABLED" and ns.scanPending) then ns.ScanSpells() end
    if event=="PLAYER_REGEN_ENABLED" and (ns.db.joint or ns.restoreLayout) and ns.ApplyUI then ns.restoreLayout=nil;ns.ApplyUI() end
    if event=="PLAYER_REGEN_ENABLED" and ns.RefreshOptions then ns.RefreshOptions() end
end
events:SetScript("OnEvent",function(...)
    local ok=pcall(Event,...)
    if not ok then ns.lastError=true end -- no secret-bearing error string is persisted/printed.
end)
local elapsedTotal,nextShotCheck=0,nil
events:SetScript("OnUpdate",function(_,elapsed)
    if not ns.db then return end
    elapsedTotal=elapsedTotal+elapsed
    if elapsedTotal<(ns.refreshCooldown and .05 or .1) and not ns.refreshShot and (not nextShotCheck or Now()<nextShotCheck) then return end
    elapsedTotal=0;ns.refreshShot=nil;ns.refreshCooldown=nil;nextShotCheck=nil
    local ok=pcall(function()
        local locked=ns.LayoutLockedByCombat()
        if ns.layoutRefreshPending or locked~=ns.lastLayoutLock then
            ns.layoutRefreshPending=nil;ns.lastLayoutLock=locked;if ns.RefreshOptions then ns.RefreshOptions() end
        end
        if ns.retryBook and Now()>=ns.retryBook then ns.ScanSpells(nil,nil,true)
        elseif ns.nextScan and Now()>=ns.nextScan and not locked then ns.ScanSpells() end
        local s=ns.Snapshot(true,true);local out=ns.Rotate(s)
        ns.fillStatus=out.key=="sniperTwo" and "建议二级" or
            (s.fillReason or (s.filler and "空档过短或主技能优先") or "检查射击专精、三级狙击及开关")
        -- Turn grey into colour on time instead of at the next 0.1 s tick.
        if out.grey and out.remaining and out.remaining>0 then nextShotCheck=s.now+out.remaining end
        ns.UpdateUI(s,out,true)
        if ns.Record then ns.Record.hunter(s,out,ns.lastDisplayReason) end
        if ns.ProbeTick then pcall(ns.ProbeTick,s) end
        if ns.TraceIcon then pcall(ns.TraceIcon,s,out,ns.lastDisplayReason) end
    end)
    if not ok then ns.ClearRotation();ns.lastError=true;if ns.ShowError then ns.ShowError() end end
end)
function ns.StartClass()
    Event(events,"PLAYER_LOGIN")
    return ns.db~=nil
end

end)
