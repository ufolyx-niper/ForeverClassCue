-- SPDX-License-Identifier: GPL-2.0-only
-- Loaded only by the integration host. Constructing a driver subscribes to nothing.
local _,ns=...
local D={}
D.__index=D
ns.CombatDriver=D
local A=ns.ReadAPI
local call,field,num=A.Call,A.Field,A.Num
local casts={UNIT_SPELLCAST_DELAYED="delay",UNIT_SPELLCAST_SENT="sent",UNIT_SPELLCAST_START="start",UNIT_SPELLCAST_SUCCEEDED="success",
    UNIT_SPELLCAST_FAILED="failed",UNIT_SPELLCAST_FAILED_QUIET="failed",UNIT_SPELLCAST_INTERRUPTED="interrupted"}
local changes={PLAYER_TARGET_CHANGED="target",UPDATE_SHAPESHIFT_FORM="shape",
    ACTIVE_TALENT_GROUP_CHANGED="page",PLAYER_TALENT_UPDATE="book",SPELLS_CHANGED="book",
    PLAYER_ENTERING_WORLD="world",PLAYER_EQUIPMENT_CHANGED="equipment",
    PLAYER_DEAD="target",PLAYER_REGEN_ENABLED="target",PLAYER_REGEN_DISABLED="state",
    SPELL_UPDATE_COOLDOWN="state",BAG_UPDATE_COOLDOWN="state",BAG_UPDATE_DELAYED="state"}
local unitEvents={UNIT_POWER_UPDATE="state",UNIT_MAXPOWER="state",UNIT_DISPLAYPOWER="shape",
    UNIT_AURA="state",UNIT_SPELLCAST_STOP="state",UNIT_SPELLCAST_CHANNEL_START="state",
    UNIT_SPELLCAST_CHANNEL_UPDATE="state",UNIT_SPELLCAST_CHANNEL_STOP="state"}
local function now() return num(call(GetTime)) end
local function casting()
    if type(UnitCastingInfo)~="function" then return end
    local ok,name,_,_,start,finish,_,guid,_,id=pcall(UnitCastingInfo,"player")
    if not ok then return end
    local _,readable=ns.Clean(name)
    if readable then
        return name~=nil,num(ns.Clean(finish)),num(ns.Clean(id)),ns.Clean(guid),num(ns.Clean(start))
    end
end
local function channeling()
    local name,ok=call(UnitChannelInfo,"player")
    if ok then return name~=nil end
end
-- Reads are deliberately unstamped. Correlating them with an acknowledged
-- spend needs independent evidence supplied by the class adapter.
local function readNumber(fn,...)
    if type(fn)~="function" then return nil,"missing" end
    local ok,raw=pcall(fn,...)
    if not ok then return nil,"error" end
    local value,public=ns.Clean(raw)
    if not public then return nil,"hidden" end
    if not num(value) then return nil,"invalid" end
    return value,"ok"
end
function D.power(kind,fixed)
    local first,one=readNumber(UnitPowerType,"player")
    local value,current=readNumber(UnitPower,"player",kind)
    local limit,maximum=readNumber(UnitPowerMax,"player",kind)
    local last,two=readNumber(UnitPowerType,"player")
    local mana=fixed and kind==0
    if not ((first==kind or (mana and one=="hidden")) and (last==kind or (mana and two=="hidden"))) then
        return nil,"类型不符或未知"
    end
    if (value and value<0) or (limit and limit<=0) or (limit and value and value>limit) then return nil,"数值无效" end
    if not value or not limit then
        if current=="hidden" and (limit or maximum=="hidden") then return nil,"受限",true end
        return nil,"不可用"
    end
    return {kind=kind,value=value,limit=limit},"可读"
end
-- Native duration objects can be userdata. Keep method lookup and invocation
-- inside the protected call, then discard unreadable return values.
local function zeroOf(obj) return obj:IsZero() end
local function remainingOf(obj) return obj:GetRemainingDuration() end
function D.zero(obj)
    if obj then
        local zero=call(zeroOf,obj)
        if type(zero)=="boolean" then return zero end
    end
end
function D.cooldown(id,facts)
    local cd
    if facts then cd=facts.cooldown(id,true)
    else cd=A.SpellAPI("GetSpellCooldown",id) end
    local own=A.SpellAPI("GetSpellCooldownDuration",id,true)
    local zero=D.zero(own)
    local left=own and num(call(remainingOf,own))
    local active,enabled
    if facts then active,enabled=cd.active,cd.enabled
    else active,enabled=field(cd,"isActive"),field(cd,"isEnabled") end
    local status
    if enabled==true then
        if (left and left>0) or zero==false then status=false
        elseif zero==true or active==false then status=true end
    end
    if facts then
        cd.ready,cd.remaining=status,left
        return cd
    end
    return {ready=status,active=active,enabled=enabled,remaining=left,
        start=num(field(cd,"startTime")),duration=num(field(cd,"duration")),rate=num(field(cd,"modRate"))}
end
function D.item(id)
    local api=C_Item
    if not api or type(api.GetItemCooldown)~="function" then return end
    local count=num(call(api.GetItemCount,id,false,false,false,false))
    if not count or count<0 then return end
    if count==0 then return {id=id,count=0} end
    local ok,start,duration,enable=pcall(api.GetItemCooldown,id)
    if not ok then return end
    local ready=ns.Clean(enable)==true and ns.Clean(start)==0 and ns.Clean(duration)==0
    return {id=id,count=count,ready=ready,usable=call(api.IsUsableItem,id)==true}
end

function D.new(spec)
    return setmetatable({session=ns.CombatSession.new(spec),spec=spec,seq=0,keys={},slots={}},D)
end
-- Retain at most 128 raw handles, in memory only. Once a handle could have
-- been evicted, an unpaired terminal notification cannot prove a new payment.
local function correlate(d,raw,kind)
    local guid=ns.Clean(raw)
    if type(guid)~="string" or guid=="" then return end
    if d.keys[guid] then return d.keys[guid] end
    if d.seq>=128 and kind~="sent" and kind~="start" then return end
    local n=d.seq+1;d.seq=n
    local pos=(n-1)%128+1
    if d.slots[pos] then d.keys[d.slots[pos]]=nil end
    d.slots[pos]=guid;d.keys[guid]=n
    return n
end
function D:stop()
    if self.frame then
        self.frame:SetScript("OnEvent",nil);self.frame:UnregisterAllEvents()
    end
    self.running=false;self.keys={};self.slots={}
    self.session:stop()
end
local function onEvent(d,event,unit,a,b,c)
    local s=d.session
    event=ns.Clean(event)
    if not event then s:change("unknown");return end
    if event=="UPDATE_SHAPESHIFT_FORM" then
        -- Never infer stable form from two matching reads on a shape user.
        -- Fixed-mana alone is insufficient (e.g. Ghost Wolf).
        local caps=d.spec.capabilities
        local refresh=caps and caps.formRefresh==true and d.spec.fixedMana==true
            and call(UnitPowerType,"player")==0
            and (not caps.requireUnshifted or call(GetShapeshiftForm)==0)
        s:change(refresh and "state" or "shape")
        if d.onForm then d.onForm(refresh==true) end
        return
    end
    if event=="BAG_UPDATE_DELAYED" then ns.Supply.inventoryChanged() end
    if changes[event] then s:change(changes[event]);return end
    local who=ns.Clean(unit)
    if who==nil then s:change("unknown");return end
    if who~="player" then return end
    if unitEvents[event] then
        if event=="UNIT_SPELLCAST_STOP" then
            local guid=ns.Clean(a)
            local key=type(guid)=="string" and d.keys[guid]
            if key and s.pending[key] then s.pending[key].stopped=true end
        end
        s:change(unitEvents[event]);return
    end
    local kind=casts[event]
    if not kind then return end
    local id,guid
    if kind=="sent" then id=num(ns.Clean(c));guid=ns.Clean(b)
    else id=num(ns.Clean(b));guid=ns.Clean(a) end
    if not id then s:change("unknown");return end
    if s.ignore[id] then return end
    if s:manual(id) then
        if kind=="success" and ns.Record then ns.Record.note("ledger","manual "..id) end
        return
    end
    if not s.byID[id] and not s.recovery[id] and ns.Watch and ns.Watch.equippedSpell and ns.Watch.equippedSpell(id) then
        if kind=="success" or kind=="failed" or kind=="interrupted" then
            s:equipmentResult(type(guid)=="string" and d.keys[guid],id)
        end
        if ns.Record then ns.Record.note("trinket",kind.." "..id) end
        return
    end
    -- A verified heal-only consumable is external to the class ledger.
    -- Never absorb an existing ticket or bypass a recovery/item owner.
    local caps=d.spec.capabilities
    if caps and caps.externalHealing and caps.externalHealing[id]==true
        and not s.byID[id] and not s.recovery[id] and not d.spec.recovery
        and type(guid)=="string" and guid~="" and not d.keys[guid] and s.count==0 then
        s:change("state")
        if kind=="success" and ns.Record then ns.Record.note("ledger","external-heal "..id) end
        return
    end
    local clock=now()
    if not clock then s:change("unknown");return end
    local remaining,origin
    if kind=="start" or kind=="delay" then
        local busy,finish,actual=casting()
        if busy and finish and actual==id then remaining=math.max(0,finish/1000-clock) end
    elseif kind=="sent" and d.spec.origin then
        -- Explicit opt-in only. The adapter must verify the request's unit,
        -- not just take the current selection for a mouseover or focus cast.
        origin=d.spec.origin(id,s.target)
    end
    local key=correlate(d,guid,kind)
    local own=s.cadence and s.cadence[s.byID[id]]
    local matched=key and s.pending[key] and s.pending[key].id==id
    local receipt,why=s:event({owner="player",id=id,ticket=key,now=clock,kind=kind,
        remaining=remaining,origin=origin})
    if (kind=="failed" or kind=="interrupted") and d.cancelForecast then
        if not own then d.cancelForecast(id)
        elseif matched and receipt then
            local other=false
            for _,pending in pairs(s.pending) do if pending.id==id then other=true end end
            if not other then d.cancelForecast(id) end
        end
    end
    if receipt and d.quote and (kind=="sent" or kind=="start") then
        d.quote(s.pending[key],kind,clock)
    end
    if ns.Record and why then ns.Record.note("ledger",kind.." "..id.." "..why) end
end
function D:start()
    if self.running or self.session.closed or ns.active~=self.spec.class or not ns.active then return false end
    if call(InCombatLockdown)~=false then return false end
    local f=CreateFrame("Frame")
    self.frame=f
    local ok=pcall(function()
        for e in pairs(casts) do assert(f:RegisterUnitEvent(e,"player")~=false) end
        for e in pairs(unitEvents) do assert(f:RegisterUnitEvent(e,"player")~=false) end
        for e in pairs(changes) do assert(f:RegisterEvent(e)~=false) end
    end)
    if not ok then self:stop();return false end
    self.running=true
    f:SetScript("OnEvent",function(_,event,...)
        if not self.running then return end
        local success=pcall(onEvent,self,event,...)
        if success and self.observe and not self.session.closed then
            local unit,ty=...
            success=pcall(self.observe,ns.Clean(event),ns.Clean(unit),(ns.Clean(ty)))
        end
        if success and self.wake and not self.session.closed then
            local key=ns.Clean(event)
            if casts[key] or key=="SPELL_UPDATE_COOLDOWN" or key=="UNIT_SPELLCAST_STOP"
                or key=="PLAYER_TARGET_CHANGED" or key=="PLAYER_EQUIPMENT_CHANGED" or key=="SPELLS_CHANGED" then
                success=pcall(self.wake,casts[key] or (key=="SPELL_UPDATE_COOLDOWN" and "cd" or "change"))
            end
        end
        if not success or self.session.closed then self:stop() end
    end)
    return true
end
-- Item accounting requires an explicitly verified local consumption, not
-- a cooldown update or a BAG_UPDATE. Use the same ticket allocator.
function D:consumed(item,id,receipt)
    if not self.running then return end
    if not num(receipt) or receipt<=0 or receipt%1~=0 or
        not ((item=="potion" and id==13444) or (item=="rune" and (id==12662 or id==20520))) then
        self.session:change("unknown");return nil,"unmatched"
    end
    if receipt<=(self.receipt or 0) then return nil,"duplicate" end
    self.receipt=receipt;self.seq=self.seq+1
    local paid,why=self.session:event({owner="player",kind="item",item=item,id=id,
        ticket=self.seq,now=now()})
    if self.session.closed then self:stop() end
    return paid,why
end
function D:sample(collect)
    if not self.running then return nil,"inactive" end
    local t=self.session:beginFrame(now())
    if not t then return nil,"clock" end
    local busy,finish,id,guid,start=casting()
    local channel=channeling()
    if busy and channel==false and type(guid)=="string" and start and finish
        and start>=0 and start<=t.now*1000 and finish>t.now*1000 and finish-start<=30000 then
        t.reading={key=self.keys[guid],id=id,start=start,finish=finish}
    end
    local dead=call(UnitIsDeadOrGhost,"player")
    local ok,o=pcall(collect,t)
    if not ok or type(o)~="table" then self:stop();return nil,"collector" end
    local still,ends,actual,handle,began=casting()
    if busy~=false or still~=false then o.casting=true end
    if channel~=false or channeling()~=false then o.channeling=true end
    if (o.castPreview or o.intent) and (not still or o.channeling or ends~=finish or began~=start or actual~=id
        or handle~=guid or (self.spec.class~="MAGE" and call(IsPlayerMoving)==true)) then
        o.castPreview,o.intent=nil,nil
    end
    if dead~=false or call(UnitIsDeadOrGhost,"player")~=false then o.alive=false end
    local valid,v,reason=pcall(self.session.finishFrame,self.session,t,now(),o)
    if not valid then self:stop();return nil,"invalid" end
    return v,reason
end
