-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("HUNTER","SniperProbe",function(...)
local _,ns=...
-- A one-shot capture. No gameplay module reads this file's results.
local LOW,HIGH,RAPID,WELL=1310785,1310786,3045,1293537
local LIMIT,SECONDS=6000,1800
local frame,db,session
local eventKinds={
    UNIT_SPELLCAST_SENT="sent",UNIT_SPELLCAST_START="start",
    UNIT_SPELLCAST_SUCCEEDED="ok",UNIT_SPELLCAST_FAILED="fail",
    UNIT_SPELLCAST_FAILED_QUIET="quiet",UNIT_SPELLCAST_INTERRUPTED="interrupt",
    UNIT_SPELLCAST_DELAYED="delay",
}
-- Only plain typed scalars go to the writer. No tostring on game objects.
local function clean(v)
    if issecretvalue and issecretvalue(v) then return nil,"s" end
    if v==nil then return nil,"-" end
    return v
end
local function scalar(v)
    local x,err=clean(v)
    if err then return err end
    if type(x)=="boolean" then return x and "Y" or "N" end
    if type(x)=="number" and ns.ReadAPI.Num(x) then return string.format("%.12g",x) end
    return "x"
end
local function object(fn,...)
    if type(fn)~="function" then return nil,"m" end
    local ok,v=pcall(fn,...)
    if not ok then return nil,"e" end
    return clean(v)
end
local function one(fn,...)
    local x,err=object(fn,...)
    return err or scalar(x)
end
local function pair(fn,...)
    if type(fn)~="function" then return "m","m" end
    local ok,a,b=pcall(fn,...)
    if not ok then return "e","e" end
    return scalar(a),scalar(b)
end
local function index(t,k) return t[k] end
local function field(t,k,err)
    if err then return err end
    return one(index,t,k)
end
local function method(t,k,err)
    if err then return err end
    local f,why=object(index,t,k)
    return why or one(f,t)
end
local function manaCost(id)
    local rows,err=object(C_Spell and C_Spell.GetSpellPowerCost,id)
    if err then return err,err end
    local why="empty"
    for i=1,8 do
        local row,problem=object(index,rows,i)
        if problem then
            if problem~="-" then why=problem end
            return why,why
        end
        local kind=field(row,"type")
        if kind=="0" then return field(row,"cost"),field(row,"minCost") end
        if not tonumber(kind) then why=kind elseif why=="empty" then why="other" end
    end
    return "cap","cap"
end
local function rank(id)
    local api=C_Spell or {}
    local info,ie=object(api.GetSpellInfo,id)
    local cd,ce=object(api.GetSpellCooldown,id)
    local own,de=object(api.GetSpellCooldownDuration,id,true)
    local usable,oom=pair(api.IsSpellUsable,id)
    local cost,minimum=manaCost(id)
    return table.concat({
        one(IsPlayerSpell,id),one(C_SpellBook and C_SpellBook.IsSpellKnown,id),
        usable,oom,one(api.IsSpellInRange,id,"target"),
        one(GetSpellBaseCooldown,id),field(cd,"isActive",ce),field(cd,"isEnabled",ce),
        field(cd,"startTime",ce),field(cd,"duration",ce),method(own,"IsZero",de),
        method(own,"GetRemainingDuration",de),field(info,"spellID",ie),
        field(info,"castTime",ie),cost,minimum},",")
end
local function well()
    local restricted=one(C_Secrets and C_Secrets.ShouldAurasBeSecret)
    if restricted~="N" then return "gate:"..restricted end
    local a,err=object(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID,WELL)
    if err then return err end -- nil is only an empty query, never proof of absence.
    local id=field(a,"spellId")
    if id~="1293537" then return "id:"..id end
    return "1293537:"..field(a,"applications")
end
local function cast()
    if type(UnitCastingInfo)~="function" then return "m" end
    local ok,_,_,_,start,finish,_,_,_,id=pcall(UnitCastingInfo,"player")
    if not ok then return "e" end
    local value=scalar(id)
    if value=="1310785" or value=="1310786" then
        return table.concat({value,scalar(start),scalar(finish)},",")
    end
    return tonumber(value) and "other" or value
end
local function ranged()
    if type(UnitAttackSpeed)~="function" then return "m" end
    local ok,_,_,speed=pcall(UnitAttackSpeed,"player")
    if not ok then return "e" end
    return scalar(speed)
end
local function scene()
    local inside,kind=ns.ReadAPI.Pair(IsInInstance)
    if inside==false then return "world" end
    if inside~=true then return "-" end
    if kind=="party" then return "party" end
    if kind~="raid" then return "other" end
    local busy=one(C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress or IsEncounterInProgress)
    return busy=="Y" and "boss" or busy=="N" and "raid" or "raid-unknown"
end
local function stamp()
    local wall=object(date,"%Y-%m-%d %H:%M:%S")
    if type(wall)~="string" or not wall:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$") then wall="-" end
    return wall..","..one(GetServerTime)
end
local function write(now,kind,...)
    local r=session.summary
    local line=table.concat({r.number,math.floor((now-session.start)*1000+.5),kind,...},"|")
    if #line>480 then r.oversize=r.oversize+1;return end
    local i=db.total%LIMIT+1
    db.rows[i]=line;db.total=db.total+1;r.rows=r.rows+1
end
local function sample(now,kind,id,request)
    local regen,casting=pair(GetManaRegen)
    local current=one(UnitPower,"player",0)
    local max=one(UnitPowerMax,"player",0)
    local combat=one(UnitAffectingCombat,"player")
    local lock=one(InCombatLockdown)
    local aura=well()
    local low,high=rank(LOW),rank(HIGH)
    local r=session.summary
    if combat=="Y" or lock=="Y" then
        r.combat=r.combat+1
        if tonumber(current) then r.mana=r.mana+1 end
    end
    if aura:match("^1293537:") then r.aura=r.aura+1 end
    write(now,kind,id or 0,request or 0,scene(),combat,lock,current,max,regen,casting,
        ranged(),one(IsPlayerMoving),cast(),aura,low,high)
end
local function flags(id)
    local info,err=object(C_Spell and C_Spell.GetSpellCooldown,id)
    return field(info,"isActive",err)..","..field(info,"isOnGCD",err)
end
-- Short-lived request numbers distinguish queued presses. The raw key
-- never leaves this session or enters SavedVariables.
local function requestNumber(guid)
    local key=clean(guid)
    if (type(key)~="string" and type(key)~="number") or key=="" then return 0 end
    local known=session.ids[key]
    if known then return known end
    local seq=session.seq+1;session.seq=seq
    local pos=seq%32+1
    local old=session.recent[pos]
    if old then session.ids[old]=nil;session.success[old]=nil end
    session.recent[pos]=key;session.ids[key]=seq
    return seq
end
local function refresh()
    local c=ns.optionControls
    if c and c.diagRecord then c.diagRecord:SetText(session and "停止记录" or "开始记录") end
end
local function finish(now,why)
    local r=session.summary
    r.reason=why
    frame:SetScript("OnUpdate",nil);frame:SetScript("OnEvent",nil)
    frame:UnregisterAllEvents()
    write(now,"end",why,stamp())
    session=nil
    refresh()
end
local function tick(_,event,unit,a,b,c)
    if not session then return end
    local now=ns.ReadAPI.Now()
    if now<session.start or now-session.start>=SECONDS then
        finish(now,now<session.start and "clock" or "limit");return
    end
    event=clean(event)
    if not event then
        if now<session.next then return end
        session.next=now+(ns.ReadAPI.Call(InCombatLockdown)==false and 3 or 1)
        sample(now,"tick")
    elseif event=="PLAYER_LOGOUT" then finish(now,"logout")
    elseif event=="SPELL_UPDATE_COOLDOWN" then
        local state=flags(LOW).."|"..flags(HIGH)
        if session.flags~=state then write(now,"cd",state);session.flags=state end
    elseif eventKinds[event] then
        local r=session.summary
        local actor=clean(unit)
        if actor~="player" then
            if not actor then r.unknown=r.unknown+1 end
            return
        end
        local id,guid
        if event=="UNIT_SPELLCAST_SENT" then id=clean(c);guid=clean(b)
        else id=clean(b);guid=clean(a) end
        if type(id)~="number" then r.unknown=r.unknown+1;return end
        if id~=LOW and id~=HIGH and id~=RAPID then return end
        local number=requestNumber(guid)
        local kind=eventKinds[event]
        if kind=="ok" and (number==0 or not session.success[guid]) then
            if number~=0 then session.success[guid]=true end
            local name=id==LOW and "two" or id==HIGH and "three" or "rapid"
            r[name]=r[name]+1
        end
        sample(now,kind,id,number)
    else sample(now,event) end
end
local function protected(...)
    if not session then return end
    local ok=pcall(tick,...)
    if not ok and session then
        local r=session.summary;r.errors=r.errors+1
        if r.errors>=3 then finish(ns.ReadAPI.Now(),"error") end
    end
end
local function update(self,elapsed)
    if not session then return end
    session.elapsed=session.elapsed+(elapsed or 0.1)
    if session.elapsed>=0.1 then session.elapsed=0;protected(self) end
end
local function valid(t)
    return type(t)=="table" and t.schema==1 and type(t.rows)=="table"
        and type(t.total)=="number" and t.total>=0 and t.total%1==0 and t.total<1e12
        and type(t.last)=="table" and type(t.last.number)=="number"
end
local function start()
    if session then return "正在记录，未重复启动。" end
    if ns.LayoutLockedByCombat() then return "请脱战后开始记录。" end
    local old=FCCSniperProbe
    if old~=nil and not valid(old) then return "记录格式异常，请先备份，再使用 /fcc diag clear 清空。" end
    db=old or {schema=1,total=0,rows={},last={number=0}}
    local now=ns.ReadAPI.Now()
    if not frame then frame=CreateFrame("Frame");ns.sniperProbeFrame=frame end
    local missing=0
    for event in pairs(eventKinds) do
        if not pcall(frame.RegisterUnitEvent,frame,event,"player") then missing=missing+1 end
    end
    for _,event in ipairs({"PLAYER_LOGOUT","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED","SPELL_UPDATE_COOLDOWN","PLAYER_TARGET_CHANGED"}) do
        if not pcall(frame.RegisterEvent,frame,event) then missing=missing+1 end
    end
    local r={number=db.last.number+1,version=ns.version,rows=0,two=0,three=0,rapid=0,combat=0,mana=0,aura=0,
        marks=0,unknown=0,errors=0,oversize=0,missing=missing}
    db.last=r;FCCSniperProbe=db
    session={start=now,elapsed=0,next=now+1,summary=r,ids={},seq=0,recent={},success={}}
    frame:SetScript("OnEvent",protected);frame:SetScript("OnUpdate",update)
    write(now,"begin",ns.version,scalar(now),stamp())
    sample(now,"initial")
    refresh()
    return "已开始狙击诊断，最多记录 30 分钟。"
end
local function status()
    local t=FCCSniperProbe
    if not valid(t) then return "暂无狙击诊断记录。" end
    local r=t.last
    local state=session and "记录中" or r.reason=="limit" and "已到时" or r.reason=="error" and "异常停止" or "已停止"
    return string.format("%s · 第 %d 次 · 二级成功 %d · 三级成功 %d · 急速射击 %d · 战斗法力可读 %d/%d · 标记 %d · 点名可读样本 %d · 未识别事件 %d · 异常 %d · 未注册 %d · 累计覆盖 %d",
        state,r.number,r.two,r.three,r.rapid,r.mana,r.combat,r.marks,r.aura,r.unknown,r.errors+r.oversize,r.missing,math.max(0,t.total-LIMIT))
end
function ns.SniperRecording() return session~=nil end
local function handle(arg)
    if arg=="start" then return start() end
    if arg=="stop" then
        if session then finish(ns.ReadAPI.Now(),"manual") end
        return status()
    end
    if arg=="status" or arg=="" then return status() end
    if arg=="mark" then
        if not session then return "请先开始记录。" end
        local now=ns.ReadAPI.Now()
        session.summary.marks=session.summary.marks+1
        write(now,"mark",stamp());sample(now,"manual")
        return "已记录手动标记 "..session.summary.marks
    end
    if arg=="clear" then
        if session or ns.LayoutLockedByCombat() then return "请脱战并停止记录后再清空。" end
        db=nil;FCCSniperProbe=nil
        return "已清空当前角色的狙击诊断。"
    end
    return "/fcc diag start · status · mark · stop · clear"
end
function ns.SniperCommand(arg)
    local ok,text=pcall(handle,arg)
    if not ok then
        if session then finish(ns.ReadAPI.Now(),"error") end
        return "狙击诊断异常，记录已停止。"
    end
    return text
end
end)
