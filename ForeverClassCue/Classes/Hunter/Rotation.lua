-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Rotation",function(...)
-- The main icon. One meaning: the spell to press at the next moment the
-- player can act. Pure policy over the adapter snapshot; no game reads here.
--
-- Colour  = press this next. A mask over it shows the wait until then.
-- Grey    = nothing comes off cooldown by then; this is the soonest one.
-- Hidden  = no valid target, talents being scanned, or a cast whose end is
--           not readable (channels).
--
-- Nothing but the shots themselves feeds this file: no mana budget, no burst,
-- Mark, Sting or consumable state.
local _,ns=...
local N=ns.NextAction
local SYNC=N.sync
local state
function ns.ClearRotation() state={usable={}} end
ns.ClearRotation()
function ns.RotationState() return state end

-- 1.x target-count thresholds. Volley only when the player enabled it.
local function GroupOrder(s)
    if (s.targets or 1)<2 then return nil end
    if s.aoeVolley~=true or s.targets==2 or (s.spec=="bm" and s.targets==3) then return {"multi"} end
    if s.targets>=6 and s.spec~="mm" and s.spec~="bm" then return {"volley","multi"} end
    return {"multi","volley"}
end
function ns.RotationOrder(s)
    local list=GroupOrder(s) or {}
    local function Add(...) for _,k in ipairs({...}) do list[#list+1]=k end end
    if s.spec=="bm" or s.basicHawk then
        if s.hawkPhase==2 then Add("arcane","hawk","aimed") else Add("hawk","arcane","aimed") end
    elseif s.spec=="mm" then
        Add("arcane","aimed")
        if s.mmSniper~=false then Add("sniper") end
    elseif s.spec=="sv" then Add("aimed","arcane")
    else Add("arcane","aimed") end
    return list
end
-- Two Hawks, then one Arcane. Where the count stands is unknown (a long
-- reload): start over with a Hawk; one Hawk too many costs little, an empty
-- icon costs the cast. Arcane is due but the target is inside its minimum
-- range: Hawk has none, so it takes the place.
local function Cadence(s,k)
    if k=="hawk" then
        if s.spec~="bm" and not s.basicHawk then return false end
        if s.hawkUnknown then return false end
        local arcane=s.spells.arcane
        if s.hawkPhase==2 and (arcane or s.arcaneUnknown) and not (arcane and arcane.range==false) then return false end
    elseif k=="arcane" then
        if s.spec=="bm" or s.basicHawk then
            if s.hawkUnknown or (s.spells.hawk and s.hawkPhase~=2) then return false end
        elseif s.spec=="generic" and (s.spells.hawk or s.hawkUnknown) then return false end
    elseif k=="sniper" then
        if s.spec~="mm" or s.mmSniper==false then return false end
    end
    return true
end
-- nil when the spell cannot be offered at all. Otherwise its own cooldown
-- remainder (nil = running but unreadable) and whether it needs standing.
local function Facts(s,k,m)
    local p=s.spells[k]
    if not p or not Cadence(s,k) then return nil end
    if p.unavailable or type(p.usable)~="boolean" or p.oom~=false then return nil end
    if not ns.selfSpell[k] and p.range~=true and not (k=="volley" and p.range==nil and s.ranged==true) then return nil end
    if p.usable then m.usable[k]=s.now
    else
        -- Some clients report "not usable" for the length of a GCD or cast.
        -- Accept that only for a spell seen usable shortly before this busy
        -- stretch began (a Sniper Shot cast alone lasts four seconds).
        local seen=m.usable[k]
        if not (m.busySince and seen and seen<=s.now and m.busySince-seen<=3) then return nil end
    end
    local left,estimated
    if p.ownClear==true then left=0
    elseif type(p.remaining)=="number" and p.remaining>=0 then left=p.remaining;estimated=p.estimated==true or nil end
    return {left=left,estimated=estimated}
end
local function Family(set,k)
    set[k]=true
    for _,member in ipairs(ns.family[k] or {}) do set[member]=true end
end
local function Hidden(text) return {text=text} end
-- Free to act, yet the game calls every learned shot unusable, and not for
-- lack of mana: usually an empty quiver. One unclear answer and nothing is said.
local SHOTS={arcane=true,aimed=true,multi=true,sniper=true,volley=true}
local function ShotsBlocked(s)
    local any=false
    for k,p in pairs(s.spells) do
        if SHOTS[k] then
            if p.usable~=false or p.oom~=false then return false end
            any=true
        end
    end
    return any
end
local function filler(s)
    if s.filler and ns.FillerFits(s.filler) then return {key="sniperTwo"} end
end
function ns.Rotate(s,memo)
    local m=memo or state
    -- Kept only by the last lines of this function: any other outcome restarts it.
    local blockedSince=m.blockedSince;m.blockedSince=nil
    m.usable=m.usable or {}
    if s.target~=true or s.scanBlocked then m.pin=nil;m.grey=nil;m.last=nil;return Hidden() end
    local now=s.now or 0
    local T,mask,maskStart,maskDuration=N.Horizon(s)
    if not T then m.pin=nil;m.grey=nil;m.last=nil;return Hidden("施法中") end
    -- Settings and target changes drop the pin. So does any player action,
    -- except finishing the very cast the pin was announced for: what was
    -- shown during the cast stays when it lands.
    local base=table.concat({s.generation or 0,s.spec or "",tostring(s.mmSniper),tostring(s.aoeVolley),s.targetsManual or 0},"|")
    local act=(s.actionSerial or 0).."|"..(s.casting and tostring(s.castID or s.castStartedAt) or "")
    blockedSince=N.Begin(s,m,base,act,blockedSince)
    local order=ns.RotationOrder(s)
    local facts,casting,synced={},{},{}
    if s.casting and s.castKey then Family(casting,s.castKey) end
    local syncing=false
    -- A cast bar that just ended: its spell's cooldown may not have started
    -- in the client yet, so it is not offered again for a moment.
    -- A bar that vanished well before its end was interrupted: nothing was spent.
    if s.casting then m.castEnd=nil;m.wasCasting=s.castKey;m.castDue=now+s.castRemaining
    elseif m.wasCasting then
        if m.castDue and now>=m.castDue-0.3 then m.castEnd={key=m.wasCasting,at=now} end
        m.wasCasting=nil;m.castDue=nil
    end
    if m.castEnd then
        if now>=m.castEnd.at and now-m.castEnd.at<SYNC then Family(synced,m.castEnd.key);syncing=true else m.castEnd=nil end
    end
    for _,k in ipairs(order) do
        facts[k]=Facts(s,k,m) or false
        local p=s.spells[k]
        if p and (p.syncing or (p.succeededAt and now>=p.succeededAt and now-p.succeededAt<SYNC and p.ownClear~=false)) then
            Family(synced,k);syncing=true
        end
    end
    local held=m.pin and m.pin.key
    if held and facts[held]==nil then facts[held]=Facts(s,held,m) or false end
    local kept=m.hold and m.hold.key
    if kept and facts[kept]==nil then facts[kept]=Facts(s,kept,m) or false end
    local out=N.Pick(s,m,order,facts,casting,synced,syncing,T,mask,maskStart,maskDuration,filler)
    if out then return out end
    if s.ranged==false then return Hidden("调距离") end
    for _,k in ipairs(order) do
        local p=s.spells[k]
        if p and p.oom==true and Cadence(s,k) then return Hidden("法力不足") end
    end
    if T<=0 and s.gcdKnown and not s.gcd and not s.casting and not syncing and ShotsBlocked(s) then
        if not blockedSince or blockedSince>now then blockedSince=now end
        m.blockedSince=blockedSince
        if now-blockedSince>=0.5 then return Hidden(s.noAmmo==true and "没弹药" or "射击不可用") end
    end
    return Hidden()
end

end)
