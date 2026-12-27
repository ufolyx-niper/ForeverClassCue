-- SPDX-License-Identifier: GPL-2.0-only
-- Stable monitor identities. Placement and visual emphasis never choose a spell.
local _,n=...
local W={caps={3,6,2,2},groups={"上方","爆发","左侧","右侧"}}
n.Watch=W
local L=n.Layout

-- Submission only. Success says nothing about visibility or spell readiness.
function W.duration(frame,object)
    if not object or not frame.SetCooldownFromDurationObject then return false end
    local ok=pcall(frame.SetCooldownFromDurationObject,frame,object)
    return ok
end

-- Keep timer, sweep and count independent. The caller owns failure handling.
function W.bindAura(button,method,widget,...)
    local ok=pcall(method,button,widget,...)
    return ok
end

-- A monitor never issues an action. The class declares spell IDs, minimum
-- stacks and explicit requests for native, unobservable presentation.
function W.indicator(rule,effect,id,native)
    if not id then return end
    if effect then
        if rule.preset=="resource" then
            return {id=rule.aura,kind="present",stacks=effect.count,seconds=effect.left}
        end
        local high=not rule.threshold or effect.count and effect.count>=rule.threshold or false
        return {id=id,kind="present",boost=high,stacks=effect.count,seconds=effect.left,
            label=not effect.count and rule.short or nil}
    end
    if native and rule.filter and not rule.threshold then
        return {id=id,kind="present",nativeProc=true,boost=true,label=rule.short}
    end
end
function W.indicators(out,x,monitors,book)
    x.proc="base"
    for _,m in ipairs(monitors) do
        local key=m.effect
        out[m.key]=W.indicator(m,x.effects[key],book[m.spell],x.native and x.native[key])
        local slot=out[m.key]
        if slot and slot.boost and not slot.nativeProc then x.proc=x.proc=="base" and key or "multiple" end
    end
end
local defs={
 DRUID={{"top1","形态",1},{"top2","资源",1},{"top3","连击点",1},{"left","撕扯 / 月火 / 割伤",3},
    {"rake","扫击 / 虫群",3},{"right","撕扯提示 / 急救",4},{"bottom1","激活",2},{"bottom2","树皮术",2},{"bottom3","复生",2},{"bottom4","职业技能",2}},
 SHAMAN={{"top1","护盾",1,"shield"},{"top2","漩涡武器",1,"stacks"},{"top3","回蓝",1},{"left","烈焰震击",3},
    {"right","震击提示",4,"interrupt"},{"bottom1","爆发",2,"burst"},{"bottom2","法力之潮",2}},
}
local byKey,placements={},{}
local function index(cl,rows)
    rows[#rows+1]={"item1","饰品一",2}
    rows[#rows+1]={"item2","饰品二",2}
    -- Additional rows follow the complete legacy wire sequence.
    local first=#rows-2
    while first>0 and rows[first].append do first=first-1 end
    if first<#rows-2 then
        table.insert(rows,first+1,table.remove(rows,#rows-1))
        table.insert(rows,first+2,table.remove(rows))
    end
    byKey[cl]={}
    for i,spec in ipairs(rows) do
        assert(not byKey[cl][spec[1]],"duplicate monitor")
        byKey[cl][spec[1]]=spec
        spec.index=i
    end
end
for cl,rows in pairs(defs) do index(cl,rows) end

-- Compile active-class declarations to the existing ordered FCC4 schema.
-- Display changes never change a source or assign it a different wire key.
function W.register(class,entries,defaults)
    assert(not defs[class] and #entries>0,"duplicate or empty class")
    local rows,seen={}, {item1=true,item2=true,main=true}
    for i,entry in ipairs(entries) do
        local key=entry.key
        assert(type(key)=="string" and key:match("^[a-z][%w]*$") and not seen[key],"duplicate or invalid monitor")
        assert(entry.label and W.caps[entry.group] and entry.summary and entry.emphasis,"incomplete monitor")
        seen[key]=true
        rows[i]={key,entry.label,entry.group,entry.option,entry.glow,source=entry.source,append=entry.append}
    end
    for _,entry in ipairs(entries) do n.Visibility.register(class,entry.key,entry) end
    index(class,rows)
    defs[class]=rows
    placements[class]=defaults
end
function W.list() return defs[n.active] end
function W.spec(key) return byKey[n.active] and byKey[n.active][key] end
local function item(key) return key=="item1" or key=="item2" end
W.item=item
local function decode(str,cl)
    if type(str)~="string" or #str>1024 then return end
    local cfg={axis={1,1},gap={4,4},mode=0}
    if str=="" then return cfg end
    local mode,l,r,g,h,tail=str:match("^1(%d)([01])([01])(%d+),(%d+);(.*)$")
    if not mode or tonumber(mode)>2 or #g>2 or #h>2 or tonumber(g)>16 or tonumber(h)>16 then return end
    cfg.mode=tonumber(mode);cfg.axis={tonumber(l),tonumber(r)};cfg.gap={tonumber(g),tonumber(h)}
    local used={}
    local retired
    while tail~="" do
        local key,group,rank,size,hi,show,id,more=tail:match("^(%w+),([1-4]),(%d+),(%d+),([0-2]),([01]),(%d+);(.*)$")
        local old=cl=="PALADIN" and key=="right"
        if old then
            if retired then return end
            retired=true
        end
        if not key or not (old or byKey[cl][key]) or cfg[key] or #rank>2 or #size>2 or #id>8 then return end
        group,rank,size,id=tonumber(group),tonumber(rank),tonumber(size),tonumber(id)
        if rank<1 or rank>32 or size>72 or size>0 and size<16 or id~=0 and not item(key) or
            used[group*100+rank] or (id>0 and used["i"..id]) then return end
        used[group*100+rank]=true;if id>0 then used["i"..id]=true end
        cfg[key]={group=group,rank=rank,size=size,hi=tonumber(hi),show=show=="1",id=id}
        tail=more
    end
    if retired then
        -- Discard only the retired task, never transfer its display policy.
        if cfg.judge then return end
        local prev=cfg.right
        if prev.show then
            local visible=0
            for k,v in pairs(cfg) do
                if type(v)=="table" and v.group==prev.group and v.show then visible=visible+1 end
            end
            if visible>W.caps[prev.group] then return end
        end
        used[prev.group*100+prev.rank]=nil
        cfg.right=nil
        local rank=32
        while used[400+rank] do rank=rank-1 end
        local full=0
        for k,v in pairs(cfg) do
            if byKey[cl][k] and v.group==4 and v.show then full=full+1 end
        end
        cfg.judge={group=4,rank=rank,size=0,hi=0,show=full<W.caps[4],id=0}
    end
    local counts={0,0,0,0}
    local legacy=cl=="MAGE" and not cfg.right and not cfg.bottom1
    for _,spec in ipairs(defs[cl]) do
        local k=spec[1];local v=cfg[k]
        if legacy and spec.append then
            local g=spec[3]
            local rank=32
            while used[g*100+rank] do rank=rank-1 end
            -- Do not shrink or displace an existing side monitor.
            local show=counts[g]<(g==4 and 1 or W.caps[g])
            v={group=g,rank=rank,size=0,hi=0,show=show,id=0}
            cfg[k]=v
        end
        if not v then return end
        if (item(k) and v.show and v.id==0) or
            (not v.show and (spec[4] or k=="mana")) then return end
        if v.show and (not item(k) or v.id>0) then counts[v.group]=counts[v.group]+1 end
    end
    for j=1,4 do if counts[j]>W.caps[j] then return end end
    return cfg
end
function W.valid(str,cl) return str==nil or str=="" or byKey[cl] and decode(str,cl)~=nil end
local function encode(cfg)
    local rows={"1"..cfg.mode..cfg.axis[1]..cfg.axis[2]..cfg.gap[1]..","..cfg.gap[2]..";"}
    for _,d in ipairs(W.list()) do
        local k=d[1];local v=cfg[k]
        rows[#rows+1]=table.concat({k,v.group,v.rank,v.size,v.hi,v.show and 1 or 0,v.id},",")..";"
    end
    return table.concat(rows)
end
function W.defaults(d)
    local cfg=decode("",n.active)
    local m=d.modules or L.New(n.layoutSchema)
    local known=W.aspectKnown and not d.watchLegacy
    for _,spec in ipairs(W.list()) do
        local k,group=spec[1],spec[3]
        if group>=3 and m.flip then group=7-group end
        local show=not item(k) and (k~="aspect" or known==true)
        cfg[k]={group=group,rank=spec.index+12,size=0,hi=0,show=show,id=0}
    end
    for i=1,2 do
        local spec=n.layoutSchema.rows[i]
        for j=1,#m[i].order do
            local k=spec.keys[tonumber(m[i].order:sub(j,j))]
            if cfg[k] then cfg[k].rank=j+1 end
        end
    end
    local place=placements[n.active]
    if place then place(cfg,known) end
    return cfg
end
function W.read(d)
    d=d or n.db
    if d.watch and d.watch~="" then
        local cfg=decode(d.watch,n.active)
        if cfg then return cfg end
    end
    return W.defaults(d)
end
function W.sorted(cfg,group)
    local list={}
    for _,def in ipairs(W.list()) do
        local k=def[1]
        if cfg[k].group==group then list[#list+1]=k end
    end
    table.sort(list,function(i,j)return cfg[i].rank<cfg[j].rank end)
    return list
end
function W.enabled(k,d,cfg)
    local spec=W.spec(k)
    if not spec then return true end
    local v=(cfg or W.read(d))[k]
    if not v.show or item(k) and v.id==0 then return false end
    if k=="mana" then return d.manaPotion or d.manaRune end
    if spec[4] then return d[spec[4]]~=false and d[spec[4]]~="off" end
    return true
end
-- When an action shares a monitor with passive information, hiding the
-- monitor must not suppress the sole authorized next press.
function W.keepAction(view,context)
    if view.main or n.active~="DRUID" then return end
    for _,k in ipairs({"left","right","rake","bottom1"}) do
        local item=view[k]
        if item and item.kind=="action" and (not W.enabled(k,n.db,W.current)
            or context and not n.Visibility.open(n.db,k,context)) then
            view.main=item;view[k]=nil
            return
        end
    end
end
function W.highlight(k,base)
    local v=W.current and W.current[k]
    if not v or v.hi==0 then return base==true end
    return v.hi==1
end
function W.export(d)
    if d.watch and d.watch~="" then return d.watch end
    -- With custom modules a legacy FCC2 import protects the old layout.
    -- Disambiguate a new user's automatic aspect without changing old codes.
    if n.active=="HUNTER" and d.joint and W.aspectKnown and not d.watchLegacy and L.Custom(d.modules) then
        return encode(W.defaults(d))
    end
end
local function originalSize(k)
    for _,row in ipairs(n.db.modules or {}) do
        if row.sizes[k]~=nil then return row.sizes end
    end
end
function W.hasSize(k,cfg)
    local sizes=originalSize(k)
    return cfg[k].size>0 or sizes and sizes[k]>0
end
function W.store(cfg,reset)
    if n.LayoutLockedByCombat() then return false,"请先脱战" end
    local value=encode(cfg)
    if not decode(value,n.active) then return false,"该栏已满，先移出一个图标" end
    if reset then
        local sizes=originalSize(reset)
        if sizes then sizes[reset]=0 end
    end
    do
        local old=W.read()
        for _,key in ipairs({"item1","item2"}) do
            if cfg[key].id~=old[key].id then
                n.Visibility.assign(n.db,key.."Look",cfg[key].id>0 and "ready" or "timer")
            end
        end
    end
    n.db.watch=value
    if not n.preview then n.Profiles.Save() end
    n.ApplyUI()
    if n.RefreshOptions then n.RefreshOptions() end
    return true
end
local function insert(cfg,k,group,at)
    local v=cfg[k]
    local keys=W.sorted(cfg,group)
    local order={}
    for _,name in ipairs(keys) do if name~=k then
        if name==at then order[#order+1]=k end
        order[#order+1]=name
    end end
    if not at then order[#order+1]=k end
    v.group=group
    for i,name in ipairs(order) do cfg[name].rank=i end
end
function W.move(k,group,at)
    local cfg=W.read()
    if not cfg[k] or not W.caps[group] or (at and (not cfg[at] or cfg[at].group~=group)) then return false end
    if at==k then return true end
    insert(cfg,k,group,at)
    return W.store(cfg)
end
function W.shift(k,dir)
    local cfg=W.read()
    local list={}
    for _,other in ipairs(W.sorted(cfg,cfg[k].group)) do
        if k==other or cfg[other].show then list[#list+1]=other end
    end
    for i,key in ipairs(list) do
        if k==key and list[i+dir] then
            local b=cfg[list[i+dir]]
            cfg[k].rank,b.rank=b.rank,cfg[k].rank
            return W.store(cfg)
        end
    end
    return false,"已在该栏边缘"
end
function W.swap(k,other)
    if k==other then return true end
    local cfg=W.read()
    local a,b=cfg[k],cfg[other]
    if not a or not b then return false end
    a.rank,b.rank=b.rank,a.rank
    a.group,b.group=b.group,a.group
    return W.store(cfg)
end
function W.change(k,field,value)
    if n.preview and
        (field=="show" or field=="hi" or field=="id" or k=="aspectMode") then
        return false,"先保存或取消布局，再改提醒"
    end
    local cfg=W.read()
    if k=="aspectMode" then cfg.mode=value
    elseif k=="axis" or k=="gap" then cfg[k][field]=value
    elseif cfg[k] then
        if field=="size" and cfg[k].group==2 then return false,L.burstNote() end
        if field=="id" then
            if not item(k) or type(value)~="number" or value%1~=0 or value<0 or value>99999999 then return false,"请输入物品 ID" end
            if value>0 and cfg[k=="item1" and "item2" or "item1"].id==value then return false,"这个饰品已添加" end
            cfg[k].show=value>0
        end
        if k=="aspect" and field=="show" and value and cfg.aspect.group==1 and cfg.track.group==1 and cfg.mark.group>=3 then
            insert(cfg,"track",cfg.mark.group)
        end
        cfg[k][field]=value
    else return false end
    return W.store(cfg,field=="size" and value==0 and k)
end
function W.resetPlacement(d)
    d.watchLegacy=false
    if not d.watch or d.watch=="" then return end
    local src=W.read(d)
    local cfg=W.defaults(d)
    cfg.mode=src.mode
    for _,spec in ipairs(W.list()) do
        local k=spec[1];local r=cfg[k]
        r.id,r.hi,r.show=src[k].id,src[k].hi,src[k].show
    end
    if cfg.aspect and cfg.aspect.show then
        cfg.track.group=cfg.mark.group;cfg.track.rank=28;cfg.aspect.rank=1
    end
    d.watch=encode(cfg)
end

function W.prepare(schema,d,sizes)
    if not W.list() or schema~=n.layoutSchema or not d.joint then return end
    local c=W.read(d)
    if d==n.db then W.current=c end
    if c.aspect and c.aspect.show then sizes.aspect=28 end
    if c.rake then sizes.rake=d.stingSize end
    if n.active=="MAGE" then
        c.extra=true
        sizes.bottom1=L.burstSize
    end
    for _,k in ipairs({"item1","item2"}) do
        if W.enabled(k,d,c) then sizes[k]=L.burstSize end
    end
    for _,spec in ipairs(W.list()) do
        local k=spec[1]
        if not c[k].show then sizes[k]=nil end
    end
    return c
end
function W.lane(c,g,sizes)
    local out={}
    for _,k in ipairs(W.sorted(c,g)) do
        if sizes[k] then out[#out+1]=k end
    end
    return out
end
function W.sides(cfg,d,sizes,include,p)
    local half=d.mainSize/2
    local side,edge=half,half
    for g=3,4 do
        local col=g-2
        local list=W.lane(cfg,g,sizes)
        local dir=g==3 and -1 or 1
        local vertical=cfg.axis[col]==1
        local span=-cfg.gap[col]
        for _,k in ipairs(list) do
            local size=cfg[k].size>0 and cfg[k].size or (#list>1 and math.min(24,d.stingSize) or d.stingSize)
            span=span+size+cfg.gap[col]
            include(k,0,0,size,0)
        end
        local start=0
        for _,k in ipairs(list) do
            local b=p.items[k]
            b.x=dir*(half+d.cueSpacing+b.size/2+(vertical and 0 or start))
            b.y=vertical and (span/2-start-b.size/2) or 0
            start=start+b.size+cfg.gap[col]
            side=math.max(side,math.abs(b.x)+b.size/2)
            edge=math.max(edge,math.abs(b.y)+b.size/2)
            if k=="sting" or k=="mark" then p[k]=b.x end
        end
    end
    return side,edge
end
