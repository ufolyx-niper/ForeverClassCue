-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("DRUID","Decision",function(_,ns)
local D=ns.Druid
local roles={cat=true,bear=true,balance=true,resto=true}
local function strategy(s,options)
    local role=options.role or "auto"
    if role~="auto" then return roles[role] and role end
    if roles[s.duty] or s.duty=="basic" then return s.duty end
    local p=s.points
    if not p or not D.natural(p.balance) or not D.natural(p.feral) or not D.natural(p.resto) then return end
    if p.balance>p.feral and p.balance>p.resto then return "balance" end
    if p.resto>p.balance and p.resto>p.feral then return "resto" end
    if p.balance+p.feral+p.resto==0 then return "basic" end
    if p.feral>p.balance and p.feral>p.resto then return nil,"feral" end
    return nil,"tie"
end

D.strategy=strategy

local function unlearned(book,key)
    return not book.known[key] and not book.unknown[key]
end

local function cat(book,t,combo,pick,capClaw)
    if t.stealth~=false or not combo then return end
    if combo==5 and not (unlearned(book,"Rip") and unlearned(book,"FerociousBite")) then
        if capClaw then return pick("Claw") end
        if t.rip==true or t.maintain==false or unlearned(book,"Rip") then
            return pick("FerociousBite","conditional")
        end
        if t.maintain==true and t.rip==false then return pick("Rip","conditional") end
        return
    end
    return (t.maintain==true and t.rake==false and pick("Rake","maintain"))
        or (t.behind==true and pick("Shred")) or pick("Claw")
end

-- Only an observed five-stack bleed can enter this window. A forecast
-- needs the current GCD horizon, never an estimated personal cooldown.
local function fullBleed(session,s,t)
    local left=ns.ReadAPI.Num(t.fullBleedLeft)
    if not left or left<=0 or s.rageSettled~=true then return end
    local book=session.book
    local id=book.known.Lacerate
    if not id then return end
    if s.gcdClear==true then
        if not session:ready("Lacerate",id,s.spells[id]) then return end
    else
        local view=s.view
        local row=view and view.forecast and view.forecast[id]
        local horizon=view and ns.ReadAPI.Num(view.horizon)
        if not s.advice or not row or row.kind~="next" or not horizon or horizon<=0 then return end
        left=left-horizon
    end
    if left<=0 then return end
    if left<=1.5 then return "renew" end
    if unlearned(book,"PrimalBite") then return "fill" end
end

local function bear(s,t,pick,bleed)
    if s.rageSettled~=true then return end
    local swipe=t.cleaveSafe==true and s.single==false
    return (swipe and t.group==true and pick("Swipe"))
        or ((t.lacerateDue==true or bleed=="renew") and pick("Lacerate","maintain"))
        or pick("PrimalBite")
        or (bleed=="fill" and pick("Lacerate"))
        or (swipe and pick("Swipe"))
end

local function fits(window,required)
    return D.natural(window) and D.natural(required) and window>=required
end

local function balance(s,t,pick)
    local d=s.druid
    return (s.single==false and t.group==true and t.groundSafe==true
            and s.canChannel==true and s.moving==false and d and fits(d.covered,5)
            and fits(d.standMs,d.channelMs) and d.channelMs>0
            and fits(d.coverMs,d.channelMs) and pick("Hurricane"))
        or (t.maintain==true and t.moonfire==false and pick("Moonfire","maintain"))
        or (t.maintain==true and t.swarm==false and pick("InsectSwarm","maintain"))
        or (s.eclipse==true and pick("Starfire")) or pick("Wrath") or pick("Starfire")
end

-- A missing forecast row for a higher priority spell says nothing about
-- whether its maintenance will be due when the current cast completes.
local function covered(book,key,present,remaining,wait)
    return unlearned(book,key) or (present==true and ns.ReadAPI.Num(remaining) and remaining>wait)
end

local function repeatCast(book,s,role)
    local p,t=s.castPreview,s.unit
    if s.moving~=false or t.kind~="enemy" or t.task or s.clearcasting~=false then return end
    local key=D.byID[p.id]
    if (key~="Wrath" and key~="Starfire") or book.known[key]~=p.id then return end
    local a=s.spells[p.id]
    -- Regeneration can raise the observed value without raising the safe
    -- budget. Compare the quote directly, never infer cost from the gap.
    local quote=ns.ReadAPI.Num(ns.Clean(p.fee))
    if not a or not a.affordable or not ns.ReadAPI.Num(a.cast) or a.cast<=0
        or not D.natural(a.cost) or a.cost==0 or a.cost~=quote
        or p.budget>p.value-a.cost then return end
    if role=="basic" then return key=="Wrath" and key end
    if role~="balance" then return end
    if t.maintain~=false and not (
        covered(book,"Moonfire",t.moonfire,t.moonLeft,p.left)
        and covered(book,"InsectSwarm",t.swarm,t.swarmLeft,p.left)) then return end
    if key=="Wrath" then
        -- Do not assume the in-flight Wrath will land and grant Eclipse.
        if s.eclipse==false or unlearned(book,"Starfire") then return key end
    elseif s.eclipse==true then
        -- One charge is committed to the current Starfire.
        local stacks=s.eclipseStacks
        if D.natural(stacks) and stacks>=2 and stacks<=4 and s.eclipseLeft and s.eclipseLeft>p.left then
            return key
        end
    elseif s.eclipse==false and unlearned(book,"Wrath") then
        return key
    end
end

local function heal(s,t,pick)
    if t.task=="groupHeal" then
        local d=s.druid
        return d and d.party==true and d.need==true and d.coverage==true and s.moving==false
            and fits(d.standMs,d.castMs) and fits(d.deadlineMs,d.castMs) and pick("WildGrowth")
    end
    if t.task=="urgent" then
        return ((t.rejuvenation==true or t.regrowth==true) and pick("Swiftmend","conditional"))
            or pick("Regrowth") or pick("HealingTouch")
    end
    if t.task=="maintain" and t.rejuvenation==false then return pick("Rejuvenation","maintain") end
end

local function allowed(d,key)
    return not d or d.held[key]==nil or d.held[key]==false
end

-- The next Rip is a separate expense. Never reserve it twice at five points.
local function poolForRip(d,t,out,book)
    if d and d.pool==true and out.combo==4 and t.maintain==true and t.rip==false
        and book.known.Rip and book.known.Rip==d.ripID and allowed(d,"Rip")
        and D.natural(d.ripCost) then return d.ripCost end
    return 0
end

local function canShift(d,out,cost,needed)
    return needed and d.shift==true and d.follow==true and D.natural(d.gain)
        and d.gain>0 and out.power+d.gain<=out.limit and out.power+d.gain>=needed
        and D.natural(d.mana) and fits(d.manaMax,d.mana) and d.manaMax>0
        and D.natural(d.manaFloor) and d.mana>=cost+d.manaFloor
end

-- Each candidate is a single action, with exactly one presentation slot.
function D.decide(session,s,out)
    local options=s.options or D.defaults
    local role=strategy(s,options)
    local form,t,d=out.form,s.unit,s.druid
    local caster=form=="human" or form=="moonkin"
    local tank=form=="bear" or form=="dire"
    local floor=d and d.floor or 0
    local pool=poolForRip(d,t,out,session.book)
    local needed
    local complete=s.synced==true and s.free==true and not s.limited and not s.adviceOnly
    -- At cap this is direct damage only. A known but unavailable Bite must wait.
    local capClaw=complete and form=="cat" and out.combo==5 and session.book.known.Rip~=nil
        and unlearned(session.book,"FerociousBite") and (t.maintain==false or t.rip==true)
    local bleed=complete and tank and fullBleed(session,s,t)
    local repeatKey=s.castPreview and caster and repeatCast(session.book,s,role)
    local queue=s.view and not (d and (d.guard or d.hold)) and role~="resto" and ns.Forecast.begin(session,s.view,
        table.concat({role or "?",form,t.kind,tostring(out.combo),tostring(floor),tostring(s.eclipse),t.task or "-",
            tostring(t.maintain),tostring(t.rake),tostring(t.rip),tostring(t.lacerateDue),
            tostring(t.moonfire),tostring(t.swarm),tostring(capClaw),bleed or "-",repeatKey or "-"},"/"))
    local canAct=s.limited or (s.synced and s.free and s.gcdClear and not s.adviceOnly)
    local function pick(key,slot)
        local id=session.book.known[key]
        if not id or not allowed(d,key) then return end
        local a=s.spells[id]
        local direct=canAct and session:ready(key,id,a)
        local cue=s.advice and s.view.forecast[id]
        if not a or (not direct and not cue) or a.frame~=s.frame or a.target~=s.target
            or a.range~=true or not D.natural(a.cost)
            or (s.moving~=false and a.mobile~=true) then return end
        if s.limited then
            if not s.limited[id] or a.usable~=true or a.kind~=s.resource.observedKind then return end
            if not ((caster and key=="Wrath") or (form=="cat" and key=="Claw")) then return end
        elseif key=="Barkskin" then
            if a.usable~=true or a.cost~=0 or (a.kind~=0 and a.kind~=1) then return end
        elseif key=="ShiftingPower" then
            if a.usable~=true or a.kind~=0 or not canShift(d,out,a.cost,needed) then return end
        else
            if a.kind~=s.resource.kind then return end
            if key=="FerociousBite" and floor>0 and d.keepsExtra~=true then return end
            local minimum=floor+a.cost
            if minimum+pool<=out.limit then minimum=minimum+pool end
            local available=s.castPreview and s.castPreview.budget or out.power
            if minimum>available then
                -- A second, independently payable mana action is only worth
                -- considering if energy was the sole obstacle to this attack.
                if direct and form=="cat" and d and d.shift==true and minimum<=out.limit
                    and (a.usable==true or (a.usable==false and a.energyOnly==true and a.cost>out.power)) then
                    needed=math.min(needed or minimum,minimum)
                end
                return
            end
            if a.usable~=true then return end
        end
        if queue and (direct or cue) then ns.Forecast.offer(queue,id,direct) end
        if not direct then return end
        out.action={key=key,id=id,slot=slot or "main"}
        return true
    end
    if tank and d and d.guard==true then
        if not pick("Barkskin","conditional") then out.reason="guard" end
        return out
    end
    if d and d.hold then out.reason="hold";return out end
    if s.castPreview then
        if repeatKey and queue and s.adviceOnly and s.advice and not s.free and not s.limited then
            pick(repeatKey)
        end
        if queue then
            local _,preview=ns.Forecast.choose(queue)
            if preview and preview.id==s.castPreview.id and preview.kind=="wait" then out.preview=preview end
        end
        return out
    end
    if not role then out.reason="role"
    elseif role=="cat" and form=="cat" then
        if t.kind=="enemy" then
            cat(session.book,t,out.combo,pick,capClaw)
            if not out.action and needed then pick("ShiftingPower") end
        end
    elseif role=="bear" and tank then
        if t.kind=="enemy" and (not d or (d.guard==false and D.natural(d.maulDue))) then
            if d then floor=floor+d.maulDue end
            bear(s,t,pick,bleed)
        end
    elseif role=="balance" and caster then
        if t.kind=="enemy" then balance(s,t,pick) end
    elseif role=="basic" and (form=="human" or (form=="moonkin" and s.duty=="basic")) then
        if t.kind=="enemy" then pick("Wrath") end
    elseif role=="resto" and form=="human" then
        if t.kind=="ally" then heal(s,t,pick) end
    else out.reason="form" end
    local assigned=t.kind=="ally" and (t.task=="urgent" or t.task=="maintain" or t.task=="groupHeal")
    if not out.action and not assigned and caster and options.reserveInnervate==false
        and options.showInnervate==true and s.lowMana==true and s.innervated==false and s.selfCast==true then
        pick("Innervate","innervate")
    end
    if queue then
        local id,preview=ns.Forecast.choose(queue)
        if not id or not out.action or id~=out.action.id then out.action=nil end
        if not out.action then out.preview=preview end
    end
    if out.action or out.preview then out.reason=nil else out.reason=out.reason or "empty" end
    return out
end
end)
