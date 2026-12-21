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
    function pg.section(title)
        if title then
            local heading=S.Heading(f.content,title,W)
            heading:SetPoint("TOPLEFT",f.content,"TOPLEFT",14,-pg.height-6)
            pg.height=pg.height+29
        end
        local card={frame=S.Panel(f.content,nil,"card"),height=4}
        card.frame:SetSize(W,4)
        card.frame:SetPoint("TOPLEFT",f.content,"TOPLEFT",14,-pg.height)
        pg.height=pg.height+14
        function card.row(h)
            local row=CreateFrame("Frame",nil,card.frame)
            row:SetSize(W,h)
            row:SetPoint("TOPLEFT",card.frame,"TOPLEFT",0,-card.height+2)
            card.height=card.height+h;pg.height=pg.height+h
            card.frame:SetHeight(card.height)
            return row
        end
        return card
    end
    return pg
end
local tips={
    SHAMAN="可断表示机会。需要专门负责打断时，开启保留震击。萨满的药水和符文提示暂未启用。",
    PALADIN="默认上方看圣印，左侧看目标审判，中央看下一步。防护默认保留审判。接手 /fcc take confirm，驱散 /fcc clean，治疗 /fcc heal。确认多目标安全、未铺奉献并能停留8秒后输入 /fcc area confirm，5秒内有效。/fcc cancel 取消。",
    DRUID="选「自动」跟随猫、熊和巨熊形态。手选后固定策略。治疗任务用 /fcc druid heal 或 /fcc druid hot，熊防护用 /fcc druid guard。"
}
function n.BuildLiveSettings(a)
    local win,selected
    local tabs,pages,refresh,controls={},{},{},{}
    local function show(i)
        selected=i;n.liveReset=nil;S.CloseDropdowns()
        for j,pg in ipairs(pages) do
            pg.frame:SetShown(j==i);tabs[j]:SetSelected(i==j)
        end
        pages[i].frame:SetVerticalScroll(0);pages[i].frame.UpdateBar()
        n.RefreshOptions()
    end
    local function option(card,o)
        local row=card.row(40)
        local key=o.key
        local function get() return n.db[key] end
        local function set(v) n.SetOption(key,v) end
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
    local function build()
        win=S.Panel(UIParent,"ForeverClassCueOptionsWindow","window")
        n.optionsWindow=win;n.optionControls=controls
        win:Hide();win:SetSize(760,560);win:SetPoint("CENTER");win:SetClampedToScreen(true)
        win:SetFrameStrata("DIALOG");win:EnableMouse(true);win:SetMovable(true)
        win:RegisterForDrag("LeftButton");win:SetScript("OnDragStart",function(self)self:StartMoving()end)
        win:SetScript("OnDragStop",function(self)self:StopMovingOrSizing();self:SetUserPlaced(false)end)
        win:SetScript("OnHide",function()S.CloseDropdowns();n.liveReset=nil end)
        if UISpecialFrames then table.insert(UISpecialFrames,"ForeverClassCueOptionsWindow") end
        local title=S.Text(win,"Forever Class Cue   /   "..n.layoutSchema.className.."    "..n.version,nil,"GameFontNormal")
        title:SetPoint("TOPLEFT",16,-12)
        S.CloseButton(win,function()win:Hide()end):SetPoint("TOPRIGHT",-4,-2)
        for i,text in ipairs(n.cuePages) do
            pages[i]=page(win)
            tabs[i]=S.NavButton(win,text,124,32,function()show(i)end)
            tabs[i]:SetPoint("TOPLEFT",8,-48-(i-1)*36)
        end
        n.optionsView={pages=pages,nav=tabs,showPage=show,page=function()return selected end}
        selected=1
        local c=pages[1].section("显示条件")
        option(c,{key="cueEnabled",label="启用本职业提示"})
        n.DefaultTiming(c,controls,refresh)
        addNote(c,"主技能使用默认条件。单独调整图标请到「监控与布局」。治疗和已确认的友方任务可在没有敌人时提示。")
        local basics={strategy=true,main=true,single=true,hold=true,status=true}
        selected=3
        local detail=pages[3].section(n.layoutSchema.className)
        local mapped={}
        for _,def in ipairs(n.Watch.list()) do
            if def[4] then mapped[def[4]]=def[1] end
        end
        for _,o in ipairs(a.options) do
            if n.active=="SHAMAN" and o.key=="items" then
                addNote(detail,"本版暂不提示萨满药水与符文。")
            elseif not mapped[o.key] or o.choices then
                option(basics[o.key] and c or detail,o)
            end
        end
        addNote(c,tips[n.active])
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
        controls.resetLayout=S.Button(row,"恢复布局",170,function()reset(true)end)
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
            controls.resetLayout:SetText(n.liveReset=="layout" and "确认恢复布局" or "恢复布局")
        end
        n.BuildProfiles(pages[5],addNote,refresh)
        n.BuildTrace(pages[6],addNote,refresh)
        c=pages[6].section("提示说明")
        addNote(c,"金色方标为建议动作，蓝色竖标为条件机会。灰色转圈为冷却，其他图标为独立状态。数字为层数或资源，R 表示技能等级。")
        addNote(c,"输入 /fcc status 看当前判断。战斗中重载或切换天赋，需等脱战后恢复。受限时保留已确认状态，不能验证就绪时不催按。")
        addNote(c,"恢复默认会重置当前方案的本职业选项与共享布局。其他职业的专属设置保留。")
        controls.reset=S.Button(c.row(44),"恢复默认",180,function()reset(false)end)
        controls.reset:SetPoint("LEFT",12,0)
        refresh[#refresh+1]=function()controls.reset:SetText(n.liveReset=="all" and "确认恢复默认" or "恢复默认")end
        for _,pg in ipairs(pages) do pg.frame.content:SetHeight(pg.height+12);pg.frame.UpdateBar() end
        selected=1
    end
    function n.RefreshOptions()
        if not win or not win:IsShown() or n.LayoutLockedByCombat() then return end
        for _,fn in ipairs(refresh) do fn() end
    end
    S.afterChange=n.RefreshOptions
    function n.OpenOptions()
        if n.LayoutLockedByCombat() then return false end
        if n.preview then n.FinishLive(false) end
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
