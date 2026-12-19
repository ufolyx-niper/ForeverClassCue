-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Probe",function(...)
-- Readability probe. Counts, once a second in combat, whether a handful of
-- reads came back usable. It stores counters only: no names, GUIDs or values.
-- Nothing here feeds the rotation or any reminder.
local _,ns=...
local nextAt=0
local labels={aurasSecretFlag="减益整体受保护",auraFirstId="目标首个减益编号",targetGUID="目标标识",
    gcdActive="公共冷却状态",gcdDuration="公共冷却时长",ownZero="奥术射击自身冷却是否结束",
    ownRemaining="奥术射击自身冷却剩余",usable="奥术射击可用性",moving="自身移动速度",
    cdActive="奥术射击冷却标记",oom="奥术射击蓝量是否足够",range="奥术射击射程",playerMoving="自身是否移动",
    classification="目标分类",healthMax="目标最大生命",level="目标等级",baseCooldown="狙击基础冷却",talent="奥术射击冷却天赋",
    stingBox="钉刺容器宽度",markBox="印记验证容器宽度",ammoID="弹药栏物品",ammoCount="弹药数量"}
local order={"aurasSecretFlag","auraFirstId","targetGUID","gcdActive","gcdDuration","ownZero","ownRemaining","usable","moving",
    "cdActive","oom","range","playerMoving","classification","healthMax","level","baseCooldown","talent","stingBox","markBox","ammoID","ammoCount"}
local scenes={world="野外",party="五人副本",raid="团本",boss="团本首领战"}
local sceneOrder={"world","party","raid","boss"}
-- "missing": the interface does not exist. "secret": protected value.
-- "none": nothing to read (for example no debuff on the target).
local function Read(fn,...)
    if type(fn)~="function" then return nil,"missing" end
    local ok,v=pcall(fn,...)
    if not ok then return nil,"secret" end
    if issecretvalue and issecretvalue(v) then return nil,"secret" end
    return v,"ok"
end
local function Field(t,k)
    if type(t)~="table" then return nil,"none" end
    return Read(function() return t[k] end)
end
local function Scene()
    local ok,inside,kind=pcall(IsInInstance)
    if not ok or (issecretvalue and (issecretvalue(inside) or issecretvalue(kind))) then return "world" end
    if inside~=true then return "world" end
    if kind=="raid" then
        local query=C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress or IsEncounterInProgress
        local busy=Read(query)
        return busy==true and "boss" or "raid"
    end
    return kind=="party" and "party" or "world"
end
local function Count(scene,name,result)
    local db=FCCProbe
    db[scene]=type(db[scene])=="table" and db[scene] or {}
    local row=db[scene][name]
    if type(row)~="table" then row={};db[scene][name]=row end
    row[result]=math.min(1e9,(tonumber(row[result]) or 0)+1)
end
function ns.ProbeTick(s)
    if not ns.db or not ns.db.probe or not s or not s.inCombat or not s.target then return end
    if s.now<nextAt and nextAt-s.now<=1 then return end
    nextAt=s.now+1
    if type(FCCProbe)~="table" then FCCProbe={} end
    local scene=Scene()
    local flag,how=Read(C_Secrets and C_Secrets.ShouldAurasBeSecret)
    Count(scene,"aurasSecretFlag",how~="ok" and how or flag==true and "yes" or "no")
    local aura,auraHow=Read(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex,"target",1,"HARMFUL")
    if auraHow~="ok" then Count(scene,"auraFirstId",auraHow)
    elseif aura==nil then Count(scene,"auraFirstId","none")
    else
        local id,idHow=Field(aura,"spellId")
        Count(scene,"auraFirstId",idHow=="ok" and (type(id)=="number" and "ok" or "none") or idHow)
    end
    local guid,guidHow=Read(UnitGUID,"target")
    Count(scene,"targetGUID",guidHow=="ok" and (type(guid)=="string" and "ok" or "none") or guidHow)
    local info,infoHow=Read(C_Spell and C_Spell.GetSpellCooldown,61304)
    local active,activeHow=Field(info,"isActive")
    Count(scene,"gcdActive",infoHow~="ok" and infoHow or activeHow=="ok" and (type(active)=="boolean" and "ok" or "none") or activeHow)
    local object,objectHow=Read(C_Spell and C_Spell.GetSpellCooldownDuration,61304,false)
    if objectHow~="ok" or object==nil then Count(scene,"gcdDuration",objectHow~="ok" and objectHow or "none")
    else
        local left,leftHow=Read(function() return object:GetRemainingDuration() end)
        Count(scene,"gcdDuration",leftHow=="ok" and (type(left)=="number" and "ok" or "none") or leftHow)
    end
    local speed,speedHow=Read(GetUnitSpeed,"player")
    Count(scene,"moving",speedHow=="ok" and (type(speed)=="number" and "ok" or "none") or speedHow)
    local id=ns.known and ns.known.arcane
    if id then
        local own,ownHow=Read(C_Spell and C_Spell.GetSpellCooldownDuration,id,true)
        if ownHow~="ok" or own==nil then
            Count(scene,"ownZero",ownHow~="ok" and ownHow or "none");Count(scene,"ownRemaining",ownHow~="ok" and ownHow or "none")
        else
            local zero,zeroHow=Read(function() return own:IsZero() end)
            Count(scene,"ownZero",zeroHow=="ok" and (type(zero)=="boolean" and "ok" or "none") or zeroHow)
            local left,leftHow=Read(function() return own:GetRemainingDuration() end)
            Count(scene,"ownRemaining",leftHow=="ok" and (type(left)=="number" and "ok" or "none") or leftHow)
        end
        local usable,usableHow=Read(C_Spell and C_Spell.IsSpellUsable,id)
        Count(scene,"usable",usableHow=="ok" and (type(usable)=="boolean" and "ok" or "none") or usableHow)
        local okPair,_,noMana=pcall(C_Spell.IsSpellUsable,id)
        Count(scene,"oom",not okPair and "secret" or (issecretvalue and issecretvalue(noMana)) and "secret" or type(noMana)=="boolean" and "ok" or "none")
        local cd,cdHow=Read(C_Spell and C_Spell.GetSpellCooldown,id)
        local flag,flagHow=Field(cd,"isActive")
        Count(scene,"cdActive",cdHow~="ok" and cdHow or flagHow=="ok" and (type(flag)=="boolean" and "ok" or "none") or flagHow)
        local range,rangeHow=Read(C_Spell and C_Spell.IsSpellInRange,id,"target")
        Count(scene,"range",rangeHow=="ok" and (type(range)=="boolean" and "ok" or "none") or rangeHow)
    end
    local function Simple(name,kind,fn,...)
        local v,vHow=Read(fn,...)
        Count(scene,name,vHow=="ok" and (type(v)==kind and "ok" or "none") or vHow)
    end
    Simple("playerMoving","boolean",IsPlayerMoving)
    Simple("classification","string",UnitClassification,"target")
    Simple("healthMax","number",UnitHealthMax,"target")
    Simple("level","number",UnitLevel,"target")
    Simple("ammoID","number",GetInventoryItemID,"player",0)
    Simple("ammoCount","number",GetInventoryItemCount,"player",0)
    if ns.known and ns.known.sniper then Simple("baseCooldown","number",GetSpellBaseCooldown,ns.known.sniper) end
    Count(scene,"talent",ns.clockTalent~=nil and "ok" or "none")
    if ns.StingProbeState then
        local ok,_,_,_,_,_,sting,mark=pcall(ns.StingProbeState)
        if ok then
            Count(scene,"stingBox",sting=="s" and "secret" or sting=="-" and "missing" or "ok")
            Count(scene,"markBox",mark=="s" and "secret" or mark=="-" and "missing" or "ok")
        end
    end
end
function ns.ProbeReport()
    local lines={}
    local db=type(FCCProbe)=="table" and FCCProbe or {}
    for _,scene in ipairs(sceneOrder) do
        local rows=db[scene]
        if type(rows)=="table" then
            lines[#lines+1]=scenes[scene].."："
            for _,name in ipairs(order) do
                local row=rows[name]
                if type(row)=="table" then
                    local parts={}
                    for _,result in ipairs({"ok","yes","no","none","secret","missing"}) do
                        if row[result] then
                            parts[#parts+1]=({ok="可读",yes="是",no="否",none="无对象",secret="受保护",missing="无接口"})[result].." "..row[result]
                        end
                    end
                    lines[#lines+1]="  "..labels[name].."  "..table.concat(parts," / ")
                end
            end
        end
    end
    if #lines==0 then lines[1]="探测：尚无记录。进入战斗并选中目标后开始累计。" end
    return lines
end

-- Action trace: recommendation and display request, not verified screen output.
-- A ring of short text lines in the same saved table. Spell keys, times and
-- flags only: no unit names, GUIDs or chat. Written after the icon has been
-- decided and never read back by the addon.
local TRACE_MAX=6000
local trace={stamped=false,combat=false}
local function Line(now,kind,...)
    if not ns.db or not ns.db.probe then return end
    if type(FCCProbe)~="table" then FCCProbe={} end
    local db=FCCProbe
    if type(db.trace)~="table" then db.trace={};db.traceNext=1 end
    local function Put(text)
        local i=tonumber(db.traceNext) or 1
        if i<1 or i>TRACE_MAX then i=1 end
        db.trace[i]=text;db.traceNext=i%TRACE_MAX+1
    end
    if not trace.stamped then
        trace.stamped=true
        local ok,stamp=pcall(date,"%Y-%m-%d %H:%M")
        Put(string.format("%.2f|session|%s|%s",now,tostring(ns.version),ok and type(stamp)=="string" and stamp or "?"))
    end
    local parts={string.format("%.2f",now),kind}
    for i=1,select("#",...) do parts[#parts+1]=tostring((select(i,...))) end
    Put(table.concat(parts,"|"))
end
local opening=ns.CueCore.buffer(1.5,24)
local function enabled() return ns.db and ns.db.probe end
function ns.ResetOpening()
    opening.clear()
    trace.combat=false;trace.paused=true;trace.request=nil
end
function ns.TraceBoundary(event,now)
    if not enabled() then ns.ResetOpening();return end
    if event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_DEAD" or event=="PLAYER_ENTERING_WORLD"
        or event=="PLAYER_LOGOUT" or event=="ACTIVE_TALENT_GROUP_CHANGED" then
        if trace.combat then Line(now,"leave",trace.spec or "?") end
        ns.ResetOpening()
    end
end
-- Only the primary shot record is a hit on this path. A "same" report
-- is evidence about the other source, never a second shot.

function ns.TraceEvent(kind,key,now)
    if not enabled() then return end
    if not trace.combat then
        if kind=="shot" and (key:match("^cast%-shot|") or key:match("^swing%-shot|")) then
            opening.push(now,"shot",key)
        end
        return
    end
    Line(now,kind,key)
end
local function Flag(id)
    local info,how=Read(C_Spell and C_Spell.GetSpellCooldown,id)
    if how~="ok" then return "s" end
    local v,vHow=Field(info,"isActive")
    if vHow~="ok" then return "s" end
    return v==true and "1" or v==false and "0" or "?"
end
-- Classification and level of the target: classes of values, not identities.
local function TargetKind()
    local kind,kindHow=Read(UnitClassification,"target")
    local level,levelHow=Read(UnitLevel,"target")
    local guid,guidHow=Read(UnitGUID,"target")
    return kindHow=="ok" and type(kind)=="string" and kind or "s",
        levelHow=="ok" and type(level)=="number" and tostring(level) or "s",
        guidHow=="ok" and type(guid)=="string" and "id" or "noid"
end
function ns.TraceTarget(now)
    trace.selection=(trace.selection or 0)+1
    if trace.combat and ns.db and ns.db.probe then Line(now,"target",trace.selection,TargetKind()) end
end
function ns.TraceCast(key,now)
    if not enabled() then return end
    if not trace.combat then
        if ns.spells[key] then opening.push(now,"cast",key) end
        return
    end
    Line(now,"cast",key)
end
function ns.TraceIcon(s,out,request)
    if not enabled() then
        if not trace.paused then ns.ResetOpening() end
        trace.combat=s.inCombat==true
        return
    end
    local now=s.now
    local combat=s.inCombat==true
    if combat~=trace.combat or (combat and trace.paused) then
        trace.paused=nil;trace.combat=combat;trace.request=nil;trace.spec=s.spec
        if combat then
            for _,entry in ipairs(opening.drain(now)) do
                Line(entry.at,"opening",entry.kind,entry.key)
            end
        else opening.clear() end
        Line(now,combat and "combat" or "leave",s.spec or "?")
        trace.distance=nil;trace.shown=nil;trace.casting=nil;trace.moving=nil;trace.targets=nil;trace.flags=nil;trace.sting=nil;trace.hawk=nil;trace.mask=nil;trace.maskLines=0
        if combat then
            -- What the clock is working with in this fight.
            local function D(key) local d=ns.ClockDuration and ns.ClockDuration(key,key);return d and string.format("%.2f",d) or "?" end
            Line(now,"config","talent",ns.clockTalent==nil and "unread" or ns.clockTalent,"arcane",D("arcane"),"aimed",D("aimed"),"multi",D("multi"),"sniper",D("sniper"),"volley",D("volley"),"markbox",ns.markGate and "built" or ns.markGateFailed and "failed" or "off")
            Line(now,"target",trace.selection or 0,TargetKind())
        end
    end
    if not combat then return end
    if request and request~=trace.request then trace.request=request;Line(now,"display",request) end
    local distance=ns.shownDistance or "-"
    if distance~=trace.distance then
        if trace.distance or distance~="-" then Line(now,"distance",distance) end
        trace.distance=distance
    end
    local casting=s.casting and (s.castKey or "other") or nil
    if casting~=trace.casting then trace.casting=casting;Line(now,casting and "bar" or "barend",casting or "") end
    local moving=s.moving==true
    if moving~=trace.moving then trace.moving=moving;Line(now,moving and "move" or "stop") end
    local status=ns.targetStatus or {}
    local targets=(s.targets or "?").."|"..(status.code or "-").."|"..(status.count or "-")
    if targets~=trace.targets then trace.targets=targets;Line(now,"targets",targets) end
    -- The game's "cooling down" flags for the global cooldown and for Arcane
    -- Shot, as they flip: shows whether the spell flag is also set by the
    -- global cooldown alone.
    local flags=Flag(61304)..(ns.known and ns.known.arcane and Flag(ns.known.arcane) or "-")..(ns.known and ns.known.aimed and Flag(ns.known.aimed) or "-")
    if flags~=trace.flags then trace.flags=flags;Line(now,"flags",flags) end
    if ns.StingProbeState then
        local ok,a,b,c,d,e,f,g,h=pcall(ns.StingProbeState)
        local sting=ok and table.concat({a,b,c,d,e,f,g,h},",") or "error"
        if sting~=trace.sting then trace.sting=sting;Line(now,"sting",sting) end
    end
    if ns.TrueshotProbeState then
        local ok,a,b,c=pcall(ns.TrueshotProbeState)
        local aura=ok and table.concat({a,b,c},",") or "error"
        if aura~=trace.aura then trace.aura=aura;Line(now,"trueshot",aura) end
    end
    local hawks=ns.hawkState
    if hawks and ns.known and ns.known.hawk then
        local slots={};for i,h in ipairs(hawks.records) do slots[i]=(h.slot or "-")..(h.tentative and "?" or "") end
        local text=(hawks.phase or "?").."|"..#hawks.records.."|"..table.concat(slots,",")
        if text~=trace.hawk then trace.hawk=text;Line(now,"hawk",text,hawks.reason or "-") end
    end
    -- Sweep changes, capped per fight: enough to see a sweep that keeps restarting.
    local mask=(out.mask or "-")..(out.maskDuration and "+" or "")
    if mask~=trace.mask then
        trace.mask=mask;trace.maskLines=(trace.maskLines or 0)+1
        if trace.maskLines<=300 then Line(now,"mask",mask,s.gcd==true and "gcd" or "free",s.gcdClock and "clock" or "read",type(s.gcdRemaining)=="number" and string.format("%.2f",s.gcdRemaining) or "-") end
    end
    local shown=(out.key or out.text or "none").."|"..(out.key and (out.grey and "grey" or "colour") or "-")
    if shown~=trace.shown then
        trace.shown=shown
        local p=out.key and s.spells and s.spells[out.key]
        Line(now,"icon",shown,out.mask or "-",type(out.remaining)=="number" and string.format("%.1f",out.remaining) or "-",
            s.gcd==true and "gcd" or s.gcd==false and "free" or "?",s.target and "target" or "notarget",
            p and (p.predicted and "clock" or p.ownClear~=nil and "read" or "unknown") or "-",
            s.markElsewhere and "held" or s.mark==true and "mark" or s.mark==false and "nomark" or "mark?")
    end
end

end)
