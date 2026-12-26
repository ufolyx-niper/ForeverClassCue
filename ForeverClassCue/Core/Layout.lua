-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...

-- The three lane IDs are stable across classes. An item's index within
-- its registered lane belongs to a single class and never drives rotation.
-- Effective dimensions in joint mode. Legacy settings stay round-trippable.
local L={burstSize=24,burstGap=3}
L.prep={prepSize=26,prepX=715,prepY=575}
function L.burstNote()
    return "爆发技能与饰品统一为 "..L.burstSize.."，间距 "..L.burstGap.."。"
end
function L.mergeNote(p)
    local row=p and p.lanes and p.lanes[2]
    if row and #row.cells>=5 then return "使用 FRA 合并强调时，请预览末端饰品并按需移开整排。" end
end
function L.inBurst(key)
    local cell=ns.cue and ns.cue.items[key]
    return cell and cell.lane==2
end
ns.Layout=L
local function sequence(n) return ("123456789"):sub(1,n) end
local function perm(s,n)
    if type(s)~="string" or #s~=n then return false end
    for i=1,n do if not s:find(tostring(i),1,true) then return false end end
    return true
end
local function num(s,lo,hi)
    local v=tonumber(s)
    if v and v>=lo and v<=hi and math.floor(v)==v and tostring(v)==s then return v end
end
local function parts(s)
    local t={}
    for v in (s..","):gmatch("([^,]*),") do t[#t+1]=v end
    return t
end
function L.New(schema)
    local m={deck="123",flip=false}
    for i,r in ipairs(schema.rows) do
        m[i]={free=false,x=0,y=0,axis=0,dir=0,gap=-1,order=sequence(#r.keys),sizes={}}
        for _,k in ipairs(r.keys) do m[i].sizes[k]=0 end
    end
    return m
end
function L.Encode(m,schema)
    schema=schema or ns.layoutSchema
    m=m or L.New(schema)
    local common={m.deck}
    local personal={m.flip and "1" or "0"}
    for i,r in ipairs(schema.rows) do
        local v=m[i]
        common[#common+1]=table.concat({v.free and 1 or 0,v.x,v.y,v.axis,v.dir,v.gap},",")
        personal[#personal+1]=v.order
        for _,k in ipairs(r.keys) do personal[#personal+1]=v.sizes[k] end
    end
    return table.concat(common,","),table.concat(personal,",")
end
function L.Decode(common,personal,schema)
    schema=schema or ns.layoutSchema
    if type(common)~="string" or type(personal)~="string" or #common+#personal>512 then return end
    local c,p=parts(common),parts(personal)
    if #c~=19 or not perm(c[1],3) or not num(p[1],0,1) then return end
    local m=L.New(schema)
    m.deck=c[1];m.flip=p[1]=="1"
    local j=1
    for i,r in ipairs(schema.rows) do
        local v=m[i]
        local h=1+(i-1)*6
        local free=num(c[h+1],0,1)
        v.free=free==1
        v.x=num(c[h+2],-4000,4000);v.y=num(c[h+3],-4000,4000)
        v.axis=num(c[h+4],0,1);v.dir=num(c[h+5],-1,1);v.gap=num(c[h+6],-1,24)
        if not (free and v.x and v.y and v.axis and v.dir and v.gap) then return end
        if not v.free and (v.x~=0 or v.y~=0) then return end
        if r.bar and (v.axis~=0 or v.dir~=0 or v.gap~=-1) then return end
        j=j+1;v.order=p[j]
        if not perm(v.order,#r.keys) then return end
        for _,k in ipairs(r.keys) do
            j=j+1
            local size=num(p[j],0,72)
            if not size or size>0 and size<16 then return end
            v.sizes[k]=size
        end
    end
    if j==#p then return m end
end
function L.Copy(m)
    return L.Decode(L.Encode(m))
end
function L.Custom(m,schema)
    if not m then return false end
    local a,b=L.Encode(m,schema)
    local c,d=L.Encode(nil,schema)
    return a~=c or b~=d
end
function L.Load(common,personal)
    local c,p=L.Encode()
    return L.Decode(common or c,personal or p) or L.New(ns.layoutSchema)
end
local function exchange(s,a,b)
    return (s:gsub(".",function(k) if k==a then return b elseif k==b then return a end end))
end
function L.Dock(m,i,seat)
    local v=m[i]
    if not v or not seat or seat<1 or seat>3 then return end
    local other=tonumber(m.deck:sub(seat,seat))
    m.deck=exchange(m.deck,tostring(i),tostring(other))
    v.free=false;v.x=0;v.y=0
end
function L.Swap(m,i,k1,k2,schema)
    schema=schema or ns.layoutSchema
    if i==0 then
        local s=schema.sides
        if not s[2] and schema==ns.layoutSchema and ns.Watch and ns.Watch.spec("right") then s={"left","right"} end
        if k1~=k2 and (s[1]==k1 or s[2]==k1) and (s[1]==k2 or s[2]==k2) then m.flip=not m.flip end
        return
    end
    local a,b
    for j,k in ipairs(schema.rows[i].keys) do
        if k==k1 then a=tostring(j) end
        if k==k2 then b=tostring(j) end
    end
    if a and b then m[i].order=exchange(m[i].order,a,b) end
end
function L.Limit(v,a,b) return math.max(a,math.min(b,v)) end
function L.Detach(m,i,x,y)
    local row=m[i]
    row.x=L.Limit(math.floor(x+.5),-4000,4000)
    row.y=L.Limit(math.floor(y+.5),-4000,4000)
    row.free=true
end

-- Coordinates below are group units, positive up, centred at the action icon.
function L.Plan(schema,m,sizes,p,d,w,h,barW,barH)
    local lanes,items={},{}
    p.lanes,p.items,p.seats=lanes,items,{}
    local changed=L.Custom(m,schema)
    local W=ns.Watch
    local cfg=W and W.prepare(schema,d,sizes)
    local customWatch=cfg and (d.watch and d.watch~="" or sizes.aspect or sizes.rake)
    local extended=customWatch or cfg and cfg.extra
    changed=changed or customWatch and true or false
    p.custom=changed
    local half=d.mainSize/2
    p.mainHalf=half
    local top,bottom,side=math.max(half,p.side/2),math.max(half,p.side/2),half
    local function include(k,x,y,size,lane)
        local b={key=k,x=x,y=y,size=size,lane=lane}
        items[k]=b
        return b
    end
    if extended then
        side,top=W.sides(cfg,d,sizes,include,p)
        bottom=top
    else
    if m.flip then p.sting,p.mark=p.mark,p.sting end
    if sizes[schema.sides[1]] then include(schema.sides[1],p.sting,0,d.stingSize,0) end
    if sizes[schema.sides[2]] then include(schema.sides[2],p.mark,0,d.stingSize,0) end
    if sizes[schema.sides[1]] or sizes[schema.sides[2]] then side=half+d.cueSpacing+d.stingSize end
    end
    local limitX,limitY=w/2-12*p.k,h/2-12*p.k
    local q=p.q
    for seat=1,3 do
        local i=tonumber(m.deck:sub(seat,seat))
        local spec,v=schema.rows[i],m[i]
        local row={id=i,seat=seat,free=v.free,cells={},w=0,h=0,x=0,y=0}
        lanes[i]=row
        local edge=0
        local keys=extended and i<3 and W.lane(cfg,i,sizes)
        local burst=i==2
        local skills=0
        for j=1,(keys and #keys or #v.order) do
            local k=keys and keys[j] or spec.keys[tonumber(v.order:sub(j,j))]
            if sizes[k] then
                local size
                if burst then
                    size=L.burstSize
                    if not (W and W.item(k)) then skills=skills+1 end
                else
                    size=v.sizes[k] or 0
                    if keys and cfg[k].size>0 then size=cfg[k].size end
                    if size==0 then
                        size=keys and cfg[k].group~=W.spec(k)[3] and (d.topSize or 28) or sizes[k]
                    end
                end
                edge=math.max(edge,size)
                row.cells[#row.cells+1]=include(k,0,0,size,i)
            end
        end
        local pitch=edge+(burst and L.burstGap or v.gap<0 and d.cueSpacing or v.gap)
        local span=math.max(0,#row.cells-1)*pitch
        local horizontal=v.axis==0
        local shift=v.dir*span/2
        -- In centred horizontal mode keep the first skill positions fixed.
        -- row.x is the centre of the entire occupied rectangle (incl. items).
        if burst and horizontal and v.dir==0 and skills>0 and not row.free then
            shift=(#row.cells-math.min(4,skills))*pitch/2
        end
        row.w=edge+(horizontal and span or 0)
        row.h=edge+(horizontal and 0 or span)
        if spec.bar then row.w=barW;row.h=barH end
        local cx=horizontal and shift or 0
        local cy=0
        if spec.bar and seat==3 then cx=62-barW/2 end
        local extra=seat==1 and 1 or seat==2 and 4 or 3
        if seat==2 and burst and row.h>0 and horizontal then extra=5 end
        if seat==3 and spec.bar and lanes[2] and lanes[2].seat==2 and lanes[2].h>0 and m[2].axis==0 then extra=4 end
        local base=seat==1 and top or bottom
        if extended and (seat==1 or seat==2) then base=math.max(half,base-3) end
        if not changed then base=half end
        cy=(seat==1 and 1 or -1)*(base+d.cueSpacing+extra+row.h/2)
        if not changed and spec.bar then cy=p.hawkY-row.h/2 end
        p.seats[seat]={x=row.h>0 and cx or 0,y=cy,w=math.max(row.w,60),h=math.max(row.h,20)}
        if row.free then
            -- Keep the lower dock above the bottom one even when empty.
            -- Reattaching this row must not make the lower two seats jump.
            if seat==2 and row.h>0 then bottom=math.max(bottom,-cy+row.h/2) end
            cx,cy=0,0
        elseif row.h>0 then
            side=math.max(side,math.abs(cx)+row.w/2)
            top=math.max(top,cy+row.h/2)
            bottom=math.max(bottom,-cy+row.h/2)
        end
        row.x,row.y=cx,cy
        row.pitch=pitch
        if changed and row.free and row.h>0 then
            q=math.min(q,2*limitX/row.w,2*limitY/row.h)
        end
    end
    if changed then
        q=math.max(.001,math.min(q,limitX/side,2*limitY/(top+bottom)))
        p.q=q
        p.x=L.Limit(p.x,-limitX+side*q,limitX-side*q)
        p.y=L.Limit(p.y,-limitY+bottom*q,limitY-top*q)
    end
    p.bounds={side=side,top=top,bottom=bottom}
    for i,row in ipairs(lanes) do
        local v=m[i]
        if row.free then
            row.x=(L.Limit(v.x*p.k,-limitX+row.w*q/2,limitX-row.w*q/2)-p.x)/q
            row.y=(L.Limit(v.y*p.k,-limitY+row.h*q/2,limitY-row.h*q/2)-p.y)/q
        end
        for j,b in ipairs(row.cells) do
            local f=(j-(#row.cells+1)/2)*row.pitch*(v.dir==-1 and -1 or 1)
            b.x=row.x+(v.axis==0 and f or 0)
            b.y=row.y-(v.axis==1 and f or 0)
        end
    end
    local lower,last=p.seats[2],p.seats[3]
    last.y=math.min(last.y,lower.y-(lower.h+last.h)/2-3)
    for _,row in ipairs(lanes) do
        if not row.free and row.h>0 then p.seats[row.seat].x=row.x end
    end
    return p
end

-- Pure editing operations. A drag supplies a point relative to the
-- original main icon; icon drops never escape their own module.
function L.Destination(p,drag,x,y)
    if drag.key then
        for key,b in pairs(p.items) do
            if drag.id==b.lane and math.abs(x-b.x)<=b.size/2 and math.abs(y-b.y)<=b.size/2 then
                return "icon",key,b
            end
        end
        return "cancel"
    end
    local best,dist,rect
    for seat,b in ipairs(p.seats) do
        local dx,dy=math.abs(x-b.x),math.abs(y-b.y)
        if dx<=b.w/2+25 and dy<=b.h/2+6 and (not dist or dy<dist) then
            best,dist,rect=seat,dy,b
        end
    end
    if best then return "dock",best,rect end
    if math.abs(x)<p.bounds.side+6 and math.abs(y)<p.mainHalf+6 then return "cancel" end
    return "free"
end

function L.Warn(d,p)
    local z=p.q/p.k
    local boxes,seen,notes={},{},{}
    local function add(text)
        if not seen[text] then seen[text]=true;notes[#notes+1]=text end
    end
    local function overlap(a,b)
        return a[1]<b[3] and a[3]>b[1] and a[2]<b[4] and a[4]>b[2]
    end
    local avoid={{1056,290,1146,430,"本人减益"},{1151,308,1391,528,"普通计时条"},
        {826,349,1043,375,"首领读条"},{632,355,818,420,"强调条"},{880,435,1010,650,"人物区域"},
        {634,438,874,514,"目标建议"},{414,430,650,490,"副坦提示"}}
    if d.prepPanel or ns.active~="HUNTER" and d.prepSize and ns.Visibility.mode(d,"prepBar")=="on" then
        local px,py=d.prepX,d.prepY
        if not d.prepAuto then
            px=px-(UIParent:GetWidth()/p.k-1920)/2
            py=py-(UIParent:GetHeight()/p.k-1080)/2
        end
        local r=d.prepSize*z/2
        local hw=(6*d.prepSize+15)*z/2
        avoid[#avoid+1]={px-hw,py-r,px+hw,py+3*r+3*z,"准备栏"}
    end
    if d.attackBar then
        local sx,sy=960+d.attackX,540-d.attackY
        local hw=d.attackWidth*z/2
        local hh=ns.AttackTimer.dimensions(d.attackHeight,d.attackFont,d.attackHeight>=d.attackFont+2,false)*z/2
        avoid[#avoid+1]={sx-hw,sy-hh,sx+hw,sy+hh,"主手平砍"}
    end
    if ns.AttackRows and (d.swingBar or ns.MainHandEnabled(d)) then
        local sx,sy=960+d.swingX,540-d.swingY
        local hw=d.swingWidth*z/2
        local row,step=ns.AttackRows(d)
        avoid[#avoid+1]={sx-hw,sy-row*z/2,sx+hw,sy+(row/2+step)*z,ns.MainHandEnabled(d) and "攻击计时" or "自动射击条"}
    end
    local function check(x,y,w,h)
        x=960+p.x/p.k+x*z;y=540-p.y/p.k-y*z
        local box={x-w*z/2,y-h*z/2,x+w*z/2,y+h*z/2}
        for _,a in ipairs(avoid) do if overlap(box,a) then add(a[5]) end end
        for _,other in ipairs(boxes) do if overlap(box,other) then add("职业模块") end end
        boxes[#boxes+1]=box
    end
    check(0,0,d.mainSize,d.mainSize)
    for _,b in pairs(p.items) do if b.lane==0 then check(b.x,b.y,b.size,b.size) end end
    for _,r in ipairs(p.lanes) do if r.h>0 then check(r.x,r.y,r.w,r.h) end end
    if ns.TeamDebuffs then
        local ok,note=pcall(ns.TeamDebuffs.warning)
        if ok and note then add(note) end
    end
    if #notes>0 then return "可能重叠："..table.concat(notes,"、") end
    return "已按配置方案排列。请在预览中核对其他界面的位置。"
end
