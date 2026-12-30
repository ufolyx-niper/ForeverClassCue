-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local S,P=n.Skin,n.Profiles
local W=586
local function addNote(card,text,_,font,min)
    local row=card.row(18+16*math.max(min or 1,math.ceil(#text/112)))
    local line=S.Text(row,text,W-24,font or "GameFontHighlightSmall")
    line:SetPoint("LEFT",row,"LEFT",12,0)
    return line
end
local function page(win)
    local pg={height=10}
    local f=S.ScrollArea(win,620,520,610)
    pg.frame=f;pg.scroll=f
    f:SetPoint("TOPLEFT",win,"TOPLEFT",140,-38)
    f:Hide()
    local cards={}
    function pg.section(title)
        local card={frame=S.Panel(f.content,nil,"card"),rows={}}
        cards[#cards+1]=card
        if title then card.heading=S.Heading(f.content,title,W) end
        card.frame:SetSize(W,4)
        function card.row(h,vis)
            local row=CreateFrame("Frame",nil,card.frame)
            row:SetSize(W,h)
            card.rows[#card.rows+1]={obj=row,h=h,vis=vis}
            return row
        end
        return card
    end
    -- The shared reminder list changes height when a player opens a row.
    -- Only move controls when the set of visible rows or their height changes.
    function pg.layout()
        local changed=not pg.laidOut
        for _,card in ipairs(cards) do
            for _,it in ipairs(card.rows) do
                local show=it.vis==nil or it.vis()
                if it.show~=show then it.show=show;changed=true end
            end
        end
        if not changed then return end
        pg.laidOut=true
        local y=10
        for _,card in ipairs(cards) do
            local any=false
            for _,it in ipairs(card.rows) do if it.show then any=true end end
            if card.heading then card.heading:SetShown(any) end
            card.frame:SetShown(any)
            if card.heading and any then
                card.heading:ClearAllPoints()
                card.heading:SetPoint("TOPLEFT",f.content,"TOPLEFT",14,-y-6)
                y=y+29
            end
            card.frame:ClearAllPoints()
            card.frame:SetPoint("TOPLEFT",f.content,"TOPLEFT",14,-y)
            card.y=y
            local h=4
            for _,it in ipairs(card.rows) do
                it.obj:SetShown(it.show)
                if it.show then
                    it.obj:ClearAllPoints()
                    it.obj:SetPoint("TOPLEFT",card.frame,"TOPLEFT",0,2-h)
                    h=h+it.h
                end
            end
            card.frame:SetHeight(h)
            if any then y=y+h+10 end
        end
        pg.height=y
        f.content:SetHeight(y+12)
        if f:GetVerticalScroll()>f:GetVerticalScrollRange() then f:SetVerticalScroll(f:GetVerticalScrollRange()) end
        f.UpdateBar()
    end
    return pg
end
local tips={
    MAGE="自动按天赋选常用法术。天赋不明确时用已学基础法术。彩色「下个」预告读条结束后的基础法术，金色方标表示当前可按。触发高亮独立显示，左侧看奥冲层数。",
    SHAMAN="可断表示机会。需要专门负责打断时，开启保留震击。萨满的药水和符文提示暂未启用。",
    PALADIN="默认上方看圣印，左侧看目标审判，中央看下一步。防护默认保留审判。基础和惩戒的普通审判默认在右，可换栏。双金标表示任选一招先按，再看另一招。治疗 /fcc heal。群攻安全、未铺奉献且能站满8秒时，/fcc area confirm 确认一次，5秒有效。惩戒单体也可确认。/fcc cancel 取消。",
    DRUID="选「自动」跟随猫、熊和巨熊形态。手选后固定策略。治疗任务用 /fcc druid heal 或 /fcc druid hot，熊防护用 /fcc druid guard。"
}
function n.BuildLiveSettings(a)
    local win,selected
    local tabs,pages,refresh,controls={},{},{},{}
    local function show(i)
        if selected~=i and n.TeamDebuffs and n.TeamDebuffs.edit then n.TeamDebuffs.finish(false) end
        selected=i;n.liveReset=nil;S.CloseDropdowns()
        for j,pg in ipairs(pages) do
            pg.frame:SetShown(j==i);tabs[j]:SetSelected(i==j)
        end
        pages[i].frame:SetVerticalScroll(0);pages[i].frame.UpdateBar()
        n.RefreshOptions()
    end
    local function option(card,o,visible)
        local row=card.row(40,visible)
        local key=o.key
        local function get()
            if o.timing then
                local v=n.Visibility.mode(n.db,key)
                if o.choices then return v end
                return v=="on"
            end
            return n.db[key]
        end
        local function set(v)
            if o.timing then n.Visibility.set(key,o.choices and v or v and "on" or "off")
            else n.SetOption(key,v) end
        end
        local ctrl
        if o.choices or o.min then
            S.Text(row,o.label,302):SetPoint("LEFT",row,"LEFT",12,0)
            if o.choices then
                local keys,names={},{}
                for _,p in ipairs(o.choices) do
                    names[p[1]]=p[2]
                    if key~="shield" or p[1]~="off" then keys[#keys+1]=p[1] end
                end
                ctrl=S.Dropdown(row,{w=216,get=get,set=set,values=function()return keys end,
                    show=function(v)return names[v] end})
            else
                ctrl=S.Slider(row,{lo=o.min,hi=o.max,step=o.step or 1,w=176,valueW=64,scroll=pages[selected or 1].frame,
                    fmt=o.fmt or "%d",get=get,set=set})
            end
            ctrl:SetPoint("RIGHT",row,"RIGHT",-12,0)
        else
            ctrl=S.Toggle(row,o.label,get,set,W,40,{labelW=W-65})
            ctrl:SetPoint("LEFT",row,"LEFT")
        end
        controls[key]=ctrl
        refresh[#refresh+1]=ctrl.Update
    end
    local function preparation(pg)
        local c=pg.section("开怪准备")
        option(c,{key="prepBar",label="显示脱战准备栏",timing=true})
        if n.prepOnly then option(c,{key="xpFood",label="未满 60 级提醒 5% 经验食物",timing=true}) end
        local roles={{"auto","自动"}}
        for _,role in ipairs(n.Consumables.source.classes[n.active].roles) do
            roles[#roles+1]={role:lower(),n.Consumables.roleNames[role]}
        end
        if #roles>2 then option(c,{key="prepRole",label="团本职责",timing=true,choices=roles}) end
        local choices={}
        for _,key in ipairs(n.Visibility.choices("raidFood")) do
            choices[#choices+1]={key,n.Consumables.stat[key] or "关闭"}
        end
        option(c,{key="raidFood",label="满级团本食物",timing=true,choices=choices})
        option(c,{key="raidFlask",label="满级团本合剂（任一种）",timing=true})
        option(c,{key="raidExtras",label="另查本职责的长期药剂和魂能",timing=true})
        option(c,{key="prepSize",label="准备图标大小",min=20,max=52})
        addNote(c,"职责不明时接受任一已知属性食物，不催补职责药剂。野德和增强可手选职责。增益无法确认时不报缺。")
        local line=c.row(42)
        controls.prepMove=S.Button(line,"预览并移动",155,function()n.EditLive()end)
        controls.prepMove:SetPoint("LEFT",12,0)
        controls.prepReset=S.Button(line,"恢复准备栏布局",185,function()
            if n.LayoutLockedByCombat() or n.preview then return end
            n.Preparation.reset();n.Profiles.Save();n.ApplyUI();n.RefreshOptions()
        end)
        controls.prepReset:SetPoint("LEFT",184,0)
        if n.prepOnly then
            controls.prepDefaults=S.Button(line,"恢复准备提醒",155,function()
                if n.LayoutLockedByCombat() or n.preview then return end
                for _,k in ipairs({"xpFood","prepBar","prepRole","raidFood","raidFlask","raidExtras"}) do
                    n.Visibility.assign(n.db,k,(k=="raidExtras" and "off" or (k=="prepRole" or k=="raidFood") and "auto" or "on"))
                end
                n.Profiles.Save();n.ApplyUI();n.RefreshOptions()
            end)
            controls.prepDefaults:SetPoint("LEFT",391,0)
            addNote(c,"本职业已启用准备提醒，暂未接入战斗循环。位置和大小跟随当前共享方案。")
        end
    end
    local function build()
        win=S.Panel(UIParent,"ForeverClassCueOptionsWindow","window")
        n.optionsWindow=win;n.optionControls=controls
        win:Hide();win:SetSize(760,560);win:SetPoint("CENTER");win:SetClampedToScreen(true)
        win:SetFrameStrata("DIALOG");win:EnableMouse(true);win:SetMovable(true)
        win:RegisterForDrag("LeftButton");win:SetScript("OnDragStart",function(self)self:StartMoving()end)
        win:SetScript("OnDragStop",function(self)self:StopMovingOrSizing();self:SetUserPlaced(false)end)
        win:SetScript("OnHide",function()S.CloseDropdowns();n.liveReset=nil;if n.TeamDebuffs and n.TeamDebuffs.edit then n.TeamDebuffs.finish(false) end end)
        if UISpecialFrames then table.insert(UISpecialFrames,"ForeverClassCueOptionsWindow") end
        local title=S.Text(win,"Forever Class Cue   /   "..n.layoutSchema.className.."    "..n.version,nil,"GameFontNormal")
        title:SetPoint("TOPLEFT",16,-12)
        S.CloseButton(win,function()win:Hide()end):SetPoint("TOPRIGHT",-4,-2)
        local lite=n.prepOnly and n.ManaDisplay.supports(n.active)
        local nav=lite and {"开怪准备","监控与布局","配置方案"} or n.prepOnly and {"开怪准备"} or n.cuePages
        for i,text in ipairs(nav) do
            pages[i]=page(win)
            tabs[i]=S.NavButton(win,text,124,32,function()show(i)end)
            tabs[i]:SetPoint("TOPLEFT",8,-48-(i-1)*36)
        end
        n.optionsView={pages=pages,nav=tabs,showPage=show,page=function()return selected end}
        selected=1
        if n.prepOnly then
            preparation(pages[1])
            if lite then
                n.ManaDisplay.menu(pages[2],refresh)
                if n.TeamDebuffs then
                    pcall(n.TeamDebuffs.entry,pages[2])
                    local go=pages[1].section("目标团队减益（试验）")
                    S.Button(go.row(40),"监控与布局",145,function()show(2)end):SetPoint("LEFT",12,0)
                end
                n.BuildProfiles(pages[3],addNote,refresh)
            elseif n.TeamDebuffs then pcall(n.TeamDebuffs.entry,pages[1]) end
            for _,pg in ipairs(pages) do pg.layout() end
            return
        end
        n.ManaDisplay.menu(pages[2],refresh)
        local c=pages[1].section("显示条件")
        option(c,{key="cueEnabled",label="职业提示"})
        n.DefaultTiming(c,controls,refresh)
        addNote(c,"主技能使用默认条件。单独调整图标请到「监控与布局」。治疗和已确认的友方任务可在没有敌人时提示。")
        local basics={strategy=true,main=true,single=true,hold=true,status=true}
        selected=3
        preparation(pages[3])
        local detail=pages[3].section(n.layoutSchema.className)
        local mapped={}
        for _,def in ipairs(n.Watch.list()) do
            if def[4] then mapped[def[4]]=def[1] end
        end
        local area,supply,expanded
        if n.active=="MAGE" then
            area=pages[1].section("群体循环")
            supply=pages[3].section("补给")
            local scope=addNote(supply,"",nil,nil,2)
            refresh[#refresh+1]=function()
                scope:SetText((n.db.allFights and "所有战斗" or "仅团本首领战").."提醒药水和符文。宝石可在所有战斗中提醒。")
            end
        end
        for _,o in ipairs(a.options) do
            if supply and o.section=="supply" then
                local key=o.key
                local basic=key=="gem" or key=="runes" or key=="bottle" or key=="evo"
                if key=="gemPrep" then
                    local row=supply.row(40)
                    local button
                    button=S.Button(row,"详细设置",156,function()
                        expanded=not expanded
                        S.CloseDropdowns()
                        button:SetText(expanded and "收起详细设置" or "详细设置")
                        pages[3].layout()
                    end)
                    button:SetPoint("LEFT",12,0)
                    controls.supplyDetails=button
                end
                option(supply,o,function()
                    local d=n.db
                    if basic then return true end
                    if not expanded then return false end
                    if key=="preferRune" then return d.runes and d.gem end
                    if key=="gemFirst" then return d.bottle and d.gem end
                    if key=="runeFloor" then return d.runes end
                    if key=="reserveStone" then return d.runes or d.gem end
                    if key=="allFights" then return d.runes or d.bottle end
                    return true
                end)
            elseif n.active=="SHAMAN" and o.key=="items" then
                addNote(detail,"本版暂不提示萨满药水与符文。")
            elseif not mapped[o.key] or o.choices then
                option(o.section=="area" and area or basics[o.key] and c or detail,o)
            end
        end
        if n.defaults.supplyMode then
            local card=pages[3].section("补给")
            option(card,{key="supplyMode",label="用法力格显示补给",choices={
                {"off","只显示资源"},{"raid","团本首领 · 药水"},{"raidRune","团本首领 · 药水和符文"},
                {"all","所有战斗 · 药水"},{"allRune","所有战斗 · 药水和符文"}}})
            addNote(card,(n.active=="DRUID" and "仅人形和枭兽形态。需开启状态显示。" or "需在监控页开启法力。")..
                "战斗中用补给提醒替代法力数值。符文要求生命至少 80% 且不低于 2000。")
        end
        addNote(c,tips[n.active])
        if n.active=="MAGE" then
            addNote(area,"蓝色近身、正面、选点均须自行确认范围与控怪。自动优先检测近身，位置不明用 /fcc area near 或 far 确认 8 秒，/fcc area cancel 撤销。/fcc toggle 或单体锁按键切换，离战复原。")
            addNote(detail,"在「循环」选择自动、奥术、火焰、冰霜或霜火。霜火需要手选，选回自动后按天赋判断。")
            addNote(detail,"在「监控与布局」移动触发格或关闭高亮。寒冰指看冰枪，升温三层看炎爆，连射看飞弹。高亮只提示触发，不会抢换正在连按的技能。")
            local links=detail.row(40)
            controls.mageStrategy=S.Button(links,"选择常用法术",168,function()show(1)end)
            controls.mageStrategy:SetPoint("LEFT",12,0)
            controls.mageWatch=S.Button(links,"调整法师提醒",168,function()show(2)end)
            controls.mageWatch:SetPoint("LEFT",192,0)
        end
        if a.capabilities and a.capabilities.mainHand then
            selected=2
            local card=pages[2].section("攻击计时")
            local expanded=false
            local function details() return expanded end
            option(card,{key="attackBar",label="显示主手攻击计时条"})
            local row=card.row(38)
            local adjust=S.Button(row,"调整",108,function() expanded=not expanded;n.RefreshOptions() end)
            controls.attackDetails=adjust
            adjust:SetPoint("RIGHT",row,"RIGHT",-12,0)
            local status=S.Text(row,"",444,"GameFontHighlightSmall")
            status:SetPoint("LEFT",row,"LEFT",12,0)
            option(card,{key="attackCombat",label="仅战斗中显示"},details)
            option(card,{key="attackText",label="显示主手剩余秒数"},details)
            for _,field in ipairs({{"attackWidth","长度"},{"attackHeight","粗细"},{"attackFont","文字大小"}}) do
                local range=n.liveOptionBounds[field[1]]
                option(card,{key=field[1],label=field[2],min=range[1],max=range[2]},details)
            end
            refresh[#refresh+1]=function()
                adjust:SetText(expanded and "收起" or "调整")
                status:SetText(n.attackFault and "无法使用当前客户端的平砍计时" or
                    not n.db.attackBar and "已关闭" or (n.db.attackCombat and "仅战斗中" or "战斗内外")..
                    " · 确认主手挥击后显示，计时结束收起")
                for _,key in ipairs({"attackCombat","attackText","attackWidth","attackHeight","attackFont"}) do
                    S.SetEnabled(controls[key],n.db.attackBar and not n.preview)
                end
                S.SetEnabled(controls.attackBar,not n.preview)
            end
            selected=3
        end
        n.BuildWatch(pages[2],addNote,refresh)
        for key,k in pairs(mapped) do
            if not controls[key] then controls[key]=n.watchControls[k].toggle end
        end
        if controls.shield then
            addNote(detail,"在「监控与布局」开启护盾后，可选择护盾类型。")
            refresh[#refresh+1]=function()S.SetEnabled(controls.shield,n.db.shield~="off")end
        end
        selected=4
        c=pages[4].section("统一布局")
        n.MotionSetting(c,controls,refresh)
        option(c,{key="cueLabels",label="显示技能短名称"})
        local row=c.row(44)
        controls.edit=n.watchControls.edit
        local function reset(layout)
            local scope=layout and "layout" or "all"
            if n.liveReset==scope then n.liveReset=nil;n.ResetLive(layout)
            else n.liveReset=scope;n.RefreshOptions() end
        end
        controls.resetLayout=S.Button(row,"恢复默认布局",170,function()reset(true)end)
        controls.resetLayout:SetPoint("LEFT",12,0)
        addNote(c,"在「监控与布局」点「预览并移动」，拖动标题或主图标移动整组。拖动行手柄分离模块，拖动图标排序或换栏。右键可以调整单项。位置与方向按方案共享。")
        for _,o in ipairs({
            {"jointScale","整体缩放",70,140,"%d%%"},{"mainSize","主图标",24,160},
            {"cueSpacing","基础间距",4,12},{"stingSize","左右图标",16,128},
            {"topSize","状态与资源图标",16,72}
        }) do option(c,{key=o[1],label=o[2],min=o[3],max=o[4],fmt=o[5] or "%d px"}) end
        addNote(c,n.Layout.burstNote().."拖到其他栏后可单独调整大小。")
        local warn=addNote(c,"",nil,"GameFontHighlightSmall",2)
        refresh[#refresh+1]=function()
            warn:SetText(n.cue and (n.Layout.Warn(n.db,n.cue).."\n"..(n.Layout.mergeNote(n.cue) or "")) or "")
            controls.resetLayout:SetText(n.liveReset=="layout" and "确认恢复默认布局" or "恢复默认布局")
        end
        n.BuildProfiles(pages[5],addNote,refresh)
        n.BuildTrace(pages[6],addNote,refresh)
        c=pages[6].section("提示说明")
        addNote(c,"金色方标为建议动作，蓝色竖标为条件机会。灰色转圈为冷却，其他图标为独立状态。数字为层数或资源，R 表示技能等级。")
        addNote(c,"输入 /fcc status 看当前判断。战斗中重载或切换天赋，需等脱战后恢复。受限时保留已确认状态，不能验证就绪时不催按。")
        c=pages[5].section("恢复默认")
        addNote(c,"恢复默认会重置当前方案的本职业选项与共享布局。其他职业的专属设置保留。")
        controls.reset=S.Button(c.row(44),"重置职业设置和共享布局",250,function()reset(false)end)
        controls.reset:SetPoint("LEFT",12,0)
        refresh[#refresh+1]=function()controls.reset:SetText(n.liveReset=="all" and "确认重置职业设置和共享布局" or "重置职业设置和共享布局")end
        for _,pg in ipairs(pages) do pg.layout() end
        selected=1
    end
    function n.RefreshOptions()
        if n.TeamDebuffs then n.TeamDebuffs.refresh() end
        if not win or not win:IsShown() or n.LayoutLockedByCombat() then return end
        for _,fn in ipairs(refresh) do fn() end
        for _,pg in ipairs(pages) do pg.layout() end
    end
    S.afterChange=n.RefreshOptions
    function n.OpenOptions()
        if n.LayoutLockedByCombat() then return false end
        if n.preview then n.FinishLive(false) end
        if n.ManaDisplay.class then n.ManaDisplay.ensure() end
        if not win then build() end
        win:SetScale(math.min(1,(UIParent:GetWidth()-24)/760,(UIParent:GetHeight()-24)/560))
        win:Show();win:Raise();show(selected)
        return true
    end
    local panel=CreateFrame("Frame",nil,UIParent)
    panel:Hide()
    n.optionsLauncher=panel
    S.Text(panel,"Forever Class Cue  "..n.version,nil,"GameFontNormalLarge"):SetPoint("TOPLEFT",16,-16)
    panel.open=S.Button(panel,"打开设置",160,function()
        if n.LayoutLockedByCombat() then return end
        if SettingsPanel and SettingsPanel.Close and SettingsPanel:IsShown() then pcall(SettingsPanel.Close,SettingsPanel,true) end
        n.OpenOptions()
    end)
    panel.open:SetPoint("TOPLEFT",16,-54)
    local ok=pcall(function()
        local category=Settings.RegisterCanvasLayoutCategory(panel,"Forever Class Cue")
        Settings.RegisterAddOnCategory(category);n.optionsCategory=category:GetID()
    end)
    if not ok then n.optionsCategory=nil end
    panel:Hide()
end
