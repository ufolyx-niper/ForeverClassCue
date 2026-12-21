-- SPDX-License-Identifier: GPL-2.0-only
-- One observer per character. Only plain derived facts and public spell
-- numbers enter the ring. The recommendation engine never reads it.
local _,n=...
-- Stamped by sync_docs. Metadata may still describe the preceding UI.
n.version = "1.3.0"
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
    enabled=db.choice==true or (db.choice==nil and channel=="playtest")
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
local function battle(v,c,o,read,state)
    if n.preview then return end
    local combat=A.Call(UnitAffectingCombat,"player")==true
    if not combat and not o.main and not o.conditional then
        if last then put("idle");last=nil end
        return
    end
    local parts={n.active, o.role or "?",read.talentText or "?",combat and "fight" or "open",
        "t"..v.target,"p"..v.serial,v.reason or "ready", read.reason or "-",read.fence or "-",
        "29515="..(read.classic or "?"),"61304="..(read.retail or "?"),"source="..id(read.gcdSource),
        "gcd="..(read.gcd or "?"),"free"..flag(v.free),"target"..flag(v.targetFresh),"S"..icon(o.top1),
        "M"..icon(o.main),"C"..icon(o.conditional),"L"..icon(o.left),"R"..icon(o.right),
        "hud"..flag(n.db.cueEnabled),"bind"..flag(n.nativeChoiceBound),n.choiceRequest or "-"}
    if read.castReason then
        local why=read.castReason
        if v.castPreview then why=o.main and "preview" or "policy" end
        parts[#parts+1]="cast="..why
    end
    if n.active=="PALADIN" then
        traceForecast(v,o,state)
        parts[#parts+1]="sealClip"..flag(n.sealClip)
        local x=c.x
        parts[#parts+1]=x.sealReason or "seal?"
        parts[#parts+1]=x.seal==0 and "empty" or id(x.alias or x.seal)
        parts[#parts+1]=x.relation or "none"
        parts[#parts+1]="reserve="..n.db.reserveJudgement
        for _,key in ipairs({"Judgement","HolyStrike","HammerOfWrath","Exorcism","Consecration","HolyShield"}) do
            local k=state.actor.known[key]
            local z=k and x.spells[k]
            if z then
                parts[#parts+1]=id(k)..":"..flag(z.eligible)..flag(z.rawRange)..flag(z.rawUsable)..flag(z.oom)..
                    flag(z.cost~=nil)..flag(z.cast~=nil)..flag(z.rawReady)..flag(v.limited and v.limited[k])..
                    (v.forecast and v.forecast[k] and v.forecast[k].kind or ".")..(z.via or "")
                if key=="Judgement" and z.rawRange==nil then parts[#parts+1]="bar"..actionRange(k) end
            end
        end
    else
        local ids={}
        for k in pairs(v.spells) do ids[#ids+1]=k end
        if v.limited then for k in pairs(v.limited) do if not v.spells[k] then ids[#ids+1]=k end end end
        table.sort(ids)
        for i=1,math.min(14,#ids) do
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
        if n.active=="DRUID" then
            parts[#parts+1]="form="..(c.r.form or "?")
            parts[#parts+1]="limit="..(c.modeReason or "-")
        elseif n.active=="SHAMAN" then
            parts[#parts+1]="reserve"..flag(n.db.reserve)
            if c.usedLevelBolt then parts[#parts+1]="fallback=bolt" end
            if c.modeReason then parts[#parts+1]="limit="..c.modeReason end
        end
    end
    change("view",table.concat(parts," "))
end
function R.live(...)safe(battle,...)end
local function hunter(s,o,why)
    if n.preview or not s then return end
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
    change("view",table.concat(a," "))
end
function R.hunter(...)safe(hunter,...)end
