-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Spellbook",function(...)
local _,ns=...
local api=ns.ReadAPI
local Call,Now=api.Call,api.Now
local function CommitSpells(known,ids,uncertain,readable)
    local mapChanged=false
    for key,id in pairs(known) do if ns.known[key]~=id then mapChanged=true end end
    for key,id in pairs(ns.known) do if known[key]~=id then mapChanged=true end end
    ns.known=known;ns.ids=ids;ns.unknownSpells=uncertain;ns.scanDegraded=not readable
    if mapChanged or ns.talentSwitchPending then ns.ResetTracking() end
    ns.talentSwitchPending=nil;ns.scanCandidate=nil
    if next(known) and not known.hawk and not uncertain.hawk then ns.ResetHawks(0) end
end
function ns.ResolvePendingScan()
    local c=ns.scanCandidate
    if ns.talentSwitchPending and c and (ns.enteringCombat==true or Call(InCombatLockdown)==true) then
        -- Use the already sanitized positive map; never keep old-talent skills
        -- or blank the entire fight while waiting for a protected rescan.
        CommitSpells(c.known,c.ids,c.uncertain,false);ns.scanPending=true
    end
end
local function Learned(id)
    local yes=Call(IsPlayerSpell,id)
    if type(yes)~="boolean" then yes=Call(C_SpellBook and C_SpellBook.IsSpellKnown,id) end
    if type(yes)=="boolean" then return yes end
end
-- No protected layout or migration here. A reload has no trustworthy skill
-- cache. An ordinary talent notification must not erase a live rotation.
local function CombatScan(now,reset,retry)
    ns.scanPending=true
    if reset then
        ns.known={};ns.ids={};ns.scanCandidate=nil;ns.talentSwitchPending=nil
        ns.ResetTracking(true)
    end
    if not reset and not ns.retryBook and next(ns.known) then return end
    -- A timer retries only unresolved groups. Skill events still read a
    -- fresh map, and a specialization change invalidates every confirmation.
    local ranks=ns.spells
    if retry and next(ns.known) and not reset then
        ranks={}
        for key in pairs(ns.unknownSpells) do ranks[key]=ns.spells[key] end
    end
    local known,ids,uncertain=ns.CueCore.confirmed(ranks,Learned)
    if ranks~=ns.spells then
        for key,id in pairs(ns.known) do known[key]=id;ids[id]=key end
    end
    local changed=reset
    for key,id in pairs(known) do if ns.known[key]~=id then changed=true end end
    for key,id in pairs(ns.known) do if known[key]~=id then changed=true end end
    -- Unreadable results cannot establish a rank or a specialization.
    if not next(known) then for key in pairs(ns.spells) do uncertain[key]=true end end
    ns.known,ns.ids,ns.unknownSpells=known,ids,uncertain
    ns.scanDegraded=next(uncertain)~=nil
    ns.scanComplete=false
    ns.retryBook=ns.scanDegraded and now+.5 or nil
    if changed then
        ns.refreshShot=true
        if ns.RefreshCombatSlots then ns.RefreshCombatSlots() end
    end
end
function ns.ScanSpells(switch,hardSwitch,retry)
    local now=Now()
    if ns.enteringCombat or Call(InCombatLockdown)~=false then CombatScan(now,hardSwitch,retry);return end
    ns.retryBook=nil
    if switch and not ns.talentSwitchPending then ns.talentSwitchPending=true;ns.scanTries=0;if ns.ClearRotation then ns.ClearRotation() end end
    local known,ids,uncertain={},{},{};local readable=true
    for key,ranks in pairs(ns.spells) do
        local learned={}
        for _,id in ipairs(ranks) do
            local yes=Learned(id)
            if type(yes)~="boolean" then readable=false;uncertain[key]=true end
            if yes==true then learned[id]=true end
        end
        local id=ns.SelectRank(ranks,learned)
        if id then known[key]=id;ids[id]=key end
    end
    if not next(known) then
        -- A transient empty spellbook cannot prove a talent was unlearned.
        readable=false;for key in pairs(ns.spells) do uncertain[key]=true end
    end
    ns.scanCandidate={known=known,ids=ids,uncertain=uncertain}
    local changed=false
    for key,id in pairs(known) do if ns.known[key]~=id then changed=true end end
    for key in pairs(ns.known) do if not known[key] and not uncertain[key] then changed=true end end
    ns.scanTries=(ns.scanTries or 0)+1
    ns.scanPending=not readable;ns.scanComplete=readable and next(known)~=nil
    if not readable and next(ns.known) and (changed or ns.talentSwitchPending) and ns.scanTries<3 then
        ns.talentSwitchPending=true;ns.nextScan=now+.5;return
    end
    if readable or changed or ns.talentSwitchPending or not next(ns.known) or ns.scanTries>=3 then
        CommitSpells(known,ids,uncertain,readable)
    end
    ns.nextScan=not readable and now+(ns.scanTries<3 and .5 or 5) or nil
    if readable then ns.scanTries=0 end
    if ns.ApplyUI then ns.ApplyUI() end
    if ns.RefreshOptions then ns.RefreshOptions() end
end
function ns.Profile()
    if ns.db.spec~="auto" then return ns.db.spec end
    if ns.known.wrath then return "bm" end
    if ns.known.strider then return "sv" end
    if ns.known.sniper then return "mm" end
    local u=ns.unknownSpells or {}
    if u.wrath or u.strider or u.sniper then return "generic" end
    return "bm"
end

end)
