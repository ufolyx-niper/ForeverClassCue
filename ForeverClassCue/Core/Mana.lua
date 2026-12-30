-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local T={}
n.ManaDisplay=T
local supported={PRIEST=true,SHAMAN=true,PALADIN=true,DRUID=true,MAGE=true,HUNTER=true,WARLOCK=true}
function T.supports(token) return supported[token]==true end
function T.initialize(class)
    if not supported[class] or T.class then return end
    T.class=class
--[[
Five Second Rule Forever 1.0.0, Tracker.lua (unmodified), by Leuce
https://www.curseforge.com/wow/addons/five-second-rule-forever/files/10182141
MIT License
Copyright (c) 2026 Leuce

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]
local function loadTracker(...)
local _, FSR = ...
FSR.MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0

function FSR.Public(value)
    return not (issecretvalue and issecretvalue(value))
end

-- Tracks mana spending and the five-second countdown.
local Tracker = {}
Tracker.__index = Tracker
FSR.Tracker = Tracker

function Tracker.New(now)
    return setmetatable({pending={}, unknownUntil=now + 5, lastDrop=-100,
        casting=false, channel=false, channelRate=0}, Tracker)
end

local function Key(guid)
    if FSR.Public(guid) and type(guid) == "string" then return guid end
end

function Tracker:ReadCost(spellID)
    if not FSR.Public(spellID) or type(spellID) ~= "number" then return nil end
    local costs = C_Spell.GetSpellPowerCost(spellID)
    if not FSR.Public(costs) then return nil end
    -- Public spell IDs from cast events are valid; nil means no resource cost.
    if costs == nil then return 0, 0 end
    if type(costs) ~= "table" then return nil end
    local total, rate = 0, 0
    for _, entry in ipairs(costs) do
        if not FSR.Public(entry.type) then return nil end
        if entry.type == FSR.MANA then
            if not FSR.Public(entry.requiredAuraID) or not FSR.Public(entry.hasRequiredAura) then return nil end
            if not entry.requiredAuraID or entry.requiredAuraID == 0 or entry.hasRequiredAura then
                if not FSR.Public(entry.cost) or not FSR.Public(entry.costPerSec) then return nil end
                total = total + (entry.cost or 0)
                rate = rate + (entry.costPerSec or 0)
            end
        end
    end
    return total, rate
end

function Tracker:Snapshot(guid, spellID, now)
    for key, entry in pairs(self.pending) do
        if now - entry.at > 30 then self.pending[key] = nil end
    end
    local key = Key(guid)
    if key and self.pending[key] then return end
    local cost, rate = self:ReadCost(spellID)
    local entry = {cost=cost, rate=rate, at=now}
    if key then self.pending[key] = entry end
end

function Tracker:Spend(now)
    self.lastSpend, self.unknownUntil = now, 0
end

function Tracker:Unknown(now)
    self.lastSpend, self.unknownUntil = nil, now + 5
end

function Tracker:Observe(mana, maximum, now)
    if not FSR.Public(mana) or not FSR.Public(maximum) then
        self.mana, self.maximum = nil, nil
        if self.channel and self.channelRate > 0 then self:Unknown(now) end
        return
    end
    if self.mana and maximum == self.maximum and mana < self.mana then
        self.lastDrop = now
        if self.channel and self.channelRate > 0 then self:Spend(now) end
        if self.awaitingDrop and now - self.awaitingDrop <= 0.3 then
            self:Spend(now)
            self.awaitingDrop = nil
        end
    end
    self.mana, self.maximum = mana, maximum
end

function Tracker:Succeeded(guid, spellID, now)
    local key = Key(guid)
    local entry = key and self.pending[key]
    if key then self.pending[key] = nil end
    local cost, rate
    if entry and now - entry.at <= 30 then cost, rate = entry.cost, entry.rate
    else cost, rate = self:ReadCost(spellID) end
    if cost and cost > 0 then
        self:Spend(now)
    elseif cost == nil then
        if now - self.lastDrop <= 0.3 then self:Spend(self.lastDrop)
        else self:Unknown(now); self.awaitingDrop = now end
    end
    if self.channel and rate then self.channelRate = rate end
end

function Tracker:Start(guid, spellID, now, channel)
    self:Snapshot(guid, spellID, now)
    self.casting = true
    self.channel = not not channel
    self.castKey = Key(guid)
    if channel then
        local _, rate = self:ReadCost(spellID)
        self.channelRate = rate or 0
        self.channelUnknown = rate == nil
    end
end

function Tracker:Stop(guid, now, failed)
    local key = Key(guid)
    -- A queued cast's late STOP must not stop a newer cast's indicator.
    if self.castKey and key and self.castKey ~= key then return end
    if self.channel and (self.channelUnknown or (self.channelRate > 0 and self.mana == nil)) then
        self:Unknown(now)
    end
    self.casting, self.channel, self.channelRate, self.castKey = false, false, 0, nil
    self.channelUnknown = nil
    if failed and key then self.pending[key] = nil end
end

function Tracker:State(now)
    local preparing = self.casting and not self.channel
    if now < self.unknownUntil or (self.channel and (self.channelUnknown or (self.channelRate > 0 and self.mana == nil))) then
        return {unknown=true, casting=preparing}
    end
    local remaining = self.lastSpend and math.max(0, 5 - (now - self.lastSpend)) or 0
    return {unknown=false, remaining=remaining, casting=preparing,
        active=remaining > 0, regenerating=remaining <= 0 and not preparing,
        -- Animation phase; not synchronized to server mana ticks.
        phase=((now - (self.lastSpend and self.lastSpend + 5 or self.unknownUntil)) % 2) / 2}
end
end
local FSR={}
loadTracker("FiveSecondRule",FSR)
local api=n.ReadAPI
local call,num=api.Call,api.Num

local function defaults()
    return {mode=1,combat=true,full=true,seconds=true,pom=true,name=false,scale=1,pomScale=1,pomCombat=true}
end
T.defaults=defaults
function T.auto(tree,strategy)
    if class=="PRIEST" then return tree==1 or tree==2 end
    if class=="PALADIN" or class=="DRUID" or class=="SHAMAN" then
        if strategy and strategy~="auto" then return strategy=="resto" or strategy=="holy" end
        return tree==(class=="PALADIN" and 1 or 3)
    end
    return false
end
local tracker,seen,started,enabled,accepted
function T.reset()
    tracker=FSR.Tracker.New(GetTime())
    seen,started={},{}
    accepted=nil;T.deadline=nil;T.full=nil
end
T.reset()
function T.refreshRole()
    local config,slot=api.ActiveBuild()
    local tree=call(api.PrepTree)
    local strategy=n.db and n.db.strategy
    local staged=config and call(C_Traits and C_Traits.ConfigHasStagedChanges,config)
    local again,group=api.ActiveBuild()
    local key
    if config and staged==false and config==again and slot==group then
        key=slot and slot>0 and slot%1==0 and "slot"..slot or "build"..config
    elseif config or slot then tree=nil end
    local profile=n.Profiles.current
    if not T.cfg or key~=T.key or config~=T.config or tree~=T.tree or strategy~=T.strategy or profile~=T.profile then
        if T.cancel then T.cancel() end
        T.reset()
        T.roleChanged=true
        T.key,T.config,T.tree,T.strategy,T.profile=key,config,tree,strategy,profile
        T.cfg=T.decode(n.Profiles.displayValue(key)) or defaults()
    end
    T.healer=T.auto(tree,strategy)
    T.holy=class=="PRIEST" and tree==2
end
function T.enabled()
    local d=T.cfg
    return d and (d.mode==2 or d.mode==1 and T.healer) and n.db and n.db.cueEnabled~=false
        and n.db.enabled~=false and not n.liveFault and not n.liveSuspended
end
-- Keep the public tracker in its own namespace. Never pass its result to the rotation.
local function observe(now)
    local mana=UnitPower("player",FSR.MANA)
    local maximum=UnitPowerMax("player",FSR.MANA)
    T.full=FSR.Public(mana) and FSR.Public(maximum) and type(mana)=="number"
        and type(maximum)=="number" and maximum>0 and mana>=maximum
    tracker:Observe(mana,maximum,now)
end
local function available()
    if not T.enabled() or call(UnitIsDeadOrGhost,"player")~=false then
        if enabled then T.reset() end
        enabled=false
        return false
    end
    if not enabled then enabled=true;observe(GetTime()) end
    return true
end
local function output(now)
    local state=tracker:State(now)
    T.deadline=state.active and now+state.remaining or nil
    if state.active and not (T.cfg.full and T.full) and num(call(UnitPowerType,"player"))==FSR.MANA then
        return state.remaining
    end
end
local function left(now)
    if available() then return output(now) end
end
function T.left(now)
    local ok,v=pcall(left,now)
    if ok then return v end
    T.reset()
end

local function dispatch(ev,unit,a,b,c)
    if ev=="PLAYER_DEAD" or ev=="PLAYER_ALIVE" or ev=="PLAYER_ENTERING_WORLD" or ev=="PLAYER_LEAVING_WORLD" then
        T.reset();enabled=false;return
    end
    if not FSR.Public(unit) then T.reset();return end
    if unit~="player" or not available() then return end
    local now=GetTime()
    if ev=="UNIT_POWER_UPDATE" or ev=="UNIT_MAXPOWER" then
        if FSR.Public(a) and a=="MANA" then observe(now) end
    elseif ev=="UNIT_DISPLAYPOWER" then
        -- Keep a paid form change's clock but do not show it on rage/energy.
        observe(now)
    else
        local sent=ev=="UNIT_SPELLCAST_SENT"
        local guid,id=a,b
        if sent then guid,id=b,c end
        local key=FSR.Public(guid) and type(guid)=="string" and guid~="" and guid or nil
        guid=key
        for k,t in pairs(seen) do if now-t>30 then seen[k]=nil end end
        for k,t in pairs(started) do if now-t>30 then started[k]=nil end end
        if ev=="UNIT_SPELLCAST_STOP" or ev=="UNIT_SPELLCAST_CHANNEL_STOP" then
            tracker:Stop(guid,now,false)
        elseif ev=="UNIT_SPELLCAST_FAILED" or ev=="UNIT_SPELLCAST_INTERRUPTED" or ev=="UNIT_SPELLCAST_FAILED_QUIET" then
            tracker:Stop(guid,now,true)
            if key then seen[key]=now;started[key]=nil;tracker.pending[key]=nil end
        elseif ev=="UNIT_SPELLCAST_CHANNEL_START" then
            tracker:Start(guid,id,now,true)
        elseif key and seen[key] then
            return
        elseif sent then
            tracker:Snapshot(guid,id,now)
        elseif ev=="UNIT_SPELLCAST_START" then
            if key and not started[key] then
                -- SENT can still be queued behind a different paid spell.
                tracker.pending[key]=nil
                started[key]=now
            end
            tracker:Start(guid,id,now,false)
        elseif ev=="UNIT_SPELLCAST_SUCCEEDED" then
            if key then seen[key]=now end
            local start=key and started[key]
            if key then started[key]=nil end
            if start and accepted and start<accepted and now-start<=30 then
                -- A late result from an older cast must not restart a newer clock.
                tracker.pending[key]=nil
                tracker:Unknown(now)
            else
                tracker:Succeeded(guid,id,now)
                if start and tracker.lastSpend==now then accepted=now end
            end
        end
    end
    output(now)
end
function T.event(...)
    if not pcall(dispatch,...) then T.reset() end
end

end
