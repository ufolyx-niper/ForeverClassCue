-- SPDX-License-Identifier: GPL-2.0-only
-- Private integration component. All inputs are plain, pre-checked facts.
local _,ns=...
local C={}
ns.CombatSession=C
C.__index=C
local function num(n) return type(n)=="number" and n==n and math.abs(n)<1e12 end
local function natural(n) return num(n) and n>=0 and n%1==0 end
local function positive(n) return natural(n) and n>0 end
local function advance(s)
    s.version=s.version+1
    s.open=nil
    s.view=nil
end
local function logical(s,id)
    local key=s.byID[id]
    if key then return s.timers.key(key,id) end
end
local function invalidate(s,id)
    advance(s)
    s.barrier=true
    local key=logical(s,id)
    if key then
        for _,k in ipairs(s.timers.family[key] or {key}) do s.dirty[k]=s.version;s.uncertain[k]=s.version end
    else s.allDirty=s.version;s.ambiguous=s.version end
end
function C.new(spec)
    assert(type(spec.timers)=="table" and not next(spec.timers.invalid))
    local ids={}
    for key,list in pairs(spec.ranks) do
        for _,id in ipairs(list) do
            assert(positive(id) and not ids[id] and not (spec.ignore and spec.ignore[id]))
            ids[id]=key
        end
    end
    return setmetatable({canForecast=spec.forecast==true,perSpell=spec.perSpell==true and spec.allowedPower,byID=ids,timers=spec.timers,ignore=spec.ignore or {},accept=spec.accept,recovery=spec.recovery or {},
        pending={},count=0,seen={},high=0,serial=0,paid={},dirty={},uncertain={},allDirty=1,
        version=1,frame=0,config=1,shape=1,target=1,revision=1,barrier=true},C)
end
function C:stop()
    self.closed=true
    self.pending={};self.count=0
    advance(self)
end
function C:change(kind)
    if self.closed then return end
    if kind=="page" or kind=="world" then
        self.config=self.config+1;self.revision=self.revision+1
        self.shape=self.shape+1;self.target=self.target+1
        invalidate(self);self.ambiguous=nil
    elseif kind=="book" then
        self.revision=self.revision+1;advance(self)
    elseif kind=="target" then
        self.target=self.target+1;advance(self)
    elseif kind=="shape" or kind=="equipment" then
        self.shape=self.shape+1;invalidate(self);self.ambiguous=nil
    elseif kind=="unknown" then invalidate(self)
    else advance(self) end
end
local function remove(s,ticket)
    if s.pending[ticket] then
        s.pending[ticket]=nil;s.count=s.count-1
    end
end
-- A slot may resolve after SENT. Close exactly that outstanding request
-- without treating the equipment spell as a paid class ability.
function C:equipmentResult(ticket,id)
    local row=ticket and self.pending[ticket]
    if row and row.id==id and not self.byID[id] and not self.recovery[id] then
        remove(self,ticket);row.done=true;advance(self)
    end
end
local function time(s,now)
    if not num(now) or now<0 then invalidate(s);return false end
    if s.now and now<s.now then
        -- Deadlines are no longer comparable. Require a complete new sample.
        s.pending={};s.count=0;s.now=now;invalidate(s);return false
    end
    s.now=now
    for t,p in pairs(s.pending) do
        if p.deadline<=now then remove(s,t);invalidate(s,p.id) end
    end
    return true
end

-- 'ticket' is supplied by an identity correlator, never a frame number.
-- Keep bounded tombstones. A retired ticket cannot become a fresh success.
local function track(s,e)
    local ticket=e.ticket
    local prior=s.pending[ticket] or s.seen[ticket]
    if prior then
        if prior.id==e.id and prior.item==e.item then return prior end
        return nil
    end
    if ticket<=s.high then return nil end
    s.high=ticket
    if ticket>128 then
        for k in pairs(s.seen) do if k<=ticket-128 then s.seen[k]=nil end end
    end
    -- Origin is only supplied if the actual target has been verified.
    local row={id=e.id,item=e.item,config=s.config,shape=s.shape,
        target=e.origin==s.target and s.target or nil}
    s.seen[ticket]=row
    return row,true
end
function C:event(e)
    if self.closed then return nil,"closed" end
    if self.dispatching then self:stop();return nil,"reentrant" end
    if e.owner~="player" then return nil,"owner" end
    if not time(self,e.now) then return nil,"time" end
    if (e.kind=="failed" or e.kind=="interrupted") and not positive(e.ticket) then
        return nil,"unmatched"
    end
    if not positive(e.id) or not positive(e.ticket) then
        invalidate(self);return nil,"unmatched"
    end
    if self.ignore[e.id] and not e.item then return nil,"ignored" end
    local kind=e.kind
    if kind~="sent" and kind~="start" and kind~="delay" and kind~="success" and kind~="failed"
        and kind~="interrupted" and kind~="item" then return nil,"effect" end
    if (kind=="item" and not ((e.item=="potion" and e.id==13444)
        or (e.item=="rune" and (e.id==12662 or e.id==20520)))) or (e.item and kind~="item") then
        invalidate(self);return nil,"item"
    end
    local p,fresh=track(self,e)
    if not p then invalidate(self);return nil,"stale" end
    if p.serial or p.done then return nil,"duplicate" end
    local ticket=e.ticket
    if kind=="delay" then
        if self.pending[ticket] and num(e.remaining) and e.remaining>=0 then
            p.deadline=math.max(p.deadline,e.now+math.min(30,e.remaining+2));advance(self)
        end
        return
    end
    if kind=="sent" or kind=="start" then
        if not fresh and (not self.pending[ticket] or kind=="sent" or p.started) then return nil,"duplicate" end
        if fresh and self.count>=64 then invalidate(self);return nil,"overflow" end
        if fresh then self.count=self.count+1 end
        if fresh then
            p.sentAt=e.now;p.selection=self.target;p.revision=self.revision;p.serialAtSend=self.serial
        end
        p.started=kind=="start"
        local remaining=num(e.remaining) and e.remaining>=0 and e.remaining or 8
        p.deadline=math.max(p.deadline or 0,e.now+math.min(30,remaining+2))
        self.pending[ticket]=p
        advance(self)
        return {kind=kind,id=e.id,request=ticket,expires=p.deadline,origin=p.target}
    end
    remove(self,ticket)
    advance(self)
    if kind=="failed" or kind=="interrupted" then
        p.cancelled=true
        -- A late first success may still supersede this failure.
        return {kind=kind,id=e.id,request=ticket}
    end
    local key=e.item or logical(self,e.id)
    if not key then
        p.done=true;invalidate(self);return nil,"unregistered"
    end
    local seq=self.serial+1
    local paid={kind=kind,id=e.id,request=ticket,serial=seq,origin=p.target,selection=p.selection,
        config=p.config,shape=p.shape,now=e.now,item=e.item}
    if self.accept then
        self.dispatching=true
        local ok,accepted=pcall(self.accept,paid)
        self.dispatching=nil
        if self.closed or not ok or accepted~=true then self:stop();return nil,"rejected" end
    end
    self.serial=seq;p.serial=seq
    if e.item or self.recovery[e.id] then self.settle=e.now+.8 end
    for _,k in ipairs(self.timers.family[key] or {key}) do
        self.paid[k]=seq;self.dirty[k]=self.version
    end
    return paid
end
function C:beginFrame(now)
    if self.closed or self.dispatching or not time(self,now) then return end
    self.frame=self.frame+1
    local t={frame=self.frame,config=self.config,revision=self.revision,shape=self.shape,
        target=self.target,serial=self.serial,version=self.version,now=now}
    self.open=t;self.view=nil
    return t
end
local function stamped(row,t)
    return type(row)=="table" and row.sample==t and row.through==t.serial and row.confirmed==true
end
local function independent(s,t,id,row)
    local k=logical(s,id)
    if not k or type(row)~="table" or row.sample~=t or row.confirmed~=true
        or not natural(row.through) or row.through>t.serial or row.through<(s.paid[k] or 0)
        or not natural(row.checkedAt) or row.checkedAt>t.version
        or row.checkedAt<math.max(s.allDirty,s.dirty[k] or 0)
        or type(row.ready)~="boolean" then return nil end
    return {ready=row.ready,through=row.through}
end
-- A new read is not automatically a confirmed read. The adapter owns the
-- proof for each source. Keep an unknown or native-only field out of actions.
function C:finishFrame(t,now,o)
    if self.closed or not time(self,now) or not t or self.open~=t then return nil,"stale" end
    self.open=nil
    if t.version~=self.version or t.frame~=self.frame or t.serial~=self.serial
        or t.target~=self.target or t.shape~=self.shape or t.config~=self.config
        or t.revision~=self.revision or not num(t.now) or t.now>now or now-t.now>.5
        or type(o)~="table" or o.sample~=t then return nil,"changed" end
    local v={frame=t.frame,config=t.config,revision=t.revision,target=t.target,shape=t.shape,
        now=now,version=t.version,serial=t.serial,spells={},free=false,synced=false}
    self.view=v
    if self.barrier then self.barrier=false;v.reason="barrier";return v end
    local p,g=o.power,o.gcd
    local targetFresh=stamped(o.unit,t) and o.unit.target==t.target
    local idle=self.count==0 and o.alive==true and o.controlled==false and o.casting==false
        and o.channeling==false
    -- Advice is never an action receipt. A brief, matching pending cast
    -- gets a grey acknowledgement only; other pending tickets veto it.
    if self.canForecast and targetFresh and o.alive==true and o.controlled==false then
        v.areaTarget=true
        local a=o.castPreview
        local pending=a and self.pending[a.ticket]
        if a and a.sample==t and pending and self.count==1 and pending.started and not pending.stopped
            and pending.id==a.id and pending.selection==t.target and pending.config==t.config
            and pending.shape==t.shape and pending.revision==t.revision and pending.startQuote
            and pending.startQuote.serial==t.serial and o.casting==true and o.channeling==false
            and a.finish>now and a.left>0 and a.budget>=a.fee then
            -- This is a visual wait, even after the GCD clears. No action
            -- receipt, debit confirmation or synthetic power comes from it.
            v.castPreview=a
            v.horizon=a.left
            v.forecast={[a.id]={kind="wait",seconds=a.left,through=t.serial,checkedAt=t.version}}
        elseif g and g.sample==t and o.forecast and (idle or self.count==1) then
            v.forecast={}
            for id,row in pairs(o.forecast) do
                local pending=row.pending and self.pending[row.pending]
                local flight=self.count==1 and pending and pending.id==id and pending.selection==t.target
                    and pending.config==t.config and pending.shape==t.shape and pending.revision==t.revision
                    and not pending.startQuote and pending.serialAtSend==t.serial and pending.sentAt and now-pending.sentAt<=.45
                    and row.kind=="wait" and not o.casting and not o.channeling
                if logical(self,id) and row.sample==t and row.through==t.serial and row.checkedAt==t.version
                    and (not row.untilTime or now<=row.untilTime) and (idle or flight)
                    and ((row.kind=="next" and g.clear==false) or row.kind=="wait") then
                    v.forecast[id]=row
                end
            end
            v.horizon=o.horizon
        end
    end
    -- Restricted numeric power never authorizes the ordinary decision path.
    if self.perSpell and not p and self.perSpell[o.expectedPower] and o.limited==true
        and g and g.sample==t and g.clear==true and targetFresh and idle then
        v.limited={}
        for id,row in pairs(o.spells or {}) do
            local checked=independent(self,t,id,row)
            if checked and checked.ready and checked.through==t.serial
                and row.affordable==true then v.limited[id]=true end
        end
    end
    if not stamped(p,t) or not stamped(g,t) or not natural(p.kind) or p.kind~=o.expectedPower
        or not num(p.value) or p.value<0 or not num(p.limit) or p.limit<=0 or p.value>p.limit
        or type(g.clear)~="boolean" or o.calibrated~=true then v.reason="unconfirmed";return v end
    v.synced=true;v.through=t.serial;v.gcdClear=g.clear
    v.power={kind=p.kind,value=p.value,limit=p.limit}
    v.targetFresh=targetFresh
    for id,row in pairs(o.spells or {}) do
        v.spells[id]=independent(self,t,id,row)
    end
    v.free=idle and o.unresolved==false
    if not v.free then v.reason="busy" end
    return v
end
function C:current(v,now)
    return not self.closed and self.view==v and v~=nil and num(now) and now>=self.now and now-v.now<=.5 and v.version==self.version
end
-- A reserved member blocks every ordinary source that would spend it.
-- Explicit tactical permission, not the existence of an opportunity, releases it.
function C:available(v,id,now,reserved,authorized)
    if not positive(id) or not self:current(v,now) or not v.free or not v.gcdClear or not v.targetFresh then return false end
    local row=v.spells[id]
    if not row or not row.ready then return false end
    local k=logical(self,id)
    if reserved and authorized~=id then
        for _,member in ipairs(self.timers.family[k] or {k}) do
            if reserved[member] then return false end
        end
    end
    return true
end
