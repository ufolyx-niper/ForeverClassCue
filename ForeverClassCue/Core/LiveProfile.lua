-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local P,L=n.Profiles,n.Layout
local labels={MAGE="法师",SHAMAN="萨满",DRUID="德鲁伊",PALADIN="圣骑士"}
local slotNames={
    MAGE={"奥冲"},
    SHAMAN={"烈焰","打断","护盾","漩涡","法力","爆发","法潮"},
    DRUID={"维持","条件","形态","资源","连击点","激活","树皮","复生","职责"},
    PALADIN={"目标","条件","圣印","法力","回响","爆发","防护","辅助","职责"}}
local cellOrder={"left","right","top1","top2","top3","bottom1","bottom2","bottom3","bottom4"}
function n.InstallLiveProfile(a)
    local class=n.active
    local schema={className=assert(labels[class]),sides={"left","right"},names={},
        rows={{label="状态与资源",keys={"top1","top2","top3"}},
            {label="爆发与辅助",keys={"bottom1","bottom2","bottom3","bottom4"}},
            {label="持续时间",keys={},bar=true,empty=true}},extras={}}
    for i,k in ipairs(cellOrder) do
        local example=a.preview and a.preview[k]
        schema.names[k]=(a.slotNames and a.slotNames[k]) or (example and example.label) or slotNames[class][i] or "辅助 "..i
    end
    if class=="SHAMAN" then schema.rows[2].keys={"bottom1","bottom2"} end
    if class=="MAGE" then
        schema.sides={"left"}
        schema.rows[2].keys={}
        schema.rows[2].empty=true
    end
    n.layoutSchema=schema
    local def={joint=true,locked=true,cueEnabled=true,cueLabels=true,combatOnly=false,
        x=118,y=44,mainSize=46,stingSize=34,topSize=28,burstSize=L.burstSize,jointScale=100,cueSpacing=6}
    local bounds={x={-4000,4000},y={-4000,4000},mainSize={24,160},stingSize={16,128},topSize={16,72},
        burstSize={12,96},jointScale={70,140},cueSpacing={4,12}}
    local values,keys={},{}
    for _,o in ipairs(a.options) do
        assert(o.key:match("^[a-zA-Z][a-zA-Z0-9]*$") and def[o.key]==nil and o.key~="probe")
        def[o.key]=o.default
        if o.choices then
            values[o.key]={}
            for _,v in ipairs(o.choices) do values[o.key][v[1]]=v[2] end
        elseif type(o.default)=="number" then bounds[o.key]={o.min,o.max} end
    end
    for key,value in pairs(a.retiredDefaults or {}) do def[key]=value end
    local parallel=a.capabilities and a.capabilities.parallel
    if parallel then
        schema.sides[2]=parallel.key
        schema.names[parallel.key]=a.slotNames[parallel.key]
    end
    -- Optional class-private fields use the existing extension envelope.
    -- Never append them to the positional FCC1 fields or to shared hunter geometry.
    local attack,base,extension={}
    if a.capabilities and a.capabilities.mainHand then
        schema.extras[1]={label="主手平砍",frame="attackRoot",x="attackX",y="attackY",width="attackWidth",height="attackHeight"}
        base={}
        for key in pairs(def) do base[#base+1]=key end
        table.sort(base)
        extension={"attackBar","attackCombat","attackText","attackX","attackY","attackWidth","attackHeight","attackFont"}
        def.attackBar,def.attackCombat,def.attackText=true,true,true
        def.attackX,def.attackY,def.attackWidth,def.attackHeight,def.attackFont=2,-60,154,6,11
        bounds.attackX,bounds.attackY={-4000,4000},{-4000,4000}
        bounds.attackWidth,bounds.attackHeight,bounds.attackFont={80,400},{3,40},{8,24}
        for _,key in ipairs(extension) do attack[key]=true end
    end
    if class=="DRUID" or class=="PALADIN" then
        if not base then
            base={}
            for k in pairs(def) do base[#base+1]=k end
            table.sort(base)
        end
        def.supplyMode="off"
        values.supplyMode={off=true,raid=true,all=true,raidRune=true,allRune=true}
    end
    for key in pairs(def) do keys[#keys+1]=key end
    table.sort(keys)
    local extra={}
    for _,o in ipairs(a.options) do if o.extra then extra[o.key]=true end end
    if next(extra) then
        assert(not extension)
        base,extension={},{}
        for _,k in ipairs(keys) do
            local list=extra[k] and extension or base
            list[#list+1]=k
        end
    end
    -- Keep all previous FCC1/FCC3 field lists unchanged.
    schema.extras[#schema.extras+1]={label="准备栏",frame="prepPreview",x="prepX",y="prepY",size="prepSize",auto=true}
    for key,val in pairs(L.prep) do def[key]=val end
    bounds.prepX,bounds.prepY,bounds.prepSize={-4000,4000},{-4000,4000},{20,52}
    n.defaults=def
    n.liveOptionBounds=bounds
    local function valid(k,v)
        if def[k]==nil or type(def[k])~=type(v) then return false end
        if k=="joint" or k=="locked" then return v==true end
        if values[k] then return values[k][v]~=nil end
        if bounds[k] then
            local b=bounds[k]
            return v>=b[1] and v<=b[2] and (k=="x" or k=="y" or k=="prepX" or k=="prepY" or k=="attackX" or k=="attackY" or v%1==0)
        end
        return type(v)=="boolean"
    end
    for _,k in ipairs(keys) do assert(valid(k,def[k]),k) end
    local function normalized(input)
        local d={}
        for _,k in ipairs(keys) do
            if valid(k,input[k]) then d[k]=input[k] else d[k]=def[k] end
        end
        for key,val in pairs(L.prep) do d[key]=val end
        d.prepAuto=true
        d.modules=L.New(schema)
        return d
    end
    function n.DefaultProfile() return normalized(def) end
    local function apply(d)
        n.db=d
        n.LiveInvalidate()
        n.ApplyUI();n.RefreshOptions()
    end
    local function describe(d)
        return schema.className.." · 主图标 "..d.mainSize.." · "..(d.cueEnabled and "提示开启" or "提示关闭")
    end
    n.db=P.Load({class=class,keys=keys,base=base,extension=extension,position={},valid=valid,normalize=normalized,fresh=n.DefaultProfile,
        describe=describe,apply=apply,preserveExtras=true,preparation=true})
    function n.SetOption(key,v)
        if n.LayoutLockedByCombat() or not valid(key,v) then return false end
        if L.prep[key] then
            n.db[key]=v
            if key~="prepSize" then n.db.prepAuto=false end
            if not n.preview then P.Save() end
            n.ApplyUI();n.RefreshOptions()
            return true
        end
        if attack[key] then
            if n.preview and key~="attackWidth" and key~="attackHeight" then return false end
            n.db[key]=v
            if not n.preview then P.Save() end
            if n.attackBar then n.attackBar.layout() end
            n.RefreshEditControls();n.RefreshOptions()
            return true
        end
        n.db[key]=v
        if not n.preview then n.LiveInvalidate();P.Save() end
        n.ApplyUI();n.RefreshOptions()
        return true
    end
    -- Both the preview toolbar and the options page reset the same geometry.
    -- Preview owns its transaction; only the options page commits immediately.
    function n.ResetLiveGeometry()
        local defaults=n.DefaultProfile()
        for key in pairs(bounds) do
            if attack[key] or key=="x" or key=="y" or key=="jointScale" or key=="cueSpacing"
                or key=="mainSize" or key=="stingSize" or key=="burstSize" or key=="topSize" then
                n.db[key]=defaults[key]
            end
        end
        for k,v in pairs(L.prep) do n.db[k]=v end
        n.db.prepAuto=true
        n.db.modules=defaults.modules
        n.Watch.resetPlacement(n.db)
    end
    function n.ResetLive(layoutOnly)
        if P.Blocked() then return end
        if layoutOnly then n.ResetLiveGeometry() else n.db=n.DefaultProfile() end
        n.ManaDisplay.resetSettings(layoutOnly)
        if n.TeamDebuffs then n.TeamDebuffs.reset(not layoutOnly) end
        apply(n.db);P.Save()
    end
end
