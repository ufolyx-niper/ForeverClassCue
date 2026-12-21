-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local A=n.ReadAPI
local function say(text) print("|cff75c9ffForever Class Cue|r  "..text) end
function n.StartLive(adapter)
    local frame=CreateFrame("Frame")
    n.liveFrame=frame
    local state,spec,driver,read,bookConfig,bookRev,retry,ready
    local current,summary,lastView,elapsed=nil,"等待脱战初始化",nil,0
    function n.LayoutLockedByCombat() return n.enteringCombat or A.Call(InCombatLockdown)~=false end
    local function clear(reason)
        current,lastView=nil,nil
        summary=reason
        if n.Record then n.Record.note("clear",reason) end
        if n.PaintLive then n.PaintLive() end
    end
    local function fault(reason)
        n.liveFault=reason
        if n.Record then n.Record.note("fault",reason) end
        if driver then driver:stop() end
        if n.hud then n.hud:Hide() end
        if n.Watch then n.Watch.paint(nil,false,false) end
        if n.Editor then n.Editor.Close() end
        if n.editControls then n.editControls:Hide() end
        frame:SetScript("OnUpdate",nil)
    end
    local function status()
        if n.liveFault then return n.liveFault.."，请脱战后 /reload。" end
        if not ready then return "等待脱战后初始化。" end
        local role=current and current.role or "待确认"
        local how=n.db.strategy=="auto" and "自动" or "手选"
        role=how..role.." · 天赋 "..(read.talentText or "待确认")..(n.traitFallback and "（轮询）" or "")
        local main=current and current.main
        return table.concat({n.version,n.layoutSchema.className,role,
            main and ((main.kind=="next" and "预告 " or main.kind=="wait" and "等待 " or "")..(main.kind=="action" and (main.label or "技能").." " or "")..main.id) or "主位空",
            not n.db.cueEnabled and "提示关闭" or summary or "观察中",
            retry and not n.traitFallback and "补查技能书" or "技能书已扫",
            (read.kind==3 and "能量" or read.kind==1 and "怒气" or "法力")..(read.resource or "未知").."，公共冷却"..(read.gcd=="未知" and "不可读，暂不预告" or read.gcd or "未知"),
            n.active=="PALADIN" and ((state.diag or "待采样")..(state.lastBlock and (" · 最近战斗主位空时 "..state.lastBlock) or "")) or nil}," · ")
    end
    n.LiveStatus=status
    local function scan()
        if n.LayoutLockedByCombat() then return end
        local s=driver.session
        local config,revision=s.config,s.revision
        if config~=bookConfig and n.UnmountLive then n.UnmountLive() end
        local complete=adapter.scan(state,config,revision,read)
        read.rescan=false
        if read.retryTalents then complete=false end
        if config~=s.config or revision~=s.revision then return end
        bookConfig,bookRev=config,revision
        retry=not complete and A.Now()+3 or n.traitFallback and A.Now()+10 or nil
        if adapter.layout then n.liveLayoutDue=true end
        if n.MountLive then n.MountLive() end
    end
    function n.LiveInvalidate()
        if not driver then return end
        driver.session:change("target")
        if adapter.command then
            adapter.command(state,"cancel","",n.db)
            adapter.command(state,"druid","clear",n.db)
        end
        clear("设置已更新")
    end
    local function refresh()
        if not ready or n.liveFault then return end
        local s=driver.session
        if not driver.running or s.closed then fault("职业事件已停止");return end
        local now=A.Now()
        local lock=n.LayoutLockedByCombat()
        if lock and read.rescan and bookConfig==s.config then
            local active=A.ActiveBuild()
            if active and read.activeID and active~=read.activeID then
                s:change("page")
            elseif adapter.refreshTalents then
                adapter.refreshTalents(state,read,s.revision)
                read.rescan=false;retry=0
            end
        end
        if n.preview or n.dragging then return end
        if not lock and (read.rescan or bookConfig~=s.config or bookRev~=s.revision or (retry and now>=retry)) then scan() end
        if bookConfig~=s.config then clear("等待脱战确认天赋");return end
        if n.liveLayoutDue and not lock then n.ApplyUI() end
        if n.liveSuspended and lock then clear("等待脱战恢复布局");return end
        if n.preview then return end
        local context
        local options=n.Visibility.forClass(n.db)
        local v,err=driver:sample(function(t)
            local o,c=adapter.collect(state,t,options,read)
            context=c
            if spec.combo and o.expectedPower==spec.combo.power and not read.comboOK(t,o) then
                o.calibrated=false;o.limited=false
                o.projection,o.forecast,o.horizon=nil,nil,nil
                read.reason="等待连击点"
            end
            return o
        end)
        if not driver.running then fault("采样失败");return end
        if not v or not context or not s:current(v,A.Now()) then clear("等待新读数");return end
        local output=adapter.draw(state,v,context,options)
        if not s:current(v,A.Now()) or type(output)~="table" then clear("状态已变");return end
        local alt=output.conditional
        if alt then
            local id=alt.id
            local row=v.spells[id]
            local valid=alt.kind=="action" and ((v.free and v.gcdClear and v.targetFresh and row and row.ready==true)
                or (v.limited and v.limited[id]==true))
            local advice=v.forecast and v.forecast[id]
            if not n.nativeChoiceBound or not n.db.main or not (valid or
                (advice and advice.kind==alt.kind and (alt.kind=="wait" or alt.kind=="next"))) then
                output.conditional=nil
            end
        end
        if not v.free or not v.gcdClear or not v.targetFresh then
            for k,x in pairs(output) do
                if type(x)=="table" and (x.kind=="action" or x.kind=="opportunity") then
                    local direct=spec.perSpell==true and (k=="main" or k=="conditional") and x.kind=="action"
                        and v.limited and v.limited[x.id]==true
                    if not direct then output[k]=nil end
                end
            end
        end
        for k,x in pairs(output) do
            if type(x)=="table" and (x.kind=="next" or x.kind=="wait") then
                local proof=v.forecast and v.forecast[x.id]
                if (k~="main" and k~="conditional") or not proof or proof.kind~=x.kind then output[k]=nil
                elseif v.castPreview then x.castWait=true
                elseif x.kind=="next" then x.gcdID=proof.gcdID
                else x.estimate=proof.estimate end
            end
        end
        local timing=n.Visibility.context()
        timing.support=context.support
        n.Watch.keepAction(output,timing)
        current,lastView=output,v
        summary=read.reason or output.reason or (not v.free and "等待同步" or "已采样")
        n.PaintLive(output,timing)
        if n.Record then n.Record.live(v,context,output,read,state) end
    end
    n.LiveRefresh=refresh
    function n.Command(message)
        local cmd,arg=message:lower():match("^%s*(%S*)%s*(.-)%s*$")
        if cmd=="status" or not ready then say(status());return end
        if cmd=="" or cmd=="config" or cmd=="options" then
            if not n.OpenOptions() then say("请脱战后打开设置。") end
        elseif cmd=="edit" or cmd=="preview" then
            if n.LayoutLockedByCombat() then say("请脱战后编辑布局。")
            elseif n.preview then n.FinishLive(false) else n.EditLive() end
        elseif cmd=="help" then say("/fcc 设置 · /fcc edit 编辑 · /fcc status 查看判断。职业命令见「诊断」。")
        elseif adapter.command and not n.liveFault and not n.preview and n.db.cueEnabled then
            local cancel=cmd=="cancel" or (cmd=="druid" and arg=="clear")
            if not cancel and not pcall(refresh) then fault("无法更新任务");say(status());return end
            if not cancel and not driver.session:current(lastView,A.Now()) then say("请等候新读数。");return end
            if not cancel and not lastView.targetFresh and not (cmd=="area" and lastView.areaTarget) then say("目标尚未确认。");return end
            local ok,text=pcall(adapter.command,state,cmd,arg,n.db)
            say(ok and text or "请查看 /fcc help。")
        else say("请查看 /fcc help。") end
    end
    local function init()
        if ready or n.liveFault or n.LayoutLockedByCombat() then return end
        state,spec=adapter.create()
        assert(spec.class==n.active)
        driver=n.CombatDriver.new(spec)
        read=n.LiveReader(driver)
        n.liveDriver=driver
        if n.active=="PALADIN" and n.Record then n.Record.book=function()return state.actor.known end end
        if n.active=="SHAMAN" then state.session=driver.session end
        n.InstallLiveProfile(adapter)
        n.BuildLiveHUD(adapter,state)
        n.BuildLiveSettings(adapter)
        scan()
        if not driver:start() then fault("事件注册失败");return end
        ready=true
        n.ApplyUI()
        refresh()
        frame:SetScript("OnUpdate",function(_,dt)
            elapsed=elapsed+dt
            if elapsed<(n.LayoutLockedByCombat() and .1 or .35) then return end
            elapsed=0
            if not pcall(refresh) then fault("职业提示刷新失败") end
        end)
    end
    local function event(_,e,id)
        e=n.Clean(e)
        if e=="TRAIT_CONFIG_UPDATED" then
            if not ready then return end
            local active=A.Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID)
            if active and A.Num(n.Clean(id)) and id~=active then return end
            driver.session:change("book")
            read.invalidateTalents()
        elseif e=="PLAYER_REGEN_ENABLED" then
            n.enteringCombat=nil
            if not ready then init();return end
            n.liveLayoutDue=true;retry=0
        elseif e=="PLAYER_LOGOUT" then
            if n.preview then n.FinishLive(false) end
            if ready then n.Profiles.Save() end
            if driver then driver:stop() end
            return
        elseif e=="PLAYER_REGEN_DISABLED" then
            n.enteringCombat=true
            if state and n.active=="PALADIN" then state.lastBlock=nil end
            if n.optionsWindow then n.optionsWindow:Hide() end
            if n.preview then n.FinishLive(false) end
        elseif e=="DISPLAY_SIZE_CHANGED" or e=="UI_SCALE_CHANGED" then n.liveLayoutDue=true
        end
        if ready and not n.liveFault then clear("重新采样");elapsed=1 end
    end
    for _,ev in ipairs({"PLAYER_LOGOUT","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED",
        "UI_SCALE_CHANGED","PLAYER_TARGET_CHANGED","ACTIVE_TALENT_GROUP_CHANGED","UPDATE_SHAPESHIFT_FORM","PLAYER_DEAD"}) do
        frame:RegisterEvent(ev)
    end
    local traitOK,registered=pcall(frame.RegisterEvent,frame,"TRAIT_CONFIG_UPDATED")
    n.traitFallback=not traitOK or registered==false
    frame:SetScript("OnEvent",function(...)
        if not pcall(event,...) then fault("职业事件处理失败") end
    end)
    if not pcall(init) then fault("职业初始化失败") end
    return true
end
