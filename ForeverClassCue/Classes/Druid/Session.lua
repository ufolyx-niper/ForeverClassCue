-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("DRUID","Session",function(_,ns)
local D=ns.Druid
local Session={}
Session.__index=Session
function D.new()
    return setmetatable({last=0,paid={},pending={}},Session)
end

-- Inputs are normalized public facts, not raw UNIT_* payloads. Tickets identify
-- requests, serials order confirmed successes. Either may arrive without the other.
function Session:event(e)
    if e.owner~="player" or not D.natural(e.id) then return false end
    local key=D.byID[e.id]
    if not key then return false end
    local pending=self.pending[key]
    local ticket=D.natural(e.ticket) and e.ticket>0
    if e.kind=="sent" then
        if not ticket or not ns.ReadAPI.Num(e.untilTime) or not D.natural(e.config)
            or e.config~=self.config or e.ticket<=(self.ticket or 0) then return false end
        self.ticket=e.ticket
        self.pending[key]={ticket=e.ticket,id=e.id,expires=e.untilTime}
        return true
    end
    local success=e.kind=="success"
    if not success and e.kind~="failed" and e.kind~="interrupted" then return false end
    if pending and ticket and pending.ticket==e.ticket and pending.id==e.id then
        self.pending[key]=nil
    end
    if not success or not D.natural(e.serial) or e.serial==0 then return false end
    local changed=false
    for _,member in ipairs(D.timers.family[key]) do
        local old=self.paid[member]
        if not old or old.serial<e.serial then
            self.paid[member]={serial=e.serial,id=e.id}
            changed=true
        end
    end
    self.last=math.max(self.last,e.serial)
    return changed
end

function Session:ready(key,id,spell)
    if not self.book or not id or self.pending[key] or not spell or spell.ready~=true
        or self.book.known[key]~=id or not D.natural(spell.through)
        or spell.through>self.last then return false end
    local paid=self.paid[key]
    return not paid or spell.through>=paid.serial
end

local function older(current,previous)
    return not D.natural(current) or (previous and current<previous)
end

-- Previous display choices do not authorize any action. The first sample after a switch is a barrier,
-- even if the reported power type happens to be the same as before.
function Session:step(s)
    -- Latch even a malformed or stale first packet. Only a new character
    -- instance may return to the legacy, unreserved caller contract.
    if s.druid~=nil then self.requireDruid=true end
    local out={}
    local function stop(reason) out.reason=reason;return out end
    if not D.natural(s.frame) or s.frame<=(self.frame or -1) then return stop("stale") end
    self.frame=s.frame
    if older(s.config,self.config) or older(s.shape,self.shape) or older(s.target,self.target)
        or not ns.ReadAPI.Num(s.now) then
        self.form=nil
        return stop("generation")
    end
    local switched=s.config~=self.config or s.shape~=self.shape
    if s.config~=self.config then self.pending={};self.book=nil;self.revision=nil end
    self.config,self.shape,self.target=s.config,s.shape,s.target
    for key,p in pairs(self.pending) do
        if s.now>=p.expires then self.pending[key]=nil end
    end
    local book=s.book
    if not older(s.revision,self.revision) then
        self.revision=s.revision
        if book and book.config==s.config and book.revision==s.revision then self.book=book end
    end
    local r=s.resource
    if s.alive~=true or not r or r.frame~=s.frame or r.shape~=s.shape or not r.form then
        self.form=nil
        return stop("unconfirmed")
    end
    switched=switched or self.form~=r.form
    self.form=r.form
    out.form=r.form
    if not D.power[r.form] then return stop("form") end
    if switched or s.through~=self.last then return stop("sync") end
    if s.limited then
        if r.observedKind~=D.power[r.form] or r.value or not s.druid
            or s.druid.floor~=0 or s.druid.guard or s.druid.shift or s.druid.pool then return stop("resource") end
    else
        if s.synced~=true and not s.adviceOnly then return stop("sync") end
        if r.kind~=D.power[r.form] or not D.natural(r.value) or not D.natural(r.limit)
            or r.value>r.limit or r.limit==0 then return stop("resource") end
        out.power,out.limit=r.value,r.limit
    end
    local t=s.unit
    if not t or t.target~=s.target or t.frame~=s.frame or t.through~=self.last then return stop("target") end
    if r.form=="cat" and t.kind=="enemy" and r.target==s.target and D.natural(r.combo)
        and r.combo<=D.combo.max then out.combo=r.combo end
    if not self.book or self.book~=book or not D.natural(s.revision)
        or self.revision~=s.revision or book.revision~=s.revision then return stop("book") end
    if s.limited then
        if t.kind~="enemy" or t.task then return stop("target") end
        if r.form=="cat" then
            if r.target~=s.target or not D.natural(s.limitedCombo) or s.limitedCombo>=D.combo.max then return stop("resource") end
            out.combo=s.limitedCombo
        end
    end
    if self.requireDruid then
        local d=s.druid
        if type(d)~="table" or d.frame~=s.frame or d.shape~=s.shape or d.target~=s.target
            or d.config~=s.config or d.revision~=s.revision or d.through~=s.through
            or not D.natural(d.floor) or type(d.hold)~="boolean"
            or type(d.held)~="table" or d.heldComplete~=true then return stop("context") end
    end
    if (not s.advice and not s.limited and (s.free~=true or s.gcdClear~=true)) or not s.spells then return stop("busy") end
    return D.decide(self,s,out)
end
end)
