-- SPDX-License-Identifier: GPL-2.0-only
local _, ns = ...
ns.RegisterModule("PALADIN", "Policy", function()
    local P, number = ns.Paladin, ns.ReadAPI.Num
    local modes = {holy = true, ret = true, prot = true, basic = true}
    local function role(x)
        if modes[x.strategy] then return x.strategy end
        if x.strategy ~= nil and x.strategy ~= "auto" then return "basic" end
        local points = x.points
        if type(points) ~= "table" then return "basic" end
        local high, best = 0, "basic"
        for _, key in ipairs({"holy", "prot", "ret"}) do
            local n = points[key]
            if not number(n) or n < 0 or n % 1 ~= 0 then return "basic" end
            if n > high then high, best = n, key
            elseif n == high then best = "basic" end
        end
        return best
    end

    local function spell(s, x, key)
        local id = s.known[key]
        local facts = id and type(x.spells) == "table" and x.spells[id]
        if type(facts) ~= "table" or s:blocked(key) then return end
        local paid = s.paid[key]
        if paid and (not number(facts.checked) or facts.checked < paid
            or facts.checked > x.revision) then return end
        return facts, id
    end

    local function action(s, x, key, instant)
        local a, id = spell(s, x, key)
        if not a or a.ready ~= true or a.usable ~= true or a.eligible ~= true
            or a.inRange ~= true or not number(a.cost) or a.cost < 0
            or not number(x.mana) or x.mana < a.cost
            or (number(x.maxMana) and x.mana > x.maxMana)
            or not number(a.cast) or a.cast < 0 then return end
        if a.cast > 0 and (instant or x.moving ~= false) then return end
        if x.gcd ~= false then
            local judge = P.global.during[id]==true
            if not judge or x.gcd ~= true or a.duringGCD ~= true then return end
        end
        return id
    end

    local function state(s, x, mode, opt, out)
        if opt.seal ~= false and P.seals[x.seal] then out.seal = x.seal end
        if opt.mana ~= false and number(x.mana) and number(x.maxMana)
            and x.mana >= 0 and x.maxMana > 0 and x.mana <= x.maxMana then
            out.mana = math.floor(100 * x.mana / x.maxMana)
        end
        local echo = x.echo
        if mode == "ret" and opt.echo ~= false and x.unsealed == true and type(echo) == "table"
            and echo.mine == true and P.echoes[echo.id] and number(echo.stacks)
            and echo.stacks % 1 == 0 and echo.stacks >= 1 and echo.stacks <= 3 then
            out.echo = {id = echo.id, stacks = echo.stacks}
        end
        -- Auxiliary icons report independent readiness only.
        if mode == "prot" and opt.bulwark ~= false and x.forbearance == false then
            local a, id = spell(s, x, "TemplarsBulwark")
            if a and a.ready == true then out.bulwark = id end
        elseif mode == "holy" and opt.favor ~= false then
            local a, id = spell(s, x, "DivineFavor")
            if a and a.ready == true then out.favor = id end
        end
    end

    local function reserved(mode, opt)
        if opt.reserveJudgement == nil then return mode == "prot" end
        return opt.reserveJudgement ~= false
    end

    local function groundAllowed(x, task, single)
        if task ~= "area" or x.singleLock ~= false or x.areaSafe ~= true
            or not number(x.coverage) or x.coverage < 8 or x.groundActive ~= false then return false end
        return x.multiContact == true or (single and x.multiContact == false and x.singleContact == true)
    end

    local function laterThan(facts, window)
        return facts and facts.ready == false and number(facts.remaining) and facts.remaining > window
    end

    -- Experiment only. This is a tested fixture speed, not a live speed classifier.
    local function twist(s, x, r, judge, window)
        local echo = x.echo
        if r.twist ~= true or r.twoHand ~= true or r.stable ~= true or r.contact ~= true
            or r.baseSpeed ~= 3.8 or not number(r.nextSwing) or r.nextSwing <= r.margin
            or judge.remaining <= r.nextSwing + window or x.unsealed ~= true
            or type(echo) ~= "table" or echo.mine ~= true or not number(echo.remaining)
            or echo.remaining <= r.nextSwing + r.margin or not number(echo.stacks)
            or echo.stacks % 1 ~= 0 or echo.stacks < 1 or echo.stacks > 3 then return end
        if s.known.SealOfCommand ~= 20920 or s.known.SealOfRighteousness ~= 20293 then return end
        local nextKey
        if x.seal == 20920 and echo.id == 1311703 and echo.stacks == 3 then
            nextKey = "SealOfRighteousness"
        elseif x.seal == 20293 and echo.id == 1311704 then
            nextKey = "SealOfCommand"
        else
            return
        end
        local id = action(s, x, nextKey, true)
        local back = spell(s, x, P.family[x.seal])
        if id and back and number(back.cost) and back.cost >= 0
            and x.mana >= x.spells[id].cost + back.cost + r.floor then return id end
    end

    local function filler(s, x, task, hold)
        local r = x.ret
        if type(r) ~= "table" or x.moving ~= false or not number(r.floor) or r.floor < 0
            or not number(r.gcd) or r.gcd <= 0 or not number(r.margin) or r.margin < 0 then return end
        local window = r.gcd + r.margin
        local judge = spell(s, x, "Judgement")
        if not laterThan(judge, window) or not laterThan(spell(s, x, "HolyStrike"), window) then return end
        if groundAllowed(x, task, false) then
            local id = action(s, x, "Consecration", true)
            if id and x.mana >= x.spells[id].cost + r.floor then return id end
        end
        if not hold then return twist(s, x, r, judge, window) end
    end

    function P.preferredSeal(s,mode)
        local key = mode == "ret" and "SealOfCommand" or mode == "prot" and "SealOfFury"
            or "SealOfRighteousness"
        if not s.known[key] and not s.unknown[key] then key="SealOfRighteousness" end
        return key
    end

    P.role=role
    function P.holdJudgement(s,x,mode,opt)
        -- Learning a defensive spell does not make an otherwise unknown
        -- character a tank. The damage-seal gate is separate and mandatory.
        return reserved(mode,opt)
    end
    -- A single max-rank priority list for each duty. The same loop filters
    -- untrained ranks, unavailable situational skills and reserved actions.
    local priorities={
        parallel={"Judgement"},
        ret={"HammerOfWrath","HolyStrike","HolyShock","Exorcism","Consecration"},
        prot={"HolyShield","Consecration","HolyStrike","Judgement","Exorcism"},
    }
    local function eligible(key,x,opt,judge)
        if key=="Judgement" then return judge end
        if key=="HolyShield" then return x.shield==true and x.takingHits==true and x.holyShield==false end
        if key=="Consecration" then return x.area==true or (x.mode=="prot" and groundAllowed(x,x.areaTask,false)) end
        if key=="HammerOfWrath" then
            return opt.execute~=false and number(x.healthPct) and x.healthPct>0 and x.healthPct<=20
        end
        -- Basic shares this list but cannot infer a damage role from a heal.
        if key=="HolyShock" then return x.mode=="ret" and x.offensiveShock==true end
        if key=="Exorcism" then return x.exorcism==true end
        return true
    end
    local function nextAttack(s,x,mode,opt,judge,branch)
        local memo=branch and s[branch] or {}
        if not memo then memo={} end
        local base=table.concat({x.page,x.target,x.generation or 0,mode,x.seal or "?",tostring(judge),
            tostring(x.area),tostring(x.shield),tostring(opt.execute)},"/")
        if branch then
            if memo.base~=base or (memo.stamp and x.now-memo.stamp>.65) then memo={} end
            s[branch]=memo;memo.stamp=x.now
        end
        local view={now=x.now,serial=x.revision,lastReceipt=x.lastReceipt,horizon=x.horizon,forecast=x.forecast}
        local q={view=view,memo=memo,base=base,order={},facts={},
            independent=branch=="decision" and mode~="prot" and P.capabilities.parallel.ids}
        for _,key in ipairs(branch=="parallel" and priorities.parallel or priorities[mode] or priorities.ret) do
            local id=s.known[key]
            local a=id and type(x.spells)=="table" and x.spells[id]
            if a and eligible(key,x,opt,judge) and not s:blocked(key) and a.eligible==true and a.inRange==true
                and number(a.cost) and a.cost>=0 and number(a.cast) and a.cast>=0
                and (a.cast==0 or x.moving==false) then
                local paid=a.usable==true and x.limited and x.limited[id]==true
                -- Only an explicitly qualified, current instant can replace
                -- an earlier hold. Keep normal and native seal choices separate.
                local instant=x.offGCD and x.offGCD[id]==true and P.global.during[id]==true
                    and a.usable==true and a.cast==0
                if instant then
                    if branch then s[branch]={base=base,stamp=x.now,lastPick=id} end
                    return id
                end
                local direct=(x.free==true and action(s,x,key)) or paid
                local cue=x.forecast and x.forecast[id]
                ns.Forecast.offer(q,id,direct,cue and (cue.availableSoon or cue.bridge))
                if q.winner then break end
            end
        end
        local id=ns.Forecast.select(q)
        if not branch or branch=="decision" then x.selectionReason=view.selectionReason end
        if id and id==q.winner then return id end
        if id and x.forecast and x.forecast[id] then return nil,id end
    end
    local function attack(s,x,mode,task,opt,out)
        local family=P.family[x.seal]
        local damage=family=="SealOfCommand" or family=="SealOfRighteousness"
        local hold=P.holdJudgement(s,x,mode,opt)
        local upkeep=x.upkeep==true and mode~="prot" and not task
        x.mode=mode
        x.areaTask=task=="area" and task or nil
        x.pairReason=nil
        local split=mode=="ret" or mode=="basic"
        local allowed=(damage or upkeep) and not hold
        out.main,out.preview=nextAttack(s,x,mode,opt,not split and allowed,x.live and "decision")
        -- Keep the native aura gate as an output request only. No protected
        -- state may decide whether to recommend the central action.
        local native=(x.conditional or x.maintenanceGate) and not task and not damage and not upkeep
        if split and not hold and (allowed or native) then
            local act,wait=nextAttack(s,x,mode,opt,true,"parallel")
            if act and out.main then
                local a,b=x.spells[out.main],x.spells[act]
                -- An opt-in for this independent slot only. No hidden
                -- balance estimate and no reuse after either spell is sent.
                local fixed=not a.variableCost and not b.variableCost
                local balance=x.free and fixed and x.mana or nil
                if number(x.maxMana) and number(balance) and balance>x.maxMana then balance=nil end
                local limited=fixed and not x.free and x.mana==nil and x.limited
                local compatible=a.cast==0 and b.cast==0
                for _,key in ipairs(P.cooldowns.family[P.family[act]]) do
                    if key==P.family[out.main] then compatible=false end
                end
                out.main,act,x.pairReason=ns.Forecast.parallel(out.main,act,compatible,
                    balance,a.cost,b.cost,false,limited)
            end
            if act or wait then
                local kind=act and "action" or x.forecast[wait].kind
                if native then out.conditional,out.conditionalKind=act or wait,kind
                else out.judge,out.judgeKind=act or wait,kind end
            end
        else s.parallel=nil end
        if not out.main and not out.preview and x.free and mode=="ret" and damage and x.ret then
            local finisher=number(x.healthPct) and x.healthPct>0 and x.healthPct<=20 and action(s,x,"HammerOfWrath",true)
            if not finisher then out.main=filler(s,x,task,hold) end
        end
    end

    local function timely(s, x, key, deadline, vigil)
        local id = action(s, x, key)
        if not id then return end
        -- Compare absolute instants to keep an exact deadline out of the window.
        local duration = x.spells[id].cast + x.heal.margin
        if x.now + duration < deadline and (not vigil or duration < vigil) then return id end
    end

    local function healing(s, x)
        local h = x.heal
        if h == nil then
            return action(s, x, "HolyShock") or action(s, x, "FlashOfLight") or action(s, x, "HolyLight")
        end
        if type(h) ~= "table" or not number(h.deadline) or not number(h.margin) or h.margin < 0 then return end
        local deadline = math.min(s.task.expires, h.deadline)
        if x.now + h.margin >= deadline then return end
        if h.kind == "party" then
            local v = x.effect
            if type(v) ~= "table" or v.mine ~= true or not P.vigils[v.id]
                or not number(h.vigilRemaining) then return end
            return timely(s, x, "HolyShock", deadline, h.vigilRemaining)
        end
        if h.kind ~= "steady" and h.kind ~= "large" then return end
        local first = h.kind == "steady" and "FlashOfLight" or "HolyLight"
        local other = h.kind == "steady" and "HolyLight" or "FlashOfLight"
        return timely(s, x, first, deadline) or timely(s, x, "HolyShock", deadline)
            or timely(s, x, other, deadline)
    end

    local function friendly(s, x, mode, task, opt, out)
        if mode == "holy" and task == "heal" and opt.main ~= false and x.injured == true then
            out.main = healing(s, x)
        end
    end

    -- x is a fresh plain snapshot, never raw game objects. Nothing here
    -- advances the game, consumes mana, assigns a task or chooses a unit.
    function P.evaluate(s, x, opt)
        local out = {}
        opt = opt or {}
        if x.page ~= s.page or x.target ~= s.target or not number(x.now)
            or not number(x.revision) or x.revision % 1 ~= 0 or x.revision < s.last
            or (s.observed and x.revision < s.observed)
            or (s.time and x.now < s.time) then return out end
        s.observed, s.time = x.revision, x.now
        s:expire(x.now)
        -- A missing reading hides this frame only. A confirmed loss
        -- cancels the assignment even if another field is still unknown.
        if x.alive == false or x.combat == false or x.targetAlive == false then
            s.task = nil
        end
        if x.alive ~= true or (x.combat ~= true and not x.opener) then s.decision,s.parallel=nil,nil;return out end
        local mode = role(x)
        out.role = mode
        state(s, x, mode, opt, out)
        local enemy = x.relation == "enemy"
        if x.targetAlive ~= true or (not enemy and x.relation ~= "friend") then s.decision,s.parallel=nil,nil;return out end
        local effect = x.effect
        if opt.effect ~= false and type(effect) == "table" and effect.mine == true and
            ((enemy and P.judgements[effect.id]) or
            (not enemy and mode == "holy" and P.vigils[effect.id])) then
            out.effect = effect.id
        end
        local task=s.task and s.task.kind
        local exclusive=task=="heal"
        if enemy and mode~="holy" and opt.main~=false and not exclusive then
            attack(s,x,mode,task,opt,out)
        else
            s.decision,s.parallel=nil,nil
            if x.free and not enemy then friendly(s,x,mode,task,opt,out) end
        end
        return out
    end
end)
