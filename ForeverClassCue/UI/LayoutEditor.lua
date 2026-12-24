-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...

-- All controls are allocated lazily, only while editing out of combat.
local S,L=ns.Skin,ns.Layout
local W,targets=ns.Watch,{}
local E={targets=targets}
ns.Editor=E
local canvas,menu,ghost,title,outline,gear
local tools,buttons,highlights={},{},{}
local drag,selected,selectedKey,armed
local function editable()
    return ns.positioning and ns.preview and ns.cue and ns.db and ns.db.joint and not ns.db.locked
        and not ns.LayoutLockedByCombat() and not (ns.optionsWindow and ns.optionsWindow:IsShown())
end
local function help(text)
    ns.editorHelp=text
    if ns.RefreshEditControls and ns.preview and not ns.LayoutLockedByCombat() then ns.RefreshEditControls() end
end
local function current()
    if not ns.db.modules then ns.db.modules=L.New(ns.layoutSchema) end
    return ns.db.modules
end
local function refresh(message)
    ns.layoutArmed=nil
    ns.ApplyUI()
    if ns.RefreshOptions then ns.RefreshOptions() end
    help(message)
end
local function mouse()
    local x,y=GetCursorPosition()
    local s=UIParent:GetEffectiveScale()
    return x/s-UIParent:GetWidth()/2,y/s-UIParent:GetHeight()/2
end
local function point(frame,p,id,x,y)
    frame:ClearAllPoints()
    local lane=p.lanes[id]
    if lane and lane.free then
        frame:SetPoint("CENTER",UIParent,"CENTER",p.x/p.q+x,p.y/p.q+y)
    else frame:SetPoint("CENTER",ns.hud,"CENTER",x,y) end
end
local function label(id)
    if id==0 then return "核心技能" end
    return (ns.layoutSchema.rows[id] or ns.layoutSchema.extras[id-3]).label
end
local function tip(f,text)
    f:HookScript("OnEnter",function() if editable() and not drag then help(text) end end)
    f:HookScript("OnLeave",function() if not drag then help(nil) end end)
end
local function showMenu(id,key)
    if not editable() then return end
    selected,selectedKey=id,key;armed=nil
    menu:Show()
    E.Menu()
end
local function stop()
    drag=nil
    for _,b in ipairs(targets) do b:Hide() end
    if ghost then ghost:Hide();ghost:SetScript("OnUpdate",nil) end
    for _,f in ipairs(highlights) do f:Hide() end
end
function E.Close()
    stop()
    ns.editorHelp=nil;armed=nil
    if menu then menu:Hide() end
    if canvas then canvas:Hide() end
end
local function hover()
    if not drag or not editable() then stop();return end
    local p=ns.cue
    local mx,my=mouse()
    local x,y=(mx-p.x)/p.q,(my-p.y)/p.q
    local kind,at,b=L.Destination(p,drag,x,y)
    if drag.key then
        for k,cell in pairs(p.items) do
            if W.spec(k) and math.abs(cell.x-x)<=cell.size/2 and math.abs(cell.y-y)<=cell.size/2 then
                kind,at,b="icon",k,cell
                break
            end
        end
        for g,hit in ipairs(targets) do
            if math.abs(x-hit.x)<31 and math.abs(y-hit.y)<13 then
                kind,at,b="lane",g,hit
                break
            end
        end
    end
    if kind=="free" then x=x+drag.ox;y=y+drag.oy end
    drag.kind,drag.at,drag.x,drag.y=kind,at,x,y
    local size=b and b.size
    ghost:SetSize(size or (b and b.w) or drag.w,size or (b and b.h) or drag.h)
    ghost:ClearAllPoints()
    ghost:SetPoint("CENTER",UIParent,"CENTER",p.x/p.q+(b and b.x or x),p.y/p.q+(b and b.y or y))
    if kind~=drag.last or at~=drag.lastAt then
        drag.last,drag.lastAt=kind,at
        local action=kind=="icon" and ("换到「"..ns.layoutSchema.names[at].."」的位置")
            or kind=="lane" and ("移至"..W.groups[at])
            or kind=="dock" and ("移到"..({"上排","下排","底排"})[at])
            or kind=="free" and "独立显示" or "松开取消"
        help(action..(drag.key and " · 仅调整本职业图标" or " · 同方案所有职业"))
        ghost.edge.Set(kind=="cancel" and S.C.warn or S.C.accent)
    end
end
local function start(id,key)
    if not editable() or drag or ns.dragging then return end
    menu:Hide()
    local p=ns.cue
    local r=key and p.items[key] or p.lanes[id]
    if not r then return end
    local mx,my=mouse()
    drag={id=id,key=key,ox=r.x-(mx-p.x)/p.q,oy=r.y-(my-p.y)/p.q,w=r.w or r.size,h=r.h or r.size}
    if key then
        local w,h=UIParent:GetWidth()/2/p.q,UIParent:GetHeight()/2/p.q
        local cx=L.Limit(p.x/p.q,-w+138,w-138)-p.x/p.q
        local y=p.y/p.q+p.bounds.top+58
        if y>h-18 then y=p.y/p.q-p.bounds.bottom-40 end
        y=L.Limit(y,-h+18,h-18)-p.y/p.q
        for g,f in ipairs(targets) do
            f.x,f.y,f.w,f.h=cx+(g-2.5)*67,y,62,26
            f:ClearAllPoints()
            f:SetPoint("CENTER",UIParent,"CENTER",p.x/p.q+f.x,p.y/p.q+y);f:Show()
        end
    else
        for i,seat in ipairs(p.seats) do
            local f=highlights[i]
            f:SetSize(seat.w,seat.h);point(f,p,0,seat.x,seat.y);f:Show()
        end
    end
    ghost:Show();ghost:SetScript("OnUpdate",hover);hover()
end
function E.FinishDrag()
    if not drag then return end
    if not editable() then stop();return end
    hover()
    local d=drag
    stop()
    if not d then return end
    local m,p=current(),ns.cue
    if d.kind=="lane" or d.kind=="icon" and (p.items[d.key].lane~=p.items[d.at].lane
        or ns.db.watch and ns.db.watch~="" or p.items.rake or p.items.aspect) then
        local ok,why
        if d.kind=="lane" then ok,why=W.move(d.key,d.at)
        else ok,why=W.swap(d.key,d.at) end
        help(ok and "已调整，保存并锁定后生效" or why)
        return
    elseif d.kind=="icon" then L.Swap(m,d.id,d.key,d.at)
    elseif d.kind=="dock" then L.Dock(m,d.id,d.at)
    elseif d.kind=="free" then L.Detach(m,d.id,(p.x+d.x*p.q)/p.k,(p.y+d.y*p.q)/p.k) end
    refresh(nil)
end
local function edge(parent,alpha)
    local f=CreateFrame("Frame",nil,parent)
    f:EnableMouse(false);f.edge=S.Edge(f,S.C.accent);f:SetAlpha(alpha);f:Hide()
    return f
end
local function wire(f,id,key)
    f:RegisterForClicks("LeftButtonUp","RightButtonUp")
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function() start(id,key) end)
    f:SetScript("OnDragStop",E.FinishDrag)
    f:SetScript("OnClick",function(_,which)
        if which=="RightButton" or not key then showMenu(key and ns.cue.items[key] and ns.cue.items[key].lane or id,key) end
    end)
    tip(f,key and ("拖动"..ns.layoutSchema.names[key].."调整顺序 · 仅本职业，右键设置")
        or ("拖动"..label(id).."换位或拖出 · 同方案所有职业，点击设置"))
end
local function hit(id,key)
    local f=CreateFrame("Button",nil,canvas)
    f:SetFrameLevel(canvas:GetFrameLevel()+6)
    f:EnableMouse(true)
    wire(f,id,key)
    return f
end
local function init()
    canvas=CreateFrame("Frame",nil,UIParent)
    canvas:SetFrameStrata("FULLSCREEN");canvas:SetSize(1,1);canvas:SetPoint("CENTER")
    canvas:EnableMouse(false)
    outline=edge(canvas,.62)
    title=S.Button(canvas,"职业提示",96,nil,22)
    title:RegisterForDrag("LeftButton")
    title:RegisterForClicks("RightButtonUp")
    title:SetScript("OnDragStart",function()
        if not editable() then return end
        menu:Hide()
        ns.hud:GetScript("OnDragStart")(ns.hud)
    end)
    title:SetScript("OnDragStop",function()
        if ns.dragging then ns.hud:GetScript("OnDragStop")(ns.hud) end
    end)
    title:SetScript("OnClick",function() showMenu(0) end)
    tip(title,"拖动整组 · 同方案所有职业")
    gear=S.Button(canvas,"设置",46,function() showMenu(0) end,22)
    gear:SetPoint("LEFT",title,"RIGHT",2,0)
    tip(gear,"模块设置 · 可选择任意模块")
    for i,spec in ipairs(ns.layoutSchema.rows) do
        local f=S.Button(canvas,"≡",22,nil,20)
        wire(f,i);tools[i]=f
        highlights[i]=edge(canvas,.7)
    end
    for _,k in ipairs(ns.layoutSchema.sides) do buttons[k]=hit(0,k) end
    for i,spec in ipairs(ns.layoutSchema.rows) do
        for _,k in ipairs(spec.keys) do buttons[k]=hit(i,k) end
    end
    for _,def in ipairs(W.list()) do
        local key=def[1]
        ns.layoutSchema.names[key]=ns.layoutSchema.names[key] or def[2]
        if not buttons[key] then buttons[key]=hit(0,key) end
    end
    for g,text in ipairs(W.groups) do
        local f=S.Button(canvas,text,62,nil,26)
        f:EnableMouse(false);f:Hide();targets[g]=f
    end
    ghost=edge(canvas,1);ghost:SetFrameLevel(canvas:GetFrameLevel()+12)
    menu=S.Panel(UIParent,nil,"window");menu:Hide();menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true);menu:EnableMouse(true)
    menu:SetPoint("CENTER",UIParent,"CENTER",-265,0)
    menu.title=S.Text(menu,"",250,"GameFontNormal")
    menu.title:SetPoint("TOPLEFT",menu,"TOPLEFT",14,-14)
    local close=S.CloseButton(menu,function() menu:Hide() end)
    close:SetPoint("TOPRIGHT",menu,"TOPRIGHT",-3,-3)
    menu.rows={}
    local function context(frame,id)
        if frame then
            frame:HookScript("OnMouseUp",function(_,button)
                if button=="RightButton" and editable() then showMenu(id) end
            end)
        end
    end
    context(ns.hud,0)
    for j,spec in ipairs(ns.layoutSchema.extras or {}) do context(ns[spec.frame],3+j) end
    for j,spec in ipairs(ns.layoutSchema.rows) do if spec.frame then context(ns[spec.frame],j) end end
    E.view={canvas=canvas,tools=tools,buttons=buttons,title=title,menu=menu,ghost=ghost,gear=gear}
end

-- A compact, reused menu. Only controls the selected module supports appear.
function E.Menu()
    if not editable() or not menu:IsShown() then return end
    local id,key=selected,selectedKey
    local m=current()
    local spec=ns.layoutSchema.rows[id]
    local v=m[id]
    local p=ns.cue
    local n=0
    menu.title:SetText(label(id).." · 模块设置")
    local function button(text,fn)
        n=n+1
        local b=menu.rows[n]
        if not b then
            b=S.Button(menu,"",258,nil,25);menu.rows[n]=b
            b:SetPoint("TOPLEFT",menu,"TOPLEFT",12,-40-(n-1)*29)
            b:SetScript("OnClick",function(self)
                if not editable() or not menu:IsShown() then return end
                self.action()
            end)
        end
        b:SetText(text);b.action=fn;b:Show()
        return b
    end
    local function confirm(text,fn)
        button(armed==text and "确认"..text or text,function()
            if armed==text then
                armed=nil;fn();refresh("已"..text)
            else armed=text;E.Menu() end
        end)
    end
    local function change(fn,localOnly)
        return function()
            armed=nil;fn()
            refresh(localOnly and "只调整本职业的显示，不改变技能优先级" or "模块位置和排列方式在方案内共用")
        end
    end
    button("切换模块   "..label(id).."  ›",function()
        local count=4+#(ns.layoutSchema.extras or {})
        selected=(id+1)%count
        while ns.layoutSchema.rows[selected] and ns.layoutSchema.rows[selected].empty do
            selected=(selected+1)%count
        end
        selectedKey=nil;armed=nil;E.Menu()
    end)
    local function grow(field,caption)
        local value=ns.db[field]
        for _,step in ipairs({-1,1}) do
            button((step<0 and "减小" or "增大")..caption.."   "..value,function()
                armed=nil;ns.SetOption(field,value+step);E.Menu()
            end)
        end
    end
    local custom=ns.db.watch and ns.db.watch~="" or p.items.rake or p.items.aspect
    if key and W.spec(key) then
        menu.title:SetText(W.spec(key)[2].." · 图标设置")
        local function one(fn)
            return function()
                local ok,why=fn()
                if not ok then help(why) else menu:Hide() end
            end
        end
        local entry=W.read()[key]
        for g,name in ipairs(W.groups) do
            if g~=entry.group then button("移动到"..name,one(function()return W.move(key,g)end)) end
        end
        if id~=2 and (id==0 or custom) then
            for _,step in ipairs({-2,2}) do
                local cell=p.items[key]
                if cell then button((step<0 and "缩小图标" or "放大图标").."   "..cell.size,
                    one(function()return W.change(key,"size",L.Limit(cell.size+step,16,72))end)) end
            end
            button("恢复图标大小",one(function()return W.change(key,"size",0)end))
        end
    end
    if id>3 then
        local info=ns.layoutSchema.extras[id-3]
        if info.size then grow(info.size,"图标")
        else grow(info.width,"条宽");grow(info.height,"条高") end
        local function restore()
            local base=ns.DefaultProfile(true)
            ns.db[info.x],ns.db[info.y]=base[info.x],base[info.y]
            if info.auto then ns.db.prepAuto=true end
        end
        button("恢复默认位置",change(restore))
        confirm("恢复模块默认值",function()
            restore()
            local base=ns.DefaultProfile(true)
            if info.size then ns.db[info.size]=base[info.size]
            else ns.db[info.width]=base[info.width];ns.db[info.height]=base[info.height] end
        end)
    elseif id==0 then
        grow("mainSize","主图标")
        grow("cueSpacing","整组间距")
        button("交换左右图标",change(function()
            if custom then
                local cfg=W.read()
                for _,def in ipairs(W.list()) do
                    local b=cfg[def[1]]
                    if b.group>=3 then b.group=7-b.group end
                end
                W.store(cfg)
            else m.flip=not m.flip end
        end,true))
        if not custom then button("恢复默认顺序",change(function() m.flip=false end,true)) end
        button("恢复整组位置",change(function()
            local d=ns.DefaultProfile(true);ns.db.x,ns.db.y=d.x,d.y
        end))
        confirm("恢复本职业排列",function()
            local fresh=L.New(ns.layoutSchema)
            m.flip=false
            for j,row in ipairs(m) do row.order=fresh[j].order;row.sizes=fresh[j].sizes end
            W.resetPlacement(ns.db)
        end)
    else
        local row=p.lanes[id]
        local seat=row.seat
        button(v.free and "移回提示组" or "独立显示",change(function()
            if v.free then L.Dock(m,id,seat)
            else L.Detach(m,id,p.x/p.k+(p.bounds.side+row.w/2+64)*p.q/p.k,(p.y+row.y*p.q)/p.k) end
        end))
        button("所属位置   "..(v.free and "独立" or ({"上排","下排","底排"})[seat]).."  ›",
            change(function() L.Dock(m,id,seat%3+1) end))
        if not spec.bar then
            button("排列方向   "..(v.axis==0 and "横向" or "纵向").."  ›",change(function() v.axis=1-v.axis end))
            if v.axis==1 then
                local order=v.dir==-1 and "从下到上" or "从上到下"
                button("图标顺序   "..order.."  ›",change(function() v.dir=v.dir==-1 and 0 or -1 end))
            else
                local order=({"向左","居中","向右"})[v.dir+2]
                button("展开方向   "..order.."  ›",change(function() v.dir=v.dir==1 and -1 or v.dir+1 end))
            end
            if id==2 then
                if not custom then
                    button("恢复默认顺序",change(function() v.order=L.New(ns.layoutSchema)[id].order end,true))
                end
            else
                local gap=v.gap<0 and ns.db.cueSpacing or v.gap
                for _,step in ipairs({-1,1}) do
                    button((step<0 and "减小间距" or "增大间距").."   "..gap,change(function() v.gap=L.Limit(gap+step,0,24) end))
                end
                if not custom then
                key=key or (row.cells[1] and row.cells[1].key) or spec.keys[1]
                button("图标   "..ns.layoutSchema.names[key].."  ›",function()
                    for j,k in ipairs(spec.keys) do if k==key then selectedKey=spec.keys[j%#spec.keys+1];break end end
                    E.Menu()
                end)
                local size=v.sizes[key]
                local actual=size>0 and size or (p.items[key] and p.items[key].size or 26)
                for _,step in ipairs({-2,2}) do
                    button((step<0 and "缩小图标" or "放大图标").."   "..actual,change(function()
                        v.sizes[key]=L.Limit(actual+step,16,72)
                    end,true))
                end
                button("恢复默认顺序",change(function() v.order=L.New(ns.layoutSchema)[id].order end,true))
                button("恢复图标大小",change(function() v.sizes[key]=0 end,true))
                end
            end
        else
            grow(spec.width,"条宽");grow(spec.height,"条高")
        end
        button("恢复默认位置",change(function() L.Dock(m,id,id) end))
        confirm("恢复模块默认值",function()
            L.Dock(m,id,id);m[id]=L.New(ns.layoutSchema)[id]
            if spec.bar then
                local base=ns.DefaultProfile(true)
                ns.db[spec.width]=base[spec.width];ns.db[spec.height]=base[spec.height]
            end
        end)
    end
    for i=n+1,#menu.rows do menu.rows[i]:Hide() end
    local h=48+n*29
    menu:SetSize(282,h);menu:SetScale(math.min(1,(UIParent:GetHeight()-16)/h,(UIParent:GetWidth()-16)/282))
end

function E.Refresh()
    if not editable() then E.Close();return end
    if not canvas then init() end
    current()
    local p=ns.cue
    local bounds=p.bounds
    canvas:SetScale(p.q);canvas:Show()
    outline:SetSize(2*bounds.side+10,bounds.top+bounds.bottom+10)
    point(outline,p,0,0,(bounds.top-bounds.bottom)/2);outline:Show()
    title:ClearAllPoints()
    local upper=UIParent:GetHeight()/2-p.y>(bounds.top+34)*p.q
    point(title,p,0,-24,upper and bounds.top+19 or -bounds.bottom-19)
    for i,row in ipairs(p.lanes) do
        local f=tools[i]
        local dx=row.x-row.w/2-17
        if p.x+dx*p.q< -UIParent:GetWidth()/2+12*p.q then dx=row.x+row.w/2+17 end
        point(f,p,i,dx,row.y)
        f:SetShown(row.h>0)
    end
    for k,b in pairs(buttons) do
        local cell=p.items[k]
        b:SetShown(cell~=nil)
        if cell then
            b:SetSize(cell.size,cell.size);point(b,p,cell.lane,cell.x,cell.y)
            local tex=ns.layoutSchema.sideTexture and ns.layoutSchema.sideTexture(k)
            if tex then
                if not rawget(b,"art") then b.art=b:CreateTexture(nil,"ARTWORK");b.art:SetAllPoints(b) end
                b.art:SetTexture(tex)
            end
        end
    end
    if menu:IsShown() then E.Menu() end
end
