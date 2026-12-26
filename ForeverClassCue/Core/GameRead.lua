-- SPDX-License-Identifier: MIT
-- All game-state reads and event payloads terminate in this guarded adapter.
local _, ns = ...
function ns.Clean(v)
    if issecretvalue and issecretvalue(v) then return nil,false end
    return v,true
end
local function Call(fn,...)
    if type(fn)~="function" then return nil,false end
    local ok,v=pcall(fn,...)
    if not ok then return nil,false end
    return ns.Clean(v)
end
local function Pair(fn,...)
    if type(fn)~="function" then return nil,nil,false end
    local ok,a,b=pcall(fn,...)
    if not ok then return nil,nil,false end
    local av,ar=ns.Clean(a);local bv,br=ns.Clean(b)
    return av,bv,ar and br
end
local function ReadField(t,k) return t[k] end
local function Field(t,k)
    local v,readable=ns.Clean(t)
    if not readable or type(v)~="table" then return nil,false end
    return Call(ReadField,v,k)
end
local function Num(v)
    if type(v)=="number" and v==v and math.abs(v)<1e15 then return v end
end
local function Now() return Call(GetTime) or 0 end
local function SpellAPI(name,...)
    return Call(C_Spell and C_Spell[name],...)
end
ns.ReadAPI={Call=Call,Pair=Pair,Field=Field,Num=Num,Now=Now,SpellAPI=SpellAPI}
-- Use only the stable second return, independently of the localized name.
-- A protected value may go straight to a native display sink, never to policy.
function ns.ReadAPI.CreatureTypeID(unit,display)
    if type(UnitCreatureType)~="function" then return end
    local ok,_,raw=pcall(UnitCreatureType,unit)
    if not ok then return end
    local value,public=ns.Clean(raw)
    if not public then
        if display then
            local painted,accepted=pcall(display,raw)
            return nil,painted and accepted==true
        end
        return
    end
    if Num(value) and value>0 and value%1==0 then return value end
end

-- The owning class declares point mechanics. Unknown is never zero.
function ns.ReadAPI.ComboPoints(spec)
    if not spec then return end
    local count=Num(Call(GetComboPoints,"player","target"))
    if count and count>=0 and count%1==0 and count<=spec.max then return count end
end

-- Forever has one active build with three class-specific node groups.
-- A missing currency row is not evidence for zero investment.
local function positive(x) return Num(x) and x>0 and x%1==0 end
local function configID()
    local api=C_SpecializationInfo
    local group=Num(Call(api and api.GetActiveSpecGroup))
    local id=group and Num(Call(api.GetCombatConfigIDForSpecGroup,group))
    local live=Num(Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID))
    if positive(id) and positive(live) and id~=live then return nil,group end
    if positive(live) then return live,group end
    if positive(id) then return id,group end
end
ns.ReadAPI.ActiveBuild=configID
function ns.ReadAPI.TalentPoints(groups)
    local api=C_Traits
    local id,slot=configID()
    if not api or not id then return nil,"配置未确认" end
    local staged=Call(api.ConfigHasStagedChanges,id)
    if staged~=false then return nil,staged and "待提交" or "提交状态未知",id end
    local valid,ids={},{}
    for _,k in ipairs(groups) do valid[k]=true end
    local tree,verifiedTree
    if api.GetGroupDisplayInfoByTreeID and api.GetConfigInfo then
        tree=Num(Field(Field(Call(api.GetConfigInfo,id),"treeIDs"),1))
        local list=tree and Call(api.GetGroupDisplayInfoByTreeID,tree)
        if list then
            local seen={}
            for i=1,16 do
                local row=Field(list,i)
                if not row then break end
                local g=Num(Field(row,"groupID"))
                if valid[g] and not seen[g] then ids[#ids+1]=g;seen[g]=true end
            end
            if #ids~=3 then return nil,"天赋树不完整",id end
            verifiedTree=true
        end
    end
    if #ids==0 then for i,g in ipairs(groups) do ids[i]=g end end
    local rows,ok=Call(api.GetGroupCurrencyInfo,id,ids)
    if not ok or type(rows)~="table" then return nil,"点数接口不可用",id end
    local p,total,problem={committed=true},0
    local missing,seen,shared={},{}
    local function onlyOne(list)
        return Call(function()
            for k in pairs(list) do if k~=1 then return false end end
            return true
        end)==true
    end
    local function empty(list)
        return next(list)==nil
    end
    local function validKeys(list)
        for key in pairs(list) do
            if not positive(key) or key>3 then return false end
        end
        return true
    end
    if not Call(validKeys,rows) then return nil,"分组异常",id end
    local single,absent=true,false
    for i=1,3 do
        local row,returned=Field(rows,i)
        local g=Num(Field(row,"traitNodeGroupID"))
        local currency,readable=Field(row,"currencyInfos")
        local first,visible=Field(currency,1)
        local amount,safe=Field(first,"spent")
        if not returned then problem="读数受限"
        elseif row==nil then absent=true
        elseif not valid[g] or seen[g] then problem="分组异常"
        elseif not readable or (currency and not visible) or (first and not safe) then problem="读数受限"
        elseif not first and Call(empty,currency)==true then missing[#missing+1]=g
        elseif not first or amount==nil then problem="空点数"
        elseif not Num(amount) or amount<0 or amount%1~=0 then problem="点数异常"
        else
            p[g]=amount;total=total+amount
            local unit=Num(Field(first,"traitCurrencyID"))
            if not positive(unit) or (shared and unit~=shared) or not onlyOne(currency) then single=false end
            shared=unit
        end
        if g then seen[g]=true end
    end
    -- Some clients omit the currency for a zero-investment group. An
    -- empty group alone proves nothing. Require an independent tree total.
    -- A compact response may omit whole zero-point groups. Query those
    -- groups individually before the independent total check. An error,
    -- secret, wrong group or conflicting currency is never a zero.
    if absent and not problem then
        for _,key in ipairs(groups) do
            if not seen[key] then
                local extra,queried=Call(api.GetGroupCurrencyInfo,id,{key})
                if not queried or type(extra)~="table" then return nil,"分系不可用",id end
                local row,visible=Field(extra,1)
                if not visible then return nil,"读数受限",id end
                local list=Field(row,"currencyInfos")
                if Call(empty,extra)==true then missing[#missing+1]=key
                elseif not onlyOne(extra) or Field(row,"traitNodeGroupID")~=key then return nil,"分组异常",id
                elseif Call(empty,list)==true then missing[#missing+1]=key
                else
                    local currency=Field(list,1)
                    local unit=Num(Field(currency,"traitCurrencyID"))
                    local amount=Num(Field(currency,"spent"))
                    if not onlyOne(list) or not positive(unit) or (shared and unit~=shared)
                        or not amount or amount<0 or amount%1~=0 then return nil,"补读异常",id end
                    p[key]=amount;total=total+amount;shared=unit
                end
            end
        end
    end
    local proven=false
    if not problem and #missing>0 then
        local sums=verifiedTree and tree and single and shared and total>0 and Call(api.GetTreeCurrencyInfo,id,tree,true)
        local sum=Field(sums,1)
        local inTree,public=Field(sum,"spentInTree")
        if sum and public and onlyOne(sums) and Field(sum,"traitCurrencyID")==shared
            and Num(Field(sum,"spent"))==total and (inTree==nil or inTree==total) then
            for _,g in ipairs(missing) do p[g]=0 end
            proven=true
        else problem=absent and "缺行" or "空点数" end
    end
    local now,group=configID()
    if id~=now or group~=slot or Call(api.ConfigHasStagedChanges,id)~=false then return nil,"配置变化" end
    local x,y,z=p[groups[1]],p[groups[2]],p[groups[3]]
    local values=table.concat({x or "?",y or "?",z or "?"},"/")
    if problem or not (x and y and z) or total>51 then return nil,(problem or "点数异常").." "..values,id end
    local best=math.max(x,y,z)
    local tie=(x==best and 1 or 0)+(y==best and 1 or 0)+(z==best and 1 or 0)>1
    return p,values..(proven and " 总数核实" or "")..(best==0 and " 未加点" or tie and " 并列" or ""),id
end

local function talentNode(api,id,node,strict)
    local data=Call(api.GetNodeInfo,id,node)
    local rank=Num(Field(data,"activeRank"))
    local entry=Field(Field(data,"activeEntry"),"entryID")
    if not entry or not rank or rank<=0 then return end
    if strict and (not Num(entry) or rank%1~=0 or Field(data,"ID")~=node) then return end
    local def=Field(Call(api.GetEntryInfo,id,entry),"definitionID")
    if strict then def=Num(def) end
    if def then return Field(Call(api.GetDefinitionInfo,def),"spellID"),rank end
end

-- Walk the committed active entries, not the spec's point total. A
-- missing or restricted tree never implies a learned cooldown modifier.
function ns.ReadAPI.TalentRanks(wanted)
    local api=C_Traits
    local id,page=configID()
    if not api or not id or Call(InCombatLockdown)~=false or Call(api.ConfigHasStagedChanges,id)~=false then return end
    local trees=Field(Call(api.GetConfigInfo,id),"treeIDs")
    local ranks={}
    local scanned=0
    for i=1,8 do
        local tree=Num(Field(trees,i))
        if not tree then break end
        local nodes=Call(api.GetTreeNodes,tree)
        for j=1,400 do
            local node=Num(Field(nodes,j))
            if not node then break end
            scanned=scanned+1
            if scanned>400 then return end
            local key,rank=talentNode(api,id,node,true)
            if Num(key) and wanted[key] then
                if ranks[key] or rank>wanted[key] then return end
                ranks[key]=rank
            end
        end
    end
    local active,slot=configID()
    if id==active and page==slot and Call(api.ConfigHasStagedChanges,id)==false then return ranks end
end

-- Three states. An unreadable higher rank must not select a cheaper rank.
function ns.ReadAPI.Learned(id)
    local yes=Call(IsPlayerSpell,id)
    if type(yes)~="boolean" then yes=Call(C_SpellBook and C_SpellBook.IsSpellKnown,id) end
    if type(yes)=="boolean" then return yes end
end

-- C_Item.GetItemInfo returns the equipment set at position 16.
local function setID(item) return (select(16,C_Item.GetItemInfo(item))) end
function ns.ReadAPI.SetPieces(set,slots)
    if not (C_Item and C_Item.GetItemInfo and GetInventoryItemID) then return end
    local count=0
    for _,slot in ipairs(slots) do
        local item=Num(Call(GetInventoryItemID,"player",slot))
        if item and Call(setID,item)==set then count=count+1 end
    end
    return count -- confirmed pieces only
end

-- Compatibility for callers that prefer the active spec group, even when the live ID lags.
function ns.ReadAPI.SpecGroupConfig()
    local spec=C_SpecializationInfo
    local config
    if spec and spec.GetActiveSpecGroup and spec.GetCombatConfigIDForSpecGroup then
        local group,ok=Call(spec.GetActiveSpecGroup)
        if not ok then return false end
        if type(group)=="number" then
            config,ok=Call(spec.GetCombatConfigIDForSpecGroup,group)
            if not ok then return false end
        end
    end
    if config==nil then config=Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID) end
    if not Num(config) or config<=0 then return false end
    return config
end

-- Compatibility observation only. New committed builds use TalentRanks.
function ns.ReadAPI.ObservedRank(config,spellID)
    if not config or not Num(spellID) then return nil end
    local traits=C_Traits;if not traits then return nil end
    local info=Call(traits.GetConfigInfo,config)
    local trees=Field(info,"treeIDs");if type(trees)~="table" then return nil end
    local seen=0
    for _,tree in ipairs(trees) do
        local nodes=Call(traits.GetTreeNodes,tree)
        if type(nodes)=="table" then
            for _,node in ipairs(nodes) do
                seen=seen+1;if seen>400 then return nil end
                local key,rank=talentNode(traits,config,node,false)
                if key==spellID then return rank end
            end
        end
    end
    return seen>0 and 0 or nil
end

do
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
local function Count(db,scene,name,result)
    db[scene]=type(db[scene])=="table" and db[scene] or {}
    local row=db[scene][name]
    if type(row)~="table" then row={};db[scene][name]=row end
    row[result]=math.min(1e9,(tonumber(row[result]) or 0)+1)
end
ns.ReadAPI.Probe={read=Read,field=Field,scene=Scene,count=Count}
end

-- Complete three-group read for clients using the first talent tree.
function ns.ReadAPI.GroupLeader(t,config,groupsByID,tie)
    local tree=Num(Field(Field(Call(t.GetConfigInfo,config),"treeIDs"),1))
    if not tree then return end
    local groups=Call(t.GetGroupDisplayInfoByTreeID,tree)
    local ids,seen={},{}
    for i=1,16 do
        local row=Field(groups,i)
        if not row then break end
        local id=Num(Field(row,"groupID"))
        if groupsByID[id] and not seen[id] then ids[#ids+1]=id;seen[id]=true end
    end
    if #ids~=3 then return end
    local spend=Call(t.GetGroupCurrencyInfo,config,ids)
    local best,lead=0,tie
    for i=1,3 do
        local row=Field(spend,i)
        local id=Num(Field(row,"traitNodeGroupID"))
        local points=Num(Field(Field(Field(row,"currencyInfos"),1),"spent"))
        if not seen[id] or not points or points<0 or points%1~=0 then return end
        seen[id]=nil
        if points>best then best,lead=points,groupsByID[id]
        elseif points==best then lead=tie end
    end
    return lead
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
function ns.ReadAPI.EngagedTargets(probes,checkIsolation,coverage)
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
    -- Optional geometry is recorded only for accepted units. It cannot
    -- expand the set of engagements or be inferred from ordinary range.
    local function include(unit)
        result.count=result.count+1
        if coverage then
            local near,risk=coverage(unit)
            if unit==anchor then result.anchorNear=near end
            if near==true then result.near=(result.near or 0)+1 elseif near==false then result.outside=true end
            if risk then result.risk=true end
        end
    end
    include(anchor);result.valid=true;result.code="ok";result.reason="已确认交战目标（估算）"
    local pending={}
    -- First cover all player/pet engagements, so foreign raid combat cannot
    -- consume the full budget before our own pack is considered.
    for _,unit in ipairs(units) do
        if unit~=anchor then
            local eligible=Eligible(unit)
            if eligible==true then
                local ownThreat=Threat(unit,own)
                if ownThreat==true then include(unit)
                else pending[#pending+1]={unit=unit,unknown=ownThreat==nil} end
            elseif eligible==nil then result.unknown=result.unknown+1 end
            if result.count>=6 then return result end
        end
    end
    for i,p in ipairs(pending) do
        local threat=Threat(p.unit,team)
        if threat==true or ((threat==nil or p.unknown) and Victim(p.unit)) then include(p.unit)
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

function ns.ReadAPI.TargetSample(owner,T,estimate,now,probes,checkIsolation,coverage)
    local key=table.concat(probes,":")..(checkIsolation and ":isolated" or "")
    local c=owner.targetScan
    if not c or c.coverage~=coverage or c.key~=key or now<c.at or now-c.at>=.5 then
        c=ns.ReadAPI.EngagedTargets(probes,checkIsolation,coverage);c.coverage=coverage;c.at=now;c.key=key;owner.targetScan=c
        if c.valid then
            c.effective,c.targetIsolated=T.Observe(estimate,now,c.count,c.isolated)
            if c.effective<T.Category(c.count) then c.reason="等待连续确认" end
        end
    end
    if not c.valid then
        -- Asked on every refresh, not only on a new scan: the time limit is exact.
        c.effective=T.Suspend(estimate,now)
    end
    return c
end

-- HunterCue raid supplies. An unknown sibling cooldown vetoes the rune pair.
do
local Read=Call
local function Number(v)
    return type(v)=="number" and v>=0 and v<1e10 and v or nil
end
ns.ReadAPI.SupplyNumber=Number
function ns.ReadAPI.RaidBoss(encounter)
    local ok,inside,kind=pcall(IsInInstance)
    if not ok or ns.Clean(inside)~=true or ns.Clean(kind)~="raid" then return false end
    local query=C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress or IsEncounterInProgress
    if type(query)=="function" then return Read(query)==true end
    return encounter==true
end
function ns.ReadAPI.BagCount(id)
    local count=Number(Read(C_Item and C_Item.GetItemCount,id,false,false,false,false))
    if count and count%1==0 then return count end
end
function ns.ReadAPI.SupplyItem(id,strict)
    if not C_Item then return false,true end
    local count=Number(Read(C_Item.GetItemCount,id,false,false,false,false))
    if count==0 then return false,false,true end
    if not count then return false,true end
    local ok,start,duration,enabled=pcall(C_Item.GetItemCooldown,id)
    if not ok or ns.Clean(enabled)~=true or ns.Clean(start)~=0 or ns.Clean(duration)~=0 then return false,true end
    local usable=Read(C_Item.IsUsableItem,id)
    if strict and (count%1~=0 or type(usable)~="boolean") then return false,true end
    return usable==true,false
end
end

-- Presentation only. Do not fall back to tab order when a build is in transition.
function ns.ReadAPI.teamTree()
    local id=configID()
    local groups=ns.Consumables.talents[ns.active]
    if not id or not groups then return end
    local points,_,verified=ns.ReadAPI.TalentPoints(groups)
    if not points or not points.committed or verified~=id then return end
    local best,tree=0,nil
    for i,g in ipairs(groups) do
        local v=points[g]
        if not v then return end
        if v>best then best,tree=v,i elseif v==best then tree=nil end
    end
    return tree
end
function ns.ReadAPI.teamTarget(scope)
    if scope=="raid" and Call(IsInRaid)~=true then return false end
    if scope=="group" and Call(IsInGroup)~=true and Call(IsInRaid)~=true then return false end
    return Call(UnitIsDeadOrGhost,"player")==false and Call(UnitExists,"target")==true
        and Call(UnitCanAttack,"player","target")==true and Call(UnitIsDeadOrGhost,"target")==false
end
function ns.ReadAPI.PrepTree()
    local active=configID()
    if active and C_Traits and C_Traits.ConfigHasStagedChanges and Call(C_Traits.ConfigHasStagedChanges,active)~=false then return end
    if active and C_Traits and C_Traits.GetGroupCurrencyInfo then
        local ids=ns.Consumables.talents[ns.active]
        local points=ids and ns.ReadAPI.TalentPoints(ids)
        if not points or not points.committed then return end
        local tree,max,total=nil,0,0
        for i,id in ipairs(ids) do
            local value=points[id]
            if not value then return end
            total=total+value
            if value>max then tree,max=i,value elseif value==max then tree=nil end
        end
        if total<=51 then return tree end
        return
    end
    local direct=Num(Call(C_SpecializationInfo and C_SpecializationInfo.GetSpecialization)) or Num(Call(GetSpecialization))
    if direct and direct%1==0 and direct>=1 and direct<=3 then return direct end
    local max,tree=0,nil
    for i=1,3 do
        local ok,first,_,third,_,fifth=pcall(GetTalentTabInfo,i)
        if not ok or not ns.Clean(first) then return end
        local value
        if type(first)=="number" then value=Num(ns.Clean(fifth)) else value=Num(ns.Clean(third)) end
        if not value or value<0 or value%1~=0 then return end
        if value>max then max,tree=value,i elseif value==max then tree=nil end
    end
    return tree
end
-- Only completed, active effects count; never infer a buff from stock.
function ns.ReadAPI.HasFlask(found)
    if not found then return end
    for _,id in pairs(ns.Consumables.flasks) do if found[id] then return true end end
    return false
end
local capped=false
function ns.ReadAPI.LevelUp(level)
    -- UnitLevel can lag behind the level-up event for one frame.
    local value=Num(ns.Clean(level))
    if value and value>=60 then capped=true end
end
function ns.ReadAPI.PrepBuffs()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and Call(C_Secrets.ShouldAurasBeSecret)~=false then return end
    local found={}
    local fedName=SpellAPI("GetSpellName",1248420)
    for j=1,80 do
        local a,ok=Call(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex,"player",j,"HELPFUL")
        if not ok then return end
        if a==nil then return found end
        local id=Field(a,"spellId")
        if not Num(id) or id<=0 or id%1~=0 then return end
        if not ns.Consumables.xp[id] and id~=19705 and id~=1283082 then
            local name,public=Field(a,"name")
            if not public or type(fedName)=="string" and fedName~="" and name==fedName then
                found.unclassifiedFood=true
            end
        end
        found[id]=true
    end
end

-- Only a complete negative scan may request a reminder. State is shared
-- by the raid checklist and the passive indicator; no target is needed.
function ns.ReadAPI.ExperienceFood(found)
    if capped then return "cap" end
    local level=Num(Call(UnitLevel,"player"))
    if not level or level<1 or level%1~=0 then return "unknown" end
    if level>=60 then return "cap" end
    if Call(UnitIsDeadOrGhost,"player")~=false or Call(UnitAffectingCombat,"player")~=false
        or Call(InCombatLockdown)~=false then return "inactive" end
    local inside,kind,ok=Pair(IsInInstance)
    if not ok or not ((inside==false and kind=="none") or
        (inside==true and (kind=="party" or kind=="raid" or kind=="scenario"))) then return "inactive" end
    found=found or ns.ReadAPI.PrepBuffs()
    if not found then return "unknown" end
    for id in pairs(ns.Consumables.xp) do if found[id] then return "present" end end
    if found.unclassifiedFood then return "unknown" end
    return "missing"
end

-- Missing gear and unreadable gear are distinct. Only a complete scan proves absence.
function ns.ReadAPI.PrepSlot(slot)
    if not GetInventoryItemID then return "unknown" end
    local ok,id=pcall(GetInventoryItemID,"player",slot)
    if not ok or (issecretvalue and issecretvalue(id)) then return "unknown" end
    if type(id)=="number" and id>0 then return id end
    if id==nil and GetInventoryItemTexture then
        local good,tex=pcall(GetInventoryItemTexture,"player",slot)
        if good and not (issecretvalue and issecretvalue(tex)) and tex==nil then return "empty" end
    end
    return "unknown"
end

-- Opt-in counters; no raw IDs or readings are persisted.
function ns.ReadAPI.Probe.sample(store,scene,id)
    local probe=ns.ReadAPI.Probe
    local Read,Field=probe.read,probe.field
    local function Count(zone,key,result) probe.count(store,zone,key,result) end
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
        local okPair,_,noMana=pcall(C_Spell and C_Spell.IsSpellUsable,id)
        Count(scene,"oom",not okPair and "secret" or (issecretvalue and issecretvalue(noMana)) and "secret" or type(noMana)=="boolean" and "ok" or "none")
        local cd,cdHow=Read(C_Spell and C_Spell.GetSpellCooldown,id)
        local flag,flagHow=Field(cd,"isActive")
        Count(scene,"cdActive",cdHow~="ok" and cdHow or flagHow=="ok" and (type(flag)=="boolean" and "ok" or "none") or flagHow)
        local range,rangeHow=Read(C_Spell and C_Spell.IsSpellInRange,id,"target")
        Count(scene,"range",rangeHow=="ok" and (type(range)=="boolean" and "ok" or "none") or rangeHow)
    end
end
