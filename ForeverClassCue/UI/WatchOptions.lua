-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local W,S,D=n.Watch,n.Skin,n.Visibility
n.cuePages={"循环","监控与布局","职业设置","外观","配置方案","诊断"}
local timing={follow="跟随默认",target="有敌对目标时",combat="仅战斗中",always="始终显示",
    rest="仅脱战时",pull="双方脱战时",engaged="任一方战斗中",never="不显示"}
local hunterTimes={target="有敌对目标时",combat="仅战斗中",always="战斗内外",rest="仅脱战时",
    pull="双方脱战时",engaged="任一方战斗中",never="不显示"}
local function rule(key,preset,summary,emphasis,options,legacy,accept,timing)
    D.register("HUNTER",key,{preset=preset,summary=summary,emphasis=emphasis,
        options=options,legacy=legacy,accept=accept,timing=timing})
end
rule("main","action","显示下一招")
rule("aspect","alert","没开或开错才提醒","提醒时",{"alert","current"},"alert",function(state,mode,states)
    if mode=="current" then return state=="hawk" or state=="wrong" end
    return states[state]
end)
rule("sting","maintain","毒蛇还在时显示转圈","需要补时")
rule("mark","maintain","缺少或快结束时提醒","缺少且可补时")
rule("track","alert","追踪不符时提醒","追踪不符时")
rule("trueshot","alert","缺少才提醒，休息区脱战时隐藏","缺少时",nil,nil,nil,"always")
rule("air","alert","缺少风之优雅时提醒","缺少时")
rule("mana","resource","需要补蓝时提醒","需要补蓝时")
for _,key in ipairs({"berserking","rapid","wrath"}) do
    rule(key,"ready","冷却结束才提醒","就绪时")
end
for _,key in ipairs({"item1","item2"}) do
    rule(key,"ready","冷却结束才提醒","就绪时",{"ready","timer"},"timer",function(state,mode,states)
        return states[state] or (mode=="timer" and state=="cd")
    end)
end
local looks={alert="没开或开错",current="只看当前守护",ready="仅冷却结束时",timer="显示冷却计时"}
local function at(obj,x)
    obj:SetPoint("LEFT",x,0)
    return obj
end
local function button(row,x,w,text,fn)
    return at(S.Button(row,text,w,fn),x)
end
local function text(row,x,w,line)
    local t=S.Text(row,line,w,"GameFontHighlightSmall")
    t:SetPoint("LEFT",row,"LEFT",x,0)
    return t
end
local function when(row,key,width,x)
    return at(S.Dropdown(row,{w=width,get=function()return D.mode(n.db,key) end,
        set=function(v)D.set(key,v)end,values=function()return D.choices(key) end,
        show=function(v)
            if n.active~="HUNTER" then return timing[v] end
            if v=="follow" then return "和首页一起改（"..hunterTimes[D.mode(n.db,"default")].."）" end
            return hunterTimes[v]
        end}),x)
end
function n.MotionSetting(card,controls,updates)
    local row=card.row(40)
    text(row,12,270,"高亮效果")
    controls.motion=at(S.Dropdown(row,{w=206,get=function()return D.mode(n.db,"motion")end,
        set=function(v)D.set("motion",v)end,values=function()return D.choices("motion")end,
        show=function(v)return v=="loop" and "金色旋转" or "静态金边" end}),368)
    updates[#updates+1]=controls.motion.Update
end
function n.DefaultTiming(card,controls,updates)
    local r=card.row(40)
    text(r,12,270,n.active=="HUNTER" and "默认什么时候显示" or "默认显示条件")
    controls.visibility=when(r,"default",206,368)
    updates[#updates+1]=function()
        controls.visibility.Update()
        if n.active=="HUNTER" then S.SetEnabled(controls.visibility,not n.preview) end
    end
end
local function glowing(spec)
    local d=n.db
    if spec[5] then return d[spec[5]] end
    local k=spec[1]
    if n.burstOption and n.burstOption[k] then return W.highlight(k,d.burstGlow) end
    return W.highlight(k)
end
function W.toggle(k)
    if n.LayoutLockedByCombat() or n.preview then return false,"请先结束预览或战斗" end
    local spec,d=W.spec(k),n.db
    local value=not W.enabled(k,d)
    if k=="mana" then
        if not value then d.priorMana=(d.manaPotion and 1 or 0)+(d.manaRune and 2 or 0) end
        d.manaPotion=value and d.priorMana~=2
        d.manaRune=value and d.priorMana~=1
    elseif spec[4] then
        local field=spec[4]
        if field=="markReminder" then
            if not value then d.priorMark=d.markReminder end
            value=value and (d.priorMark or "priority") or "off"
        elseif field=="shield" then
            if not value then d.priorShield=d.shield end
            value=value and (d.priorShield or "auto") or "off"
        end
        if not n.SetOption(field,value) then return false,"暂时不能更改" end
    else return W.change(k,"show",value) end
    n.Profiles.Save()
    if not spec[4] then n.ApplyUI();n.RefreshOptions() end
    return true
end
function n.BuildWatch(pg,add,updates)
    local controls={}
    local hunter=n.active=="HUNTER"
    local expanded
    local arrange=false
    n.watchControls=controls
    local function refresh(fn) updates[#updates+1]=fn end
    local c=pg.section("图标监控")
    local row=c.row(39)
    controls.edit=button(row,12,126,"预览并移动",function()
        if n.LayoutLockedByCombat() then return end
        if not n.db.joint then n.SetOption("joint",true)
        elseif n.EditLive then n.EditLive() else n.StartPositioning() end
    end)
    local message=text(row,151,422,"")
    local function result(ok,reason)
        local line=ok and "已保存" or (reason or "请先脱战")
        S.Paint(message,ok and S.C.accent or S.C.warn);message:SetText(line)
        if not ok then print("Forever Class Cue  "..line) end
    end
    refresh(function()
        controls.edit:SetText(n.db.joint and "预览并移动" or "切换统一布局")
        S.Paint(message,S.C.dim)
        message:SetText(hunter and n.preview and "请先结束预览或保存布局，再改提醒。" or n.db.joint and "拖动图标可换栏。高亮不改变技能顺序。" or "当前为独立布局。切换后可跨栏、添加守护和饰品。")
    end)
    local burstInfo=text(c.row(38),12,564,"")
    refresh(function()
        burstInfo:SetText(n.db.joint and (n.Layout.burstNote()..(n.Layout.mergeNote(n.cue) or "")) or "独立布局请在「外观」调整大小。切到统一布局可调整顺序和位置。")
    end)
    row=c.row(38)
    controls.arrange=button(row,12,126,"",function()
        S.CloseDropdowns();arrange=not arrange;n.RefreshOptions()
    end)
    local summary=text(row,151,hunter and 286 or 420,"")
    if hunter then
        controls.home=button(row,444,130,"修改默认时间",function()n.optionsView.showPage(1)end)
    end
    refresh(function()
        controls.arrange:SetText(arrange and "返回显示设置" or "排序与大小")
        S.SetEnabled(controls.arrange,n.db.joint)
        if not n.db.joint then arrange=false;controls.arrange:SetText("排序与大小") end
        if hunter then
            controls.home:SetShown(not arrange)
            summary:SetText(arrange and "前后调整顺序，点击尺寸重置" or
                "首页设置  "..hunterTimes[D.mode(n.db,"default")])
            return
        end
        summary:SetText(arrange and "前后调整同栏顺序，点击尺寸可重置。" or
            "默认 "..timing[D.mode(n.db,"default")].."。仅在满足技能条件时提示。")
    end)
    row=c.row(28)
    local headings={}
    for _,h in ipairs({{12,"监控"},{148,"开关"},{209,"显示条件"},{358,"高亮方式"},{489,"位置"}}) do
        headings[#headings+1]=text(row,h[1],82,h[2])
    end
    local orderTitle=text(row,212,100,"同栏顺序")
    local sizeTitle=text(row,387,80,"大小")
    refresh(function()
        if hunter then
            headings[3]:SetText("提醒条件");headings[5]:SetText(arrange and "位置" or "操作")
        end
        headings[3]:SetShown(not arrange);headings[4]:SetShown(not hunter and not arrange)
        orderTitle:SetShown(arrange);sizeTitle:SetShown(arrange)
    end)
    local prompts={sting="需要补时",mark="可补时",air="缺少时",trueshot="缺少时"}
    local function monitor(def)
        local key=def[1]
        local r=c.row(hunter and 58 or 36)
        local record=hunter and c.rows[#c.rows]
        local u={}
        local policy=D.rule(key)
        local function opened()return not arrange and expanded==key end
        local function field(label)
            if not hunter then return r end
            local line=c.row(34,opened)
            text(line,28,222,label)
            return line
        end
        controls[key]=u
        u.label=text(r,12,135,def[2])
        u.toggle=button(r,148,52,"",function()result(W.toggle(key))end)
        if hunter then
            u.summary=text(r,209,275,"")
            u.source=text(r,12,131,"")
            u.source:ClearAllPoints();u.source:SetPoint("BOTTOMLEFT",r,"BOTTOMLEFT",12,6)
            S.Paint(u.source,S.C.dim)
            local function expand()
                S.CloseDropdowns()
                expanded=expanded~=key and key or nil
                n.RefreshOptions()
            end
            u.expand=button(r,493,78,"调整",expand)
            r:EnableMouse(true)
            r:SetScript("OnMouseUp",function(_,which) if which=="LeftButton" and not arrange then expand() end end)
        end
        local t=field("什么时候显示")
        if D.fixed[key] then u.scene=text(t,hunter and 265 or 211,136,D.fixed[key])
        else u.when=when(t,key,hunter and 300 or 141,hunter and 265 or 206) end
        if hunter then
            local line=field("哪些情况显示")
            if policy.options then
                u.look=at(S.Dropdown(line,{w=300,get=function()return D.mode(n.db,key.."Look")end,
                    values=function()return policy.options end,show=function(v)return looks[v] end,
                    set=function(v)result(D.set(key.."Look",v))end}),265)
            else text(line,265,300,policy.summary) end
        end
        local g=field("什么时候高亮")
        if key=="aspect" then
            local function alert()return D.mode(n.db,"aspectLook")=="alert" end
            u.glow=at(S.Dropdown(g,{w=300,get=function()
                local v=D.mode(n.db,"aspectGlow")
                return v=="plain" and 2 or (v=="glow" and not alert() and 3 or 1)
            end,values=function()return alert() and {1,2} or {1,2,3} end,
            show=function(i)return ({alert() and "提醒时高亮" or "开错时高亮","不高亮","出现就高亮"})[i] end,
            set=function(i) result(D.set("aspectGlow",({"other","plain","glow"})[i])) end}),265)
            u.limit=text(c.row(44,opened),28,537,"")
        else
            u.glow=button(g,hunter and 265 or 352,hunter and 300 or 130,"",function()
                if n.preview or n.LayoutLockedByCombat() then return end
                if n.burstOption and n.burstOption[key] and not n.db.joint then result(n.SetOption("burstGlow",not n.db.burstGlow))
                elseif def[5] then result(n.SetOption(def[5],not glowing(def)))
                else result(W.change(key,"hi",glowing(def) and 2 or 1)) end
                if hunter then n.Profiles.Save() end
            end)
        end
        local function group(parent,width,x)
            return at(S.Dropdown(parent,{w=width,get=function()return W.read()[key].group end,
                set=function(v)if W.read()[key].group~=v then result(W.move(key,v)) end end,
                values=function()return {1,3,4,2} end,show=function(v)return W.groups[v] end}),x)
        end
        u.group=group(r,84,489)
        if hunter then
            local loc=field("放在哪里")
            u.location=group(loc,300,265)
            u.restore=button(c.row(36,opened),265,300,"恢复这项的默认提醒",function()
                result(D.restoreReminder(key))
            end)
        end
        u.back=button(r,206,50,"前移",function()result(W.shift(key,-1))end)
        u.forward=button(r,261,50,"后移",function()result(W.shift(key,1))end)
        local function size()
            local entry=W.read()[key]
            local b=n.cue and n.cue.items[key]
            return b and b.size or entry.size>0 and entry.size or
                (entry.group==1 and (n.db.topSize or 28) or entry.group==2 and n.db.burstSize or n.db.stingSize)
        end
        local function change(d) result(W.change(key,"size",n.Layout.Limit(size()+d,16,72))) end
        u.smaller=button(r,335,29,"−",function()change(-2)end)
        u.reset=button(r,368,78,"",function()result(W.change(key,"size",0))end)
        u.larger=button(r,450,30,"+",function()change(2)end)
        refresh(function()
            local cfg=W.read()
            local on=W.enabled(key,n.db,cfg)
            local high=glowing(def)
            if u.when then u.when.Update();u.when:SetShown(not arrange and (not hunter or opened())) end
            if u.scene then u.scene:SetShown(not arrange) end
            u.glow:SetShown(not arrange and (not hunter or opened()))
            for _,obj in ipairs({u.back,u.forward,u.smaller,u.reset,u.larger}) do obj:SetShown(arrange) end
            u.toggle:SetText(on and "开" or "关");S.Paint(u.toggle.label,on and S.C.accent or S.C.dim)
            if key=="aspect" then u.glow.Update()
            else
                local hint=prompts[key] or ((n.burstOption and n.burstOption[key] or W.item(key)) and "就绪时" or "高亮")
                if hunter then hint=policy.emphasis.."高亮" end
                u.glow:SetText(high and hint or (hunter and "不高亮" or "普通"));S.Paint(u.glow.label,high and S.C.accent or S.C.dim)
            end
            local fixed=n.db.joint and cfg[key].group==2
            u.reset:SetText(fixed and (n.Layout.burstSize.." 固定") or tostring(size())..(W.hasSize(key,cfg) and " 重置" or " 自动"))
            u.group.Update()
            local valid=n.db.joint and (not W.item(key) or cfg[key].id>0)
            local available=valid or (not n.db.joint and (def[4]~=nil or key=="mana"))
            local burst=n.burstOption and n.burstOption[key]
            if W.item(key) and n.db.cooldowns==false then available=false end
            if burst then available=available and n.db.cooldowns and n.known and n.known[key]~=nil end
            if hunter then
                local mode,linked=D.effective(n.db,key)
                local label=D.fixed[key] or hunterTimes[mode]
                local state=policy.summary
                if u.look then
                    u.look.Update()
                    local look=D.mode(n.db,key.."Look")
                    if look=="current" then state="显示当前守护"
                    elseif look=="timer" then state=looks.timer end
                end
                if key=="aspect" then
                    local alert=D.mode(n.db,"aspectLook")=="alert"
                    high=D.mode(n.db,"aspectGlow")~="plain"
                    local note=alert and "战斗中可能无法确认没开" or "读数受限时可能隐藏"
                    if not W.hawkKnown and alert then note="尚未确认学会雄鹰守护"
                    elseif W.aspectLimit=="unknown" then note="暂时无法判断守护"
                    elseif W.aspectLimit=="positive" and alert then note="只能提示开错，无法确认没开" end
                    state=state.."。"..note
                    u.limit:SetText(alert and (note.."。进战后提示消失，不代表已开对。"
                        ..(W.lastAspectLimit and " 本次登录曾遇到读取限制。" or "")) or "显示当前已开的守护。没有守护或无法读取时可能留空。")
                end
                local why=not n.db.joint and not valid and not available and "统一布局可用" or
                    W.item(key) and cfg[key].id==0 and "未添加饰品" or
                    (W.item(key) or burst) and not n.db.cooldowns and "请先开启爆发提醒" or
                    burst and not available and "尚未确认学会此技能"
                if n.preview then available=false;valid=false end
                local info=why or (on and label.."，"..state or "已关闭")
                if on and not why then
                    local glow=key=="aspect" and u.glow:GetText() or high and policy.emphasis.."高亮" or "不高亮"
                    info=info.." · "..glow
                end
                u.summary:SetText(info);S.Paint(u.summary,on and not why and S.C.text or S.C.dim)
                u.summary:SetShown(not arrange);u.expand:SetShown(not arrange)
                u.expand:SetText(opened() and "收起" or "调整")
                u.source:SetText(D.fixed[key] and "限定场景" or linked and "随首页变化" or "单独设置")
                u.source:SetShown(not arrange)
                u.label:ClearAllPoints();u.label:SetPoint("LEFT",r,"LEFT",12,arrange and 0 or 9)
                local h=arrange and 36 or math.max(58,(u.summary:GetStringHeight() or 0)+14)
                if record.h~=h then record.h=h;r:SetHeight(h);pg.laidOut=nil end
                u.group:SetShown(arrange)
                u.location.Update();S.SetEnabled(u.location,valid)
                S.SetEnabled(u.restore,available==true)
                if u.look then S.SetEnabled(u.look,available and on or false) end
            end
            S.SetEnabled(u.toggle,available==true)
            S.SetEnabled(u.glow,available and on and (n.db.joint or def[5]~=nil or burst~=nil) or false)
            if u.when then S.SetEnabled(u.when,available and on or false) end
            for _,obj in ipairs({u.group,u.back,u.forward}) do S.SetEnabled(obj,valid) end
            for _,obj in ipairs({u.smaller,u.reset,u.larger}) do S.SetEnabled(obj,valid and not fixed) end
        end)
    end
    -- Presentation order has no impact on layout ranks or wire order.
    if W.spec("aspect") then monitor(W.spec("aspect")) end
    for _,def in ipairs(W.list()) do
        if def[1]~="aspect" and not W.item(def[1]) then monitor(def) end
    end
    c=pg.section("主动饰品")
    local notice=add(c,"选择已装备的饰品，或输入物品 ID。只显示已装备的主动饰品，不会自动使用。")
    local r=c.row(42)
    local input=at(S.Input(r,116,24,"物品 ID"),12)
    controls.input=input
    local function insert(id)
        local cfg=W.read()
        local ok,note
        if not id or id<=0 then note="请检查装备或物品 ID"
        elseif id==cfg.item1.id or id==cfg.item2.id then note="这个饰品已添加"
        elseif cfg.item1.id>0 and cfg.item2.id>0 then note="已添加两个饰品，请先移除一个"
        else
            ok,note=W.change(cfg.item1.id==0 and "item1" or "item2","id",id)
            if ok then input.eb:SetText("");note=hunter and "已添加。默认只在冷却结束时提醒。" or "已添加。就绪和冷却以实际装备为准。" end
        end
        notice:SetText(note);S.Paint(notice,ok and S.C.accent or S.C.warn)
    end
    controls.add=button(r,134,70,"添加",function()
        local value=input.eb:GetText() or ""
        insert(#value<=8 and tonumber(value:match("^%d+$") or "") or nil)
    end)
    for j=1,2 do
        local k="item"..j
        local equip=button(r,215+(j-1)*185,174,j==1 and "添加上方饰品" or "添加下方饰品",function()insert(W.equipped(12+j))end)
        controls["equip"..j]=equip
        local row=c.row(30)
        local name=text(row,12,455,"")
        local remove=button(row,496,76,"移除",function()
            if W.change(k,"id",0) then result(true);notice:SetText("已移除饰品") else result(false,"请先结束预览或战斗") end
        end)
        controls["remove"..j]=remove
        refresh(function()
            local id=W.read()[k].id
            local label=id>0 and n.ReadAPI.Call(C_Item and C_Item.GetItemNameByID,id)
            local _,state
            if id>0 then _,state=W.itemState(id) end
            name:SetText(id>0 and ((label or "饰品").."  #"..id.."  ·  "..state) or "未添加")
            local edit=n.db.joint and not (hunter and n.preview)
            S.SetEnabled(remove,edit and id>0)
            S.SetEnabled(equip,edit);S.SetEnabled(controls.add,edit)
        end)
        monitor(W.spec(k))
    end
    c=pg.section("侧栏排列")
    for j=1,2 do
        local r=c.row(38)
        text(r,12,80,j==1 and "左侧" or "右侧")
        local function gap(delta)result(W.change("gap",j,n.Layout.Limit(W.read().gap[j]+delta,0,16)))end
        local dir=button(r,102,124,"",function()result(W.change("axis",j,1-W.read().axis[j]))end)
        local small=button(r,260,68,"减小",function()gap(-1)end)
        local label=text(r,340,74,"")
        local big=button(r,418,68,"增大",function()gap(1)end)
        refresh(function()
            local cfg=W.read()
            dir:SetText(cfg.axis[j]==1 and "纵向排列" or "横向排列")
            label:SetText("间距  "..cfg.gap[j])
            for _,v in ipairs({dir,small,big}) do S.SetEnabled(v,n.db.joint) end
        end)
    end
end
function n.BuildTrace(pg,add,updates)
    local R=n.Record
    local c=pg.section("本角色战斗记录")
    local state=add(c,"")
    local r=c.row(44)
    local function command(cmd)return function()R.command("trace "..cmd)end end
    local on=button(r,12,140,"",function()R.command(R.on() and "trace off" or "trace on")end)
    local mark=button(r,163,153,"标记当前时间",command("mark"))
    local clear=button(r,328,160,"清空记录",command("clear"))
    n.traceControls={toggle=on,mark=mark,clear=clear}
    updates[#updates+1]=function()
        on:SetText(R.on() and "停止记录" or "开始记录")
        state:SetText(R.state())
        clear:SetText(R.armed() and "确认清空" or "清空记录")
        S.SetEnabled(mark,R.on())
    end
    add(c,"默认关闭，保留角色之前的选择。开启后仅保存在本机，记录满后覆盖最早的内容。")
    add(c,"遇到异常可输入 /fcc trace mark。脱战后 /reload 写入本角色存档。")
    add(c,"记录包含技能编号、目标切换、施法结果和推荐依据。游戏控制的图标只能记录显示请求。")
end
