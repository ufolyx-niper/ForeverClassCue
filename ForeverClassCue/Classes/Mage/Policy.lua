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
        if not mode or x.casting or x.effects.presence then return end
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

    function M.choose(owner,v,x)
        -- Validate every candidate in the current frame, including the
        -- previously preferred one. Side reminders are not candidates.
        local q=ns.Forecast.begin(owner,v,x.role)
        local function offer(key)
            local id=x.book[key]
            local r=x.rows[id]
            if not r then return end
            local direct,proof=ns.Forecast.candidate(q,id,r,0,x.casting)
            if direct==nil then return end
            if instant[key] then
                if r.cast~=0 then return "cast" end
            elseif r.cast==0 and key~="ArcaneMissiles" then
                if not direct or not x.effects.presence then return "instant" end
            elseif x.moving~=false then return "moving" end
            if key=="ArcaneBlast" then
                local stacks=x.effects.charge
                local casting=x.ticket and x.ticket.reading
                local nextStack=casting and M.byID[casting.id]=="ArcaneBlast"
                local count=stacks and stacks.count
                local reason=x.chargeState=="unknown" and "unknown"
                    or x.waitCharge and "settling"
                    or count and count>=4 and "cap"
                    or count and count>=3 and nextStack and "fourth"
                if reason then
                    if not (direct and v.free and v.synced and r.cost==0 and r.conditional==false
                        and x.effects.clear) then x.arcReason=reason;return reason end
                end
            end
            if not direct then
                if key=="ArcaneMissiles" then return "channel" end
                if key=="ArcaneBlast" and proof.kind~="next" and not proof.intent and not proof.pending then return "cost" end
                if v.castPreview and not M.fill[key] then return "budget" end
            end
            ns.Forecast.offer(q,id,direct)
        end
        local function list(keys)
            for _,key in ipairs(keys) do
                if q.winner then return end
                offer(key)
            end
        end
        if first[x.role] then list(first[x.role]) end
        list(common)
        if not q.winner then offer("FireBlast") end
        if not q.winner then offer("IceLance") end
        local id,advice=ns.Forecast.choose(q)
        if x.role=="arcane" and (id or advice) then
            if id==x.book.Frostbolt and id then x.arcReason=x.arcReason or "fallback"
            elseif id==x.book.ArcaneBlast and id then x.arcReason="build" end
        end
        return id,advice
    end
end)
