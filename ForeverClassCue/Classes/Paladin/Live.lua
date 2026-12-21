-- SPDX-License-Identifier: GPL-2.0-only
-- PALADIN bridge. The host owns event subscriptions, sampling and rendering.
local _, ns = ...
ns.RegisterModule("PALADIN", "Live", function()
    local P, api = ns.Paladin, ns.ReadAPI
    local call, field, num = api.Call, api.Field, api.Num
    local A = {}
    ns.ClassAdapter = A
    local groups = {11486, 11541, 11559}
    local roles = {holy="神圣", prot="防护", ret="惩戒", basic="基础"}
    local labels = {
        Exorcism="驱邪术", Judgement="审判", SwiftJudgement="迅捷审判", HolyStrike="神圣打击", HolyShield="神圣之盾",
        SealOfCommand="命令圣印", SealOfRighteousness="正义圣印", SealOfFury="愤怒圣印",
        HammerOfWrath="愤怒之锤", TemplarsBulwark="壁垒", HolyShock="神圣震击",
        FlashOfLight="圣光闪现", HolyLight="圣光术", DivineFavor="神恩术",
        Cleanse="清洁术", Purify="纯净术", LightsVigil="圣光守望", Consecration="奉献",
    }
    local selfCast = {HolyShield=true, TemplarsBulwark=true, DivineFavor=true, Consecration=true}
    local allyCast = {HolyShock=true, FlashOfLight=true, HolyLight=true, Cleanse=true, Purify=true, LightsVigil=true}
    local function icon(id, kind, label, count)
        return {id=id, kind=kind, label=label or labels[P.family[id]], count=count}
    end
    A.options = {
        {key="strategy",label="策略",default="auto",choices={{"auto","自动"},{"holy","神圣"},
            {"prot","防护"},{"ret","惩戒"},{"basic","基础"}}},
        {key="reserveJudgement",label="保留审判",default="auto",choices={
            {"auto","仅防护保留"},{"hold","始终保留"},{"allow","不保留"}}},
        {key="main",label="主要动作",default=true},
        {key="take",label="接手提示",default=true},
        {key="clean",label="驱散提示",default=true},
        {key="execute",label="愤怒之锤",default=true},
        {key="effect",label="目标效果",default=true},
        {key="seal",label="当前圣印",default=true},
        {key="mana",label="法力百分比",default=true},
        {key="echo",label="回响层数",default=true},
        {key="bulwark",label="圣殿骑士壁垒",default=true},
        {key="favor",label="神恩术",default=true},
        {key="timers",label="独立技能和保留审判计时",default=true},
    }
    A.nativeSlot="top1"
    A.conditionalID=20271
    -- Never inspect native visibility. Each rank is a distinct allowed aura.
    -- Rank-one aura alias. Do not put this in the spellbook, paid-cast
    -- ledger, or the list of spells which the character can learn.
    local sealAuras={[20154]=true}
    for id in pairs(P.seals) do sealAuras[id]=true end
    A.sealFilter=sealAuras
    A.damageFilter={}
    for _,key in ipairs({"SealOfCommand","SealOfRighteousness"}) do
        for _,id in ipairs(P.ranks[key]) do A.damageFilter[id]=true end
    end
    A.upkeepFilter={}
    for seal,effect in pairs(P.upkeep) do
        if P.seals[seal] and P.judgements[effect] then A.upkeepFilter[seal]=true end
    end
    A.effectFilter=P.judgements
    local gcd={}
    for _,key in ipairs({"HolyStrike","HolyShield","Consecration","Exorcism","HammerOfWrath"}) do
        for _,id in ipairs(P.ranks[key]) do gcd[id]=key=="HammerOfWrath" and 1 or 1.5 end
    end
    for id in pairs(P.seals) do gcd[id]=1.5 end
    A.preview={}
    A.slotNames={left="目标审判",right="任务提示",top1="当前圣印",top2="法力",top3="回响",
        bottom1="备用计时",bottom2="审判或守望",bottom3="防护或驱散",bottom4="独立技能"}

    local function options(cfg)
        local opt = {}
        for _, entry in ipairs(A.options) do
            if type(entry.default) == "boolean" then opt[entry.key] = cfg[entry.key] ~= false end
        end
        local v = cfg.reserveJudgement
        if v ~= nil and v ~= "auto" then opt.reserveJudgement = v ~= "allow" and v ~= false end
        return opt
    end

    local function learned(id)
        local yes = call(IsPlayerSpell, id)
        if type(yes) ~= "boolean" then yes = call(C_SpellBook and C_SpellBook.IsSpellKnown, id) end
        if type(yes) == "boolean" then return yes end
    end

    local function points(raw)
        if field(raw,"committed") ~= true then return end
        local h, p, r = num(field(raw,groups[1])), num(field(raw,groups[2])), num(field(raw,groups[3]))
        if not h or not p or not r or h < 0 or p < 0 or r < 0 or h+p+r > 51
            or h%1 ~= 0 or p%1 ~= 0 or r%1 ~= 0 then return end
        return {holy=h,prot=p,ret=r}
    end

    local function revoke(st)
        st.actor.task,st.detail,st.area,st.areaFrame=nil,nil,nil,nil
        st.actor.decision,st.actor.conditional=nil,nil
    end

    function A.create()
        local actor = P.new(function() return nil end)
        local st = {actor=actor,serial=0}
        local spec = {class="PALADIN",forecast=true,gcd=gcd,fixedMana=true,perSpell=true,allowedPower={[0]=true},ranks=P.ranks,timers=P.cooldowns,
            ignore={[20424]=true,[20414]=true,[20232]=true,[20418]=true,[25902]=true,
                [25903]=true,[1311596]=true,[1280345]=true,[1280346]=true,[1280347]=true,
                [1280348]=true,[1280349]=true}}
        spec.modifiers=function(revision)
            if st.modRevision==revision then return st.modifiers end
        end
        -- No origin callback: the selected unit does not identify a macro's target.
        function spec.accept(e)
            st.last, st.serial = nil, e.serial
            if e.kind == "item" then return true end
            local key = P.family[e.id]
            if not key then return false end
            if key=="Consecration" then st.area=nil end
            -- Suppress repeated utility Judgements on this selection even
            -- when the client cannot tell us which debuff actually landed.
            local origin = e.origin or 0
            if not actor:success("player",e.id,e.request,e.serial,origin) then return false end
            if key=="Judgement" or key=="SwiftJudgement" then
                -- A fresh positive self aura can rule out a maintenance
                -- cast. Do not infer one from a native display request.
                local at=st.damageAt
                if not (at and e.now>=at and e.now-at<=.25 and e.config==st.config) then
                    st.judged=actor.target;st.seenEffect=nil
                end
            end
            if P.seals[e.id] then
                st.damageAt=nil
                actor.decision,actor.conditional=nil,nil
                st.awaitSeal,st.sealAt,st.sealSerial,st.emptyAt=e.id,e.now,e.serial,nil
            end
            local task = actor.task and actor.task.kind
            if origin == 0 and ((task == "take" and (key=="Judgement" or key=="SwiftJudgement"))
                or (task == "clean" and (key=="Cleanse" or key=="Purify"))) then
                revoke(st) -- result is unknown; do not retry or assume completion
            end
            return true
        end
        return st, spec
    end

    function A.scan(st, config, revision, read)
        if not num(config) or not num(revision) or config < 1 or revision < 1
            or (st.config and (config < st.config or revision < st.revision)) then return false end
        local switched = st.config ~= nil and st.config ~= config
        if switched then revoke(st);st.awaitSeal=nil;st.damageAt=nil end
        st.actor:refresh(learned,switched)
        local ranks=api.TalentRanks and api.TalentRanks({[25956]=2,[1328551]=1})
        st.modifiers=ranks and {Judgement=ranks[25956],HolyStrike=ranks[1328551] and 4 or nil}
        st.modRevision=revision
        st.config, st.revision, st.last, st.ticket = config, revision, nil, nil
        st.points = points((read and read.points or api.TalentPoints)(groups))
        st.unsealed = learned(1310735)
        return next(st.actor.known) ~= nil and not next(st.actor.unknown)
    end

    -- The client owns the protected aura display. Never inspect its children.
    local function createSealBox(w)
        local box=CreateFrame("AuraContainer",nil,w.anchor,"CustomAuraContainerTemplate")
        w.box=box
        box:Hide()
        box:SetPoint("CENTER",w.anchor,"CENTER")
        box:AddAuraGroup("fcc-seals","HELPFUL",{
            candidateFilters={includeSpellIDs=sealAuras},maxFrameCount=1,
            layout={elementWidth=28,elementHeight=28},
            initializeFrame=function(button)
                button:SetSize(28,28)
                button:SetMouseClickEnabled(false)
                button:EnableMouseMotion(false)
                local texture=button:CreateTexture(nil,"ARTWORK")
                texture:SetAllPoints(button)
                texture:SetTexCoord(.08,.92,.08,.92)
                button:SetIcon(texture)
                if w.high then ns.Watch.outline(button) end
                -- Like hunter Sting, pass the native aura clock to a display
                -- sink. Failure of the optional sweep must not lose the icon.
                pcall(function()
                    local cd=CreateFrame("Cooldown",nil,button,"CooldownFrameTemplate")
                    cd:SetAllPoints(button)
                    cd:SetHideCountdownNumbers(false)
                    cd:SetDrawEdge(false);cd:SetDrawBling(false)
                    button:SetDurationCooldown(cd)
                end)
            end,
        })
        box:SetUnit("player")
        w.ready=true
    end
    function A.unmount(st)
        if call(InCombatLockdown)~=false then return end
        st.bound=false
        local box=st.native and st.native.box
        if box then pcall(box.Hide,box);pcall(box.SetEnabled,box,false) end
    end
    function A.mount(st,anchors)
        if call(InCombatLockdown)~=false then return false end
        local anchor=anchors and anchors.top1
        local size=anchor and num(call(anchor.GetWidth,anchor))
        if not size or size<=0 then return false end
        local high=ns.Watch and ns.Watch.highlight("top1") or false
        if st.native and st.native.high~=high then
            A.unmount(st)
            st.spare,st.native=st.native,st.spare
        end
        if not st.native then
            call(C_AddOns and C_AddOns.LoadAddOn,"Blizzard_AuraContainer")
            st.native={anchor=anchor,high=high}
            if not pcall(createSealBox,st.native) then A.unmount(st);return false end
        end
        local w=st.native
        if not w.ready or w.anchor~=anchor then return false end
        if st.bound and w.size==size then return true end
        local ok=pcall(function()
            w.box:SetScale(size/28);w.box:SetEnabled(true);w.box:Show()
        end)
        if not ok then A.unmount(st);return false end
        w.size=size;st.bound=true
        return true
    end

    local function aura(read, unit, id, filter)
        local ok, present, count, left = pcall(read.aura,unit,id,filter)
        if not ok then return end
        present = ns.Clean(present)
        if type(present) ~= "boolean" then return end
        return present,num(ns.Clean(count)),num(ns.Clean(left))
    end

    -- The complete set is small and fixed. Unknown or conflicting evidence
    -- cannot establish either an absence or a safe seal for Judgement.
    local function unique(read, unit, ids, filter)
        local found,stacks,remaining,unknown,conflict
        for id in pairs(ids) do
            local yes,n,left=aura(read,unit,id,filter)
            if yes==nil then unknown=true
            elseif yes then
                if found then conflict=true end
                found,stacks,remaining=id,n,left
            end
        end
        if conflict then return nil,nil,nil,"conflict" end
        if unknown then return nil,nil,nil,found and "partial" or "unknown" end
        return found or 0,stacks,remaining,found and "identified" or "absent"
    end
    local shieldIDs = {}
    for _,id in ipairs(P.ranks.HolyShield) do shieldIDs[id]=true end

    local function living(unit)
        local dead = call(UnitIsDeadOrGhost,unit)
        if type(dead) == "boolean" then return not dead end
    end
    local function relation()
        if call(UnitExists,"target") ~= true then return end
        local foe = call(UnitCanAttack,"player","target")
        local ally = call(UnitCanAssist,"player","target")
        if foe == true and ally == false then return "enemy" end
        if foe == false and ally == true then return "friend" end
    end
    local function health(x)
        local hp, cap = num(call(UnitHealth,"target")),num(call(UnitHealthMax,"target"))
        if hp and cap and hp > 0 and hp <= cap then
            x.injured, x.healthPct = hp < cap, 100 * hp / cap
        end
    end
    local function equipLocation(id)
        local f = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
        return (select(4,f(id)))
    end
    local function equipped(slot)
        local id = num(call(GetInventoryItemID,"player",slot))
        if id and id > 0 then return call(equipLocation,id) end
    end
    local function dispel()
        if call(C_Secrets and C_Secrets.ShouldAurasBeSecret) ~= false then return end
        local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
        -- Cleanse covers all three types. Only a confirmed disease or poison
        -- also authorizes the Purify fallback, regardless of aura order.
        local magic
        for i=1,40 do
            local row = call(get,"target",i,"HARMFUL|RAID")
            if not row then break end
            local kind = field(row,"dispelName")
            if kind=="Magic" then magic="magic" end
            if kind=="Disease" then return "disease" end
            if kind=="Poison" then return "poison" end
        end
        return magic
    end

    local function observe(st,x,read)
        local seal,_,left,certainty = unique(read,"player",sealAuras,"HELPFUL|PLAYER")
        if seal==20154 then x.alias=seal;seal=nil;certainty="display" end
        x.sealReason=certainty
        x.conditional=x.conditional and certainty=="unknown"
        x.sealLeft=left
        if st.awaitSeal then
            -- The aura can expire while its identity is protected. Require
            -- a later event and two complete, separated empty scans.
            if seal==st.awaitSeal then st.awaitSeal=nil
            elseif seal==0 and st.sealAt and x.now-st.sealAt>=1.5
                and read.auraThrough and read.auraThrough>=st.sealSerial then
                if st.emptyAt and x.now-st.emptyAt>=.09 then st.awaitSeal=nil
                elseif not st.emptyAt then st.emptyAt=x.now end
            else st.emptyAt=nil end
        end
        if not st.awaitSeal then x.seal = seal end
        st.damageAt=A.damageFilter[x.seal] and x.now or nil
        if not x.combat then return end
        x.forbearance = aura(read,"player",25771,"HARMFUL")
        if st.unsealed == true then
            local id, n = unique(read,"player",P.echoes,"HELPFUL|PLAYER")
            if id and id > 0 then x.echo={mine=true,id=id,stacks=n};x.unsealed=true end
        end
        if x.targetAlive ~= true or not x.relation then return end
        local enemy = x.relation == "enemy"
        local id, _, remaining,evidence = unique(read,"target",enemy and P.judgements or P.vigils,
            enemy and "HARMFUL|PLAYER" or "HELPFUL|PLAYER")
        if id and id > 0 then x.effect = {id=id,mine=true};x.effectLeft=remaining end
        if enemy then
            if id and id>0 and st.judged==x.target then st.seenEffect=x.target end
            if id==0 and st.seenEffect==x.target then st.judged,st.seenEffect=nil,nil end
            local need=st.judged~=x.target and (id==0 or evidence=="unknown")
            x.upkeep=need and id==0 and A.upkeepFilter[x.seal]==true
            local candidate=A.upkeepFilter[x.seal] or certainty=="unknown" and
                (not st.awaitSeal or A.upkeepFilter[st.awaitSeal])
            x.maintenanceGate=need and candidate and not x.upkeep and ns.maintenanceBound==true
            local shield = unique(read,"player",shieldIDs,"HELPFUL|PLAYER")
            if shield then x.holyShield = shield ~= 0 end
            x.shield = equipped(17) == "INVTYPE_SHIELD"
            x.takingHits = call(UnitDetailedThreatSituation,"player","target")==true
                and call(UnitIsUnit,"targettarget","player")==true and call(UnitAffectingCombat,"target")==true
        elseif st.actor.task then
            if st.actor.task.kind=="clean" then x.dispel=dispel() end
            if st.actor.task.kind=="heal" and st.detail then
                x.heal={kind=st.detail,deadline=st.actor.task.expires,margin=0.2,vigilRemaining=remaining}
            end
        end
    end

    local function readSpells(st,t,o,x,read)
        local weapon = equipped(16)
        local armed = weapon=="INVTYPE_WEAPON" or weapon=="INVTYPE_2HWEAPON" or weapon=="INVTYPE_WEAPONMAINHAND"
        for key in pairs(labels) do
            local id = st.actor.known[key]
            if id then
                local data = call(read.spell,t,o,id)
                if field(data,"id") == id then
                    local own = selfCast[key] or P.seals[id]
                    local eligible = own or (allyCast[key] and x.relation=="friend")
                        or (not allyCast[key] and x.relation=="enemy")
                    if key=="HolyStrike" then eligible = eligible and armed end
                    if key=="HolyShield" then eligible = eligible and x.shield==true end
                    x.spells[id] = {usable=field(data,"usable")==true and field(data,"oom")==false,
                        oom=field(data,"oom"),via=field(data,"via"),rawRange=field(data,"range"),
                        rawUsable=field(data,"usable"),rawReady=field(data,"ready"),
                        eligible=eligible==true, inRange=own==true or field(data,"range")==true,
                        cast=num(field(data,"cast")), cost=field(data,"kind")==0 and num(field(data,"cost")) or nil}
                end
            end
        end
    end

    function A.refreshTalents(st)
        revoke(st);st.points=nil;st.last=nil
    end
    function A.collect(st,t,cfg,read)
        local o = read.base(t,0)
        st.last, st.ticket = nil, t
        local s = st.actor
        if s.time and t.now < s.time then
            revoke(st)
            s.time = nil -- the driver already invalidated its pre-rollback view
        end
        if t.config ~= st.config or t.revision < st.revision then
            revoke(st)
            return o,nil
        end
        if t.revision ~= st.revision then
            -- Same config in combat: refresh the book without losing paid clocks.
            s:refresh(learned,false)
            st.revision, st.unsealed = t.revision, learned(1310735)
        end
        if s.target ~= t.target then
            revoke(st)
            s.target = t.target
        end
        local x={page=s.page,target=s.target,now=t.now,strategy=cfg.strategy,spells={},
            live=true,generation=table.concat({t.config,t.shape,t.revision},":"),
            conditional=ns.nativeChoiceBound==true
                and (not st.awaitSeal or A.damageFilter[st.awaitSeal]==true),
            combat=call(UnitAffectingCombat,"player"),alive=living("player"),
            relation=relation(),targetAlive=living("target"),moving=call(read.moving)}
        local pts = call(read.points,groups)
        if pts == nil and not read.talentText then x.points = st.points else x.points = points(pts) end
        if x.relation and x.targetAlive then health(x) end
        -- A deliberate hostile selection may present the first trained attack.
        -- No tactical tasks or native alternates are armed before combat.
        local duty=P.role(x)
        x.opener=x.combat==false and cfg.combatOnly==false and x.relation=="enemy"
            and x.targetAlive==true and (duty=="ret" or duty=="basic")
            and call(IsMounted)==false and call(UnitOnTaxi,"player")==false
        if x.relation=="enemy" and call(UnitIsPlayer,"target")==false then
            local _,kind,ok=api.Pair(UnitCreatureType,"target")
            x.exorcism=ok and (kind==3 or kind==6)
        end
        local npc = x.relation=="enemy" and call(UnitIsPlayer,"target")==false
        x.tauntable = npc and s.task ~= nil and s.task.kind=="take" and st.detail=="confirm"
        if x.alive == true and type(x.combat)=="boolean" then
            observe(st,x,read)
            if x.combat or x.opener then readSpells(st,t,o,x,read) end
        end
        return o,{ticket=t,base=o,resource=read.resource,gcd=read.gcd,x=x,npc=npc,token=s.token}
    end

    -- Build once per layout/configuration. Changes in visibility or cooldown
    -- never move the other skills. Slot keys remain compatible with FCC2.
    local function plan(st,cfg,currentRole)
        local role=currentRole or P.role({strategy=cfg.strategy,points=st.points})
        local known=st.actor.known
        local timers={}
        if cfg.timers~=false then
            if role=="holy" then
                timers.bottom1=known.HolyShock or known.FlashOfLight or known.HolyLight
                timers.bottom2=known.LightsVigil
                timers.bottom3=known.Cleanse or known.Purify
            else
                if cfg.reserveJudgement=="hold" or (role=="prot" and cfg.reserveJudgement~="allow") then
                    timers.bottom2=known.Judgement
                end
                if role=="prot" then timers.bottom3=known.HolyShield end
            end
        end
        if role=="holy" and cfg.favor~=false then timers.bottom4=known.DivineFavor end
        if role=="prot" and cfg.bulwark~=false then timers.bottom4=known.TemplarsBulwark end
        return timers,role
    end
    function A.layout(st,cfg)
        local timers,role=plan(st,cfg)
        local known=st.actor.known
        local mask={top1=cfg.seal and true,top2=cfg.mana,top3=cfg.echo and role=="ret" and st.unsealed}
        local example={role=roles[role]}
        local primary=role=="holy" and (known.HolyShock or known.FlashOfLight or known.HolyLight)
        if role~="holy" then
            primary=known.HolyStrike or (not timers.bottom2 and known.Judgement) or known.Exorcism
        end
        if primary and cfg.main then example.main=icon(primary,"action") end
        local seal=known[P.preferredSeal(st.actor,role)]
        if cfg.seal and seal then example.top1=icon(seal,"present","圣印");example.top1.seconds=12 end
        if mask.top2 then example.top2=icon(20268,"present","法力%",72) end
        if mask.top3 then example.top3=icon(1311703,"present","回响",3) end
        for name,id in pairs(timers) do
            mask[name]=true
            if not example.main or example.main.id~=id then example[name]=icon(id,"native")
            else example[name]={kind="placeholder",label="备"} end
        end
        if cfg.effect and known.Judgement then example.left=icon(20186,"present","审判");example.left.seconds=8 end
        if not example.main then example.main={kind="placeholder",label="下步"} end
        st.timers=timers
        return mask,example
    end
    local function render(st, x, result, v, opt)
        local role=result.role or P.role(x)
        local out, displayed = {role=roles[role] or "圣骑士"}, {}
        local function slot(name,id,kind,label,n)
            if id and id > 0 and not displayed[id] then
                displayed[id], out[name] = true, icon(id,kind,label,n)
            end
        end
        slot("main",result.main,"action")
        if result.preview and not result.main then
            local proof=v.forecast[result.preview]
            slot("main",result.preview,proof.kind,proof.kind=="wait" and not proof.availableSoon and "等待" or "下个")
            out.main.seconds=proof.seconds
        end
        if result.conditional then
            local alt=icon(result.conditional,result.conditionalKind,"审判")
            alt.damage=x.conditional==true
            alt.upkeep=x.maintenanceGate==true
            local f=v.forecast and v.forecast[result.conditional]
            if f then alt.seconds=f.seconds end
            out.conditional=alt
        end
        if result.condition then
            slot("right",result.condition,result.kind=="clean" and "action" or "opportunity",
                result.kind=="take" and "接手" or nil)
        end
        if result.effect then
            slot("left",result.effect,"present",P.vigils[result.effect] and "守望" or "审判")
            if out.left then out.left.seconds=x.effectLeft end
        end
        if opt.seal and x.alias then
            slot("top1",x.alias,"present","圣印")
            if out.top1 then out.top1.seconds=x.sealLeft end
        elseif opt.seal and x.seal and x.seal>0 then
            slot("top1",x.seal,"present","圣印")
            if out.top1 then out.top1.seconds=x.sealLeft end
        elseif opt.seal and x.seal==0 then
            local id=st.actor.known[P.preferredSeal(st.actor,role)]
            slot("top1",id,"missing","缺印")
        elseif opt.seal and st.bound then
            -- This is a paint request. Only the client can reveal the empty
            -- state. An unreadable aura can outlive awaitSeal's whole lifetime.
            local age=st.sealAt and x.now-st.sealAt
            local quiet=age and age>=0 and age<.5
            out.top1={kind="native",label="圣印"}
            if x.combat and x.sealReason=="unknown" and not quiet then
                out.top1.missingID=st.actor.known[P.preferredSeal(st.actor,role)]
            end
        end
        if result.mana then slot("top2",20268,"present","法力%",result.mana) end
        if result.echo then slot("top3",result.echo.id,"present","回响",result.echo.stacks) end

        local timers=st.timers or plan(st,opt,role)
        if opt.timers then
            for name,id in pairs(timers) do
                local key=P.family[id]
                local row=v.spells[id]
                local show=st.actor.known[key]==id
                if name=="bottom4" then show=show and row and row.ready==false end
                if name=="bottom1" then
                    show=show and role=="holy" and not out.main
                elseif key=="Judgement" then
                    show=show and P.holdJudgement(st.actor,x,role,opt)
                end
                if show then slot(name,id,not row and "native" or row.ready and "ready" or "cooldown",
                    key=="Judgement" and "审判" or key=="HolyStrike" and "打击" or nil) end
            end
        end
        if result.bulwark then slot("bottom4",result.bulwark,"ready")
        elseif result.favor then slot("bottom4",result.favor,"ready") end
        return out
    end

    function A.draw(st,v,ctx,cfg)
        st.last,st.areaFrame=nil,nil
        if not ctx or not v then return {} end
        local t,x,s = ctx.ticket,ctx.x,st.actor
        local now = num(call(GetTime))
        if not now or now<v.now or now-v.now>0.5 or ctx.used or st.ticket~=t or v.frame~=t.frame or v.version~=t.version or v.shape~=t.shape
            or v.target~=t.target or v.config~=t.config or v.revision~=t.revision
            or t.config~=st.config or st.revision~=t.revision or x.page~=s.page or s.target~=t.target
            or t.serial~=st.serial or v.serial~=t.serial or ctx.token~=s.token then return {} end
        ctx.used=true
        if v.reason=="barrier" then
            revoke(st)
            return {}
        end
        if type(x.combat)~="boolean" or x.alive~=true or ctx.base.alive~=true then
            revoke(st)
            return {}
        end
        if not x.combat then revoke(st);x.conditional=false end
        if not v.targetFresh and not v.limited and not v.forecast then s.decision,s.conditional=nil,nil end
        local duty=P.role(x)
        local reach=x.spells[s.known.HolyStrike]
        local nearby=reach and reach.inRange and reach.eligible and x.moving==false
        local enemy=x.combat and x.targetAlive and x.relation=="enemy" and ctx.npc
        if st.area and (not enemy or not nearby or st.area.target~=t.target or st.area.config~=t.config
            or st.area.shape~=t.shape or st.area.revision~=t.revision or st.area.role~=duty
            or st.area.expires<=now or s.task) then st.area=nil end
        if enemy and nearby and v.areaTarget and duty~="holy" then
            st.areaFrame={now=now,target=t.target,config=t.config,shape=t.shape,revision=t.revision,role=duty}
        end
        x.area=st.area~=nil and v.areaTarget==true
        x.horizon=v.horizon
        local fighting=x.combat and x.targetAlive and x.relation=="enemy"
        if not v.targetFresh and not v.limited and not v.forecast then
            x.relation,x.targetAlive,x.effect=nil,nil,nil
        end
        if x.targetAlive==false then revoke(st) end
        x.now,x.revision=now,v.through or ((v.limited or v.forecast) and v.serial)
        x.limited,x.forecast=v.limited,v.forecast
        x.free=v.free==true and v.targetFresh==true and v.synced==true and v.gcdClear==true
        x.gcd=v.gcdClear~=true
        if v.power and v.power.kind==0 then x.mana,x.maxMana=v.power.value,v.power.limit end
        for id,a in pairs(x.spells) do
            local row = v.spells[id]
            if row then a.ready,a.checked=row.ready,row.through end
        end
        local opt=options(cfg)
        local result=P.evaluate(s,x,opt)
        ctx.support=duty=="holy" or result.kind=="clean"
        -- Only the display can use a valid numeric sample waiting for calibration.
        local power=ctx.base.power
        if opt.mana and not result.mana and power and power.kind==0 and power.sample==t
            and num(power.value) and num(power.limit) and power.limit>0
            and power.value>=0 and power.value<=power.limit then
            result.mana=math.floor(100*power.value/power.limit)
        end
        if x.combat and v.synced and v.targetFresh and x.targetAlive==true and x.relation and result.role then
            st.last={target=t.target,page=s.page,now=v.now,role=result.role,relation=x.relation,npc=ctx.npc}
        end
        local out=render(st,x,result,v,opt)
        local k=s.known.HolyStrike
        local row=k and x.spells[k]
        local hit=not k and "未确认已学" or not row and "未查" or row.oom==true and "缺蓝"
            or row.oom~=false and "未知" or not row.eligible and "目标或武器"
            or not row.inRange and "距离未确认" or not row.usable and "不可用"
            or not (row.ready or (v.limited and v.limited[k])) and "冷却未确认" or "可用"
        local seal=x.seal==0 and "缺失" or x.seal and "生效" or st.bound and "原生显示" or "未知"
        st.diag="圣印"..seal.."，神圣打击"..hit.."，审判"..(s.known.Judgement and "已学" or "未确认")
        if x.seal==nil and s.known.Judgement then
            st.diag=st.diag..(out.conditional and "（已请求按圣印和目标效果显示）" or "（印种未知）")
        end
        if not x.healthPct and s.known.HammerOfWrath and fighting then st.diag=st.diag.."，斩杀血量未知" end
        if x.area then st.diag=st.diag.."，多目标已确认" end
        if not x.combat then st.diag=st.diag..(x.opener and "，起手" or "，脱战仅显示状态") end
        if x.combat and opt.main and not result.main and not result.preview and not result.conditional then
            if out.role==roles.holy then st.diag=st.diag.."，神圣职责"
            elseif s.task then st.diag=st.diag.."，任务中"
            elseif not fighting then st.diag=st.diag.."，无存活敌对目标"
            elseif not v.free and not v.limited then st.diag=st.diag.."，等待有效读数" end
        end
        if fighting and not out.main and not out.conditional and (ctx.base.gcd.clear~=false or not st.lastBlock) then
            st.lastBlock=st.diag.."，法力"..(ctx.resource or "未知").."，公共冷却"..(ctx.gcd or "未知")
        end
        return out
    end

    function A.command(st,cmd,arg,cfg)
        if cmd=="cancel" then
            revoke(st)
            st.last=nil
            return "已取消当前任务。"
        end
        if cmd=="area" then
            if arg~="confirm" then return "确认多目标安全、未铺奉献且可停留8秒，输入 /fcc area confirm。" end
            local r,now=st.areaFrame,num(call(GetTime))
            if not st.actor.known.Consecration then return "未确认已学奉献。" end
            if not r or not now or now<r.now or now-r.now>.5 or st.actor.task or st.actor.target~=r.target
                or call(UnitAffectingCombat,"player")~=true or relation()~="enemy" or living("target")~=true then
                return "请站定并选中近战范围内的敌人，确认无其他任务。" end
            st.area={target=r.target,config=r.config,shape=r.shape,revision=r.revision,role=r.role,expires=now+5}
            st.areaFrame=nil
            return "已允许本次多目标奉献，5秒内有效。"
        end
        if cmd~="take" and cmd~="clean" and cmd~="heal" then return nil end
        arg=arg or ""
        if cmd=="take" and arg~="confirm" then
            return "确认轮到您接手且目标可被嘲讽后，输入 /fcc take confirm。"
        end
        if cmd=="heal" and arg~="" and arg~="steady" and arg~="large" and arg~="party" then
            return "治疗任务可选 /fcc heal、/fcc heal steady、/fcc heal large 或 /fcc heal party。"
        end
        if cmd=="clean" and arg~="" then return "请使用 /fcc clean。" end
        local last,now,s=st.last,num(call(GetTime)),st.actor
        if not last or not now or now<last.now or now-last.now>0.5 or last.page~=s.page
            or last.target~=s.target or call(UnitAffectingCombat,"player")~=true
            or living("target")~=true or relation()~=last.relation then
            return "当前目标尚未确认。"
        end
        if cmd=="take" then
            if last.role~="prot" or not last.npc or last.relation~="enemy" then
                return "接手需要防护策略和可嘲讽的敌方目标。"
            end
        elseif last.relation~="friend" or (cmd=="heal" and last.role~="holy") then
            return "请选择友方目标。治疗任务需要神圣策略。"
        end
        local seconds=cmd=="heal" and 10 or 5
        if not s:assign(cmd,s.token+1,now+seconds,s.page,s.target) then return "任务未生效。" end
        st.area=nil
        st.detail=arg~="" and arg or nil
        st.last=nil
        if cmd=="heal" then return "已记录治疗请求，复核目标后提示，限时 10 秒。" end
        if cmd=="clean" then return "已记录驱散请求，复核目标后提示，限时 5 秒。" end
        return "已记录接手请求，复核目标后提示，限时 5 秒。"
    end
end)
