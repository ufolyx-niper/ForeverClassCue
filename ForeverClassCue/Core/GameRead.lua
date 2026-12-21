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
            local data=Call(api.GetNodeInfo,id,node)
            local rank=Num(Field(data,"activeRank"))
            local entry=Num(Field(Field(data,"activeEntry"),"entryID"))
            if entry and rank and rank>0 and rank%1==0 and Field(data,"ID")==node then
                local def=Num(Field(Call(api.GetEntryInfo,id,entry),"definitionID"))
                local key=def and Num(Field(Call(api.GetDefinitionInfo,def),"spellID"))
                if key and wanted[key] then
                    if ranks[key] or rank>wanted[key] then return end
                    ranks[key]=rank
                end
            end
        end
    end
    local active,slot=configID()
    if id==active and page==slot and Call(api.ConfigHasStagedChanges,id)==false then return ranks end
end
