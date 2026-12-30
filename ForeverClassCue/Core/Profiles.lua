-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...

-- Each named record owns a neutral layout and per-class settings. Live state,
-- selection, logs and uncommitted edits never alias a stored profile.
local P={}
local L=ns.Layout
ns.Profiles=P
local names,store,adapter
local DEFAULT="默认"
local shared={}
for _,k in ipairs({"x","y","jointScale","cueSpacing","mainSize","burstSize","previewFontSize",
    "prepX","prepY","prepSize","swingX","swingY","swingWidth","swingHeight","swingFont"}) do shared[k]=true end
local function tab(t) return type(t)=="table" and t or {} end
local function clone(t,seen)
    seen=seen or {}
    if seen[t] then return {} end
    if type(t)=="table" then seen[t]=true end
    local copy={}
    for k,v in pairs(tab(t)) do copy[k]=type(v)=="table" and clone(v,seen) or v end
    return copy
end
local function validName(s)
    if type(s)~="string" then return end
    s=s:match("^%s*(.-)%s*$")
    if #s>0 and #s<=36 and not s:find("[|%c]") then return s end
end
-- Local layout metadata stays outside both the rebuilt layout and share strings.
function P.teamLayout(value)
    local profile=names and names[P.current]
    if not profile then return end
    if value then profile.teamTarget=clone(value) end
    return profile.teamTarget
end
function P.List()
    local list={}
    for k in pairs(names or {}) do if validName(k)==k then list[#list+1]=k end end
    table.sort(list)
    return list
end
function P.Blocked()
    return not P.current or ns.preview or ns.LayoutLockedByCombat()
end

-- Remember switch choices per profile even when the corresponding
-- feature is off. Inactive local preferences do not change shared strings.
local function remember(dst,src)
    if adapter.class=="HUNTER" then
        dst.priorMark=src.priorMark=="all" and "all" or "priority"
        dst.priorMana=(src.priorMana==1 or src.priorMana==2) and src.priorMana or 3
    elseif adapter.class=="SHAMAN" then
        dst.priorShield=(src.priorShield=="water" or src.priorShield=="lightning") and src.priorShield or "auto"
    end
end
-- Common prep geometry is account-profile data. A preparation-only
-- client never reconstructs combat rows or edits a class's spell options.
local function readPrep(d,layout)
    local values=tab(layout.values)
    local valid=layout.version==1 and layout.preset=="joint" and layout.anchor=="CENTER" and layout.prepAnchor=="TOPLEFT"
    local function range(k,lo,hi)
        local v=values[k]
        return valid and type(v)=="number" and v>=lo and v<=hi and v
    end
    local x,y=range("prepX",-4000,4000),range("prepY",-4000,4000)
    local size=range("prepSize",20,52)
    local old=layout.prepRevision==nil and x==130 and y==255
    d.prepSize=size and size%1==0 and size or L.prep.prepSize
    d.prepAuto=not x or not y or old or (layout.prepRevision==2 and layout.prepAuto==true)
    d.prepX,d.prepY=d.prepAuto and L.prep.prepX or x,d.prepAuto and L.prep.prepY or y
    if adapter.only then d.jointScale=range("jointScale",70,140) or 100 end
end
local function savePrep(layout,d)
    layout.values=tab(layout.values)
    for k in pairs(L.prep) do layout.values[k]=d[k] end
    layout.prepRevision,layout.prepAuto=2,d.prepAuto==true
end
local function snapshot(profile,d)
    local classes=tab(profile.classes)
    local c=tab(classes[adapter.class])
    if adapter.only then
        local display=ns.Visibility.encode(d)
        c.display=display
        classes[adapter.class]=c;profile.classes=classes
        local layout=tab(profile.layout)
        if layout.version~=1 then
            layout={version=1,preset="joint",anchor="CENTER",prepAnchor="TOPLEFT"}
        end
        savePrep(layout,d);profile.layout=layout
        return profile
    end
    local mode=d.joint and "jointLayout" or "freeLayout"
    local positions,common={},{}
    local prior=tab(profile.layout)
    if adapter.preserveExtras and prior.version==1 then common=clone(prior.values) end
    c.display=ns.Visibility.encode(d)
    c.watch=ns.Watch.valid(d.watch,adapter.class) and d.watch or nil
    remember(c,d)
    if adapter.class=="HUNTER" then c.fillOptIn=nil;c.explicitFill=nil end
    c.watchLegacy=d.watchLegacy==true
    c.values={}
    for _,k in ipairs(adapter.keys) do
        if d.joint and shared[k] then common[k]=d[k]
        elseif adapter.position[k] then positions[k]=d[k]
        else c.values[k]=d[k] end
    end
    if d.joint then
        local modules,icons=L.Encode(d.modules)
        c.iconLayout=icons
        profile.layout={modules=modules,version=1,preset="joint",anchor="CENTER",prepAnchor="TOPLEFT",
            prepRevision=2,prepAuto=d.prepAuto==true,values=common}
        if adapter.preparation then savePrep(profile.layout,d)
        elseif adapter.preserveExtras and prior.version==1 then
            profile.layout.prepRevision=prior.prepRevision
            profile.layout.prepAuto=prior.prepAuto
        end
    end
    c[mode]=positions
    classes[adapter.class]=c
    profile.classes=classes
    return profile
end

local function restore(profile,override)
    local c=tab(tab(profile.classes)[adapter.class])
    if adapter.only then
        local d={cueEnabled=true,locked=true,joint=true,display=ns.Visibility.decode(c.display)}
        readPrep(d,tab(profile.layout))
        return d
    end
    local values=tab(c.values)
    local joint=override
    if joint==nil then joint=values.joint~=false end
    local layout=tab(profile.layout)
    local common=layout.version==1 and layout.anchor=="CENTER" and layout.prepAnchor=="TOPLEFT"
        and layout.preset=="joint" and tab(layout.values) or {}
    local positions=tab(joint and c.jointLayout or (not joint and c.freeLayout))
    local d=adapter.fresh(joint)
    for _,k in ipairs(adapter.keys) do
        local from=values
        if joint and shared[k] then from=common
        elseif adapter.position[k] then from=positions end
        if adapter.valid(k,from[k]) then d[k]=from[k] end
    end
    -- Only an unversioned 1.0.0 pair can represent the old default.
    -- Imports pass through snapshot first, with explicit absolute insets.
    local auto=false
    if joint and not adapter.preserveExtras then
        local hasX,hasY=adapter.valid("prepX",common.prepX),adapter.valid("prepY",common.prepY)
        local original=layout.prepRevision==nil and common.prepX==130 and common.prepY==255
        auto=original or (not hasX and not hasY) or (layout.prepRevision==2 and layout.prepAuto==true)
        if original then
            local defaults=adapter.fresh(true)
            d.prepX,d.prepY=defaults.prepX,defaults.prepY
        end
    end
    d.joint=joint
    local result=adapter.normalize(d)
    result.prepAuto=auto
    if adapter.preparation then readPrep(result,layout) end
    local jointModules=L.Load(layout.modules,c.iconLayout)
    if joint then result.modules=jointModules end
    remember(result,c)
    result.display=ns.Visibility.decode(c.display)
    if ns.Watch.valid(c.watch,adapter.class) then result.watch=c.watch end
    result.watchLegacy=c.watchLegacy==true or (c.watchLegacy==nil and L.Custom(jointModules))
    return result
end

function P.Load(schema)
    adapter=schema
    local account=tab(ForeverClassCueAccount)
    if account.version~=1 then account={version=1} end
    names=tab(account.profiles)
    if type(names[DEFAULT])~="table" then names[DEFAULT]={} end
    account.profiles=names
    ForeverClassCueAccount=account
    store=tab(ForeverClassCueCharacter)
    ForeverClassCueCharacter=store
    local chosen=validName(store.selected)
    P.current=type(names[chosen])=="table" and chosen or DEFAULT
    store.selected=P.current
    local profile=names[P.current]
    local d=restore(profile)
    d.probe=store.probe==true
    return d
end

function P.Save()
    if not P.current or not ns.started or not ns.db or ns.preview then return false end
    snapshot(names[P.current],ns.db)
    if not adapter.preserveExtras then store.probe=ns.db.probe==true end
    return true
end

function P.Layout(joint)
    if P.Blocked() or not P.Save() then return false end
    local d=restore(names[P.current],joint)
    for k in pairs(adapter.position) do ns.db[k]=d[k] end
    ns.db.prepAuto=d.prepAuto
    ns.db.modules=d.modules
    ns.db.joint=joint
    return true
end

-- Keep effective choices per character, named profile and confirmed talent slot.
-- A compact string is immutable, so neither a preview nor a copy can alias it.
local function overrides(name)
    return tab(tab(store.manaSlots)[name])
end
function P.displayValue(slot,value)
    if not P.current or not slot then return end
    local slots=overrides(P.current)
    if value~=nil then
        store.manaSlots=tab(store.manaSlots)
        store.manaSlots[P.current]=slots
        slots[slot]=value
    end
    return slots[slot]
end
local function activate(name,record,source,imported)
    if ns.TeamDebuffs and ns.TeamDebuffs.edit then ns.TeamDebuffs.finish(false) end
    if source or imported then
        store.manaSlots=tab(store.manaSlots)
        store.manaSlots[name]=source and clone(overrides(source)) or nil
        if record.importCode then
            store.manaSlots[name]={[ns.ManaDisplay.key]=record.importCode}
            record.importCode=nil
        end
    end
    local d=restore(record)
    d.probe=ns.db.probe
    names[name]=record
    store.selected=name
    P.current=name
    if adapter.only then ns.db=d;ns.ApplyUI() else adapter.apply(d) end
    if ns.ManaDisplay.ready then ns.ManaDisplay.reload() end
    if ns.TeamDebuffs then ns.TeamDebuffs.refresh() end
    return true,"当前方案  "..name
end
local function create(name,record,source)
    name=validName(name)
    if not name then return false,"请输入名称，最多 36 字节，不能含竖线或控制字符。" end
    if names[name]~=nil then return false,"名称已存在，请换一个名称。" end
    if #P.List()>=64 then return false,"已达 64 个方案上限。" end
    return activate(name,record,source,true)
end
function P.Change(action,source,name)
    if P.Blocked() or not P.Save() then return false,"请先脱战并结束定位或预览。" end
    if action=="new" then return create(name,{}) end
    if type(names[source])~="table" then return false,"请选择来源方案。" end
    if action=="switch" then return activate(source,names[source]) end
    if action=="copy" then return create(name,clone(names[source]),source) end
    if action=="replace" and source~=P.current then
        local record=clone(names[P.current])
        local src=names[source]
        record.classes[adapter.class]=clone(tab(src.classes)[adapter.class])
        record.layout=clone(src.layout)
        record.teamTarget=clone(src.teamTarget)
        return activate(P.current,record,source)
    end
    return false,"请选择其他方案。"
end

-- Versioned, bounded flat values. No script, expression or serialized table.
local function literal(v)
    if type(v)=="boolean" then return v and "1" or "0" end
    if type(v)=="number" then return string.format("%.17g",v) end
    return v
end
local function fields(keys)
    local out,changed={},false
    for _,key in ipairs(keys) do
        local v=ns.db[key]
        if not adapter.valid(key,v) then return nil,key end
        out[#out+1]=key.."="..literal(v)
        if v~=ns.defaults[key] then changed=true end
    end
    return table.concat(out,":"),changed
end
function P.Export()
    if P.Blocked() then return nil end
    local m=ns.ManaDisplay
    local code=m.ready and m.export()
    if adapter.only then
        if not m.ready then return end
        return "FCC8~"..(code or "-").."~PREP:"..adapter.class
    end
    local body,err=fields(adapter.base or adapter.keys)
    if not body then return nil,err end
    local base="FCC1:"..adapter.class..":"..body..":END"
    if ns.db.joint and L.Custom(ns.db.modules) then
        local common,icons=L.Encode(ns.db.modules)
        base=table.concat({"FCC2",base,common,icons,not adapter.preparation and ns.db.prepAuto and "1" or "0"},"~")
    end
    if adapter.extension then
        local extra,changed=fields(adapter.extension)
        if not extra then return nil,changed end
        if changed then base="FCC3~"..extra.."~"..base end
    end
    local watch=ns.Watch.export(ns.db)
    if watch then base="FCC4~"..watch.."~"..base end
    local display=ns.Visibility.encode(ns.db)
    if display then base="FCC5~"..display.."~"..base end
    if adapter.preparation and (not ns.db.prepAuto or ns.db.prepSize~=L.prep.prepSize) then
        local extra=fields({"prepX","prepY","prepSize"})
        if not extra then return end
        base=table.concat({"FCC6",ns.db.prepAuto and "1" or "0",extra,base},"~")
    end
    if ns.defaults.supplyMode and ns.db.supplyMode~="off" then
        base="FCC7~"..ns.db.supplyMode.."~"..base
    end
    if adapter.class=="HUNTER" and ns.db.allFights then base="FCC7~1~"..base end
    if code then base="FCC8~"..code.."~"..base end
    if #base<=8192 then return base end
end
local function readFields(body,keys,data)
    local i=0
    for item in (body..":"):gmatch("([^:]*):") do
        i=i+1
        local k,v=item:match("^([%a%d]+)=([%w+%.%-]+)$")
        if not k or k~=keys[i] or #v>32 then return false end
        local default=ns.defaults[k]
        if type(default)=="boolean" then
            if v~="0" and v~="1" then return false end
            v=v=="1"
        elseif type(default)=="number" then
            local number=tonumber(v)
            if not number or literal(number)~=v then return false end
            v=number
        end
        if not adapter.valid(k,v) then return false end
        data[k]=v
    end
    return i==#keys
end
-- Import-only compatibility. Reject partial, reordered and noncanonical fields.
local function oldHunterExtension(text)
    local mode,a,b,x,m=text:match("^fillMode=(%a+):fillArcane=(%d+):fillAimed=(%d+):fillExtra=(%d+):fillMana=(%d+)$")
    if mode~="off" and mode~="safe" and mode~="smart" then return false end
    local function valid(raw,lo,hi)
        local v=#raw<=5 and tonumber(raw)
        return v and v>=lo and v<=hi and literal(v)==raw
    end
    return valid(a,1,40) and valid(b,1,40) and valid(x,0,20) and valid(m,0,10000)
end
local function parse(text)
    if type(text)~="string" or #text>8192 then return end
    text=text:match("^%s*(.-)%s*$")
    local code
    if adapter.only and text:sub(1,5)~="FCC8~" then return end
    if text:sub(1,5)=="FCC8~" then
        local m=ns.ManaDisplay
        code,text=text:match("^FCC8~([^~]+)~(.+)$")
        if not text or not m.ready then return end
        if code=="-" and adapter.only then code=nil
        elseif not m.decode(code) or m.encode(m.decode(code))~=code or code==m.encode(m.defaults()) then return end
    end
    if adapter.only then
        if text=="PREP:"..adapter.class and ns.ManaDisplay.ready then return {manaCode=code} end
        return
    end
    local data={}
    if ns.defaults.supplyMode then
        data.supplyMode="off"
        if text:sub(1,5)=="FCC7~" then
            local mode,inner=text:match("^FCC7~(%a+)~(.+)$")
            if not inner or mode=="off" or not adapter.valid("supplyMode",mode) then return end
            data.supplyMode,text=mode,inner
        end
    elseif adapter.class=="HUNTER" then
        data.allFights=text:sub(1,7)=="FCC7~1~"
        if data.allFights then text=text:sub(8) end
    end
    local geometry,auto
    if text:sub(1,5)=="FCC6~" then
        local flag,extra,inner=text:match("^FCC6~([01])~([^~]+)~(.+)$")
        geometry={}
        if not adapter.preparation or not inner or not readFields(extra,{"prepX","prepY","prepSize"},geometry) then return end
        auto=flag=="1"
        if auto and (geometry.prepX~=L.prep.prepX or geometry.prepY~=L.prep.prepY) then return end
        text=inner
    end
    local display
    if text:sub(1,5)=="FCC5~" then
        local values,inner=text:match("^FCC5~([^~]+)~(.+)$")
        display=ns.Visibility.decode(values)
        if not display then return end
        text=inner
    end
    local watch
    if text:sub(1,5)=="FCC4~" then
        watch,text=text:match("^FCC4~([^~]+)~(.+)$")
        if not text or not ns.Watch.valid(watch,adapter.class) then return end
    end
    if text:sub(1,5)=="FCC3~" then
        local extra,inner=text:match("^FCC3~([^~]+)~(.+)$")
        if not inner then return end
        if adapter.class=="HUNTER" then
            if not oldHunterExtension(extra) then return end
        else
            if not adapter.extension then return end
            local keys=adapter.extension
            -- 1.4.0 mage exports predate both supply preferences. Only accept
            -- the exact legacy sequence, never a partially truncated new one.
            if adapter.class=="MAGE" and not extra:find("allFights=",1,true) then
                keys={}
                for _,key in ipairs(adapter.extension) do
                    if key=="allFights" or key=="preferRune" then data[key]=ns.defaults[key]
                    else keys[#keys+1]=key end
                end
            end
            if not readFields(extra,keys,data) then return end
        end
        text=inner
    else
        for _,key in ipairs(adapter.extension or {}) do data[key]=ns.defaults[key] end
    end
    local modules,prep
    if text:sub(1,5)=="FCC2~" then
        local base,common,icons,auto=text:match("^FCC2~([^~]+)~([^~]+)~([^~]+)~([01])$")
        if not base then return end
        modules=L.Decode(common,icons)
        if not modules then return end
        prep=auto=="1"
        text=base
    end
    local prefix="FCC1:"..adapter.class..":"
    if text:sub(1,#prefix)~=prefix or text:sub(-4)~=":END" then return end
    if not readFields(text:sub(#prefix+1,-5),adapter.base or adapter.keys,data) then return end
    local d=adapter.normalize(data)
    for _,k in ipairs(adapter.keys) do if data[k]~=d[k] then return end end
    if modules then
        if not d.joint then return end
        d.modules=modules;d.prepAuto=prep
    end
    if adapter.preparation then
        d.prepAuto=not geometry or auto
        for name,value in pairs(geometry or L.prep) do d[name]=value end
    end
    d.display=display
    d.watch=watch
    if display then
        local cfg=ns.Watch.read(d)
        for _,key in ipairs({"item1","item2"}) do
            if display[key.."Look"] and cfg[key].id==0 then return end
        end
    end
    d.manaCode=code
    d.watchLegacy=not watch and L.Custom(d.modules)
    return d
end
function P.Inspect(text)
    if P.Blocked() then return false,"请先脱战并结束定位或预览。" end
    local d=parse(text)
    if not d then return false,"字符串不完整、版本或职业不符，或包含无效设置。" end
    if adapter.only then return true,"当前职业资源监控设置" end
    return true,adapter.describe(d)
end
function P.Import(name,text)
    if P.Blocked() then return false,"请先脱战并结束定位或预览。" end
    local d=parse(text)
    if not d then return false,"导入失败，原方案未改动。" end
    if not P.Save() then return false,"尚未完成初始化。" end
    local record=adapter.only and clone(names[P.current]) or snapshot({},d)
    if d.manaCode then
        ns.ManaDisplay.refreshRole()
        if not ns.ManaDisplay.key then return false,"请确认天赋后再导入。" end
        record.importCode=d.manaCode
    end
    return create(name,record)
end
