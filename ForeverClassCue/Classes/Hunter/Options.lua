-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Options",function(...)
local _,ns=...
local S=ns.Skin
local C=S.C
local rules=ns.OptionRules
local enums,groupedFields,Combat,Refresh=rules.enums,rules.groupedFields,rules.Combat,rules.Refresh
local labels={foodKind={either="敏捷或暴击",agi="仅敏捷",crit="仅暴击"},
    rangeStyle={arrows="红框＋方向箭头",frame="仅红框",words="红框＋英文短词"},
    runeFirst={demon="恶魔符文",dark="黑暗符文"},
    spec={auto="自动识别",bm="兽王",mm="射击",sv="生存"},
    targets={[0]="自动估算",[1]="强制单体",[3]="强制 3 个以上",[6]="强制 6 个以上"},
    markReminder={off="关闭",priority="精英与首领",all="所有敌对目标"},
    trackingSide={right="主图标右侧",left="主图标左侧"},
    burstDirection={right="向右展开",left="向左展开"},
}
ns.optionEnums=enums
------------------------------------------------------------------ positioning toolbar

local win
local editBar
local snapshot
function ns.BeginPositionEdit(previewOnly)
    if ns.positioning then return end
    local d=ns.db
    -- Preview only borrows the lock. A later unlock starts the actual
    -- position transaction from the dimensions the player just chose.
    snapshot=snapshot or {locked=d.locked}
    if previewOnly then return end
    if d.joint then snapshot.modules=ns.Layout.Copy(d.modules) end
    snapshot.watch=d.watch or ""
    snapshot.watchLegacy=d.watchLegacy==true
    snapshot.prepAuto=d.prepAuto==true
    snapshot.groupLayoutVersion=d.groupLayoutVersion
    snapshot.auxiliaryLayoutVersion=d.auxiliaryLayoutVersion
    for _,key in ipairs(ns.layoutKeys) do snapshot[key]=d[key] end
end
function ns.CommitPositionEdit()
    if not snapshot or not ns.positioning or Combat() then return false end
    ns.db.locked=true
    snapshot=nil
    ns.positioning=nil
    return true
end
function ns.RollbackPosition()
    if ns.Editor then ns.Editor.Close() end
    if snapshot then
        ns.restoreLayout=true
        for key,v in pairs(snapshot) do ns.db[key]=v end
        snapshot=nil
    end
    ns.preview=false
    ns.positioning=nil
end
function ns.CancelPositionEdit()
    if not snapshot or Combat() then return end
    ns.EndPreview()
    ns.restoreLayout=nil
    Refresh()
end
function ns.RefreshEditControls()
    if not editBar and ns.preview then
        editBar=S.Panel(UIParent,"ForeverClassCueEditControls","window")
        editBar:Hide();editBar:SetSize(374,36);S.AnchorEditBar(editBar)
        editBar:SetFrameStrata("FULLSCREEN_DIALOG");editBar:SetClampedToScreen(true)
        editBar.done=S.Button(editBar,"保存并锁定",140,function()
            if ns.positioning then ns.FinishPreview() else ns.StartPositioning() end
        end)
        editBar.done:SetPoint("LEFT",editBar,"LEFT",6,0)
        editBar.settings=S.Button(editBar,"返回设置",112,function()
            if ns.Editor then ns.Editor.Close() end
            if ns.OpenOptions() then
                for i,title in ipairs(ns.cuePages) do
                    if title=="外观" then ns.optionsView.showPage(i);break end
                end
            end
        end)
        editBar.settings:SetPoint("LEFT",editBar.done,"RIGHT",6,0)
        editBar.cancel=S.Button(editBar,"取消",98,ns.CancelPositionEdit)
        editBar.cancel:SetPoint("LEFT",editBar.settings,"RIGHT",6,0)
        editBar.scope=S.Text(editBar,"",540,"GameFontHighlightSmall","CENTER")
        S.OneLine(editBar.scope)
        editBar.scope:SetPoint("TOP",editBar,"BOTTOM",0,-5)
        editBar.warning=S.Text(editBar,"",480,"GameFontHighlightSmall")
        editBar.warning:SetPoint("TOP",editBar,"BOTTOM",0,-24)
        S.Paint(editBar.warning,C.warn)
        ns.editControls=editBar
    end
    if editBar then
        editBar:SetShown(ns.preview==true and not Combat())
        if ns.preview and editBar.lastCue~=ns.cue then
            editBar.lastCue=ns.cue
            local msg=ns.LayoutAlert(ns.db,ns.cue)
            local warn=msg:find("可能重叠",1,true) and msg or ""
            if ns.TeamDebuffs then
                local ok,extra=pcall(ns.TeamDebuffs.warning)
                if ok and extra and not warn:find(extra,1,true) then warn=warn.." 可能重叠："..extra end
            end
            local note=ns.Layout.mergeNote(ns.cue)
            if note then warn=warn=="" and note or warn.."\n"..note end
            editBar.warning:SetText(warn)
        end
        if ns.preview then
            local help=ns.editorHelp or (ns.positioning and (ns.cue and "拖动标题或主技能移动整组，右键打开模块设置" or "独立布局，可分别拖动") or "仅预览，点击编辑布局开始调整")
            editBar.scope:SetText("方案 "..(ns.Profiles.current or "默认").."  ·  "..help)
        end
        editBar.done:SetText(ns.positioning and "保存并锁定" or "编辑布局")
        editBar.cancel:SetText(ns.positioning and "取消" or "结束预览")
    end
end
local function CloseGameSettings()
    if SettingsPanel and type(SettingsPanel.Close)=="function" and SettingsPanel:IsShown() then
        pcall(SettingsPanel.Close,SettingsPanel,true)
    end
end
function ns.StartPositioning()
    if Combat() then return false end
    ns.layoutArmed=nil
    ns.BeginPositionEdit()
    ns.positioning=true;ns.db.locked=false;ns.preview=true
    if win then win:Hide() end
    if ns.ApplyUI then ns.ApplyUI() end
    ns.RefreshOptions()
    CloseGameSettings()
    return true
end

------------------------------------------------------------------ the window: layout helpers

local WIN_W,WIN_H=760,560
local TOP_H,NAV_W=36,140
local PAGE_W,PAGE_H=WIN_W-NAV_W,WIN_H-TOP_H      -- the area of a page: 620 x 524
local CW=586                                     -- width of a card
local PX=14                                      -- distance of the cards from the left edge of the page
local SWITCH_W=32
local SLIDER_W,VALUE_W=190,52
local DROP_W=200

local controls={}            -- by setting key, plus the buttons and the status texts
local refreshers={}          -- functions that make a control show the saved value; they never write
local enableRules={}         -- { control, function returning whether it can be used now }
local pages,navButtons={}, {}
local currentPage=1          -- remembered for the session only
local PAGE_TITLES=ns.cuePages

-- About the width a text takes (13 pixels a Chinese character, 6.6 a Latin one), for the height of a row.
local function textWidth(str)
    local w=0
    for i=1,#str do
        local b=str:byte(i)
        if b<128 then w=w+6.6 elseif b>=224 then w=w+13 elseif b>=192 then w=w+8 end
    end
    return w
end
local function lines(text,width) return math.max(1,math.ceil(textWidth(text or "")/width)) end

-- A card: a panel with rows stacked from the top, a thin line between two shown rows. A row with a vis() function shows only
-- while that returns true and the rest closes the gap. The position and the height of every row are kept (it.y, it.h) so that
-- a test can check that the rows do not overlap.
local function newCard(parent)
    local cd={rows={},seps={}}
    cd.frame=S.Panel(parent,nil,"card")
    cd.frame:SetSize(CW,20)
    function cd.add(obj,h,vis)
        cd.rows[#cd.rows+1]={obj=obj,h=h,vis=vis}
        return obj
    end
    function cd.row(h,vis)
        local r=CreateFrame("Frame",nil,cd.frame)
        r:SetSize(CW,h)
        return cd.add(r,h,vis)
    end
    function cd.layout()
        local y,n,any=-2,0,false
        for _,it in ipairs(cd.rows) do
            if it.vis==nil or it.vis() then
                if any then
                    n=n+1
                    local sep=cd.seps[n]
                    if not sep then
                        sep=cd.frame:CreateTexture(nil,"ARTWORK")
                        S.Colour(sep,{1,1,1},0.05)
                        sep:SetHeight(1)
                        cd.seps[n]=sep
                    end
                    sep:ClearAllPoints()
                    sep:SetPoint("TOPLEFT",cd.frame,"TOPLEFT",12,y)
                    sep:SetPoint("TOPRIGHT",cd.frame,"TOPRIGHT",-12,y)
                    sep:Show()
                end
                it.obj:ClearAllPoints()
                it.obj:SetPoint("TOPLEFT",cd.frame,"TOPLEFT",0,y)
                it.obj:Show()
                it.y=y
                y=y-it.h
                any=true
            else
                it.obj:Hide()
                it.y=nil
            end
        end
        for i=n+1,#cd.seps do cd.seps[i]:Hide() end
        cd.h=-y+2
        cd.frame:SetHeight(cd.h)
    end
    return cd
end

-- A page: a scroll area at the right of the navigation. Items are laid out top to bottom.
local function newPage(index)
    local pg={index=index,items={},cards={}}
    pg.scroll=S.ScrollArea(win,PAGE_W,PAGE_H,PAGE_W-10)
    pg.frame=pg.scroll
    pg.content=pg.scroll.content
    pg.frame:SetPoint("TOPLEFT",win,"TOPLEFT",NAV_W,-TOP_H)
    pg.frame:Hide()
    function pg.add(obj,x,h,vis,dy)
        local it={obj=obj,x=x or PX,h=h,vis=vis,dy=dy or 0}
        pg.items[#pg.items+1]=it
        return it
    end
    -- a card, with a heading above it when title is given
    function pg.section(title)
        if title then
            local t=S.Heading(pg.content,title,CW)
            pg.add(t,PX+2,30,nil,-8)
        end
        local cd=newCard(pg.content)
        cd.page=pg
        pg.add(cd.frame,PX,0).card=cd
        pg.cards[#pg.cards+1]=cd
        return cd
    end
    -- which optional rows show now; the page is laid out again only when this changes, so a control is never re-anchored
    -- while it is being dragged
    function pg.signature()
        local sig={}
        for _,cd in ipairs(pg.cards) do
            for _,it in ipairs(cd.rows) do if it.vis then sig[#sig+1]=it.vis() and "1" or "0" end end
        end
        return table.concat(sig)
    end
    function pg.layout()
        pg.laidOut=pg.signature()
        local y=-6
        for _,it in ipairs(pg.items) do
            if it.vis==nil or it.vis() then
                if it.card then it.card.layout();it.h=it.card.h+14 end
                it.obj:ClearAllPoints()
                it.obj:SetPoint("TOPLEFT",pg.content,"TOPLEFT",it.x,y+it.dy)
                it.obj:Show()
                it.y=y
                y=y-it.h
            else
                it.obj:Hide()
                it.y=nil
            end
        end
        pg.height=-y+10
        pg.content:SetHeight(pg.height)
        pg.scroll.UpdateBar()
    end
    return pg
end

-- Whether a control can be used now: a layout control never in combat, and when() where given.
local function rule(ctrl,layout,when,key)
    local reminder=ns.IsReminderField(key)
    if not layout and not when and not groupedFields[key] and not reminder then return end
    enableRules[#enableRules+1]={ctrl,function()
        if reminder and ns.ReminderLocked(key) then return false end
        if (layout or (ns.db.joint and groupedFields[key])) and Combat() then return false end
        return when==nil or when()==true
    end}
end

-- A row of a card with a text on the left and room for a control (dw wide) on the right.
local function labelRow(cd,text,dw)
    local lw=CW-24-dw-12
    local h=math.max(40,14*lines(text,lw)+20)
    local row=cd.row(h)
    local l=S.Text(row,text,lw)
    l:SetPoint("LEFT",row,"LEFT",12,0)
    return row,l
end

local function addToggle(cd,key,text,layout,when)
    local lw=CW-12-12-SWITCH_W-12
    local h=math.max(36,14*lines(text,lw)+20)
    local b=S.Toggle(cd.frame,text,function() return ns.db[key]==true end,function(v) ns.SetOption(key,v) end,CW,h,{labelW=lw})
    refreshers[#refreshers+1]=b.Update
    cd.add(b,h)
    controls[key]=b
    rule(b,layout,when,key)
    return b
end

local function addSlider(cd,key,text,lo,hi,fmt,layout,when,scale,step)
    scale=scale or 1
    local row=labelRow(cd,text,SLIDER_W+8+VALUE_W)
    local c=S.Slider(row,{lo=lo,hi=hi,step=step or 1,w=SLIDER_W,valueW=VALUE_W,fmt=fmt,scroll=cd.page.scroll,
        get=function()
            if ns.db.joint then
                if key=="burstSize" then return ns.Layout.burstSize end
                if key=="trueshotSize" then return ns.IconSide("trueshot",ns.Layout.burstSize) end
                if key=="burstSpacing" then return ns.Layout.burstGap end
            end
            return ns.db[key]/scale
        end,set=function(v)
            ns.SetOption(key,scale==1 and v or math.floor(v*scale+.5))
        end})
    c:SetPoint("RIGHT",row,"RIGHT",-12,0)
    refreshers[#refreshers+1]=c.Update
    controls[key]=c
    rule(c,layout,when)
    return c
end

local function addDropdown(cd,key,text,layout,when)
    local row=labelRow(cd,text,DROP_W)
    local d=S.Dropdown(row,{w=DROP_W,values=function() return enums[key] end,
        get=function() return ns.db[key] end,set=function(v) ns.SetOption(key,v) end,
        show=function(v) return labels[key][v] or tostring(v) end})
    d:SetPoint("RIGHT",row,"RIGHT",-12,0)
    refreshers[#refreshers+1]=d.Update
    controls[key]=d
    rule(d,layout,when,key)
    return d
end

-- A whole number typed by hand. Enter or leaving the box saves it; text that is not a valid value puts the saved one back.
local function addNumber(cd,key,text,when)
    local row=labelRow(cd,text,120)
    local f
    f=S.Input(row,120,24,"",nil,function(typed)
        local n=tonumber(typed)
        if n then ns.SetOption(key,n) end
        ns.RefreshOptions()
    end,function() f.eb:SetText(tostring(ns.db[key])) end)
    f:SetPoint("RIGHT",row,"RIGHT",-12,0)
    refreshers[#refreshers+1]=function() f.SetValue(tostring(ns.db[key])) end
    controls[key]=f
    rule(f,false,when)
    return f
end

-- A line of text in the card (grey unless a font is given). minLines keeps room for a text that changes.
local function addNote(cd,text,vis,font,minLines)
    local lw=CW-24
    local row=cd.row(14*math.max(minLines or 1,lines(text,lw))+16,vis)
    local l=S.Text(row,text,lw,font or "GameFontDisableSmall")
    l:SetPoint("LEFT",row,"LEFT",12,0)
    return l,row
end

------------------------------------------------------------------ the pages

local function stingStatusText()
    return ns.stingConflict and "旧 Serpent Sting Hint 正在运行：内置监控已暂停，请停用旧插件并 /reload。"
        or ns.stingUnsupported and "当前客户端原生减益接口不可用，毒蛇监控已停用；常规循环不受影响。"
        or ns.stingInitialized and not ns.stingEstimatorReady and "可显示已有钉刺，但健康曲线接口不可用，无法估算补钉刺提醒。"
        or ns.glowUnavailable and "原生发光模板不可用：普通图标照常提醒，条件不变。"
        or "灰色转圈表示已有您的钉刺。是否提醒补放取决于存活时间或开怪血量。"
end

local function buildRotation(pg)
    local cd=pg.section()
    addToggle(cd,"enabled","职业提示")
    addNote(cd,"关闭提示不影响诊断记录。")
    ns.DefaultTiming(cd,controls,refreshers)
    addNote(cd,"主技能和射程提示使用默认条件。单独调整图标请到「监控与布局」。")
    addDropdown(cd,"spec","专精")
    addDropdown(cd,"targets","目标数量")
    addNote(cd,"自动估算无法判断敌人间距。按键设置中可绑定「切换临时单体锁定」，或输入 /fcc toggle。再次切换恢复原模式。")
    addToggle(cd,"mmSniper","允许提示狙击")
    addToggle(cd,"aoeVolley","多目标时提示乱射")
    addNote(cd,"关闭时主图标不提示乱射，由您自行判断何时施放。")
    addToggle(cd,"rangeAlert","主图标射程警告")
    addDropdown(cd,"rangeStyle","射程警告样式",false,function() return ns.db.rangeAlert end)
    addToggle(cd,"rangeSound","战斗中射程异常持续 1 秒时播放提示音",false,function() return ns.db.rangeAlert end)
    addNote(cd,"上箭头或 IN 提示靠近，下箭头或 OUT 提示后退。上下双箭头或 RANGE 表示需要调整距离，方向未确认。")
    addToggle(cd,"cueLabels","显示技能名")
    addToggle(cd,"previewNumbers","显示等待秒数")
    cd=pg.section()
    addNote(cd,"彩色图标表示下一次出手施放的技能，图标上的遮罩表示还需等待。灰色图标带倒数，表示当前没有技能转好，显示的是最快转好的一个。",nil,"GameFontHighlightSmall")
end

local function buildReminders(pg)
    local cd=pg.section("团本战斗")
    addSlider(cd,"airSize","风之优雅图标大小",20,80,"%d px",true,function() return ns.db.airCombat end)
    addNote(cd,"团内有在线且存活的萨满时检查。图标表示未受益，可能是走出范围或没有放图腾。")
    cd=pg.section("开怪准备")
    addToggle(cd,"prepPanel","脱战时用图标显示缺项")
    addSlider(cd,"prepSize","准备图标大小",20,52,"%d px",true,function() return ns.db.prepPanel end)
    addNote(cd,"红框为饰品，金框为消耗品，蓝框为团队增益。鼠标悬停可查看名称。")
    addToggle(cd,"prepCheck","就位确认时在本地聊天栏提醒")
    addNote(cd,"输入 /fcc buffs 手动检查。统一布局中，准备栏可独立拖动，风之优雅跟随主技能。独立布局中两者共用位置。")
    addToggle(cd,"checkCarrot","下马后检查棍子上的胡萝卜")
    addToggle(cd,"checkEmpty","检查空饰品栏")
    addToggle(cd,"checkMongoose","猫鼬药剂")
    addToggle(cd,"checkFood","食物增益")
    addDropdown(cd,"foodKind","食物类型",false,function() return ns.db.checkFood end)
    addToggle(cd,"checkMight","魂能之击")
    addToggle(cd,"checkFlask","合剂（任一种）")
    addNote(cd,"团本食物仍按所选属性检查。经验食物在「循环」单独开关，野外和副本共用准备栏。")
    addToggle(cd,"checkOil","主手法力之油")
    addToggle(cd,"checkScorp","蝎粉（厚甲蝎之击）")
    addToggle(cd,"checkAir","脱战检查风之优雅")
    addToggle(cd,"checkWild","野性印记或野性赐福")
    addToggle(cd,"checkKings","王者祝福")
    addToggle(cd,"checkPack","兽群领袖")
    addNote(cd,"王者祝福和兽群领袖仅在本团脱战时获得过才检查。无法确认的项目可用 /fcc buffs 查看。")
    cd=pg.section("猎人印记")
    local markOn=function() return ns.db.markReminder~="off" end
    local scope=addDropdown(cd,"markReminder","提醒范围",false,markOn)
    scope.o.values=function()return {"priority","all"} end
    local lead=addSlider(cd,"markLead","印记到期前提醒",0,15,"%d 秒",false,markOn)
    refreshers[#refreshers+1]=function() if ns.db.markLead==0 then lead.valueText:SetText("关闭") end end
    addToggle(cd,"markOnce","已上印记后，本场战斗切换目标不再提醒",false,markOn)
    addNote(cd,"在「监控与布局」开启印记。将到期时只显示可确认的倒计时，不发光。")

    cd=pg.section("毒蛇钉刺")
    local function stingOn() return ns.db.stingEnabled end
    addToggle(cd,"stingIdle","无需补钉刺时保留灰色图标",false,stingOn)
    addSlider(cd,"stingRefreshTime","预计存活时间下限，秒",1,60,"%d 秒",false,stingOn)
    addToggle(cd,"stingOpening","无法估算存活时间时参考开怪血量",false,stingOn)
    addNumber(cd,"stingOpeningHealth","开怪血量下限",function() return ns.db.stingEnabled and ns.db.stingOpening==true end)
    addToggle(cd,"stingSkipElementals","跳过元素生物",false,stingOn)
    controls.stingStatus=addNote(cd,stingStatusText(),nil,nil,2)
    refreshers[#refreshers+1]=function() controls.stingStatus:SetText(stingStatusText()) end

    cd=pg.section("雄鹰计时条")
    pg.hawkHeading=pg.items[#pg.items-1]
    local hawkOn=function() return ns.db.hawkBars==true end
    addToggle(cd,"hawkBars","显示雄鹰计时条")
    addSlider(cd,"hawkWidth","计时条长度",80,400,"%d px",true,hawkOn)
    addSlider(cd,"hawkHeight","计时条高度",3,40,"%d px",true,hawkOn)
    addSlider(cd,"hawkFont","文字大小",8,24,"%d px",true,hawkOn)
    addNote(cd,"每只雄鹰一条，显示剩余秒数，最多两条。没有雄鹰时隐藏。")

    cd=pg.section("攻击计时")
    pg.attackHeading=pg.items[#pg.items-1]
    local function rangedOn() return ns.db.swingBar==true end
    local function swingOn() return rangedOn() or ns.MainHandEnabled(ns.db) end
    local function editable() return not ns.preview and not ns.positioning and not Combat() end
    addToggle(cd,"swingBar","显示远程平射计时条",true,editable)
    local melee=S.Toggle(cd.frame,"显示主手平砍计时条",function() return ns.MainHandEnabled(ns.db) end,
        function(v) if editable() then ns.Visibility.set("mainHandLook",v and "on" or "off") end end,CW,36)
    cd.add(melee,36)
    controls.mainHandLook=melee
    refreshers[#refreshers+1]=melee.Update
    rule(melee,true,editable,"mainHandLook")
    addToggle(cd,"swingCombat","仅战斗中显示",false,swingOn)
    addNote(cd,"两条都开时，平射在上，主手平砍在下。主手条在确认挥击后显示，计时结束自动隐藏。")
    addToggle(cd,"swingText","显示计时文字",false,swingOn)
    addToggle(cd,"swingStill","平射停步提示",false,rangedOn)
    addToggle(cd,"swingSound","移动延误平射时播放一次提示音",false,function() return rangedOn() and ns.db.swingStill end)
    addSlider(cd,"swingWidth","计时条长度",80,400,"%d px",true,swingOn)
    addSlider(cd,"swingHeight","计时条高度",3,40,"%d px",true,swingOn)
    addSlider(cd,"swingFont","文字大小",8,24,"%d px",true,swingOn)
    addNote(cd,"平射条的白线标出停步位置。灰蓝色可移动，黄色需站定，红色表示移动延误，灰色表示尚未射出。提示音只在战斗中播放。")
    addNote(cd,"统一布局中雄鹰条跟随主技能，两条攻击计时一起拖动。粗细小于文字时，文字显示在条的下方。")

    cd=pg.section("补给")
    local runeOn=function() return ns.db.manaRune==true end
    addToggle(cd,"manaPotion","法力药水")
    addToggle(cd,"manaRune","恶魔符文或黑暗符文")
    addDropdown(cd,"runeFirst","两种符文都有时优先",false,runeOn)
    addSlider(cd,"runeHealth","符文最低生命值比例",70,100,"%d%%",false,runeOn)
    local fights=addToggle(cd,"allFights","所有战斗都提醒",false,function() return ns.db.manaPotion or ns.db.manaRune end)
    refreshers[#refreshers+1]=function()
        fights.label:SetText("所有战斗都提醒    ·    补给范围："..(ns.db.allFights and "所有战斗" or "仅团本首领战"))
    end

end

local function buildLook(pg)
    local cd=pg.section()
    ns.MotionSetting(cd,controls,refreshers)
    local row=cd.row(44)
    local function layoutButton(name,text,w,fn,after)
        local b=S.Button(row,text,w,fn)
        if after then b:SetPoint("LEFT",after,"RIGHT",8,0) else b:SetPoint("LEFT",row,"LEFT",12,0) end
        controls[name]=b
        rule(b,true,function()
            if name=="arrange" then return not ns.db.joint end
            if name=="layoutReset" then return not ns.preview end
            if name=="preview" then return not ns.positioning end
            return true
        end)
        return b
    end
    local b=layoutButton("position","编辑布局",110,function() ns.StartPositioning() end)
    b=layoutButton("preview","预览效果",110,function()
        ns.layoutArmed=nil
        if ns.TogglePreview then ns.TogglePreview() end
        ns.RefreshOptions()
    end,b)
    b=layoutButton("arrange","爆发栏移至主图标下方",190,function() ns.ArrangeSmallIcons() end,b)
    local reset=layoutButton("layoutReset","恢复默认布局",110,function()
        if not ns.layoutArmed then ns.layoutArmed=true;ns.RefreshOptions();return end
        ns.layoutArmed=nil;ns.ResetLayout()
    end,b)
    refreshers[#refreshers+1]=function()
        controls.arrange:SetShown(not ns.db.joint)
        reset:ClearAllPoints()
        reset:SetPoint("LEFT",ns.db.joint and controls.preview or controls.arrange,"RIGHT",8,0)
        reset:SetText(ns.layoutArmed and "确认恢复布局" or "恢复默认布局")
        controls.position:SetText(ns.positioning and "继续编辑" or "编辑布局")
        controls.preview:SetText(ns.positioning and "编辑中" or ns.preview and "结束预览" or "预览效果")
    end
    addNote(cd,"恢复默认布局会重置当前方案的共用布局与本职业排列，保留技能开关。")
    controls.layoutStatus=addNote(cd,"战斗中无法调整布局或改变统一布局的槽位。",Combat,"GameFontHighlightSmall")
    S.Paint(controls.layoutStatus,C.warn)
    local function notEditing() return not ns.preview end
    addToggle(cd,"locked","锁定位置",true,notEditing)
    addToggle(cd,"joint","使用团本统一布局",true,notEditing)
    addNote(cd,"统一布局中拖动主技能移动整组，拖动模块手柄换位，拖动图标调整顺序。右键可独立显示模块。恢复默认布局会影响共用此方案的角色。")
    local function joint() return ns.db.joint end
    local hint=addNote(cd,"",joint,"GameFontHighlightSmall",3)
    refreshers[#refreshers+1]=function() hint:SetText(ns.LayoutAlert(ns.db,ns.cue).."\n"..(ns.Layout.mergeNote(ns.cue) or "")) end
    addSlider(cd,"jointScale","统一布局缩放",70,140,"%d%%",true,joint)
    addSlider(cd,"cueSpacing","基础间距（不含爆发栏）",4,12,"%d",true,joint)
    addNote(cd,ns.Layout.burstNote().."爆发栏外可单独调节大小。",joint)

    cd=pg.section()
    addSlider(cd,"mainSize","主图标大小",24,160,"%d px",true)
    addSlider(cd,"previewFontSize","等待数字字号",10,48,"%d px",true,function() return ns.db.previewNumbers end)
    addSlider(cd,"burstSize","爆发大小（独立布局）",12,96,"%d px",true,function() return not ns.db.joint and ns.db.cooldowns end)
    addSlider(cd,"burstSpacing","爆发栏间距",0,40,"%d px",true,function() return not ns.db.joint and ns.db.cooldowns end)
    addDropdown(cd,"burstDirection","爆发栏展开方向",true,function() return not ns.db.joint end)
    addSlider(cd,"stingSize","钉刺大小（统一布局同步印记）",16,128,"%d px",true,function() return ns.db.stingEnabled or (ns.db.joint and ns.db.markReminder~="off") end)
    addSlider(cd,"trueshotSize","强击大小（独立布局）",16,128,"%d px",true,function() return not ns.db.joint and ns.db.trueshotReminder end)
    addSlider(cd,"manaSize","补蓝图标大小",24,72,"%d px",true,function() return ns.db.manaPotion or ns.db.manaRune end)
    addSlider(cd,"manaGap","补蓝图标与主图标间距",0,80,"%d px",true,function() return not ns.db.joint and (ns.db.manaPotion or ns.db.manaRune) end)
    addSlider(cd,"trackingSize","追踪图标大小",16,64,"%d px",true,function() return ns.db.trackingReminder end)
    addDropdown(cd,"trackingSide","追踪图标位置",true,function() return not ns.db.joint and ns.db.trackingReminder end)
    addNote(cd,"雄鹰和自动射击计时条的长度、粗细、文字大小在「职业设置」页调整。")
end

local function buildAbout(pg)
    local cd=pg.section()
    controls.version=addNote(cd,"版本 "..tostring(ns.version),nil,"GameFontHighlightSmall")
    addNote(cd,"/fcc 打开设置 · /fcc status 查看当前判断。全部重置会影响共享此方案的角色，保留个人诊断开关。")

    cd=pg.section("狙击诊断")
    addNote(cd,"猎人脱战后开始。记录两级狙击、法力、读条和免耗，最多 30 分钟。重载或退出后自动停止并保留记录。")
    local actions=cd.row(42)
    local function active() return ns.SniperRecording and ns.SniperRecording() end
    controls.diagRecord=S.Button(actions,"开始记录",146,function()
        ns.Command(active() and "diag stop" or "diag start")
    end)
    controls.diagRecord:SetPoint("LEFT",actions,"LEFT",12,0)
    controls.diagStatus=S.Button(actions,"查看记录状态",146,function() ns.Command("diag status") end)
    controls.diagStatus:SetPoint("LEFT",controls.diagRecord,"RIGHT",12,0)
    controls.diagMark=S.Button(actions,"添加时间标记",146,function() ns.Command("diag mark") end)
    controls.diagMark:SetPoint("LEFT",controls.diagStatus,"RIGHT",12,0)
    refreshers[#refreshers+1]=function() controls.diagRecord:SetText(active() and "停止记录" or "开始记录") end

    cd=pg.section("已知局限")
    addNote(cd,"印记：副本内无法区分目标，切回原目标也不提醒。被标记的目标提前死亡后，本场战斗中其余目标在施放印记后 2 分钟内仍不提醒。")
    addNote(cd,"公共冷却或读条期间图标保持不变。可以出手而尚未施放时，只有优先级更高的技能结束冷却才会替换它。")
    addNote(cd,"自动射击计时条，对目标数量自动估算、主图标公共冷却显示和毒蛇钉刺补放规则的调整，以及「没弹药」和「射击不可用」两种文字提示、特效法力药水提醒和生存专精尚未在游戏内实测。")

    cd=pg.section()
    addNote(cd,"猎人专项诊断默认关闭。通用记录见本页下方的「本角色战斗记录」。")
    addToggle(cd,"probe","猎人专项记录")
    addNote(cd,"记录数据可读性、主图标变化、出手顺序、平射间隔、雄鹰位置和目标分类。不保存姓名。")

    cd=pages[5].section("恢复默认")
    addNote(cd,"重置当前方案的猎人设置和共享布局，保留个人诊断开关。")
    local row=cd.row(44)
    controls.reset=S.Button(row,"全部恢复默认",170,function()
        if Combat() then return end
        if ns.resetArmed then ns.ResetAll() else ns.resetArmed=true;ns.RefreshOptions() end
    end)
    controls.reset:SetPoint("LEFT",row,"LEFT",12,0)
    rule(controls.reset,true)
    refreshers[#refreshers+1]=function() controls.reset:SetText(ns.resetArmed and "确认恢复全部默认" or "全部恢复默认") end
end

------------------------------------------------------------------ the window

local function showPage(index,keepArmed)
    if not pages[index] then index=1 end
    S.CloseDropdowns()
    if not keepArmed then ns.resetArmed=false end
    ns.layoutArmed=nil
    if currentPage~=index and ns.TeamDebuffs and ns.TeamDebuffs.edit then ns.TeamDebuffs.finish(false) end
    currentPage=index
    for i,pg in ipairs(pages) do
        if i==index then
            pg.frame:Show()
            pg.scroll:SetVerticalScroll(0)
            pg.scroll.UpdateBar()
        else
            pg.frame:Hide()
        end
        navButtons[i]:SetSelected(i==index)
    end
    ns.RefreshOptions()
end

local function build()
    win=S.Panel(UIParent,"ForeverClassCueOptionsWindow","window")
    win:Hide()
    win:SetSize(WIN_W,WIN_H)
    win:SetPoint("CENTER")
    win:SetFrameStrata("DIALOG")
    win:SetClampedToScreen(true)
    win:EnableMouse(true);win:SetMovable(true)
    win:SetScript("OnShow",function() ns.resetArmed=false end)
    win:SetScript("OnHide",function()
        if ns.TeamDebuffs and ns.TeamDebuffs.edit then ns.TeamDebuffs.finish(false) end
        if ns.Editor and ns.positioning then ns.Editor.Refresh() end
        S.CloseDropdowns()
        ns.resetArmed=false;ns.layoutArmed=nil
    end)
    if UISpecialFrames then
        local have=false
        for _,n in ipairs(UISpecialFrames) do if n=="ForeverClassCueOptionsWindow" then have=true end end
        if not have then UISpecialFrames[#UISpecialFrames+1]="ForeverClassCueOptionsWindow" end
    end

    -- left column of the navigation, top bar; the title area moves the window
    local nav=win:CreateTexture(nil,"BORDER")
    S.Colour(nav,C.nav)
    nav:SetPoint("TOPLEFT",win,"TOPLEFT",1,-TOP_H)
    nav:SetPoint("BOTTOMLEFT",win,"BOTTOMLEFT",1,1)
    nav:SetWidth(NAV_W-1)
    local line=win:CreateTexture(nil,"ARTWORK")
    S.Colour(line,{1,1,1},0.07)
    line:SetPoint("TOPLEFT",win,"TOPLEFT",1,-TOP_H)
    line:SetPoint("TOPRIGHT",win,"TOPRIGHT",-1,-TOP_H)
    line:SetHeight(1)
    local top=CreateFrame("Frame",nil,win)
    top:SetPoint("TOPLEFT",win,"TOPLEFT",0,0)
    top:SetPoint("TOPRIGHT",win,"TOPRIGHT",-40,0)
    top:SetHeight(TOP_H)
    top:EnableMouse(true);top:RegisterForDrag("LeftButton")
    top:SetScript("OnDragStart",function() win:StartMoving() end)
    top:SetScript("OnDragStop",function()
        win:StopMovingOrSizing()
        -- the position is for the session: the client must not keep it in its layout cache
        if win.SetUserPlaced then pcall(win.SetUserPlaced,win,false) end
    end)
    local title=S.Text(top,"Forever Class Cue",nil,"GameFontNormal")
    title:SetPoint("LEFT",top,"LEFT",16,0)
    S.Paint(title,C.text)
    local version=S.Text(top,tostring(ns.version),nil,"GameFontDisableSmall")
    version:SetPoint("LEFT",title,"RIGHT",10,-1)
    local close=S.CloseButton(win,function() win:Hide() end)
    close:SetPoint("TOPRIGHT",win,"TOPRIGHT",-4,-2)
    win.top,win.title,win.version,win.close=top,title,version,close

    local builders={buildRotation,function(pg)
        ns.ManaDisplay.menu(pg,refreshers)
        local card=pg.section()
        addToggle(card,"cooldowns","启用爆发技能和主动饰品")

        local jump=card.row(40)
        local go=S.Button(jump,"攻击计时",126,function()
            showPage(3)
            local page=pages[3]
            page.scroll:SetVerticalScroll(math.max(0,-page.attackHeading.y-6))
            page.scroll.UpdateBar()
        end)
        go:SetPoint("LEFT",jump,"LEFT",12,0)
        controls.attackTimers=go
        S.Text(jump,"设置远程平射和主手平砍",400):SetPoint("LEFT",jump,"LEFT",151,0)
        ns.BuildWatch(pg,addNote,refreshers)
    end,buildReminders,buildLook,function(pg) ns.BuildProfiles(pg,addNote,refreshers) end,
    function(pg) buildAbout(pg);ns.BuildTrace(pg,addNote,refreshers) end}
    for i,builder in ipairs(builders) do
        local pg=newPage(i)
        pages[i]=pg
        builder(pg)
        local b=S.NavButton(win,PAGE_TITLES[i],NAV_W-16,32,function() showPage(i) end)
        b:SetPoint("TOPLEFT",win,"TOPLEFT",8,-TOP_H-12-(i-1)*36)
        navButtons[i]=b
    end
    for _,pg in ipairs(pages) do pg.layout() end

    ns.optionsWindow=win
    ns.fallbackOptions=win
    ns.optionControls=controls
    ns.optionsView={pages=pages,nav=navButtons,showPage=showPage,size={WIN_W,WIN_H},
        page=function() return currentPage end}
end

-- Makes the window show the saved settings. It only reads: the controls are painted, nothing is written.
function ns.RefreshOptions()
    if ns.TeamDebuffs then ns.TeamDebuffs.refresh() end
    if not win or not ns.db then return end
    if ns.resetArmed and currentPage~=5 and win:IsShown() then
        showPage(5,true)      -- armed from outside (/fcc reset): the confirm button must be in view
        return
    end
    for i=1,#refreshers do refreshers[i]() end
    for i=1,#enableRules do
        local r=enableRules[i]
        S.SetEnabled(r[1],r[2]())
    end
    for _,pg in ipairs(pages) do if pg.laidOut~=pg.signature() then pg.layout() end end
end
S.afterChange=function() ns.RefreshOptions() end     -- also puts a control back when its change was refused

function ns.OpenOptions()
    if Combat() then return false end
    if not ns.db then return false end
    if not win then build() end
    win:SetScale(math.min(1,(UIParent:GetWidth()-24)/WIN_W,(UIParent:GetHeight()-24)/WIN_H))
    if ns.Editor then ns.Editor.Close() end
    win:Show();win:Raise()
    showPage(currentPage)
    return true
end

------------------------------------------------------------------ entry in the game's settings list

function ns.InitOptions()
    local panel=CreateFrame("Frame",nil,UIParent);panel:Hide()
    local t=panel:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    t:SetPoint("TOPLEFT",16,-16);t:SetText("Forever Class Cue  "..tostring(ns.version))
    local d=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    d:SetPoint("TOPLEFT",16,-44);d:SetText("设置在独立窗口中调整，也可输入 /fcc 打开。")
    panel.open=S.Button(panel,"打开设置",160,function()
        if Combat() then return end
        CloseGameSettings()
        ns.OpenOptions()
    end)
    panel.open:SetPoint("TOPLEFT",16,-72)
    ns.optionsLauncher=panel
    local ok=pcall(function()
        local category=Settings.RegisterCanvasLayoutCategory(panel,"Forever Class Cue")
        Settings.RegisterAddOnCategory(category);ns.optionsCategory=category:GetID()
    end)
    if not ok then ns.optionsCategory=nil end
    panel:Hide() -- registration is not a request to open configuration at login
end

end)
