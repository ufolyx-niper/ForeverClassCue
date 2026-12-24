-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Clock",function(...)
-- Fallback clock for cooldowns the client cannot disclose.
-- Pure logic: fed by events, never calls the game.
local _,ns=...
local GCD=1.5
-- Seconds between a cast being accepted and its success event, for spells
-- that have no cast bar. Multi-Shot needs a short stand before it fires.
local LAG={multi=0.45}
local c
function ns.ClockReset()
    local keep=c or {}
    c={gcdEnd=0,gcdStart=0,fuzzyUntil=0,ends={},starts={},last={},base=keep.base or {},modifiers=keep.modifiers or {}}
    ns.clock=c
end
ns.ClockReset()
function ns.ClockConfig(arcaneCut) c.modifiers.improvedArcane=arcaneCut end
function ns.ClockEquipment(five) c.modifiers.wildstalker=five and 1 or 0 end
function ns.ClockBase(key,seconds) c.base[key]=seconds end
function ns.ClockDuration(key,member)
    if ns.family[key] then return ns.cooldowns.duration(key,member,c.modifiers) end
    if key==member then return c.base[key] end
end
-- The game reports "cooling down" for a spell the clock holds ready, with no
-- global cooldown known. The usual cause is a spell this addon does not time
-- (Trueshot Aura, an aspect, a trap): take it as a global cooldown starting
-- now. Returns true while that explanation still holds; false once the flag
-- has outlasted a global cooldown, which means the prediction itself is wrong.
function ns.ClockContradict(key,now)
    c.contra=c.contra or {}
    if not c.contra[key] then c.contra[key]=now end
    -- A global cooldown flags every spell at once. One spell alone is more
    -- likely a wrong prediction: no sweep is started for it.
    if c.gcdEnd<=now and not c.contraGCD then
        local together=0
        for _,at in pairs(c.contra) do if now-at<0.3 then together=together+1 end end
        if together>=2 then c.gcdStart=c.contra[key];c.gcdEnd=c.contra[key]+GCD;c.contraGCD=true end
    end
    return now<c.contra[key]+GCD+0.3
end
function ns.ClockAgree(key)
    if not c.contra then return end
    c.contra[key]=nil
    if not next(c.contra) then c.contraGCD=nil end
end
-- A spell this addon does not time (an aspect, Wing Clip) went off. Whether it
-- started a global cooldown is decided a moment later, from the game's flags.
-- Field 2026-12-16: pressed as another global cooldown ended, its own was not
-- seen, and Hawk was drawn grey for up to a second.
function ns.ClockOther(now)
    if c.other and now-c.other<=0.6 then return end
    c.other=nil
    if c.gcdEnd-now<=0.35 then c.other=now end
end
function ns.ClockOtherDue(now)
    local at=c.other
    if at and (now<at or now-at>0.6) then c.other=nil;return false end
    return at~=nil and now>=at+0.1 and now>=c.gcdEnd+0.15
end
-- flags: spell key -> the game's readable "cooling down" flag. A global
-- cooldown flags every spell at once, so one spell that is readably free rules
-- it out. One use per cast. The contradiction goes on record here, because the
-- new global cooldown hides it from ClockContradict: a flag that never clears
-- is explained away for two casts in a row, not for ever.
function ns.ClockOtherJudge(now,flags)
    local at,seen=c.other,false
    for key,active in pairs(flags) do
        if active==false then return false end
        local left,known=ns.ClockLeft(key,now)
        local since=c.contra and c.contra[key]
        if active==true and known and left<=0 and not (since and since<at-GCD-0.3) then seen=seen or {};seen[key]=true end
    end
    if not seen then return false end
    c.contra=c.contra or {}
    for key in pairs(seen) do c.contra[key]=c.contra[key] or at end
    c.other=nil;c.gcdStart=at;c.gcdEnd=at+GCD;c.otherStart=at
    return true
end
-- A spell reads as free: a global cooldown inferred above is over.
function ns.ClockOtherOver(now)
    if c.otherStart and c.otherStart==c.gcdStart and c.gcdEnd>now then c.gcdEnd=now end
    c.otherStart=nil
end
function ns.ClockOtherRunning(now) return c.otherStart~=nil and c.otherStart==c.gcdStart and c.gcdEnd>now end
function ns.ClockGCD(now)
    local left=c.gcdEnd-now
    if left>0 then return left,c.gcdStart end
    return 0
end
-- A request went out or the shared clock may still be settling: the game's
-- "on cooldown" flag cannot be told apart from the global cooldown yet.
-- The same holds for a moment around the predicted end of the spell's own
-- cooldown: the clock may be a few frames ahead of the game.
function ns.ClockFuzzy(now,key)
    local e=key and c.ends[key]
    return now<c.gcdEnd+0.3 or now<c.fuzzyUntil or (e~=nil and now>=e-0.05 and now<e+0.3)
end
local function Revert(now)
    local p=c.provisional;c.provisional=nil
    if not p then return end
    for member,previous in pairs(p.previous) do
        c.ends[member]=previous or nil
        c.set[member]=p.previousSet[member]
    end
    c.starts[p.key]=nil
    -- Back to the global cooldown that was running before the press.
    if c.gcdStart==p.start then c.gcdEnd=p.gcdEnd;c.gcdStart=p.gcdStart end
    c.fuzzyUntil=math.max(c.fuzzyUntil,now+0.3)
end
-- A request left for the server. A spell without a cast bar (Multi-Shot)
-- counts as pressed from here: its global cooldown and cooldown start now,
-- provisionally, and are taken back if no success follows.
-- Returns true when the press was taken provisionally. Further presses of the
-- same spell join it: it is taken back only when every one of them has failed.
function ns.ClockSent(key,now,members,guid)
    c.fuzzyUntil=math.max(c.fuzzyUntil,now+1)
    if c.provisional and c.provisional.key==key then
        table.insert(c.provisional.requests,{guid=guid,at=now});return false
    end
    -- Pressed deep inside a global cooldown: the server will most likely
    -- refuse it. Only a press at the end of one (the queue window) counts.
    if not LAG[key] or c.provisional or now<c.gcdEnd-0.4 then return false end
    local start=math.max(now,c.gcdEnd)
    c.set=c.set or {}
    local previous,previousSet={},{}
    for _,member in ipairs(ns.family[key] or members or {key}) do
        previousSet[member]=c.set[member]
        previous[member]=c.ends[member] or false
        local d=ns.ClockDuration(key,member)
        if d then c.ends[member]=start+LAG[key]+d;c.set[member]=start end
    end
    c.provisional={key=key,requests={{guid=guid,at=now}},start=start,previous=previous,previousSet=previousSet,gcdEnd=c.gcdEnd,gcdStart=c.gcdStart}
    c.starts[key]=start
    c.gcdEnd=start+GCD;c.gcdStart=start
    return true
end
function ns.ClockProvisional(key) return c.provisional~=nil and c.provisional.key==key end
-- No success within this time after the start: taken back.
function ns.ClockProvisionalEnd() return c.provisional and c.provisional.start+1 end
-- Field 2026-12-15: a second press refused while the first was still firing
-- took the first one's global cooldown away. Only the request that failed goes.
function ns.ClockFailed(key,now,guid)
    local p=c.provisional
    if not p or p.key~=key then return end
    local index
    for i,request in ipairs(p.requests) do if guid~=nil and request.guid==guid then index=i end end
    -- An unreadable failure may belong to a press that was never recorded: it
    -- does not touch a known one. The time limit takes back what never fires.
    if not index and #p.requests==1 and guid==nil and p.requests[1].guid==nil then index=1 end
    if not index then return end
    table.remove(p.requests,index)
    local first=p.requests[1]
    if not first then Revert(now);return end
    -- A later press replaced the first one: everything counts from that press.
    local start=math.max(first.at,p.gcdEnd)
    if start<=p.start then return end
    for member in pairs(p.previous) do
        local d=ns.ClockDuration(key,member)
        if d then c.ends[member]=start+LAG[key]+d;c.set[member]=start end
    end
    if c.gcdStart==p.start then c.gcdStart=start;c.gcdEnd=start+GCD end
    c.starts[key]=start;p.start=start
end
-- Called every refresh. Takes back a provisional press that never fired, and
-- a cast bar that vanished without a success.
function ns.ClockTick(now,casting)
    if c.provisional and now-c.provisional.start>1 then Revert(now) end
    local pending=false
    for key in pairs(c.starts) do if not (c.provisional and c.provisional.key==key) then pending=true end end
    if pending and not casting then
        c.barGone=c.barGone or now
        if now-c.barGone>0.3 then
            local owned=false
            for key,at in pairs(c.starts) do
                if not (c.provisional and c.provisional.key==key) then
                    if at==c.gcdStart then owned=true end
                    c.starts[key]=nil
                end
            end
            -- Only the global cooldown that this vanished cast started is refunded.
            if owned and c.gcdEnd>now then c.gcdEnd=now end
            c.barGone=nil
        end
    else c.barGone=nil end
end
function ns.ClockStart(key,now)
    if ns.global.byKey[key] and ns.global.byKey[key].seconds==0 then return end
    c.starts[key]=now
    if now+GCD>c.gcdEnd then c.gcdEnd=now+GCD;c.gcdStart=now end
end
-- Only the cast bar that started the running global cooldown refunds it.
-- Field 2026-12-14: an interrupted Auto Shot (it fires on every step taken)
-- was cancelling the global cooldown of whatever had just been cast.
function ns.ClockInterrupt(key,now)
    local started=key and c.starts[key]
    if not started then return end
    c.starts[key]=nil
    if started==c.gcdStart and c.gcdEnd>now then c.gcdEnd=now end
    c.fuzzyUntil=math.max(c.fuzzyUntil,now+0.3)
end
-- Switching pages cancels requests, not cooldowns already paid.
function ns.ClockSwitch(now)
    Revert(now)
    c.starts={};c.modifiers.improvedArcane=nil;c.contra=nil;c.contraGCD=nil;c.other=nil
end
function ns.ClockCast(key,now,members)
    if c.provisional and c.provisional.key~=key then
        for _,member in ipairs(ns.family[key] or members or {key}) do
            if c.provisional.previous[member]~=nil then Revert(now);break end
        end
    end
    local started=c.starts[key];c.starts[key]=nil
    if c.provisional and c.provisional.key==key then c.provisional=nil end
    if not (started and now-started<=6) then started=now-(LAG[key] or 0) end
    local rule=ns.global.byKey[key]
    if (not rule or rule.seconds~=0) and started+GCD>c.gcdEnd then
        c.gcdEnd=started+GCD;c.gcdStart=started
    end
    c.last[key]=now;c.set=c.set or {}
    for _,member in ipairs(ns.family[key] or members or {key}) do
        c.set[member]=now
        local d=ns.ClockDuration(key,member)
        if d then c.ends[member]=now+d;c.unknown=c.unknown or {};c.unknown[member]=nil
        else c.unknown=c.unknown or {};c.unknown[member]=now end
    end
end
-- Seconds left, and whether the answer is known at all.
function ns.ClockLeft(key,now)
    local cast=c.unknown and c.unknown[key]
    if cast then
        if now-cast<60 then return nil,false end
        c.unknown[key]=nil
    end
    local e=c.ends[key]
    if e and e>now then return e-now,true end
    return 0,true
end
-- A readable fact overrides the clock.
function ns.ClockCorrect(key,now,left)
    -- Right after a cast the game may still report the old "finished".
    -- That goes for every spell the cast put on cooldown, not only the one cast.
    local set=c.set and c.set[key]
    if not left and set and now-set<0.5 then return end
    if c.unknown then c.unknown[key]=nil end
    c.ends[key]=left and left>0 and now+left or nil
end

end)
