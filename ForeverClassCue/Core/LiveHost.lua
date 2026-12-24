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
    local range={}
    local wakeCause,sampleCause,timed
    local timers={}
    local function clear(reason)
        range.key=nil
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
        if n.attackBar then n.attackBar.cancel() end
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
        if adapter.describe then role=role.." · "..adapter.describe(state,n.db) end
        local main=current and current.main
        return table.concat({n.version,n.layoutSchema.className,role,
            main and (((main.castPlan or main.kind=="next") and "预告 " or main.kind=="wait" and "等待 " or "")..(main.kind=="action" and (main.label or "技能").." " or "")..main.id) or (n.liveMainGate=="range" and "调整距离" or "主位空"),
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
    local function sample()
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
        return v,context,options
    end
    local function choose(v,context,options)
        -- Capture the input before a policy can withdraw its target.
        local raw=spec.class=="PALADIN" and context.x and context.x.relation
        read.inputRelation=(raw=="enemy" or raw=="friend") and raw or nil
        local output=adapter.draw(state,v,context,options)
        timed=driver.session.cadence and context.cadence~=false
        if timed then v.wake=sampleCause end
        sampleCause=nil
        if not driver.session:current(v,A.Now()) or type(output)~="table" then clear("状态已变");return end
        local function direct(id)
            return (spec.perSpell==true and v.limited and v.limited[id]==true)
                or (v.offGCD and v.offGCD[id]==true)
        end
        local policy=spec.capabilities and spec.capabilities.parallel
        local side=policy and policy.key
        if side and output[side] then
            local slot=output[side]
            local row=v.spells[slot.id]
            if not policy.ids[slot.id] or (output.main and output.main.id==slot.id)
                or (slot.kind=="action" and not (direct(slot.id)
                or v.free and v.synced and v.targetFresh and v.gcdClear and row and row.ready)) then
                output[side]=nil
            end
        end
        local alt=output.conditional
        if alt then
            local id=alt.id
            local row=v.spells[id]
            local valid=alt.kind=="action" and ((v.free and v.gcdClear and v.targetFresh and row and row.ready==true)
                or direct(id))
            local advice=v.forecast and v.forecast[id]
            if (policy and (not policy.ids[id] or output[side] or (output.main and output.main.id==id))) or not n.nativeChoiceBound or not n.db.main or not (valid or
                (advice and advice.kind==alt.kind and (alt.kind=="wait" or alt.kind=="next"))) then
                output.conditional=nil
            end
        end
        if not v.free or not v.gcdClear or not v.targetFresh then
            for k,x in pairs(output) do
                if type(x)=="table" and (x.kind=="action" or x.kind=="opportunity") then
                    local permitted=(k=="main" or k=="conditional" or k==side) and x.kind=="action" and direct(x.id)
                        or k=="main" and x.kind=="opportunity" and x.position
                        and spec.capabilities and spec.capabilities.positionHints and v.limited and v.limited[x.id]
                    if not permitted then output[k]=nil end
                end
            end
        end
        for k,x in pairs(output) do
            if type(x)=="table" and (x.kind=="next" or x.kind=="wait") then
                local proof=v.forecast and v.forecast[x.id]
                if (k~="main" and k~="conditional" and k~=side) or not proof or proof.kind~=x.kind then output[k]=nil
                elseif k=="main" and proof.approach then
                    x.queuePlan=true;x.label="下个";x.seconds=nil
                elseif k=="main" and proof.pending and driver.session.cadence and driver.session.cadence[driver.session.byID[x.id]] then
                    x.label="确认中";x.seconds=nil
                elseif v.castPreview or proof.intent then
                    x.castWait=true
                    if k=="main" and x.kind=="wait" and spec.capabilities and spec.capabilities.castPlan
                        and ((v.castIntent and proof.intent) or (v.castPreview and v.castPreview.id==x.id)) then
                        x.castPlan=true;x.label="下个"
                    end
                elseif x.kind=="next" then x.gcdID=proof.gcdID
                else x.estimate=proof.estimate end
            end
        end
        if driver.session.cadence then read.selected(v,output.main) end
        return output
    end
    local function distance(v,output,c,timing)
        local caps=spec.capabilities
        if not caps or caps.rangeFeedback~=true then range.key=nil;return end
        local x,o=c.x,c.base
        if n.preview or not n.db.cueEnabled or not n.db.main
            or not n.Visibility.open(n.db,"main",timing)
            or not x or not o or not x.combat or x.relation~="enemy" or not x.targetAlive
            or o.alive~=true or o.controlled~=false or o.casting or o.channeling
            or driver.session.count~=0 or v.areaTarget~=true or not (v.free or v.limited) then
            range.key=nil
            return
        end
        local slot=output.main or (caps.parallel and output[caps.parallel.key]) or output.conditional
        local key=slot and slot.id or range.key
        local row=key and x.spells[key]
        -- Waits, pending actions and unknown cooldowns are never range evidence.
        local ready=key and ((v.free and v.spells[key] and v.spells[key].ready) or (v.limited and v.limited[key]))
        if not ready or not row or not row.eligible or row.rawRange==nil or row.rawUsable~=true or row.oom~=false then
            range.key=nil
            return
        end
        return n.RangeFeedback(range,v.now,v.target,v.serial,
            slot and row.rawRange==true and key,not slot and row.rawRange==false)
    end
    local function present(v,output,context)
        local timing=n.Visibility.context()
        timing.support=context.support
        n.Watch.keepAction(output,timing)
        current,lastView=output,v
        summary=read.reason or output.reason or (not v.free and "等待同步" or "已采样")
        n.PaintLive(output,timing,distance(v,output,context,timing))
    end
    -- Requests, terminal events and clock changes request one sample
    -- on the next frame. A pending ticket alone never runs the loop hot.
    local function schedule()
        return n.LayoutLockedByCombat() and .1 or .35,elapsed>=1 or wakeCause~=nil
    end
    local steps={
        allowSkip=true,enabled=function() return ready and not n.liveFault end,
        now=A.Now,
        schedule=schedule,
        deadline=function(v,out)
            if timed then return n.Forecast.wakeAt(v,out,driver.session,spec.capabilities.parallel,timers) end
        end,
        consume=function(due)
            sampleCause=wakeCause or (due and "timer" or nil)
            elapsed,wakeCause=0,nil
        end,
        prepare=function() end,
        sample=sample,choose=choose,present=present,
        observe=function(v,output,context)
            if n.Record then n.Record.live(v,context,output,read,state) end
        end,
        fault=function() fault("职业提示刷新失败") end,
    }
    local function refresh() n.ActionFrame(steps) end
    n.LiveRefresh=refresh
    function n.Command(message)
        local cmd,arg=message:lower():match("^%s*(%S*)%s*(.-)%s*$")
        if cmd=="status" or not ready then say(status());return end
        if cmd=="" or cmd=="config" or cmd=="options" then
            if not n.OpenOptions() then say("请脱战后打开设置。") end
        elseif cmd=="buffs" then n.CheckPrep()
        elseif cmd=="edit" or cmd=="preview" then
            if n.LayoutLockedByCombat() then say("请脱战后编辑布局。")
            elseif n.preview then n.FinishLive(false) else n.EditLive() end
        elseif cmd=="help" then say("/fcc 设置 · /fcc edit 编辑 · /fcc status 查看判断。职业命令见「诊断」。")
        elseif adapter.command and not n.liveFault and not n.preview and n.db.cueEnabled then
            local cancel=cmd=="cancel" or (adapter.localCommand and adapter.localCommand(cmd,arg)) or (cmd=="druid" and arg=="clear")
            if not cancel and not pcall(refresh) then fault("无法更新任务");say(status());return end
            if not cancel and not driver.session:current(lastView,A.Now()) then say("请等候新读数。");return end
            if not cancel and not lastView.targetFresh and not (cmd=="area" and lastView.areaTarget) then say("目标尚未确认。");return end
            local ok,text=pcall(adapter.command,state,cmd,arg,n.db)
            if ok and adapter.localCommand then clear("重新判断");elapsed=1 end
            say(ok and text or "请查看 /fcc help。")
        else say("请查看 /fcc help。") end
    end
    local function init()
        if ready or n.liveFault or n.LayoutLockedByCombat() then return end
        state,spec=adapter.create()
        assert(spec.class==n.active)
        if spec.class=="MAGE" or spec.class=="DRUID" or spec.class=="PALADIN" then
            spec.supplyEffects=n.SupplyData.effects
            spec.supplyObserved=function(at) state.supplyUntil=at+.8 end
        end
        driver=n.CombatDriver.new(spec)
        if driver.session.cadence then
            driver.wake=function(reason)
                if timed and (not wakeCause or reason~="cd") then wakeCause=reason end
            end
        end
        -- The driver is the sole owner of the form notification. In either
        -- case re-read on the very next frame, after any adjacent events.
        driver.onForm=function(soft)
            if not soft then clear("形态待确认") end
            elapsed=1
            if n.Record then n.Record.note("ledger",soft and "form-refresh" or "form-reset") end
        end
        read=n.LiveReader(driver)
        n.liveDriver=driver
        if n.active=="PALADIN" and n.Record then n.Record.book=function()return state.actor.known end end
        if n.active=="SHAMAN" then state.session=driver.session end
        n.InstallLiveProfile(adapter)
        n.Preparation.start()
        n.BuildLiveHUD(adapter,state)
        n.BuildLiveSettings(adapter)
        scan()
        if not driver:start() then fault("事件注册失败");return end
        ready=true
        n.ApplyUI()
        refresh()
        frame:SetScript("OnUpdate",n.ActionCycle(steps))
    end
    local function event(_,e,id)
        e=n.Clean(e)
        if state and adapter.resetContext then adapter.resetContext(state,e) end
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
        "UI_SCALE_CHANGED","PLAYER_TARGET_CHANGED","ACTIVE_TALENT_GROUP_CHANGED","PLAYER_DEAD"}) do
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

-- Native-only display helpers from HunterCue (MIT); never inspect painted opacity.
do
local Read,Number=A.Call,A.SupplyNumber
-- Public thresholds only. The engine maps hidden resource percentages to
-- opacity. Never inspect the result or use it to drive a Lua decision.
local function Band(f,lower,upper)
    if not f.band then
        f.band=C_CurveUtil.CreateColorCurve();f.band:SetType(Enum.LuaCurveType.Step)
        f.off=CreateColor(1,1,1,0);f.on=CreateColor(1,1,1,1)
    end
    if f.lower~=lower or f.upper~=upper then
        f.band:ClearPoints()
        f.band:AddPoint(0,lower>0 and f.off or f.on)
        if lower>0 then f.band:AddPoint(lower,f.on) end
        if upper then f.band:AddPoint(upper,f.off) end
        f.lower=lower;f.upper=upper
    end
    return f.band
end
local function Opacity(f,color)
    local _,_,_,alpha=color:GetRGBA()
    f:SetAlpha(alpha)
end
function n.DrawManaBand(f,current,maximum,minimum,limit)
    if not maximum or maximum<=0 or minimum>maximum then f:SetAlpha(0);return end
    if current then
        local missing=maximum-current
        f:SetAlpha((missing>=minimum and (not limit or missing<limit)) and 1 or 0)
    else
        local low=limit and (maximum-limit+.5)/maximum or 0
        local high=(maximum-minimum+.5)/maximum
        Opacity(f,UnitPowerPercent("player",0,false,Band(f,low,high)))
    end
end
function n.DrawHealthGate(health,percent)
    local maximum=Number(Read(UnitHealthMax,"player"))
    if not maximum or maximum<2000 then return false end
    local minimum=n.Supply.healthFloor(maximum,percent)
    local hp=Number(Read(UnitHealth,"player",false))
    if hp then health:SetAlpha(hp>=minimum and 1 or 0)
    else Opacity(health,UnitHealthPercent("player",false,Band(health,(minimum-.5)/maximum))) end
    return true
end
end
