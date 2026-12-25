-- SPDX-License-Identifier: GPL-2.0-only
-- One observer per character. Only plain derived facts and public spell
-- numbers enter the ring. The recommendation engine never reads it.
local _,n=...
-- Stamped by sync_docs. Metadata may still describe the preceding UI.
n.version = "1.5.4"
local build=" build="..n.version
local R={}
n.Record=R
local A=n.ReadAPI
local LIMIT=3600
local lastForecast
local db,enabled,fault,confirm,last,at,frame,lastGCD,lastClear
local function id(v)
    v=n.Clean(v)
    if type(v)=="number" and v%1==0 and v>0 and v<100000000 then return tostring(v) end
    return "?"
end
local function flag(b)
    b=n.Clean(b)
    if b==true then return "+" elseif b==false then return "-" end
    return "?"
end
-- Keep the first entry in chronological order, extending only its count
-- and last timestamp. Never group unrelated IDs or cross action boundaries.
local batches,window,keys
local function bucket(kind,text,now)
    if not ((kind=="fail" or kind=="quiet") and text:match("^%d+$")
        or kind=="ledger" and text:match("^failed %d+ unmatched$")) then
        if kind~="view" and kind~="predict" and kind~="gcd" then batches=nil end
        return
    end
    local key=kind.." "..text
    if not batches or now<window or now-window>=1 or (keys>=16 and not batches[key]) then
        batches,window,keys={},now,0
    end
    local group=batches[key]
    if group and db.total-group.seq<LIMIT and now>=group.at then
        group.count=group.count+1
        group.at=now
        db.lines[group.index]=group.first..(" x%d last=%.3f"):format(group.count,now)
        return key,true
    end
    return key,false
end

local function put(kind,text)
    if not enabled or not db then return end
    if kind=="clear" or kind=="enter" or kind=="leave" or kind=="target" or kind=="on" then lastForecast=nil end
    if kind=="clear" then
        if text==lastClear then return end
        lastClear=text;last=nil
    elseif kind=="view" or kind=="on" or kind=="login" then lastClear=nil end
    local now=A.Now()
    text=text or ""
    if kind=="enter" or kind=="leave" or kind=="end" then text=n.active end
    if kind=="login" or kind=="on" or kind=="enter" or kind=="leave" or kind=="end" or kind=="view" then
        text=text..build
    end
    local line=("%.3f %s %s"):format(now,kind,text)
    -- Drop oversize records as a unit, never truncate a multibyte word.
    if #line>640 and kind=="view" then
        local start=text:find(" out=",1,true)
        if start then line=("%.3f view %s%s"):format(now,text:sub(1,start-1),build) end
    end
    if #line>640 then return end
    local key,merged=bucket(kind,text,now)
    if merged then return end
    if key and #line<=580 then
        if not batches[key] then keys=keys+1 end
        batches[key]={index=db.next,seq=db.total+1,first=line,count=1,at=now}
    end
    db.lines[db.next]=line
    db.next=db.next%LIMIT+1
    db.count=math.min(LIMIT,db.count+1)
    db.total=db.total+1
end
local function safe(fn,...)
    if not enabled or fault then return end
    if not pcall(fn,...) then enabled=false;fault=true end
end
local function change(tag,line)
    local now=A.Now()
    if line~=last or not at or now<at or now-at>=1 then
        put(tag,line);last=line;at=now
    end
end
local function reset()
    batches=nil
    db={version=1,lines={},count=0,total=0,next=1,choice=db and db.choice}
    FCCCombatLog=db;lastForecast=nil;last=nil;at=nil;lastGCD=nil;lastClear=nil
end
local events={PLAYER_REGEN_DISABLED="enter",PLAYER_REGEN_ENABLED="leave",PLAYER_TARGET_CHANGED="target",
    ACTIVE_TALENT_GROUP_CHANGED="page",PLAYER_TALENT_UPDATE="talent",PLAYER_LOGOUT="end",
    PLAYER_EQUIPMENT_CHANGED="equip",PLAYER_DEAD="dead",UPDATE_SHAPESHIFT_FORM="form"}
local unit={UNIT_SPELLCAST_SENT="sent",UNIT_SPELLCAST_START="start",UNIT_SPELLCAST_SUCCEEDED="ok",
    UNIT_SPELLCAST_FAILED="fail",UNIT_SPELLCAST_FAILED_QUIET="quiet",UNIT_SPELLCAST_INTERRUPTED="stop"}
local function event(_,ev,who,a,b,c)
    if ev=="SPELL_UPDATE_COOLDOWN" then if R.book then R.cooldown(R.book()) end;return end
    if events[ev] then put(events[ev]);last=nil;return end
    if n.Clean(who)~="player" or not unit[ev] then return end
    -- Never touch the target name or raw cast identifier.
    local spell
    if ev=="UNIT_SPELLCAST_SENT" then spell=n.Clean(c) else spell=n.Clean(b) end
    put(unit[ev],id(spell))
end
function R.start()
    if frame then return end
    local old=FCCCombatLog
    if type(old)=="table" and old.version==1 and type(old.lines)=="table"
        and type(old.next)=="number" and old.next>=1 and old.next<=LIMIT and old.next%1==0
        and type(old.total)=="number" and old.total>=0 and old.total%1==0
        and old.count==math.min(old.total,LIMIT) and old.next==old.total%LIMIT+1 then
        db=old
    else reset() end
    if type(db.choice)~="boolean" then db.choice=nil end
    local channel=A.Call(C_AddOns and C_AddOns.GetAddOnMetadata,"ForeverClassCue","X-FCC-Channel")
    enabled=db.choice==true or (db.choice==nil and (channel=="playtest" or channel=="release"))
    frame=CreateFrame("Frame")
    R.frame=frame
    if n.active=="PALADIN" then pcall(frame.RegisterEvent,frame,"SPELL_UPDATE_COOLDOWN") end
    for k in pairs(events) do pcall(frame.RegisterEvent,frame,k) end
    for k in pairs(unit) do pcall(frame.RegisterUnitEvent,frame,k,"player") end
    frame:SetScript("OnEvent",function(...)safe(event,...)end)
    put("login",n.active)
end
function R.note(tag,text) safe(put,tag,text) end
function R.state()
    if fault then return "记录异常，已暂停" end
    if not db then return "尚未启动" end
    return (enabled and "记录中" or "已停止").." · "..db.count.." / "..LIMIT.." 条"
end
function R.on() return enabled==true end
function R.armed() return confirm and A.Now()<=confirm end
function R.command(text)
    local cmd,arg=text:lower():match("^%s*(%S+)%s*(.-)%s*$")
    if cmd~="trace" then return false end
    local msg
    if not db then msg="记录尚未启动"
    elseif arg=="on" then db.choice=true;fault=nil;enabled=true;last=nil;lastGCD=nil;put("on",n.active)
    elseif arg=="off" then put("off");db.choice=false;enabled=false
    elseif arg=="mark" then
        if enabled then put("mark");last=nil;msg="已标记当前时间" else msg="请先开启记录" end
    elseif arg=="clear" then
        if A.Call(InCombatLockdown)~=false then msg="请脱战后清空"
        elseif R.armed() then reset();confirm=nil;msg="已清空本角色的战斗记录"
        else confirm=A.Now()+8;msg="8 秒内再次清空以确认" end
    elseif arg~="" and arg~="status" then msg="/fcc trace on | off | mark | clear | status" end
    if arg~="clear" then confirm=nil end
    print("Forever Class Cue  "..(msg or R.state()))
    if n.RefreshOptions and A.Call(InCombatLockdown)==false then pcall(n.RefreshOptions) end
    return true
end
local function icon(row)
    return row and (id(row.id)..":"..(row.kind or "?")) or "-"
end
-- Diagnostic cross-check only. Never turn a macro, a secret, or a nil
-- answer into permission to cast. No action bar writes or polling.
local function actionRange(id)
    local api=C_ActionBar
    local list=A.Call(api and api.FindSpellActionButtons,id)
    local answer
    if type(list)~="table" then return "?" end
    for i=1,12 do
        local slot=A.Num(A.Field(list,i))
        if not slot then break end
        local kind,spell=A.Pair(GetActionInfo,slot)
        if kind=="spell" and spell==id and A.Call(api.HasRangeRequirements,slot)==true then
            local yes=A.Call(api.IsActionInRange,slot,"target")
            if type(yes)=="boolean" then
                if answer~=nil and answer~=yes then return "!" end
                answer=yes
            end
        end
    end
    return flag(answer)
end
local function gcdEvent(known)
    local list={}
    for _,k in ipairs({"Judgement","HolyStrike"}) do
        local spell=known[k]
        if spell then
            local cd=A.SpellAPI("GetSpellCooldown",spell)
            list[#list+1]=id(spell)..":"..flag(A.Field(cd,"isOnGCD"))..flag(A.Field(cd,"isActive"))
        end
    end
    if #list>0 then
        local text=table.concat(list," ")
        if text~=lastGCD then put("gcd",text);lastGCD=text end
    end
end
function R.cooldown(known) safe(gcdEvent,known) end
-- Public display evidence only. Changes are recorded on second boundaries,
-- not on every frame of a countdown. Never inspect aura container contents.
local function traceForecast(v,o,state)
    local fields={}
    for _,name in ipairs({"Judgement","HolyStrike"}) do
        local key=state.actor.known[name]
        local r=key and v.forecast and v.forecast[key]
        if r then
            local why=r.clearHint and "clearHint" or r.retarget and "retarget" or r.returning and "range" or r.bridge and "bridge" or r.pending and "pending" or r.elapsed and "elapsed" or r.estimate
                or r.seconds and "read" or r.kind
            fields[#fields+1]=id(key).."="..why..":"..(r.seconds and math.ceil(r.seconds) or "?")
        end
    end
    local alt=o.conditional
    if alt then fields[#fields+1]="gate"..flag(alt.damage)..flag(alt.upkeep) end
    local line=table.concat(fields," ")
    if line~=lastForecast then
        lastForecast=line
        if line~="" then put("predict",line) end
    end
end
-- Optional fields describe existing evidence, not a second decision engine.
-- Keep the original view intact when space is tight. put() also checks the
-- exact formatted record, so a very long timestamp cannot evict a legacy row.
local function view(base,result,detail,extra)
    local room=640-#base-#build-32
    if #result+1<=room then
        if detail and #result+#detail+2<=room then
            base=base.." "..result.." "..detail
            if extra and #result+#detail+#extra+3<=room then base=base.." "..extra end
        else
            base=base.." "..result
        end
    end
    change("view",base)
end
local function integer(number)
    number=n.Clean(number)
    if type(number)=="number" and number>=0 and number<=99999999 and number%1==0 then return tostring(number) end
    return "?"
end
local outcomes={action="action",next="next",wait="wait",ready="status",cooldown="status",
    native="status",present="status",missing="status",opportunity="status"}
local gates={disabled="disabled",unconfirmed="scan",condition="condition",requested="request",
    range="range",["no-target"]="target",caption="caption",empty="empty",fault="fault"}
local function liveResult(v,o,read)
    local main=o.main
    local kind=main and (outcomes[main.kind] or "?") or (o.conditional and "conditional" or "none")
    local gate
    if not n.db.cueEnabled then gate="disabled"
    elseif n.db.main==false and not main then gate="mainoff"
    elseif n.liveMainGate=="condition" then gate="condition"
    elseif n.liveMainGate=="range" then gate="range"
    elseif n.liveMainGate=="request" and main then gate="request"
    elseif n.choiceRequest=="requested" or n.choiceRequest=="partial" then gate="native"
    elseif n.choiceRequest=="failed" then gate="failed"
    elseif not main then gate="empty" end
    local origin=""
    if n.active=="PALADIN" then
        origin=" input="..(read.inputRelation=="enemy" and "E" or read.inputRelation=="friend" and "F" or "?")
    end
    local reason=v.reason=="barrier" and "reset" or read.transition=="shape" and "shape"
        or read.transition=="unknown" and "loss" or nil
    local why=reason and (" block="..reason) or ""
    if v.offGCD then
        for key in pairs(v.offGCD) do why=why.." instant="..id(key);break end
    elseif read.offReason then
        why=why.." instant="..read.offReason
    end
    return "out="..kind.."/"..(gate or "?"),
        "ev="..flag(v.gcdClear)..flag(v.targetFresh)..flag(v.free)..flag(v.castPreview~=nil or v.castIntent~=nil)..origin..why
end

-- Only fixed tokens go into the file. Never persist API error or player text.
local scanCodes={ok="ok",plate="plate",idle="idle",scan="scan",notarget="target",
    unengaged="idleEnemy",combat="combat",range="range",threat="threat"}
local fillCodes={
    ["已关闭"]="off",["需要射击专精和三级狙击"]="spec",
    ["战斗或目标条件未满足"]="scene",["移动、施法或等待同步"]="busy",
    ["主技能没有确认的空档"]="shots",["多重射击没有确认的空档"]="multi",
    ["空档过短"]="short",["狙击等级待确认"]="rank",
    ["二级技能编号待确认"]="alias",["二级未确认就绪或不在射程"]="ready",
    ["当前法力受限"]="hidden",["低于法力门槛"]="mana",
    ["乱射没有确认的空档"]="volley",["读取二级状态失败"]="error",
}
local function hunterDetail(s,o)
    local mode=n.singleLock and s.targetsManual==1 and "lock" or
        (s.targetsManual==0 and "auto" or s.targetsManual and "manual" or "?")
    local scan=n.targetStatus
    local count,source,partial="?","?","?"
    if mode=="auto" and scan and scan.effective==s.targets then
        source=scanCodes[scan.code] or "?"
        if scan.valid then count=integer(scan.count) end
        if scan.partial or (scan.unknown or 0)>0 then partial="+"
        elseif scan.valid then partial="-" end
    end
    local why
    if o.key=="sniperTwo" then why="chosen"
    elseif s.fillReason then why=fillCodes[s.fillReason]
    elseif s.filler then why="defer"
    elseif s.mmSniper==false or n.db.fillMode=="off" then why="off"
    elseif s.spec~="mm" then why="spec"
    elseif not (s.spells and s.spells.sniper and s.spells.sniper.id==1310786) then why="rank" end
    return "aoe="..mode.."/"..count.."/"..integer(s.targets).."/"..source.."/"..partial..
        " t"..integer(s.generation).." p"..integer(s.actionSerial)..
        " evh="..flag(s.target)..flag(s.playerAlive)..flag(s.moving)..flag(s.casting).." fill="..(why or "?")..(s.selectionReason and " select="..s.selectionReason or "")
end
local function spellEvidence(v,k,z)
    return id(k)..":"..flag(z.eligible)..flag(z.rawRange)..flag(z.rawUsable)..flag(z.oom)..
        flag(z.cost~=nil)..flag(z.cast~=nil)..flag(z.rawReady)..flag(v.limited and v.limited[k])..
        (v.forecast and v.forecast[k] and v.forecast[k].kind or ".")..(z.via or "")
end
local function battle(v,c,o,read,state)
    if n.preview or not v or not c or not o or not read or not n.db then return end
    if n.active=="PALADIN" and (not c.x or not state or not state.actor) then return end
    local combat=A.Call(UnitAffectingCombat,"player")==true
    if not combat and not o.main and not o.conditional and not o.judge then
        if last then put("idle");last=nil end
        return
    end
    local parts={n.active, o.role or "?",read.talentText or "?",combat and "fight" or "open",
        "t"..v.target,"p"..v.serial,v.reason or "ready", read.reason or "-",read.fence or "-",
        "29515="..(read.classic or "?"),"61304="..(read.retail or "?"),"source="..id(read.gcdSource),
        "gcd="..(read.gcd or "?"),"free"..flag(v.free),"target"..flag(v.targetFresh),"S"..icon(o.top1),
        "M"..icon(o.main),"C"..icon(o.conditional),"L"..icon(o.left),"R"..icon(o.right or o.judge),
        "hud"..flag(n.db.cueEnabled),"bind"..flag(n.nativeChoiceBound),n.choiceRequest or "-"}
    local change=v.selectionReason or c.x and c.x.selectionReason
    if change then parts[#parts+1]="select="..change end
    if read.castReason or v.castIntent then
        local why=read.castReason
        if v.castPreview then why=o.main and "preview" or "policy"
        elseif v.castIntent then why=o.main and "intent" or "policy" end
        parts[#parts+1]="cast="..why
    end
    local extra
    if n.active=="PALADIN" then
        traceForecast(v,o,state)
        parts[#parts+1]="sealClip"..flag(n.sealClip)
        local x=c.x
        if v.wake then parts[#parts+1]="wake="..v.wake end
        if v.rechecked then parts[#parts+1]="recheck="..id(v.rechecked) end
        local strike=state.actor.known.HolyStrike
        local cue=strike and v.forecast and v.forecast[strike]
        if cue and (cue.approach or cue.pending or cue.carry) then
            parts[#parts+1]="press="..(cue.pending and "sent" or cue.carry and "gap" or "near")
        end
        if state.actor.known.Exorcism then parts[#parts+1]="creature="..id(x.creature) end
        if x.pairReason then parts[#parts+1]="pair="..x.pairReason end
        local shock=state.actor.known.HolyShock
        if shock and x.spells[shock] then extra=spellEvidence(v,shock,x.spells[shock]) end
        parts[#parts+1]=x.sealReason or "seal?"
        parts[#parts+1]=x.seal==0 and "empty" or id(x.alias or x.seal)
        parts[#parts+1]=x.relation or "none"
        parts[#parts+1]="reserve="..n.db.reserveJudgement
        for _,key in ipairs({"Judgement","HolyStrike","HammerOfWrath","Exorcism","Consecration","HolyShield"}) do
            local k=state.actor.known[key]
            local z=k and x.spells[k]
            if z then
                parts[#parts+1]=spellEvidence(v,k,z)
                if key=="Judgement" and z.rawRange==nil then parts[#parts+1]="bar"..actionRange(k) end
            end
        end
    else
        local ids={}
        for k in pairs(v.spells) do ids[#ids+1]=k end
        if v.limited then for k in pairs(v.limited) do if not v.spells[k] then ids[#ids+1]=k end end end
        table.sort(ids)
        for i=1,math.min(n.active=="MAGE" and 16 or 14,#ids) do
            local k=ids[i]
            parts[#parts+1]=id(k)..":"..flag(v.spells[k] and v.spells[k].ready)..flag(v.limited and v.limited[k])
        end
    end
    -- Compact, derived facts only. Never use a displayed seal or a
    -- defensive buff to infer an assignment.
    if n.active=="PALADIN" then
        local mode,via=n.CueCore.mode(n.db.strategy,nil,n.Paladin.role(c.x))
        parts[#parts+1]="mode="..mode.."/"..via
    elseif c.modeSource and o.role then
        parts[#parts+1]="mode="..(c.role or "?").."/"..c.modeSource
        if n.active=="MAGE" then
            if c.areaMode and c.areaMode~="single" then
                local hint=o.main and o.main.position
                parts[#parts+1]="pack="..c.areaMode.."/"..(c.count or 0).."/"..(c.areaReason or "-").."/"..(hint or "-")
            end
            if c.supply or c.arcReason or c.missile then
                extra="bag="..(c.supply or "-").." arc="..(c.arcReason or "-").." missiles="..(c.missile or "-")
            end
            if o.bottom1 then parts[#parts+1]="evo=request" end
            parts[#parts+1]="flow="..(c.flow or "-")
            parts[#parts+1]="charge="..(c.chargeState or "-")
            parts[#parts+1]="proc="..(c.proc or "-")
            parts[#parts+1]="cue="..(o.main and o.main.castPlan and "plan" or "base")
            if v.selectionReason=="steady" then parts[#parts+1]="stable=hold" end
            if o.top1 and o.top1.nativeProc or o.top3 and o.top3.nativeProc then
                parts[#parts+1]="nativeproc="..flag(o.top1 and o.top1.nativeProc)..flag(o.top3 and o.top3.nativeProc)
            end
            local r=c.rejected
            if r and next(r) then
                parts[#parts+1]="skip="..table.concat({r.fingers or "-",r.heat or "-",r.barrage or "-"},"/")
            end
            parts[#parts+1]="mana="..(v.limited and "single" or v.synced and "read" or "pending")
        elseif n.active=="DRUID" then
            parts[#parts+1]="form="..(c.r.form or "?")
            parts[#parts+1]="limit="..(c.modeReason or "-")
        elseif n.active=="SHAMAN" then
            parts[#parts+1]="reserve"..flag(n.db.reserve)
            if c.usedLevelBolt then parts[#parts+1]="fallback=bolt" end
            if c.modeReason then parts[#parts+1]="limit="..c.modeReason end
        end
    end
    local result,detail=liveResult(v,o,read)
    view(table.concat(parts," "),result,detail,extra)
end
function R.live(...)safe(battle,...)end
local function hunter(s,o,why)
    if n.preview or not s or not o or not n.db then return end
    if not s.inCombat and not s.target then
        if last then put("idle");last=nil end
        return
    end
    local a={"HUNTER",s.spec or "?",s.inCombat and "fight" or "open",o.key or "-",
        o.grey and "wait" or o.mask or "-",why or "-",flag(s.gcd),"source="..tostring(s.gcdSource or "?")}
    for _,key in ipairs({"arcane","aimed","sniper","hawk","multi","volley"}) do
        local r=s.spells[key]
        if r then a[#a+1]=id(r.id)..":"..flag(r.range)..flag(r.usable)..flag(r.oom)..flag(r.ownClear) end
    end
    local via=n.db.spec~="auto" and "manual" or s.spec=="generic" and "basic"
        or n.pointSpec and "talent" or "ability"
    a[#a+1]="mode="..(s.spec or "?").."/"..via
    local kind=not o.key and "none" or o.grey and "wait" or o.mask and "next" or "action"
    view(table.concat(a," "),"out="..kind.."/"..(gates[why] or "?"),hunterDetail(s,o))
end
function R.hunter(...)safe(hunter,...)end
