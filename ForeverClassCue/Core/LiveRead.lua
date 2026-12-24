-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local A,D=n.ReadAPI,n.CombatDriver
local call,num,field,pair,spell=A.Call,A.Num,A.Field,A.Pair,A.SpellAPI
local HANDOFF=.2
local function integer(v) return num(v) and v>=0 and v%1==0 end
local function moving()
    local speed=num(call(GetUnitSpeed,"player"))
    if speed then return speed>0 end
    local m=call(IsPlayerMoving)
    if type(m)=="boolean" then return m end
end
-- Per-sample index: many class ranks share the same unit and filter.
-- Only a complete scan can establish that a spell is absent.
local function scanAuras(unit,filter)
    local index={}
    if call(C_Secrets and C_Secrets.ShouldAurasBeSecret)~=false then return index end
    local query=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    local unknown=false
    for i=1,80 do
        local row,ok=call(query,unit,i,filter)
        if not ok then break end
        if not row then index.complete=not unknown;break end
        local id=num(field(row,"spellId"))
        if id then
            local count=num(field(row,"applications"))
            local ends=num(field(row,"expirationTime"))
            index[id]={count=count,left=ends and ends>0 and math.max(0,ends-A.Now()) or nil,
                expires=ends,instance=num(field(row,"auraInstanceID"))}
        else unknown=true end
    end
    return index
end
n.PublicAuraIndex=scanAuras
-- Only a unique applicable cost is a number we can budget. Inactive
-- conditional rows are not alternatives. A second real cost is ambiguous
-- except for a declared point spender whose points are checked separately.
local function cost(id,kind,pointSpender)
    local list=spell("GetSpellPowerCost",id)
    if type(list)~="table" then return end
    local amount,resource,conditional
    for i=1,9 do
        local row,ok=field(list,i)
        if not ok then return end
        if row==nil then break end
        if i>8 or type(row)~="table" then return end
        local aura,visible=field(row,"requiredAuraID")
        if not visible or (aura~=nil and not integer(aura)) then return end
        local gated=aura and aura>0
        local enabled=not gated or field(row,"hasRequiredAura")
        if type(enabled)~="boolean" then return end
        if enabled then
            local k=num(field(row,"type"))
            if not integer(k) then return end
            if not (pointSpender and k==4) then
                local v=num(field(row,"cost"))
                local rate,valid=field(row,"costPerSec")
                local minimum,readable=field(row,"minCost")
                local pct,shown=field(row,"costPercent")
                if not valid or not readable or not shown or not v or v<0
                    or (rate~=nil and rate~=0)
                    or (minimum~=nil and (not num(minimum) or minimum<0 or minimum>v))
                    or (pct~=nil and (not num(pct) or pct<0 or pct>0 and v==0))
                    or amount~=nil then return end
                amount,resource,conditional=v,k,gated==true
            end
        end
    end
    if resource==kind or amount==0 or kind==nil then return amount,resource,conditional end
end
n.ReadAPI.PowerCost=cost
n.SpellFacts.budgetCost=cost
local function known(id) return A.Learned(id)==true end
-- Only known GCD-sensitive spells may serve as a negative GCD witness.
local anchors={MAGE={133,116},SHAMAN={403,8042,331},PALADIN={635,19750,21084},DRUID={5176,774,5185,1082,779}}
-- An affirmative active clock always blocks casting. A nil, inaccessible,
-- or disabled result is not proof that this client lacks the spell.
local function reference(id,missing)
    local info=spell("GetSpellCooldown",id)
    if field(info,"isEnabled")==false then return "disabled" end
    local active=field(info,"isActive")
    if type(active)=="boolean" then return active and "busy" or "clear" end
    if missing then return "absent" end
    if info then
        local zero=D.zero(spell("GetSpellCooldownDuration",id,false))
        if type(zero)=="boolean" then return zero and "clear" or "busy" end
    end
    return "unknown"
end
local function gcd(read)
    if not read.absent and call(InCombatLockdown)==false then
        read.absent={}
        for _,id in ipairs({29515,61304}) do read.absent[id]=spell("DoesSpellExist",id)==false end
    end
    local classic=reference(29515,read.absent and read.absent[29515])
    local retail=reference(61304,read.absent and read.absent[61304])
    read.classic,read.retail=classic,retail
    if classic=="busy" then return false,29515 end
    if retail=="busy" then return false,61304 end
    if classic=="disabled" or retail=="disabled" then return end
    if classic=="clear" and (retail=="clear" or retail=="absent") then return true,29515 end
    if retail=="clear" and classic=="absent" then return true,61304 end
    for _,id in ipairs(anchors[n.active] or {}) do
        if known(id) then
            local cd=spell("GetSpellCooldown",id)
            if field(cd,"isEnabled")==true and field(cd,"isActive")==false then return true,id end
        end
    end
end
-- A negative sample vetoes immediately. Only the return to range can
-- be noisy, and only while two grey timers compete for the same slot.
local function returning(row,t,range)
    if not row then return end
    local r=row.edge
    if range==nil or (r and (r.target~=t.target or r.serial~=t.serial or r.rev~=t.revision
        or t.frame~=r.frame+1 or t.now<r.at or t.now-r.at>.25)) then
        row.edge=nil;r=nil
    end
    if range==false then
        r=r or {target=t.target,serial=t.serial,rev=t.revision}
        r.frame=t.frame;r.at=t.now;r.since=nil
        row.edge=r
    elseif range==true and r then
        r.frame=t.frame;r.at=t.now;r.since=r.since or t.now
        if t.now-r.since<.2 then return true end
        row.edge=nil
    end
end

function n.LiveReader(driver)
    local s=driver.session
    local read={moving=moving}
    -- Remember only the previously chosen approaching spell, never its
    -- readiness, target permissions or painted visibility. Carry cannot renew.
    local lastApproach
    function read.selected(v,main)
        local hint=main and main.kind=="wait" and v.forecast and v.forecast[main.id]
        if hint and hint.dueAt then
            lastApproach={id=main.id,target=v.target,serial=v.serial,config=v.config,
                shape=v.shape,rev=v.revision,frame=v.frame,due=hint.dueAt,
                expires=hint.carry and hint.untilTime or v.now+HANDOFF}
        else lastApproach=nil end
    end
    local cache,cacheID,epoch,checkedAt
    function read.invalidateTalents()
        cache,cacheID,checkedAt=nil,nil,nil
        read.talentText="待重读"
        read.rescan=true
    end
    function read.points(groups)
        if epoch~=s.config then read.invalidateTalents();epoch=s.config end
        local now=A.Now()
        if checkedAt and now>=checkedAt and now-checkedAt<2 then return cache end
        checkedAt=now
        local value,why,id=A.TalentPoints(groups)
        if id then read.activeID=id end
        if value then
            cache,cacheID=value,id
            read.talentText=why
        elseif cache and id and cacheID==id and why~="待提交" and why~="天赋树不完整" then
            read.talentText="沿用上次 "..cache[groups[1]].."/"..cache[groups[2]].."/"..cache[groups[3]].." ("..why..")"
        else
            cache,cacheID=nil,nil
            read.talentText=why
        end
        read.retryTalents=not value
        return cache
    end
    local auras={}
    function read.aura(unit,id,filter)
        local key=unit..":"..filter
        if not auras[key] then auras[key]=scanAuras(unit,filter) end
        local index=auras[key]
        if index[id] then return true,index[id].count,index[id].left end
        if index.complete then return false end
    end
    -- Optional public identity. Keep read.aura's return contract for old adapters.
    function read.effect(unit,id,filter)
        local yes=read.aura(unit,id,filter)
        if yes==true then return auras[unit..":"..filter][id] end
        if yes==false then return false end
    end
    local lastPower,spend,loss,stamp,signal,resourceSignal,latest
    local finisher,previousPoints,previousTarget,gcdEnd
    local points=driver.spec.combo
    local function pointsOnTarget()
        return A.ComboPoints(points)
    end
    local prior={}
    local watching={}
    -- When a short kill hid the running phase, two explicit clear readings
    -- can inform later grey waits only. Never write active or ready here.
    local function lateClear(w,t)
        if w.check and t.now-w.check<.1 then return end
        w.check=t.now
        local cd=D.cooldown(w.id)
        if cd.enabled~=true or cd.active~=false or cd.ready~=true
            or num(field(spell("GetSpellInfo",w.id),"spellID"))~=w.id then
            w.first,w.clear=nil,nil
            return
        end
        -- A single clear frame between GCDs starts another observation
        -- pair. It neither revokes nor extends an earlier pair's lifetime.
        if w.first and t.now-w.first>=.1 and t.now-w.first<=.6 then
            w.clear=t.now
        end
        w.first=t.now
    end
    -- CombatSession writes paid/dirty immediately AFTER accept. Confirm
    -- both at sample time. Nothing here can confirm a spell is ready.
    local function observePaid(t,live,clear)
        for key,w in pairs(watching) do
            local age=t.now-w.at
            local row=prior[w.id]
            if not live or age<0 or age>(w.length and w.length+45 or 6)
                or w.config~=t.config or w.shape~=t.shape
                or s.paid[key]~=w.serial or s.dirty[key]~=w.version or s.allDirty>=w.version
                or (row and row.dirty==w.version and row.active) then
                watching[key]=nil
            elseif age>6 then
                -- A separate, bounded observation window, independent of
                -- the forecast row which is deleted when its timer ends.
                if w.length and age>=w.length and clear and s.count==0 and signal
                    and signal>w.version and t.revision==w.rev then lateClear(w,t) end
            elseif clear and age>=1.5 and s.count==0 and signal and signal>w.version then
                local cd=D.cooldown(w.id)
                if cd.enabled==true and cd.active==true and cd.ready~=true
                    and num(field(spell("GetSpellInfo",w.id),"spellID"))==w.id then
                    if not row or row.dirty~=w.version then
                        row={dirty=w.version,at=t.now}
                        prior[w.id]=row
                    end
                    row.active=true
                    watching[key]=nil
                    if n.Record then n.Record.note("ledger","observed "..w.id) end
                elseif cd.ready==true and not w.length then watching[key]=nil end
            end
        end
    end
    local forecast=driver.spec.forecast and n.Forecast.new(s.timers,driver.spec.observeDuration)
    driver.cancelForecast=function(id)
        if lastApproach and lastApproach.id==id then lastApproach=nil end
        local key=s.byID[id]
        local w=key and watching[s.timers.key(key,id)]
        if w then w.clear,w.first=nil,nil end
        if prior[id] then
            prior[id].hintAt=nil
            prior[id].edge=nil;prior[id].seenAt=nil;prior[id].clearAt=nil;prior[id].cancelled=true
        end
    end
    local cfg,shape,transition
    local function invalidate(at)
        loss={at=at,version=s.allDirty,power=lastPower}
        -- Signal versions are validated against the event that invalidated this read.
    end
    driver.observe=function(ev,unit,ty)
        if ev=="PLAYER_TALENT_UPDATE" or ev=="ACTIVE_TALENT_GROUP_CHANGED" or ev=="PLAYER_ENTERING_WORLD" then read.invalidateTalents() end
        if finisher and (ev=="SPELL_UPDATE_COOLDOWN" or
            (ev=="UNIT_POWER_UPDATE" and unit=="player" and (ty==points.signal or ty=="COMBO_POINTS"))) then
            finisher.updated=true
        end
        if ev=="SPELL_UPDATE_COOLDOWN" then signal=s.version end
        if ev=="PLAYER_DEAD" then
            watching={}
            for _,row in pairs(prior) do row.hintAt=nil end
            if latest then latest.revoked=true end
        end
        if ev=="SPELL_UPDATE_COOLDOWN" or (ev=="UNIT_AURA" and unit=="player") then
            read.auraThrough=s.serial
        end
        if ev=="UNIT_POWER_UPDATE" and unit=="player" then
            local prev=resourceSignal and resourceSignal.kind==ty and resourceSignal.version
            resourceSignal={kind=ty,version=s.version,previous=prev}
        end
    end
    -- A queued SENT may precede the previous success. Only START can
    -- establish the basis of an uninterrupted hard cast in that case.
    local flow=driver.spec.continuity
    local fillers=driver.spec.castFill
    local function isFiller(id) return fillers and fillers[s.byID[id]] end
    driver.quote=function(ticket,event,at)
        if not ticket or not (isFiller(ticket.id) or flow and flow.cast[s.byID[ticket.id]]) then return end
        local p=D.power(0,driver.spec.fixedMana)
        local fee,kind,gated=cost(ticket.id,0)
        local q={serial=s.serial,at=at,version=s.version,limit=p and p.limit,
            value=p and p.value,fee=kind==0 and fee or nil,gated=gated}
        if event=="sent" then ticket.sentQuote=q;return end
        ticket.startQuote=q
        local sent=ticket.sentQuote
        if sent and (sent.fee~=q.fee or sent.gated~=q.gated or
            (q.fee==0 and sent.serial~=q.serial)) then q.conflict=true end
    end

    -- Read-only: this can establish a rolling budget, never an idle receipt.
    local function budget(t,p,g,left)
        local a=t.reading
        local request=a and s.count==1 and s.pending[a.key]
        local q=request and request.startQuote
        if not q or not request.sentQuote or request.stopped or request.id~=a.id or request.selection~=t.target
            or request.config~=t.config or request.shape~=t.shape or request.revision~=t.revision
            or q.version<s.allDirty or q.serial~=t.serial or t.now>=request.deadline
            or not q.value or not p or p.kind~=0 or q.limit~=p.limit or loss then return nil,"ticket" end
        if q.conflict or q.gated or not q.fee or q.fee<=0 then return nil,"quote" end
        local remain=a.finish/1000-t.now
        if (driver.spec.class~="MAGE" and moving()~=false) or (g~=true and not (g==false and left and left>0 and left<=remain)) then
            return nil,"timing"
        end
        local base=math.min(p.value,q.value)
        if spend then
            if not spend.strict or not spend.bound or spend.limit~=p.limit or spend.serial~=t.serial
                or p.value>spend.bound or not (signal and signal>spend.version or
                    resourceSignal and resourceSignal.kind=="MANA" and resourceSignal.version>spend.version) then
                return nil,"debit"
            end
        end
        if base-q.fee<q.fee then return nil,"budget" end
        return {sample=t,ticket=a.key,id=a.id,value=p.value,limit=p.limit,budget=base-q.fee,
            fee=q.fee,left=remain,finish=a.finish/1000},"candidate"
    end

    -- Never construct a budget from a hidden value or use a later quote
    -- to finance an earlier cast. The intent expires with this one read.
    -- An earlier cast can finish between SENT and START and raise the
    -- active rank's price. Only its grey intent can use the new quote.
    -- A conflicting quote remains invalid for the budget and the ledger.
    local function repriced(req,q,t)
        local sent=req.sentQuote
        return flow.dynamic and flow.dynamic[s.byID[req.id]] and not isFiller(req.id)
            and sent and not sent.gated and sent.fee and sent.fee>0 and q.fee>sent.fee
            and sent.serial+1==q.serial and req.serialAtSend==sent.serial
            and latest and latest.id==req.id and latest.serial==q.serial
            and latest.version>sent.version and latest.version<q.version
            and latest.target==t.target and latest.shape==t.shape
            and latest.config==t.config and latest.revision==t.revision and not latest.revoked
    end
    local function intent(t,p,hidden,g)
        local a=t.reading
        local req=a and s.count==1 and s.pending[a.key]
        local q=req and req.startQuote
        if not q or not req.sentQuote or req.stopped or not flow.cast[s.byID[a.id]]
            or q.serial~=t.serial or q.version<s.allDirty or not q.fee or q.gated
            or (q.conflict and not repriced(req,q,t))
            or req.id~=a.id or req.selection~=t.target or req.config~=t.config
            or req.shape~=t.shape or req.revision~=t.revision or t.now>=req.deadline
            or g==nil or (driver.spec.class~="MAGE" and moving()~=false) then return end
        if not hidden and (not p or not q.value or p.limit~=q.limit or p.kind~=0) then return end
        -- Even a transition to hidden mana cannot erase a known shortfall.
        local bound=q.value and q.value-q.fee
        if p then
            if spend and not (signal and signal>spend.version and resourceSignal
                and resourceSignal.kind=="MANA" and resourceSignal.version>spend.version) then return end
            bound=math.min(p.value,bound)
        end
        if spend and spend.strict and spend.bound then
            bound=math.min(bound or spend.bound,spend.bound-q.fee)
        end
        if bound and bound<0 then return end
        return {sample=t,ticket=a.key,id=a.id,finish=a.finish/1000,bound=bound,rows={}}
    end

    local function ledger(e,k)
        local payment={at=e.now,version=s.version,serial=e.serial,power=lastPower}
        if not isFiller(e.id) then
            local amount,unit,conditional=cost(e.id,k,points and points.finishers[s.byID[e.id]])
            payment.zero=amount==0 and unit==k
            if s.during and not spend and not loss and not conditional and amount and amount>0
                and unit==k and lastPower and lastPower.kind==k then
                payment.expected=lastPower.value-amount
            end
            return payment
        end
        payment.strict=true
        local ticket=s.seen[e.request]
        local q=ticket and (ticket.startQuote or ticket.sentQuote)
        if not q or q.serial~=s.serial or q.conflict or not q.value or not q.fee
            or ticket.done or ticket.cancelled or ticket.config~=s.config or ticket.shape~=s.shape
            or ticket.revision~=s.revision or q.version<s.allDirty then return payment end
        local base=q.value
        if spend then
            if not spend.strict or not spend.bound or spend.limit~=q.limit then return payment end
            base=math.min(base,spend.bound)
        end
        payment.power={value=q.value,kind=0,limit=q.limit}
        payment.limit=q.limit
        if q.fee==0 then
            -- No post-success repricing can create proof of a free cast.
            if spend or q.gated or not ticket.sentQuote or ticket.serialAtSend~=s.serial then return payment end
            payment.zero=true
        end
        payment.bound=base-q.fee
        return payment
    end
    local accept=s.accept
    s.accept=function(e)
        if accept and accept(e)~=true then return false end
        n.Forecast.receipt(forecast,watching,driver.spec,s,e)
        if points and (not e.origin or e.origin==s.target) and (not e.selection or e.selection==s.target) then
            local key=s.byID[e.id]
            if points.finishers[key] then
                finisher={target=s.target,at=e.now}
            elseif points.builders[key] then
                -- A successful builder at the cap cannot increment it.
                -- Keep waiting if the cap might belong to an unresolved finisher.
                local capped=previousTarget==s.target and previousPoints==points.max and not finisher
                finisher={target=s.target,at=e.now,builder=true,before=previousPoints,capped=capped}
            end
        end
        local k=driver.spec.fixedMana and 0 or (lastPower and lastPower.kind)
        spend=ledger(e,k)
        latest={id=e.id,at=e.now,version=s.version,serial=e.serial,target=s.target,selection=e.selection,
            config=e.config,shape=e.shape,revision=s.revision}
        gcdEnd=s:globalEnd(driver.spec,e,gcdEnd)
        signal=nil;resourceSignal=nil
        return true
    end
    local powerName={[0]="MANA",[1]="RAGE",[3]="ENERGY"}
    function read.comboOK(t,o)
        if not points then return true end
        local combo=pointsOnTarget()
        if o and o.pointsRead and (not combo or o.pointsRead.value~=combo) then combo=nil end
        previousPoints,previousTarget=combo,t.target
        if not finisher then return combo~=nil end
        if finisher.target~=t.target or combo==0 and not finisher.builder
            or (finisher.builder and combo and (finisher.before~=nil and combo~=finisher.before or finisher.capped)) then finisher=nil end
        if not finisher then return combo~=nil end
        -- A miss or dodge may leave points unchanged. Require a post-cast
        -- update plus two stable samples after the resource and GCD gates.
        if not (finisher.updated and t.now-finisher.at>=1 and o
            and ((o.calibrated and not o.unresolved) or o.limited) and o.gcd.clear and combo and integer(combo) and combo<=points.max) then
            finisher.last=nil
        elseif finisher.last==combo and finisher.frame~=t.frame then
            finisher=nil
            return true
        else
            finisher.last,finisher.frame=combo,t.frame
        end
        return false
    end
    function read.base(t,kind)
        auras={}
        if cfg~=t.config or shape~=t.shape then
            if cfg then
                transition={at=t.now,version=s.allDirty}
                if forecast then forecast.reset() end
            end
            lastPower,spend,loss=nil,nil,nil
            cfg,shape=t.config,t.shape
            stamp=s.allDirty;prior={};latest=nil;gcdEnd=nil
            finisher,previousPoints,previousTarget=nil,nil,nil
        elseif stamp~=s.allDirty then
            stamp=s.allDirty
            invalidate(t.now)
            if forecast then forecast.reset() end
        end
        local p,resource,hidden=D.power(kind,driver.spec.fixedMana)
        local g,source=gcd(read)
        read.gcdSource=source
        local live=call(UnitIsDeadOrGhost,"player")==false
        -- A clear fallback anchor alone is not an independent GCD witness.
        observePaid(t,live,g==true and (source==29515 or source==61304))
        local control=call(HasFullControl)
        local cast,castOK=call(UnitCastingInfo,"player")
        local channel,chOK=call(UnitChannelInfo,"player")
        local free=castOK and chOK and not cast and not channel and s.count==0
        local seen=spend or loss
        local after=not seen or (t.now-seen.at>=.5 and free)
        local powerOK=p~=nil
        local paidSample=false
        if seen then
            local before=seen.power
            local fresh=resourceSignal and resourceSignal.kind==powerName[kind] and resourceSignal.version>(seen.version or 0)
            local costPaid=p and before and p.kind==before.kind and p.value<before.value
            -- A lone regen tick, time alone or a repeated read is not a receipt.
            local rechecked=p and fresh and resourceSignal.previous and resourceSignal.previous>seen.version
                and signal and signal>seen.version and free and g==true and t.now-seen.at>=1.5
                and (not before or p.value~=before.value or p.value==p.limit)
            if seen.strict then
                costPaid=seen.bound and p and p.kind==0 and p.limit==seen.limit and p.value<=seen.bound
                -- A proc, regeneration or missing send may hide the debit.
                -- Re-establish an *idle* baseline, never a rolling cast budget.
                local stable=p and p.kind==0 and free and g==true and control==true and live
                    and signal and signal>seen.version and t.now-seen.at>=1.5
                    and (fresh or p.value==p.limit)
                rechecked=stable and seen.check==p.value and seen.checkLimit==p.limit
                    and t.now-seen.checkAt>=.1
                if not stable then seen.check=nil
                elseif seen.check~=p.value or seen.checkLimit~=p.limit then
                    seen.check,seen.checkLimit,seen.checkAt=p.value,p.limit,t.now
                end
            end
            paidSample=not loss and (seen.zero or costPaid) and free and signal and signal>seen.version
            powerOK=p and after and (seen.zero or costPaid or rechecked)
            if powerOK then
                if spend then spend=nil else loss=nil end
            end
        end
        if p and powerOK and free then lastPower=p end
        if p then p.sample=t;p.through=powerOK and t.serial or nil;p.confirmed=powerOK==true end
        -- Separate per-spell affordability from numeric planning. This view
        -- cannot clear the normal spend or unknown-event fences.
        local function settled(row)
            return not row or (signal and signal>row.version and t.now-row.at>=1.5)
        end
        read.transition=transition and not settled(transition) and "shape"
            or loss and not settled(loss) and "unknown" or nil
        -- A confirmed spell with a fresh mana notification and a subsequent
        -- cooldown sample can resume single-spell checks before the old timeout.
        -- Never promote this evidence to a resource balance.
        local current=flow and kind==0 and latest and latest.serial==t.serial
            and latest.config==t.config and latest.shape==t.shape and latest.revision==t.revision
            and not latest.revoked and not read.transition and t.now>=latest.at
            and flow.cast[s.byID[latest.id]] and not loss
        local updated=current and signal and signal>latest.version and resourceSignal
            and resourceSignal.kind=="MANA" and resourceSignal.version>latest.version
            and (source==29515 or source==61304) and g==true and free
        local limited=driver.spec.perSpell and hidden and driver.spec.allowedPower[kind]
            and g==true and free and (settled(spend) or updated) and settled(loss) and settled(transition)
        -- Advisory visuals have no access to action authorization. The last
        -- spend must have been acknowledged by a later cooldown notification.
        local press,pressed,expiry=s:pressWindow(t)
        local projection,horizon
        if driver.spec.forecast and live and control==true and (p or hidden) and settled(loss)
            and settled(transition) and (free or s.count==1 or press) then
            local last=latest and latest.serial==t.serial and latest.config==t.config
                and latest.shape==t.shape and latest.revision==t.revision
                and latest.at<=t.now and latest or nil
            local paid=last and last.target==t.target and last or nil
            local fresh=not latest or (signal and signal>latest.version)
            local duration=g==false and spell("GetSpellCooldownDuration",source,false)
            local left=duration and num(call(function(obj)return obj:GetRemainingDuration() end,duration))
            local limit=paid and gcdEnd and gcdEnd>t.now and gcdEnd or nil
            if g==false then horizon=left and left>0 and left or nil end
            local normal=g==true and (limited or (powerOK and not spend and not loss))
            local deadline=paid and paid.at+.5
            if fresh and limit then deadline=math.max(deadline,limit) end
            -- Off-GCD spending never extends the GCD. Allow a grey wait
            -- during the separate confirmed cooldown / power reconciliation.
            if fresh and paid and g==true and hidden and not limited then
                deadline=math.max(deadline,paid.at+1.5)
            end
            -- The payment belongs to the player. Never transfer an old
            -- target's deadline or bridge. A fresh target must qualify below.
            local newTarget=not paid and last and not last.revoked and free and fresh
                and hidden and not limited and g==true and spend and spend.serial==t.serial
                and t.now<last.at+1.5 and call(UnitAffectingCombat,"player")==true
                and call(UnitExists,"target")==true
                and call(UnitCanAttack,"player","target")==true
                and call(UnitIsDeadOrGhost,"target")==false and last.at+1.5 or nil
            if normal or (fresh and g==false) or (deadline and t.now<deadline) or newTarget or s.count==1 or press then
                projection={press=press,pressed=pressed,expiry=expiry,normal=normal,active=g==false and fresh,gcdID=source,retarget=newTarget,
                    deadline=deadline,paid=paid}
            end
        end
        read.fence=loss and "loss" or spend and "spend" or s.count>0 and "pending" or not free and "casting" or nil
        read.resource=resource
        read.kind=kind
        read.gcd=g==nil and "未知" or g and "结束" or "中"
        local gOK=g~=nil and after and not spend and not loss
        local exists=call(UnitExists,"target")
        local o={sample=t,paidSample=paidSample,horizon=horizon,projection=projection,limited=limited==true,power=p,expectedPower=kind,unit={sample=t,target=t.target,confirmed=type(exists)=="boolean",through=t.serial},
            gcd={sample=t,clear=g,confirmed=gOK,through=gOK and t.serial or nil},spells={},
            calibrated=powerOK==true and gOK,alive=live,controlled=control~=true,
            casting=not castOK or cast~=nil,channeling=not chOK or channel~=nil,
            unresolved=not free or not after or spend~=nil or loss~=nil}
        -- After an independent instant, recheck just the registered next
        -- family. Require both post-success notifications, then observe
        -- the source cooldown and the other spell separately in this sample.
        local policy=driver.spec.capabilities and driver.spec.capabilities.parallel
        if policy and policy.recheck and hidden and kind==0 and not limited and g==true
            and (source==29515 or source==61304) and live and control==true and free and exists==true
            and latest and spend and not spend.strict and spend.serial==t.serial
            and latest.serial==t.serial and not latest.revoked and latest.config==t.config
            and latest.revision==t.revision and latest.shape==t.shape and latest.target==t.target
            and latest.selection==t.target and latest.at<=t.now and t.now-latest.at<1.5
            and settled(transition) and settled(loss) and (not loss or loss.version<latest.version)
            and s.during and s.during[latest.id] and policy.ids[latest.id]
            and signal and signal>latest.version and resourceSignal
            and resourceSignal.kind=="MANA" and resourceSignal.version>latest.version then
            o.afterKey=policy.recheck[latest.id]
        end
        -- Keep the real global lock intact. Clear evidence for one ability
        -- may survive it, but never a change of form, pending cast or loss.
        read.offReason=nil
        if s.during and g==false then
            local acknowledged=not latest or (signal and signal>latest.version)
            local resourceUpdated=not spend or spend.zero or (resourceSignal
                and resourceSignal.kind==powerName[kind] and resourceSignal.version>spend.version)
            if not live or control~=true or not free or exists~=true then read.offReason="busy"
            elseif read.classic=="disabled" or read.retail=="disabled" or read.transition then read.offReason="sync"
            elseif not acknowledged then read.offReason="clock"
            elseif p and powerOK then o.offBudget="value"
            elseif p and spend and paidSample and resourceUpdated and spend.expected==p.value
                and spend.power and spend.power.limit==p.limit then
                -- This exact debit is sufficient for one instant only. Do not
                -- shorten the ordinary reconciliation or mark the frame free.
                o.offBudget="debit"
            elseif hidden and driver.spec.perSpell and driver.spec.allowedPower[kind]
                and resourceUpdated and not (spend and spend.strict) then o.offBudget="single"
            else read.offReason="power" end
        end
        if flow and live and control==true and exists==true and (hidden or p) and kind==0
            and not read.transition and g~=nil and chOK and not channel and castOK then
            o.updated=updated==true
            if cast then
                o.intent=intent(t,p,hidden,g)
            elseif free and (not loss or settled(loss)) then
                local untilTime=latest and latest.at+1.5
                if g==false or (current and t.now<untilTime) then
                    o.intentUntil=g==true and untilTime or nil
                    o.intentIdle=true
                end
            end
        end
        read.castReason=nil
        if flow and s.count>1 then read.castReason="queue" end
        if fillers and (not flow or t.reading and isFiller(t.reading.id)) and s.count==1 and castOK and cast and chOK and not channel and live
            and control==true and exists==true and settled(transition) then
            o.reading,read.castReason=budget(t,p,g,horizon)
        end
        read.reason=not p and "资源读数受限" or not powerOK and "等待资源同步" or g==nil and "公共冷却未知"
            or not g and "公共冷却中" or control~=true and "控制状态未知或受控" or not free and "等待施法结束" or nil
        return o
    end
    function read.spell(t,o,id)
        if not integer(id) or id==0 or o.sample~=t then return {} end
        local usable,oom,ok=pair(C_Spell and C_Spell.IsSpellUsable,id)
        local caps=driver.spec.capabilities
        local facts=caps and caps.spellFacts or (not caps and n.SpellFacts)
        local inRange,via
        if facts then
            inRange,via=facts.range(id,"target",caps and caps.rangeNames and caps.rangeNames[id])
        else
            inRange=spell("IsSpellInRange",id,"target")
        end
        local info=spell("GetSpellInfo",id)
        local resolved=num(field(info,"spellID"))
        local ms=num(field(info,"castTime"))
        local fee,kind,conditional=n.SpellFacts.budgetCost(id,o.expectedPower,points and points.finishers[s.byID[id]])
        local cd=D.cooldown(id,facts)
        local k=s.byID[id]
        k=k and s.timers.key(k,id)
        local ready=cd.ready
        local dirty=k and math.max(s.dirty[k] or 0,s.allDirty)
        if not k or (resolved and resolved~=id) or (caps and caps.requireID and resolved~=id) then ready=nil;ok=false;fee=nil;ms=nil
        else
            local row=prior[id]
            if not row or row.dirty~=dirty then
                row={dirty=dirty,at=t.now}
                prior[id]=row
            end
            if ready==false or (cd.active==true and o.gcd.clear==true and (o.gcd.confirmed or o.limited)) then
                row.active=true;ready=false
            end
            if ready==true and s.dirty[k] and s.dirty[k]>=s.allDirty then
                local noCD=#(s.timers.family[k] or {})<=1 and num(call(GetSpellBaseCooldown,id))==0
                local rearmed=flow and o.updated and flow.repeatable[k] and noCD and cd.active==false
                    and s.paid[k]==t.serial and s.uncertain[k]~=dirty
                if not (rearmed or row.active or (s.uncertain[k]==dirty and signal and signal>dirty and t.now-row.at>=.5) or (noCD and (o.gcd.confirmed or o.limited) and o.gcd.clear and t.now-row.at>=.5)) then ready=nil end
            elseif ready==true and s.ambiguous and s.ambiguous==dirty and not (signal and signal>dirty) then ready=nil end
            -- Inspect readiness after dirty/paid checks but before the
            -- normal path requires a clear global clock. Do not infer it
            -- from a merged duration, a timer estimate or a display mask.
            if o.offBudget and s.during and s.during[id] then
                if not (ready==true and cd.enabled==true and cd.active==false)
                    or (s.dirty[k] and s.dirty[k]>=s.allDirty and not row.active) then
                    read.offReason="own"
                elseif not (resolved==id and ms==0 and inRange==true and ok and usable==true
                    and oom==false and fee and kind==o.expectedPower and not conditional) then
                    read.offReason="spell"
                elseif o.offBudget~="single" and not (o.power and o.power.sample==t
                    and o.power.kind==kind and o.power.value>=fee
                    and (o.offBudget=="debit" or o.power.confirmed and o.power.through==t.serial)) then
                    read.offReason="power"
                else
                    o.offRows=o.offRows or {}
                    o.offRows[id]={sample=t,ready=true,affordable=true,confirmed=true,
                        through=t.serial,checkedAt=t.version}
                end
            end
            if o.afterKey and resolved==id and cd.enabled==true then
                if id==latest.id and cd.active==true and cd.ready~=true
                    and s.paid[k]==t.serial and s.dirty[k]==latest.version then
                    o.afterObserved=true
                elseif id~=latest.id and s.byID[id]==o.afterKey and ready==true and cd.active==false
                    and inRange==true and ms==0 and ok and usable==true and oom==false
                    and fee and kind==o.expectedPower and conditional==false then
                    o.recheck={id=id,sample=t,through=t.serial,checkedAt=t.version,confirmed=true,ready=true,affordable=true}
                end
            end
            if ready==true and not o.gcd.confirmed and not o.limited then ready=nil end
        end
        -- A short grey bridge covers the frame between the press and the
        -- client's cooldown update. No eligibility is borrowed from the UI.
        local cast=o.reading
        if cast and cast.id==id then
            if resolved==id and kind==0 and not conditional and fee==cast.fee and ok and usable==true
                and oom==false and inRange==true and ms and ms>0 and cd.enabled==true and cd.ready==true
                and not (cd.remaining and cd.remaining>0) and known(id) then
                o.castPreview=cast
            else read.castReason="spell" end
        end
        local q=o.projection
        local observed=prior[id]
        -- If a separate veto intervened, the next eligible frame is not
        -- a range-only reversal (e.g. unusable until the seal is applied).
        local range=inRange
        if usable~=true or oom~=false or cd.enabled~=true then range=nil end
        local reentry=returning(observed,t,range)
        local w=k and watching[k]
        -- Independent cooldown evidence survives switching targets but
        -- never carries over any old target eligibility or spell cost.
        if observed then
            if not o.alive or resolved~=id or cd.enabled~=true or cd.ready==false
                or (o.gcd.clear==true and cd.active==true) then
                observed.hintAt=nil
                if w then w.clear,w.first=nil,nil end
            elseif ready==true and cd.active==false and o.gcd.clear==true
                and (read.gcdSource==29515 or read.gcdSource==61304) then
                observed.hintAt=t.now;observed.hintRev=t.revision;observed.hintSerial=t.serial
            end
        end
        local left,source,elapsed
        if forecast and k then left,source,elapsed=forecast.sample(k,t,cd,ready) end
        -- A personal cooldown may already have cleared immediately before
        -- a different GCD spell. Retain only that clock fact, never target
        -- eligibility. Dirty changes replace observed, including shared CDs.
        if observed then
            if ready==true then
                observed.cancelled=nil
                observed.clearAt=t.now;observed.clearSerial=t.serial;observed.clearRev=t.revision
            elseif ready==false or cd.ready==false or left then
                if left then observed.cancelled=nil end
                observed.clearAt=nil
            end
        end
        if observed and usable==true and oom==false and inRange==true and ok and
            (ready==true or q and q.active and cd.ready==true and not left) then
            observed.seenAt=t.now;observed.target=t.target;observed.rev=t.revision;observed.serial=t.serial
        end
        if q and k and ok and type(usable)=="boolean" and oom==false and cd.enabled==true
            and resolved==id and kind==o.expectedPower and fee and ms and ms>=0
            and (not o.power or o.power.value>=fee) then
            local spent=s.dirty[k] and s.dirty[k]>=s.allDirty
            local fresh=not (s.ambiguous and s.ambiguous==dirty and not (signal and signal>dirty))
            local advice,untilTime,pending,availableSoon,bridge,due,clearHint
            local seconds=cd.remaining and cd.remaining>0 and cd.remaining or nil
            local registered=s.cadence and s.cadence[s.byID[id]]
            local carry
            if s.count>0 and registered then
                if q.pressed==id and usable and inRange==true and ms==0 and not conditional then
                    advice,untilTime,pending="wait",q.expiry,q.press
                end
            elseif s.count==1 then
                local ticket,req=next(s.pending)
                if req and req.id==id and req.sentAt then
                    advice,untilTime,pending="wait",req.sentAt+.45,ticket
                end
            elseif fresh and registered and q.active and cd.ready==nil and cd.active==nil
                and usable and inRange==true and ms==0 and not conditional and lastApproach
                and lastApproach.id==id and lastApproach.frame+1==t.frame
                and lastApproach.target==t.target and lastApproach.serial==t.serial
                and lastApproach.rev==t.revision and lastApproach.shape==t.shape
                and lastApproach.config==t.config and t.now<lastApproach.expires
                and lastApproach.due<=t.now+n.Forecast.approach and (not left or left<=n.Forecast.approach) then
                advice,untilTime,bridge,carry="wait",lastApproach.expires,true,true
            elseif fresh and (not registered or usable) and (not usable or cd.ready==nil) and cd.ready~=false and not left
                and observed and observed.target==t.target and observed.serial==t.serial
                and observed.rev==t.revision and observed.seenAt and t.now>=observed.seenAt
                and t.now-observed.seenAt<HANDOFF and o.gcd.clear==false and inRange==true then
                advice,untilTime,bridge="wait",observed.seenAt+HANDOFF,true
            elseif fresh and usable then
                local verified=not spent or (signal and signal>dirty)
                local recent=latest and latest.id==id and t.now-latest.at<1.5
                local priorClear=observed.clearAt and latest and latest.serial==t.serial
                    and observed.clearSerial==t.serial-1 and observed.clearRev==t.revision
                    and latest.at>=observed.clearAt and latest.at-observed.clearAt<=HANDOFF
                    and gcdEnd and t.now>=latest.at and t.now<gcdEnd
                due=q.active and cd.active==true and cd.ready==nil and ready==nil
                    and not left and not seconds and not recent and verified and inRange==true
                    and not observed.cancelled and (elapsed or priorClear)
                if q.active and cd.ready==true and (not spent or prior[id].active)
                    and not (latest and s.paid[k]==t.serial and t.now-latest.at<1.5) then
                    advice="next"
                elseif verified and (q.normal or q.active) and
                    (cd.ready==false or (q.normal and cd.active==true)) then
                    advice="wait"
                    if q.active and seconds and o.horizon and seconds<=o.horizon+.1 then
                        -- A known shorter personal wait must not draw a global
                        -- sweep over the period in which this skill is free.
                        if s.during and s.during[id] then availableSoon=true
                        else advice="next" end
                    end
                elseif due or (q.active and left and cd.active==true) then
                    advice="wait"
                elseif q.retarget and verified and inRange==true and cd.active==true
                    and left and left>0 and (seconds or observed.active or
                        (w and w.id==id and w.serial==s.paid[k] and w.version==dirty)) then
                    -- Rebuild this wait from a running personal timer.
                    -- Never confer availableSoon from a positive duration.
                    advice,untilTime="wait",q.retarget
                elseif q.retarget and inRange==true and verified and not observed.cancelled
                    and s.paid[k]~=t.serial and (not spent or observed.active)
                    and cd.ready==true and cd.active==false and not left then
                    advice,untilTime,availableSoon="wait",q.retarget,true
                elseif q.deadline and t.now<q.deadline then
                    advice,untilTime="wait",q.deadline
                    -- During resource reconciliation an independently clear
                    -- OTHER ability outranks the just-spent skill. Display
                    -- only: it still has no action receipt.
                    availableSoon=q.paid and s.paid[k]~=t.serial and cd.ready==true
                        and (not spent or prior[id].active) and signal and signal>q.paid.version
                end
                if advice=="wait" and q.active and q.paid and verified and inRange==true
                    and ((cd.ready==nil and cd.active==true) or (cd.ready==true and cd.active==false))
                    and not left and not seconds and not due
                    and s.paid[k]~=t.serial and not recent then
                    -- cancelForecast clears both witnesses. Only a new pair
                    -- may recover the late hint; keep other vetoes intact.
                    local at=not observed.cancelled and observed.hintRev==t.revision
                        and observed.hintSerial<t.serial and observed.hintAt
                    if w and w.id==id and w.version==dirty and w.rev==t.revision and w.clear then at=w.clear end
                    clearHint=at and t.now>=at and t.now-at<=3.5
                end
            end
            if advice then
                o.forecast=o.forecast or {}
                local estimated=advice=="wait" and not pending and not availableSoon and not bridge and not seconds and left
                local remaining=seconds or estimated
                local timedWait=registered and q.normal and advice=="wait" and not (bridge or pending)
                    and usable and ms==0 and not conditional and inRange==true and cd.active==true
                    and remaining and remaining>0
                o.forecast[id]={sample=t,gcdID=q.gcdID,kind=advice,through=t.serial,checkedAt=t.version,
                    approach=timedWait and remaining<=n.Forecast.approach+.000001 or false,carry=carry,
                    dueAt=timedWait and (t.now+remaining) or carry and lastApproach.due or nil,
                    seconds=seconds or estimated or nil,estimate=estimated and source or nil,
                    untilTime=untilTime,pending=pending,availableSoon=availableSoon==true,
                    retarget=q.retarget~=nil,clearHint=clearHint==true,
                    returning=reentry and o.gcd.clear==true and not (availableSoon and (o.limited or o.calibrated)),
                    recent=latest and latest.id==id and left and left>1,
                    elapsed=due==true,bridge=bridge,settling=not fresh or pending~=nil or bridge==true,spent=latest and latest.id==id and t.now-latest.at<1.5}
            end
        end
        -- A fresh, unambiguous spell probe can support a grey plan while
        -- the player's current cast or the resource confirmation is pending.
        -- This does not modify ready, limited, power, or castPreview.
        if flow and k and flow.preview[k] and (o.intent or o.intentIdle) and inRange==true and usable==true
            and oom==false and ok and resolved==id and cd.enabled==true and ms and ms>=0
            and kind==0 and fee and not conditional and (not o.power or o.power.value>=fee)
            and not (s.ambiguous and s.ambiguous==dirty and not (signal and signal>dirty)) then
            local a=o.intent
            local paidHere=s.paid[k]==t.serial
            local repeatable=flow.repeatable[k] and num(call(GetSpellBaseCooldown,id))==0
            local witnessed=observed and observed.active and cd.active==false
            local clear=cd.ready==true and (witnessed or not left and (ready==true or repeatable or not s.dirty[k]))
            local merged=repeatable and o.gcd.clear==false and cd.active==true and cd.ready==nil and not left
            local atEnd=a and left and left>0 and left<=a.finish-t.now and source=="read"
            local allowed=clear or merged or atEnd
            if a then
                local sourceKey=s.byID[a.id]
                local ownGroup=s.timers.edges[sourceKey]
                if (k==sourceKey and not repeatable) or (ownGroup and ownGroup[k])
                    or (a.bound and fee>a.bound) then allowed=false end
            end
            if paidHere and not repeatable and (not observed or not observed.active) then allowed=false end
            local existing=o.forecast and o.forecast[id]
            if allowed and (a or not existing or existing.kind~="next") then
                local row={sample=t,through=t.serial,checkedAt=t.version,kind="wait",confirmed=true,
                    untilTime=o.intentUntil,intent=true}
                if a then a.rows[id]=row
                else
                    o.forecast=o.forecast or {}
                    o.forecast[id]=row
                end
            end
        end
        if flow and o.forecast and k and flow.locked[k] and latest
            and s.paid[k]==t.serial and t.now-latest.at<1.5 and o.gcd.clear==false then
            o.forecast[id]=nil
        end
        if ready~=nil then
            o.spells[id]={sample=t,ready=ready,affordable=ok and usable==true and oom==false,confirmed=true,through=t.serial,checkedAt=t.version}
        end
        if not ok or type(usable)~="boolean" or type(oom)~="boolean" then usable=nil;oom=nil end
        return {id=id,usable=usable,oom=oom,range=inRange,via=via,
            cast=ms and ms>=0 and ms/1000 or nil,ready=ready,cost=fee,kind=kind,conditional=conditional}
    end
    return read
end

-- Track a consumed effect until a complete absence or evidence of a new
-- application. No raw aura objects or secret fields cross this boundary.
function n.EffectHistory()
    local last,spent={},{}
    local api={}
    function api.consume(key)
        if last[key]~=false then spent[key]=last[key] or true end
    end
    function api.observe(key,row,remainingCharges,permanent)
        if row==false then
            last[key],spent[key]=false,nil
            return nil,"absent"
        end
        if not row or (not (permanent and row.expires==0) and (not row.left or row.left<=0)) then
            if last[key]==false then last[key]=nil end
            return nil,"unknown"
        end
        local old=spent[key]
        if type(old)=="table" then
            local newID=old.instance and old.instance>0 and row.instance and row.instance>0 and row.instance~=old.instance
            local extended=old.expires and old.expires>0 and row.expires and row.expires>old.expires+.05
            local changed=remainingCharges and old.count and row.count and
                old.count>0 and row.count>0 and old.count~=row.count
            if newID or extended or changed then spent[key]=nil end
        end
        last[key]=row
        if spent[key] then return nil,"spent" end
        return row,"present"
    end
    return api
end

-- Adapted from Classes/Hunter/Sting.lua (GPL-2.0-only). One instance per effect and selection.
function n.EffectRetry(FLIGHT,RESULT_WINDOW,FAILURE_WINDOW,BACKOFF,RAPID_RETRY,waiting,absent,unknown)
    -- Retry pacing is per target selection, never a persistent immunity judgment.
    -- Only a positively attributed player cast or a real aura observation feeds it.
    local retry
    local R={}
    function R.reset()
        retry=nil
    end

    function R.cast(now)
        if retry and now>=retry.castAt and retry.pauseUntil and now<retry.pauseUntil then return end
        local previous=retry
        retry={castAt=now}
        if previous and not previous.pauseUntil and now>=previous.castAt then
            retry.rapid=now-previous.castAt<=RAPID_RETRY
            if previous.absentAt and now-previous.absentAt<=FAILURE_WINDOW then
                retry.previousAbsence=previous.absentAt
            end
        end
    end

    function R.observe(now,active)
        if not retry then return end
        local age=now-retry.castAt
        if active==true or age<0 then retry=nil;return end
        if retry.pauseUntil then
            if now>=retry.pauseUntil then retry=nil end
            return
        end
        if age>RESULT_WINDOW then
            if age>FAILURE_WINDOW then retry=nil end
            return
        end
        if age<FLIGHT or retry.absentAt then return end
        if active==false then
            retry.absentAt=now
            if retry.previousAbsence and now-retry.previousAbsence<=FAILURE_WINDOW then
                retry.reason=absent;retry.pauseUntil=now+BACKOFF
            end
        elseif retry.rapid then
            retry.reason=unknown;retry.pauseUntil=retry.castAt+RAPID_RETRY
        end
    end

    function R.reason(now)
        if not retry or now<retry.castAt then return nil end
        if retry.pauseUntil and now<retry.pauseUntil then return retry.reason end
        if now-retry.castAt<FLIGHT then return waiting end
    end
    return R
end
