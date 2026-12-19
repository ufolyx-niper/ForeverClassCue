-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","TargetScan",function(...)
local _,ns=...
local api=ns.ReadAPI
local Call,Field,Num,SpellAPI=api.Call,api.Field,api.Num,api.SpellAPI
function ns.ResetTargets(hard)
    ns.targetScan=nil
    if hard~=false then ns.targetEstimate=ns.TargetEstimator and ns.TargetEstimator.New() or nil end
end
-- Native Forever uses GetUnit/unitToken on the base. Some layouts
-- expose a legacy token on the unit frame. Read one token per plate.
local function PlateUnit(plate)
    if type(plate)~="table" or Call(Field(plate,"IsForbidden"),plate)==true then return end
    local function Valid(v)
        if type(v)=="string" and v:match("^nameplate%d+$") then return v end
    end
    local unit=Valid(Call(Field(plate,"GetUnit"),plate)) or Valid(Field(plate,"unitToken"))
        or Valid(Field(plate,"namePlateUnitToken"))
    if unit then return unit end
    for _,key in ipairs({"UnitFrame","unitFrame"}) do
        local child=Field(plate,key)
        if type(child)=="table" and Call(Field(child,"IsForbidden"),child)~=true then
            unit=Valid(Field(child,"namePlateUnitToken")) or Valid(Field(child,"unitToken"))
                or Valid(Field(child,"unit")) or Valid(Field(child,"displayedUnit"))
            if unit then return unit end
        end
    end
end
local function TargetScan(probes,checkIsolation)
    local result={count=0,unknown=0,calls=0,code="plate",reason="未确认当前目标的姓名板"}
    local plates=Call(C_NamePlate and C_NamePlate.GetNamePlates)
    if type(plates)~="table" then result.reason="姓名板列表不可读";return result end
    local size=Num(Call(function() return #plates end))
    if not size or size<0 then result.reason="姓名板列表不可读";return result end
    local units,seen={},{};local anchor
    local targetPlate=Call(C_NamePlate.GetNamePlateForUnit,"target")
    local matchedPlate=false
    result.partial=size>80
    for i=1,math.min(size,80) do
        local plate=Field(plates,i)
        local matches=type(plate)=="table" and rawequal(plate,targetPlate)
        local unit=PlateUnit(plate)
        if not unit then
            result.partial=true;result.unknown=result.unknown+1
            if matches then matchedPlate=true end
        else
            if not seen[unit] then seen[unit]=true;units[#units+1]=unit end
            local same=Call(UnitIsUnit,unit,"target")
            if same==true or (same==nil and matches) then anchor=unit end
        end
    end
    if not anchor and matchedPlate then
        -- Avoid double counting an alias when comparison itself is restricted.
        anchor="target"
        for i=#units,1,-1 do
            if Call(UnitIsUnit,units[i],"target")~=false then table.remove(units,i) end
        end
    end
    if not anchor then
        if result.partial then result.reason="当前目标姓名板未确认，部分单位不可读" end
        return result
    end
    local own={"player"};local team={}
    if Call(UnitExists,"pet")==true then own[#own+1]="pet" end
    local raid=Call(IsInRaid)
    if raid==nil then result.partial=true end
    if raid~=nil then
        local prefix=raid and "raid" or "party"
        for i=1,raid and 40 or 4 do
            local unit=prefix..i;local exists=Call(UnitExists,unit)
            if exists==true then
                team[#team+1]=unit
                if Call(UnitExists,prefix.."pet"..i)==true then team[#team+1]=prefix.."pet"..i end
            elseif exists==nil then result.partial=true end
        end
    end
    local checks={{UnitExists,true},{UnitIsDeadOrGhost,false},{UnitIsPlayer,false},{UnitAffectingCombat,true}}
    local function Eligible(unit)
        for _,probe in ipairs(checks) do
            local value=Call(probe[1],unit)
            if value==nil then return nil end
            if value~=probe[2] then return false end
        end
        local attack=Call(UnitCanAttack,"player",unit)
        if attack==false then return false end
        if attack~=true then return nil end
        local unknown=false
        for _,id in ipairs(probes) do
            local value=SpellAPI("IsSpellInRange",id,unit)
            if value==true then return true end
            if value~=false then unknown=true end
        end
        if unknown then return nil end
        return false
    end
    local function Threat(unit,engagers)
        local unknown=false
        for _,who in ipairs(engagers) do
            if result.calls>=512 then result.partial=true;return nil end
            result.calls=result.calls+1
            local value,readable=Call(UnitThreatSituation,who,unit)
            if readable and type(value)=="number" and value>=0 and value<=3 and value==math.floor(value) then return true end
            if not readable or value~=nil then unknown=true end
        end
        if unknown then return nil end
        return false
    end
    -- A restricted threat result is not positive evidence. Require a
    -- separately readable group victim, and share the threat-call budget.
    local function Victim(unit)
        local victim=unit.."target"
        if result.calls>=512 then result.partial=true;return false end
        result.calls=result.calls+1
        local member=UnitPlayerOrPetInParty
        if raid then member=UnitPlayerOrPetInRaid end
        if Call(member,victim)==true then
            result.victims=(result.victims or 0)+1;return true
        end
        for _,members in ipairs({own,team}) do
            for _,who in ipairs(members) do
                if result.calls>=512 then result.partial=true;return false end
                result.calls=result.calls+1
                if Call(UnitIsUnit,victim,who)==true then
                    result.victims=(result.victims or 0)+1;return true
                end
            end
        end
        return false
    end
    if Eligible(anchor)~=true then result.code="range";result.reason="当前目标范围或交战状态未确认";return result end
    local a=Threat(anchor,own)
    if a~=true then
        local other=Threat(anchor,team)
        a=other==true or ((a==nil or other==nil) and Victim(anchor))
    end
    if a~=true then result.code="threat";result.reason="未确认当前目标与本队交战";return result end
    result.count=1;result.valid=true;result.code="ok";result.reason="已确认交战目标（估算）"
    local pending={}
    -- First cover all player/pet engagements, so foreign raid combat cannot
    -- consume the full budget before our own pack is considered.
    for _,unit in ipairs(units) do
        if unit~=anchor then
            local eligible=Eligible(unit)
            if eligible==true then
                local ownThreat=Threat(unit,own)
                if ownThreat==true then result.count=result.count+1
                else pending[#pending+1]={unit=unit,unknown=ownThreat==nil} end
            elseif eligible==nil then result.unknown=result.unknown+1 end
            if result.count>=6 then return result end
        end
    end
    for i,p in ipairs(pending) do
        local threat=Threat(p.unit,team)
        if threat==true or ((threat==nil or p.unknown) and Victim(p.unit)) then result.count=result.count+1
        elseif threat==nil or p.unknown then result.unknown=result.unknown+1 end
        if result.count>=6 then return result end
        if result.calls>=512 then
            result.partial=true;result.unknown=result.unknown+#pending-i;break
        end
    end
    if checkIsolation and result.count==1 and not result.partial and result.unknown==0
        and Call((C_CVar and C_CVar.GetCVarBool) or GetCVarBool,"nameplateShowEnemies")==true then
        result.isolated=true
        for _,unit in ipairs(units) do
            if unit~=anchor and Call(UnitIsDeadOrGhost,unit)~=true and Call(UnitCanAttack,"player",unit)~=false then
                result.isolated=false;break
            end
        end
    end
    return result
end
function ns.EffectiveTargets(s)
    local mode=ns.singleLock and 1 or ns.db.targets
    if mode~=0 then
        ns.targetStatus={count=mode,effective=mode,code="manual",reason="手动"};return mode
    end
    local T=ns.TargetEstimator
    if not T then ns.targetStatus={count=0,effective=1,reason="请完全退出并重启游戏，加载自动目标模块"};return 1 end
    ns.targetEstimate=ns.targetEstimate or T.New()
    if not s.inCombat or not s.playerAlive then ns.ResetTargets() end
    if not s.inCombat or not s.target or s.targetInCombat~=true or s.scanBlocked or (s.ranged~=true and s.melee~=true) then
        ns.targetScan=nil
        local kept=T.Suspend(ns.targetEstimate,s.now)
        -- A live target that is readably not fighting is not part of the pack.
        local code=not s.inCombat and "idle" or s.scanBlocked and "scan" or not s.target and "notarget"
            or s.targetInCombat==false and "unengaged" or s.targetInCombat~=true and "combat" or "range"
        if code=="idle" or code=="scan" or code=="unengaged" then kept=1 end
        local reason=not s.target and (s.targetReason or "目标无效") or not s.inCombat and "玩家未进入战斗"
            or s.targetInCombat~=true and "目标交战未确认" or s.scanBlocked and "技能扫描中" or "目标射程未确认"
        ns.targetStatus={count=0,effective=kept,code=code,reason=reason..(kept>1 and "，暂时保留上次数量" or "，回退单体")};return kept
    end
    local probes={};local ranged=ns.known.arcane or ns.known.auto
    if ranged then probes[#probes+1]=ranged end
    for _,key in ipairs({"raptor","mongoose","strider"}) do if ns.known[key] then probes[#probes+1]=ns.known[key] end end
    local checkIsolation=false
    local key=table.concat(probes,":")..(checkIsolation and ":isolated" or "");local c=ns.targetScan
    if not c or c.key~=key or s.now<c.at or s.now-c.at>=.5 then
        c=TargetScan(probes,checkIsolation);c.at=s.now;c.key=key;ns.targetScan=c
        if c.valid then
            c.effective,c.targetIsolated=T.Observe(ns.targetEstimate,s.now,c.count,c.isolated)
            if c.effective<T.Category(c.count) then c.reason="等待连续确认" end
        end
    end
    if not c.valid then
        -- Asked on every refresh, not only on a new scan: the time limit is exact.
        c.effective=T.Suspend(ns.targetEstimate,s.now)
    end
    s.targetIsolated=c.targetIsolated==true
    ns.targetStatus=c
    return c.effective
end
function ns.TargetStatusText()
    local t=ns.targetStatus or {count=0,effective=1,reason="等待采样"}
    return (ns.singleLock and "临时单体" or ns.db.targets==0 and "自动估算" or "手动").." / 确认 "..t.count..(t.count>=6 and "+" or "")
        .." / 当前策略 "..t.effective.." / "..t.reason
        ..((t.unknown or 0)>0 and " / 未确认 "..t.unknown or "")..(t.partial and " / 部分采样" or "")..(t.victims and " / 正在攻击本队 "..t.victims or "")
end

end)
