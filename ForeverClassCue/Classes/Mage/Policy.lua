-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...
ns.RegisterModule("MAGE","Policy",function()
    local M=ns.Mage
    local paths={"arcane","fire","frost"}
    function M.direction(points)
        if not points or not points.committed then return end
        local best,total,role=0,0
        for i,id in ipairs(M.groups) do
            local value=points[id]
            if type(value)~="number" or value<0 or value%1~=0 then return end
            total=total+value
            if value>best then best,role=value,paths[i]
            elseif value==best then role=nil end
        end
        if total<=51 then return role end
    end
    local first={
        arcane={"ArcaneWrath","ArcaneBlast"},
        fire={"Fireball","Scorch"},
        frostfire={"FrostfireBolt","Fireball","Scorch"},
        frost={"Frostbolt","FrostfireBolt"}
    }
    local common={"Frostbolt","Fireball","Scorch","FrostfireBolt","ArcaneWrath","ArcaneBlast","ArcaneMissiles"}
    local instant={FireBlast=true,IceLance=true}
    -- Side monitors never affect the basic order or authorize an action.
    function M.area(st,v,x,cfg)
        local mode=x.placement
        if not mode or x.suppressedPlan or x.casting or x.effects.presence then return end
        local function offer(key,where)
            local id=x.book[key]
            local row=x.rows[id]
            if not row or where~="ground" and row.cast~=0 then return end
            if key=="Flamestrike" and (not row.cast or row.cast<=0) then return end
            return ns.Forecast.position(v,row,0,where)
        end
        if mode=="near" then
            if cfg.areaControl then
                if x.role=="frost" then
                    local cone=offer("Cone","front")
                    if cone then return cone end
                elseif x.role=="fire" or x.role=="frostfire" then
                    local wave=offer("BlastWave","self")
                    if wave then return wave end
                end
            end
            return offer("ArcaneExplosion","self")
        end
        if not (x.moving==false) then x.areaReason="moving";return end
        -- One opener per pack. A receipt suppresses recasting even after
        -- switching targets, but says nothing about hits or the new ground.
        local flame
        if not st.opened and (not st.groundUntil or v.now>=st.groundUntil) then
            flame=offer("Flamestrike","ground")
        end
        if x.role=="fire" and flame then return flame end
        return offer("Blizzard","ground") or flame
    end

    -- Diagnostics only. These are the same sanitized rows used in this frame.
    -- A missing quote never proves zero cost, a proc or an actual shortfall.
    local function unavailable(r,v,id)
        if r.id~=id then return "row" end
        if r.oom==true then return "oom" end
        if r.range~=true then return r.range==false and "far" or "rng" end
        if r.usable~=true or r.oom~=false then
            return r.usable==false and r.oom==false and "use" or "unk"
        end
        if not r.cost then return "fee" end
        if r.kind~=0 then return "type" end
        if not r.cast then return "cast" end
        if v.castPreview or v.castIntent then return "plan" end
        return r.ready==false and "cd" or "sync"
    end

    function M.choose(owner,v,x)
        -- Validate every candidate in the current frame, including the
        -- previously preferred one. Side reminders are not candidates.
        local arc=x.role=="arcane" and x.book.ArcaneBlast
        -- Missing rank evidence cannot authorize a spell or prove it unlearned.
        local unknown=x.unknown or {}
        local arcBook=x.role=="arcane" and (arc or unknown.ArcaneBlast)
        local dedicated=arcBook and (x.book.Frostbolt or unknown.Frostbolt)
        local q=ns.Forecast.begin(owner,v,arc and x.save and "conserve" or x.role)
        local veto
        -- Preserve the original area gate. A filtered wait used to block an
        -- opportunity, but any later immediate spell would replace that wait.
        -- This is frame-local and never grants an action or carries an icon.
        x.suppressedPlan=nil
        local function offer(key,backup,allowed)
            local id=x.book[key]
            local r=x.rows[id]
            if not r then return "row" end
            local direct,proof=ns.Forecast.candidate(q,id,r,0,x.casting)
            if direct==nil then
                if arc and key=="ArcaneBlast" then return unavailable(r,v,id) end
                return
            end
            if instant[key] then
                if r.cast~=0 then return "cast" end
            elseif r.cast==0 and key~="ArcaneMissiles" then
                if not direct or not x.effects.presence then return "inst" end
            end
            if key=="ArcaneBlast" and x.save then
                if not (direct and v.free and v.synced and r.cost==0 and r.conditional==false
                        and x.effects.clear) then return x.save end
            end
            if arcBook and key=="ArcaneWrath" and not direct and proof.kind=="wait"
                and not proof.pending and not proof.intent and (not proof.seconds or proof.seconds>.25) then
                return "cooldown"
            end
            if not direct then
                if key=="ArcaneMissiles" then return "channel" end
                if key=="ArcaneBlast" and proof.kind~="next" and not proof.intent and not proof.pending then return "weak" end
                if v.castPreview and not M.fill[key] then return "budget" end
            end
            if backup then
                if direct then
                    x.suppressedPlan=false
                elseif x.suppressedPlan~=false and (not proof.bridge or q.memo.lastPick==id) then
                    x.suppressedPlan=true
                end
                if not direct or not allowed then return end
            end
            ns.Forecast.offer(q,id,direct)
            if key=="ArcaneBlast" and not q.facts[id] then return "skip" end
        end
        local function list(keys)
            for _,key in ipairs(keys) do
                if q.winner then return end
                local why=offer(key)
                if arc and key=="ArcaneBlast" then veto=why end
            end
        end
        if first[x.role] then list(first[x.role]) end
        if arc and x.book.Frostbolt then
            local row=x.rows[arc]
            local blocked=row and row.id==arc and (row.oom==true or row.range==false)
            local fallback=x.save or blocked
            if x.save and not q.winner then
                offer("Frostbolt")
            elseif not q.order[1] then
                offer("Frostbolt",true,blocked)
            end
            if not q.order[1] then
                offer("FireBlast",true,fallback)
                if not q.order[1] then offer("IceLance",true,fallback) end
            end
        else
            -- Unknown ranks and genuinely unlearned families retain their own paths.
            if dedicated then
                if not q.winner then offer("Frostbolt") end
            else
                list(common)
            end
            if not q.winner then offer("FireBlast") end
            if not q.winner then offer("IceLance") end
        end
        local id,advice=ns.Forecast.choose(q)
        if arc or dedicated then
            local pick=M.byID[id or (advice and advice.id)]
            local reason=pick=="ArcaneWrath" and "wrath" or pick=="ArcaneBlast" and "build"
                or (arc and x.save) or (pick and "fallback" or "none")
            local gap=unknown.ArcaneBlast and (unknown.Frostbolt and "both" or "blast")
                or unknown.Frostbolt and "frost"
            x.arcReason=(x.observed and "obs-" or "read-")..reason..(gap and ":"..gap or "")
            if arc and not x.save and (reason=="none" or reason=="fallback") then
                x.arcReason=x.arcReason.."/"..(veto or "alt")
            end
        end
        return id,advice
    end
end)
