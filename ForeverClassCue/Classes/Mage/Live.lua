-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...
ns.RegisterModule("MAGE","Live",function()
    local M,call=ns.Mage,ns.ReadAPI.Call
    local names={basic="基础",arcane="奥术",fire="火焰",frost="冰霜",frostfire="霜火"}
    local A={capabilities=M.capabilities,slotNames=M.capabilities.names,preview={}}
    ns.ClassAdapter=A
    A.options={
        {key="strategy",label="常用法术",default="auto",choices={{"auto","自动"},{"arcane","奥术"},{"fire","火焰"},{"frost","冰霜"},{"frostfire","霜火"}}},
        {key="main",label="显示主技能提示",default=true},
    }
    local function option(k,label,value,choices,group)
        A.options[#A.options+1]={key=k,label=label,default=value,choices=choices,section=group or "supply",extra=true}
    end
    option("areaMode","群体打法","single",{{"single","单体"},{"auto","自动"},{"far","远程群体"},{"near","近身群体"}},"area")
    option("areaMin","群体技能最低目标数",3,{{2,"2 个"},{3,"3 个"},{4,"4 个"},{6,"6 个及以上"}},"area")
    option("areaControl","近身时考虑冰锥术和冲击波",false,nil,"area")
    option("bottle","法力药水",true)
    option("gem","法力宝石",true)
    option("runes","恶魔符文和黑暗符文",false)
    option("evo","法力不高于 20% 时提醒唤醒",true)
    option("gemPrep","副本内脱战检查法力宝石",true)
    option("reserveStone","保留可用治疗石的共享冷却",true)
    option("gemFirst","药水和宝石都可用时先用宝石",false)
    option("preferRune","宝石和符文都可用时先用符文",false)
    option("allFights","所有战斗都提醒药水与符文",false)
    A.options[#A.options+1]={key="runeFloor",label="使用符文所需生命比例（至少 2000 生命）",default=80,min=70,max=100,fmt="%d%%",section="supply",extra=true}
    local api,S=ns.ReadAPI,ns.Supply
    local learned=api.Learned
    local window=ns.CueCore.targetWindow({2,3,4,6},2,.5)
    local function forget(st)
        st.area,st.confirm,st.opened=nil,nil,nil
    end
    function A.resetContext(st,event)
        if event=="PLAYER_DEAD" then st.cycle={zero=true} end
        if event=="PLAYER_DEAD" or event=="ACTIVE_TALENT_GROUP_CHANGED" or event=="PLAYER_ENTERING_WORLD" then
            st.blastEmpty,st.blastDeadline,st.blastPaint=nil,nil,nil
        end
        if event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_DEAD" then
            st.single=nil;forget(st)
        elseif event=="PLAYER_TARGET_CHANGED" or event=="ACTIVE_TALENT_GROUP_CHANGED" then
            forget(st)
        end
    end
    function A.localCommand(cmd,arg)
        return cmd=="toggle" or cmd=="area" and arg=="cancel"
    end
    function A.command(st,cmd,arg,cfg)
        if cmd=="toggle" then
            if call(UnitAffectingCombat,"player")~=true then return "临时单体锁仅在战斗中生效。" end
            st.single=not st.single
            forget(st)
            return st.single and "临时锁定单体。" or "已恢复原群体设置。"
        end
        if cmd=="cancel" or cmd=="area" and arg=="cancel" then
            forget(st);return "已撤销临时位置确认。"
        end
        if cmd=="area" then
            if cfg.areaMode=="single" or st.single then return "当前锁定单体。" end
            if (arg~="near" and arg~="far") or (cfg.areaMode~="auto" and cfg.areaMode~=arg) then
                return "确认位置后输入 /fcc area near 或 /fcc area far，需符合群体设置。"
            end
            local a=st.area
            local now=api.Now()
            if not now or not a or not a.valid or now<a.at or now-a.at>.5 then return "等待确认交战目标。" end
            st.confirm={mode=arg,expires=now+8}
            return "位置确认有效 8 秒。/fcc area cancel 可撤销。"
        end
    end
    function ns.ToggleSingle() ns.Command("toggle") end
    function A.describe(st,cfg)
        return st.single and "单体锁" or ({single="单体",auto="自动群体",near="近身群体",far="远程群体"})[cfg.areaMode]
    end
    -- The close interaction probe is independent of the ranged spell.
    -- It is still not a hit test, especially for a cone or ground effect.
    local function coverage(unit)
        local near=call(CheckInteractDistance,unit,3)
        local risk=call(UnitIsCharmed,unit)==true or call(UnitIsCrowdControlled,unit)==true
        return near,risk
    end
    local function observe(st,x,cfg)
        local mode,t=cfg.areaMode,x.ticket
        x.areaMode=st.single and "lock" or mode
        if st.single or mode=="single" or not x.enemy or not x.combat or not x.control then
            forget(st);return
        end
        local a=st.area
        if not a or a.target~=t.target or a.shape~=t.shape or a.mode~=mode
            or a.min~=cfg.areaMin or t.now<a.at or t.now-a.at>2 then
            forget(st)
            a={estimate=window.New(),close=window.New(),target=t.target,shape=t.shape,
                min=cfg.areaMin,mode=mode,probes={},at=t.now}
            for _,key in ipairs({"Frostbolt","Fireball","FrostfireBolt","Scorch","ArcaneBlast"}) do
                local id=st.book[key]
                if id then a.probes[#a.probes+1]=id end
            end
            st.area=a
        end
        local inRange=false
        for _,id in ipairs(a.probes) do if x.rows[id].range==true then inRange=true;break end end
        local near,risk=coverage("target")
        if not inRange or risk or call(UnitAffectingCombat,"target")~=true then x.areaReason="unsafe";forget(st);return end
        local r=api.TargetSample(a,window,a.estimate,t.now,a.probes,false,coverage)
        x.count=r.count
        if not r.valid or r.partial or r.unknown>0 or r.risk or r.count<a.min then
            x.areaReason=r.risk and "unsafe" or r.valid and r.count<a.min and "few" or "unknown"
            -- Keep only the scan throttle. Neither the stable count nor
            -- an earlier position confirmation authorizes the next sample.
            a.valid=false;a.at=r.at
            if a.last~=r then
                a.last=r;a.estimate=window.New();a.close=window.New()
            end
            st.confirm,st.opened=nil,nil
            return
        end
        if r~=a.last then
            a.last=r;a.at=r.at
            a.closeCount=window.Observe(a.close,t.now,r.near or 0)
        end
        a.valid=r.effective>=a.min
        if not a.valid then x.areaReason="confirm";return end
        local temp=st.confirm
        if temp and (t.now>=temp.expires or temp.mode=="near" and (near==false or r.anchorNear==false or r.outside)) then
            st.confirm=nil;temp=nil
        end
        local chosen=temp and temp.mode or mode
        local close=near==true and r.anchorNear==true and a.closeCount>=a.min and (r.near or 0)>=a.min
        if chosen=="far" then x.placement="far"
        elseif close or chosen=="near" and temp and near~=false and r.anchorNear~=false and not r.outside then
            x.placement="near"
        end
        if not x.placement then x.areaReason="position" else x.areaReason=temp and "manual" or x.placement end
    end
    local function prepare()
        local ok,inside,kind=pcall(IsInInstance)
        if not ok or ns.Clean(inside)~=true or (ns.Clean(kind)~="party" and ns.Clean(kind)~="raid") then return end
        for _,gem in ipairs(M.gems) do
            local has=learned(gem[3])
            if has==nil then return end
            if has then
                if gem[2] and api.BagCount(gem[1])==0 then return {kind="missing",id=gem[3],label="制备"} end
                return
            end
        end
    end
    local function supplies(st,v,x,cfg,out)
        if not x.control then return end
        if x.combat==false then
            if not x.casting and cfg.gemPrep and not ns.LayoutLockedByCombat() and call(IsMounted)==false and api.Call(UnitOnTaxi,"player")==false then
                out.right=prepare()
            end
            return
        end
        if x.combat~=true then return end
        if st.supplyUntil and v.now<st.supplyUntil then x.supply="settle";return end
        local p=v.synced and v.power
        local maximum=p and p.limit or api.SupplyNumber(call(UnitPowerMax,"player",0))
        if not maximum or maximum<=0 then x.supply="unknown";return end
        local current=p and p.value or api.SupplyNumber(call(UnitPower,"player",0))
        if current and current>maximum then return end
        if cfg.evo and not x.casting and x.moving==false and (not st.bag.untilTime or v.now>=st.bag.untilTime) then
            local id=x.book.Evocation
            local r=x.rows[id]
            local valid=v.free and v.gcdClear and v.spells[id] and v.spells[id].ready and v.spells[id].through==v.serial
                or v.limited and v.limited[id]
            local need=maximum-math.floor(maximum/5)
            if valid and r and r.usable==true and r.oom==false and (not current or maximum-current>=need) then
                out.bottom1={kind="present",id=id,label="唤醒",band=not current and need or nil,maximum=maximum}
            end
        end
        local use=cfg.allFights or (cfg.bottle or cfg.runes) and api.RaidBoss()
        local bands
        bands,x.supply=S.choose(st.bag,v.now,maximum,{potion=use and cfg.bottle,
            gem=cfg.gem,rune=use and cfg.runes,reserve=cfg.reserveStone,
            gemFirst=cfg.gemFirst,preferRune=cfg.preferRune,floor=cfg.runeFloor})
        if bands then
            out.right={kind="bands",bands=bands,current=current,maximum=maximum,floor=cfg.runeFloor}
        end
    end
    -- The private estimate only selects a plan. It never supplies a
    -- displayed aura, a price, a payment or permission to cast.
    local function window(st,now)
        local c=st.cycle
        if c.untilTime and now>=c.untilTime then
            c={zero=true}
            st.cycle=c
        end
        return c
    end
    local function success(st,e)
        local c=window(st,e.now)
        local prior=c.ticket==e.request and c.before or c.count or 0
        -- The same cast can have an earlier aura update.
        c.count=math.min(4,math.max(c.count or 0,prior+1))
        c.ticket,c.before=nil,nil
        c.last=e.now
        if c.zero then c.anchored=true;c.zero=nil end
        -- A known first stack lasts 18s, with 50ms for observed jitter.
        -- If already in combat, only a quiet interval rules out old stacks.
        if not c.anchored or not c.untilTime then c.untilTime=e.now+18.05 end
    end
    local function plan(st,x)
        local t=x.ticket
        local c=window(st,t.now)
        local aura=x.effects.charge
        local settling=c.last and t.now>=c.last and t.now-c.last<1
        if x.chargeState=="none" and not settling then
            c={zero=true};st.cycle=c
        elseif aura and aura.count and aura.left and aura.left>0 then
            if not settling or aura.count>=(c.count or 0) then
                c.count=math.min(4,aura.count)
                c.untilTime=t.now+aura.left
                c.anchored,c.zero=true,nil
            end
        end
        local reading=t.reading
        local casting=reading and M.byID[reading.id]=="ArcaneBlast"
        if casting and reading.key and c.ticket~=reading.key then
            c.ticket,c.before=reading.key,c.count or 0
        end
        local count=c.count or 0
        if reading and c.untilTime and reading.finish/1000>=c.untilTime then count=0 end
        if count>=4 then x.save="cap"
        elseif count>=3 and casting then x.save="fourth" end
        x.observed=x.chargeState=="unknown" or settling
    end
    -- One presentation-only overlay. A protected application count is never a Lua
    -- decision input. Only the game's text region receives the opaque value.
    local function public(value)
        if not issecretvalue(value) then return value end
    end
    local function accessible(value)
        if issecretvalue(value) or type(value)~="table" then return end
        if not canaccesstable or canaccesstable(value) then return value end
    end
    local function includesBlast(info)
        if not info then return end
        if public(info.spellID)==400573 or public(info.overrideSpellID)==400573
            or public(info.linkedSpellID)==400573 or public(info.overrideTooltipSpellID)==400573 then return true end
        local ids=accessible(info.linkedSpellIDs)
        if ids then
            for _,id in ipairs(ids) do if public(id)==400573 then return true end end
        end
    end
    local function identify(row,data)
        local unit=public(row.auraDataUnit)
        if unit and unit~="player" then return end
        local info=accessible(row.cooldownInfo)
        local id=public(row.cooldownID) or (info and public(info.cooldownID))
        local own=info and public(info.cooldownID)
        if own and id~=own then info=nil end
        local api=C_CooldownViewer
        local meta
        if type(id)=="number" and api and api.GetCooldownViewerCooldownInfo then
            meta=accessible(call(api.GetCooldownViewerCooldownInfo,id))
            local actual=meta and public(meta.cooldownID)
            if actual and actual~=id then return end
        end
        local cached=data and public(data.spellId)
        if cached==400573 then return true end
        if type(cached)=="number" and cached>0 and cached~=1337226 and cached~=400574 then return end
        return includesBlast(meta) or includesBlast(info)
    end
    local function fromPool(viewer,now,expired)
        viewer=accessible(viewer)
        local pool=viewer and accessible(viewer.itemFramePool)
        if not pool or not pool.EnumerateActive then return end
        local empty
        for row in pool:EnumerateActive() do
            if accessible(row) then
                local raw=row.auraDataCached
                local data=accessible(raw)
                if identify(row,data) then
                    if data then
                        local finish=public(data.expirationTime)
                        if type(finish)~="number" or not (finish>0 and finish<math.huge) then finish=nil end
                        local instance=public(data.auraInstanceID)
                        local bound=public(row.auraInstanceID)
                        if finish and finish<=now or expired and expired==instance then
                            empty=true
                        elseif not (instance and bound and instance~=bound) then
                            local count=data.applications
                            if issecretvalue(count) or type(count)=="number" and count>=1 and count%1==0 then
                                return data,finish
                            end
                        end
                    elseif not issecretvalue(raw) and raw==nil then empty=true end
                end
            end
        end
        return nil,nil,empty
    end
    function A.buildCharge(root,left,st)
        local frame=CreateFrame("Frame",nil,root)
        frame:Hide()
        frame:EnableMouse(false)
        frame:SetAllPoints(left)
        frame:SetFrameLevel(left:GetFrameLevel()+6)
        local bg=frame:CreateTexture(nil,"BACKGROUND")
        bg:SetAllPoints(frame)
        bg:SetTexCoord(.08,.92,.08,.92)
        bg:SetTexture(ns.ReadAPI.SpellAPI("GetSpellTexture",400574))
        local function label()
            local fs=frame:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
            fs:SetShadowColor(0,0,0,1)
            fs:SetShadowOffset(1,-1)
            return fs
        end
        local count,clock=label(),label()
        local gold=ns.GoldBorder(frame)
        local width,scale,priorInstance
        local function fit()
            local side=left:GetWidth()
            if not side or side<=0 then return end
            local k=frame:GetEffectiveScale()
            local _,height=ns.ReadAPI.Pair(GetPhysicalScreenSize)
            local h=UIParent:GetHeight()
            if type(height)=="number" and height>0 and height<math.huge and h>0 and UIParent:GetEffectiveScale()>0 then
                k=k*height/h/UIParent:GetEffectiveScale()
            end
            if k<=0 then return end
            if side~=width or k~=scale then
                local minimum=math.ceil(9/k-1e-7)
                local a=math.max(minimum,math.floor(side*.34))
                local b=math.max(minimum,math.floor(side*.44))
                count:SetFont(count:GetFont(),a,"OUTLINE")
                clock:SetFont(clock:GetFont(),b,"OUTLINE")
                count:ClearAllPoints();clock:ClearAllPoints()
                count:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-1,1)
                clock:SetPoint("CENTER",frame,"CENTER",0,math.max(.12*side,a+.5*b-side*.5+1))
                count:SetTextColor(1,.86,.28)
                ns.SizeGold(gold,side,true)
                width,scale=side,k
            end
            return true
        end
        local function clear()
            st.blastEmpty,st.blastDeadline,priorInstance=nil,nil,nil
        end
        -- Losing a timer label must not consume the original receipt or a valid count.
        local faded=false
        local function hideClock()
            if pcall(clock.Hide,clock) then return true end
            if not pcall(clock.SetText,clock,"") then
                faded=true
                pcall(clock.SetAlpha,clock,0)
            end
            return false
        end
        local function paintClock(remaining,actual)
            local digits=math.ceil(remaining)
            if digits<=3 then clock:SetTextColor(1,.24,.18)
            elseif actual then clock:SetTextColor(1,1,1)
            else clock:SetTextColor(.77,.94,1) end
            clock:SetText(tostring(digits))
            if faded then clock:SetAlpha(1);faded=false end
            clock:Show()
        end
        local function draw(timerReady,view,timing,visible)
            local sample=st.blastPaint
            st.blastPaint=nil
            -- LiveHost clears the canvas between a target event and its fresh sample.
            -- That blank paint carries no new evidence about the player's debuff.
            if not view and visible and not ns.preview then return end
            if not sample or sample.view~=view or not visible or ns.preview
                or not ns.cue or not ns.cue.items.left or ns.Watch.native.left
                or not ns.Watch.enabled("left",ns.db,ns.Watch.current) then clear();return end
            local D=ns.Visibility
            local mode,inherited=D.effective(ns.db,"left")
            if not (inherited and mode=="target") and not D.open(ns.db,"left",timing) then clear();return end
            local slot=view.left
            if slot and (slot.id~=400573 or slot.kind~="present") then clear();return end
            local now=sample.now
            local data,ends,empty
            if not sample.absent and not (slot and slot.stacks) then
                data,ends,empty=fromPool(BuffIconCooldownViewer,now,sample.expired)
                if not data then
                    local alt,finish,miss=fromPool(BuffBarCooldownViewer,now,sample.expired)
                    data,ends,empty=alt,finish,empty or miss
                end
            end
            local instance=data and public(data.auraInstanceID)
            if instance and sample.instance and sample.instance~=instance then data,ends,instance=nil,nil,nil end
            instance=sample.instance or instance
            if not slot and not data then
                priorInstance=nil
                if sample.absent or sample.expired or empty then
                    -- Retain the first receipt only through the observed cache handoff.
                    if not st.blastEmpty or not st.blastDeadline or now-st.blastDeadline+18>1 then
                        st.blastDeadline=nil;st.blastEmpty=true
                    end
                else clear() end
                return
            end
            if instance and priorInstance and instance~=priorInstance then st.blastDeadline=nil end
            priorInstance=instance or priorInstance
            st.blastEmpty=nil
            if slot and slot.seconds and slot.seconds>0 then ends=now+slot.seconds end
            if ends then st.blastDeadline=ends end
            local deadline=ends or st.blastDeadline
            if not fit() then return end
            if slot and slot.stacks then count:SetText(tostring(slot.stacks))
            elseif data then
                local value=data.applications
                if issecretvalue(value) then count:SetText(value)
                else count:SetText(tostring(value)) end
            end
            local hasCount=data~=nil or slot and slot.stacks~=nil or false
            count:SetShown(hasCount)
            if deadline and deadline>now then
                if not timerReady or not pcall(paintClock,deadline-now,ends) then
                    hideClock()
                    if not hasCount then return end
                end
            end
            gold:SetShown(ns.Watch.highlight("left",slot and slot.boost))
            frame:Show()
            left:Hide()
        end
        left.blast={frame=frame,count=count,clock=clock}
        return function(...)
            frame:Hide();count:Hide()
            local timerReady=hideClock()
            if not pcall(draw,timerReady,...) then clear();frame:Hide();count:Hide();hideClock() end
        end
    end

    function A.create()
        local st={cycle={},bag={},book={},history=ns.EffectHistory()}
        local spec={class="MAGE",capabilities=A.capabilities,ranks=M.events,timers=M.timers,
            global=M.global,ignore=M.ignore,recovery=M.recovery,continuity=M.flow,castFill=M.fill,
            forecast=true,perSpell=true,fixedMana=true,allowedPower={[0]=true}}
        spec.modifiers=function(revision)
            if st.modRevision==revision then return st.modifiers end
        end
        function spec.accept(e)
            local k=M.byID[e.id]
            if k=="ArcaneBlast" then
                success(st,e)
                -- Display-only: observed ranks, first receipt after a known empty slot.
                if st.blastEmpty and not st.blastDeadline and (e.id==1239697 or e.id==1239699) then
                    st.blastDeadline=e.now+18
                end
            end
            if k=="Flamestrike" then st.groundUntil=e.now+8;st.opened=true end
            if k=="Replenish" or k=="Evocation" then
                st.bag={untilTime=e.now+.8}
            end
            if k=="Flamestrike" or k=="Conjure" then st.history.consume("presence") end
            if k=="IceLance" or k=="Frostbolt" or k=="FrostfireBolt" then
                st.history.consume("fingers")
            end
            if k=="ArcaneMissiles" then st.history.consume("barrage") end
            if k=="Pyroblast" and not (st.instant and e.now>=st.instant and e.now-st.instant<=.4
                and st.config==e.config and st.revision==st.instantRev) then
                st.history.consume("heat")
            end
            if M.flow.cast[k] or k=="Sheep" then st.history.consume("presence") end
            st.instant=nil
            return true
        end
        return st,spec
    end
    function A.scan(st,config,revision,read)
        forget(st)
        local book,_,unknown=ns.CueCore.confirmed(M.ranks,learned)
        if st.config~=config then st.history=ns.EffectHistory() end
        st.instant=nil
        local ranks=ns.ReadAPI.TalentRanks({[11078]=2})
        st.modifiers=ranks and {improvedFireBlast=ranks[11078]}
        st.modRevision=revision
        st.config,st.revision,st.book,st.unknown=config,revision,book,unknown
        st.direction=M.direction(read.points(M.groups))
        return not next(unknown)
    end
    function A.refreshTalents(st,read)
        st.direction=M.direction(read.points(M.groups))
    end
    function A.layout(st,cfg)
        local mask,example={},{}
        local k=cfg.strategy=="auto" and st.direction or cfg.strategy
        local id=st.book[({arcane="ArcaneWrath",fire="Fireball",frost="Frostbolt",frostfire="FrostfireBolt"})[k]]
            or st.book.Frostbolt or st.book.Fireball or st.book.ArcaneBlast
        example.main=cfg.main and id and {id=id,kind="action",label=M.labels[M.byID[id]]}
            or {kind="placeholder",label="下步"}
        for _,m in ipairs(M.monitors) do
            mask[m.key]=true
            example[m.key]=ns.Watch.indicator(m,{count=m.threshold or 2,left=6},st.book[m.spell] or m.aura)
        end
        mask.right,mask.bottom1=true,true
        example.right={kind="present",id=10054,label="补给"}
        example.bottom1={kind="present",id=12051,label="唤醒"}
        return mask,example
    end
    local function scanEffects(st,x,read)
        x.rejected={};x.native={}
        for key,id in pairs(M.aura) do
            local filter=key=="charge" and "HARMFUL|PLAYER" or "HELPFUL|PLAYER"
            local raw=read.effect("player",id,filter)
            local effect,why=st.history.observe(key,raw,key=="fingers",key=="presence")
            if key=="barrage" and x.channel then
                -- Suppress during a channel, without spending a second grant.
                effect=nil
            end
            if effect then
                local count=effect.count
                x.effects[key]={count=count and count>0 and count or nil,left=effect.left}
            elseif why=="spent" then x.rejected[key]=why
            elseif why=="unknown" and not (raw and raw.left~=nil) and not (key=="barrage" and x.channel)
                and (key=="fingers" or key=="barrage") then
                x.native[key]=true
            end
            if key=="charge" then
                if raw then
                    if raw.left==0 then x.expiredBlast=raw.instance
                    else x.blastInstance=raw.instance end
                end
                -- Use only the current public count. Keep the planner's history untouched.
                if why=="unknown" and raw and raw.left==nil and raw.count and raw.count>0 then
                    x.displayCharge=raw.count
                end
                local count=x.effects.charge and x.effects.charge.count
                x.chargeState=why=="absent" and "none" or (count and (count>=4 and "cap" or "partial")) or "unknown"
            end
        end
    end
    function A.collect(st,t,cfg,read)
        if t.config==st.config and st.revision<t.revision then A.scan(st,t.config,t.revision,read) end
        local o=read.base(t,0)
        local x={ticket=t,book=st.book,unknown=st.unknown,rows={},effects={},channel=o.channeling,casting=o.casting or o.channeling}
        x.role,x.modeSource=ns.CueCore.mode(cfg.strategy,nil,st.direction,true)
        x.valid=st.config==t.config and st.revision==t.revision and o.alive
        if not x.valid then forget(st);return o,x end
        x.combat=call(UnitAffectingCombat,"player")
        x.control=o.controlled==false
        scanEffects(st,x,read)
        plan(st,x)
        if (cfg.evo and st.book.Evocation and not x.casting) or cfg.areaMode~="single" then
            x.moving=read.moving()
        end
        x.enemy=call(UnitExists,"target")==true and call(UnitCanAttack,"player","target")==true
            and call(UnitIsPlayer,"target")==false and call(UnitIsDeadOrGhost,"target")==false
            and (call(UnitAffectingCombat,"player")==true or
                (call(IsMounted)==false and call(UnitOnTaxi,"player")==false))
        -- Keep learning the personal clock while target eligibility is lost.
        for _,id in pairs(st.book) do x.rows[id]=read.spell(t,o,id) end
        -- Prefer a validated intent over the filler-only repeat budget
        -- when an Arcane spell can take over at this boundary.
        if x.role=="arcane" and o.castPreview and o.intent then
            local rows=o.intent.rows
            if rows[x.book.ArcaneWrath] or (not x.save and rows[x.book.ArcaneBlast]) then
                o.castPreview=nil
            end
        end
        observe(st,x,cfg)
        local pyro=x.rows[st.book.Pyroblast]
        st.instant=x.effects.presence and pyro and pyro.cast==0 and not x.casting and t.now or nil
        st.instantRev=st.revision
        return o,x
    end
    function A.draw(st,v,x,cfg)
        local out={role=names[x.role]}
        if not x.valid or x.used or x.ticket.frame~=v.frame or x.ticket.target~=v.target then return out end
        x.used=true
        st.blastPaint=nil
        if x.role=="arcane" and x.book.ArcaneBlast then
            st.blastPaint={view=out,now=v.now,absent=x.chargeState=="none",expired=x.expiredBlast,instance=x.blastInstance}
        end
        ns.Watch.indicators(out,x,M.monitors,st.book)
        if x.displayCharge then
            for _,monitor in ipairs(M.monitors) do
                if monitor.effect=="charge" then
                    out[monitor.key]=ns.Watch.indicator(monitor,{count=x.displayCharge},st.book[monitor.spell])
                end
            end
        end
        supplies(st,v,x,cfg,out)
        if not cfg.main or not x.enemy then ns.Forecast.reset(st);return out end
        x.flow=v.castIntent and "read" or v.castPreview and "budget"
            or x.channel and "channel" or x.casting and "unverified" or v.limited and "single" or "idle"
        -- Observation only. The queued action is never inferred from a timer.
        local buff=x.effects.barrage
        if buff and not x.channel then
            local reading=x.ticket.reading
            local remain=reading and reading.finish and reading.finish/1000-v.now
            if reading and M.byID[reading.id]~="ArcaneMissiles" and remain and remain>0 then
                x.missile=buff.left and buff.left>remain and "after" or "short"
            elseif not x.casting and v.free and v.gcdClear then x.missile="idle"
            else x.missile="watch" end
        end
        local id,advice=M.choose(st,v,x)
        if id then out.main={id=id,kind="action",label=M.labels[M.byID[id]]} end
        ns.Forecast.present(out,advice)
        if not advice and not x.channel then
            local hint=M.area(st,v,x,cfg)
            if hint then ns.Forecast.reset(st);out.main=hint
            elseif x.placement and x.areaReason~="moving" then x.areaReason="veto" end
        end
        return out
    end
end)
