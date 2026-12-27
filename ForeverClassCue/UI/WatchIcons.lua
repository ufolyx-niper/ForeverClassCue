-- SPDX-License-Identifier: GPL-2.0-only
-- Display-only consumers. Never infer aura state from a native widget.
local _,n=...
local W,A=n.Watch,n.ReadAPI
local call,num=A.Call,A.Num
local rows,bound,edges,cache={},{},{},{}
W.native={}
local function set(ids)
    local t={}
    for _,id in ipairs(ids) do t[id]=true end
    return t
end
local hawk=set({13165,14318,14319,14320,14321,14322,25296})
-- Active ranks only (Forever hunter spell_data_auto_gen). 415718 is
-- an action-bar override, 6150/469144 are procs, not equipped aspects.
local other=set({13163,13159,5118,13161,1299445,1299446,1299447,20043,20190,415423,469145})
local D=n.Visibility
local aspectState={}
local function forget()
    aspectState={db=n.db}
end
local function learned(ids)
    for id in pairs(ids) do
        local yes=call(IsPlayerSpell,id)
        if type(yes)~="boolean" then yes=call(C_SpellBook and C_SpellBook.IsSpellKnown,id) end
        if type(yes)~="boolean" then yes=call(IsSpellKnown,id) end
        if yes==true then return true end
    end
    return false
end
local function aspectChanged(frame,event,unit,cast,id)
    event,unit,id=n.Clean(event),n.Clean(unit),n.Clean(id)
    if aspectState.db~=n.db then forget() end
    local s=aspectState
    if not event then forget();return end
    if event=="UNIT_AURA" then
        if unit=="player" then s.updated=true;s.sample=nil end
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" then
        if unit=="player" and (hawk[id] or other[id]) then
            s.after=A.Now()+1.5;s.updated=false;s.empty=nil;s.sample=nil
        end
    else
        if event=="SPELLS_CHANGED" then
            -- The same positive spellbook evidence used by Hunter/Spellbook.
            -- Revalidate only. Never register or move frames in combat.
            W.hawkKnown=learned(hawk)
            s.empty=nil;s.sample=nil
        elseif event~="PLAYER_REGEN_ENABLED" then forget() end
        if not n.LayoutLockedByCombat() then W.learn() end
    end
end
function W.learn()
    if n.active=="HUNTER" and not W.aspectEvents then
        local f=CreateFrame("Frame")
        W.aspectEvents=f
        for _,e in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST",
            "SPELLS_CHANGED","PLAYER_REGEN_ENABLED"}) do f:RegisterEvent(e) end
        f:RegisterUnitEvent("UNIT_AURA","player")
        f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED","player")
        f:SetScript("OnEvent",aspectChanged)
    end
    if not n.LayoutLockedByCombat() then
        W.hawkKnown=learned(hawk)
        W.aspectKnown=W.hawkKnown or learned(other)
    end
end
local function raised(key,mismatch)
    if key=="aspect" then
        local mode=n.Visibility.mode(n.db,"aspectGlow")
        return mode=="glow" or mode=="other" and mismatch==true and W.hawkKnown==true
    end
    return W.highlight(key)
end
local function outline(parent,size)
    return n.GoldBorder(parent,size or 28)
end
function W.edge(parent,k)
    local border=outline(parent)
    edges[border]={key=k}
    border:SetShown(raised(k))
    return border
end

-- Ask for public item data from the equipment slots, not bag counts.
function W.equipped(slot) return num(call(GetInventoryItemID,"player",slot)) end
W.outline=outline
local function active(id)
    local _,spell,ok=A.Pair(C_Item and C_Item.GetItemSpell,id)
    if ok and num(spell) and spell>0 then return spell end
end
function W.equippedSpell(spell)
    for slot=13,14 do
        local id=W.equipped(slot)
        if id and active(id)==spell then return true end
    end
    return false
end
function W.itemState(id)
    local slot
    for i=13,14 do if W.equipped(i)==id then slot=i;break end end
    if not slot then return nil,"未装备" end
    if not active(id) then return nil,"未确认主动技能" end
    local ok,st,dur,on=pcall(GetInventoryItemCooldown,"player",slot)
    st=num(n.Clean(st));dur=num(n.Clean(dur));on=n.Clean(on)
    if not ok or not st or not dur or st<0 or dur<0 or (on~=1 and on~=true) then return nil,"冷却未知" end
    if dur>0 and st>0 and st+dur>A.Now() then return "cd","冷却中",st,dur end
    if st==0 and dur==0 and call(C_Item.IsUsableItem,id)==true then return "ready","可用" end
    return nil,"暂不可用"
end
-- The shape remains distinct with both names and animated highlights off.
local function badge(parent,wrong)
    local tag=parent:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    tag:SetPoint("BOTTOM",parent,"BOTTOM",0,1)
    tag:SetTextColor(1,.86,.4)
    tag:SetShadowColor(0,0,0,1);tag:SetShadowOffset(1,-1)
    tag:SetText(wrong and "换" or "!")
    return tag
end
local function make(key)
    local b=CreateFrame("Frame",nil,UIParent)
    b:EnableMouse(false);b:Hide()
    b.art=b:CreateTexture(nil,"ARTWORK")
    b.art:SetAllPoints(b);b.art:SetTexCoord(.08,.92,.08,.92)
    b.cd=CreateFrame("Cooldown",nil,b,"CooldownFrameTemplate")
    b.cd:SetAllPoints(b);b.cd:EnableMouse(false);b.cd:SetHideCountdownNumbers(false)
    b.hl=W.edge(b,key)
    if key=="aspect" then b.badge=badge(b,false);W.aspectCell=b end
    rows[key]=b
    return b
end
local function bind(parent,key,ids,own,mismatch,high,alert)
    local box=CreateFrame("AuraContainer",nil,parent,"CustomAuraContainerTemplate")
    box:SetPoint("TOPLEFT",parent,"TOPLEFT")
    local source=W.spec(key).source
    local filter=own and "HELPFUL|PLAYER" or source and source.filter or "HARMFUL|PLAYER"
    box:AddAuraGroup("fcc-watch-"..key..(mismatch and "-other" or ""),filter,{
        candidateFilters={includeSpellIDs=ids},maxFrameCount=1,
        layout={elementWidth=28,elementHeight=28},
        initializeFrame=function(button)
            button:SetSize(28,28);button:SetMouseClickEnabled(false);button:EnableMouseMotion(false)
            local tex=button:CreateTexture(nil,"ARTWORK")
            tex:SetAllPoints(button);tex:SetTexCoord(.08,.92,.08,.92)
            button:SetIcon(tex)
            if high then outline(button) end
            if alert then
                local tag=badge(button,true)
                tag:SetText(n.db.cueLabels and "换鹰" or "换")
            end
            pcall(function()
                local cd=CreateFrame("Cooldown",nil,button,"CooldownFrameTemplate")
                cd:SetAllPoints(button);cd:EnableMouse(false);cd:SetHideCountdownNumbers(false)
                cd:SetDrawBling(false);cd:SetDrawEdge(false);W.bindAura(button,button.SetDurationCooldown,cd)
            end)
        end})
    box:SetUnit(own and "player" or "target");box:SetEnabled(true);box:Show()
    return box
end
local function native(key,ids,own)
    local high,otherHigh=raised(key),own and raised(key,true)
    local alert=own and D.mode(n.db,"aspectLook")=="alert"
    local variant=key..(high and "+" or "-")..(otherHigh and "+" or "-")
        ..(alert and (n.db.cueLabels and "alert" or "symbol") or "")
    if cache[variant]~=nil then bound[key]=cache[variant];return bound[key] end
    local holder=CreateFrame("Frame",nil,UIParent)
    holder:Hide();holder:EnableMouse(false);holder:SetSize(28,28)
    call(C_AddOns and C_AddOns.LoadAddOn,"Blizzard_AuraContainer")
    local ok=pcall(function()
        if not alert then bind(holder,key,ids,own,false,high) end
        if own then bind(holder,key,other,true,true,otherHigh,alert) end
    end)
    cache[variant]=ok and holder or false
    bound[key]=cache[variant];return bound[key]
end
local function anchor(b,p,c,isNative)
    local factor=isNative and c.size/28 or 1
    b:SetScale(p.q*factor);b:ClearAllPoints()
    if not isNative then b:SetSize(c.size,c.size) end
    local lane=p.lanes[c.lane]
    if n.positioning and not (lane and lane.free) then
        b:SetPoint("CENTER",n.hud,"CENTER",c.x/factor,c.y/factor)
    else
        b:SetPoint("CENTER",UIParent,"CENTER",(p.x/p.q+c.x)/factor,(p.y/p.q+c.y)/factor)
    end
end
local function place(p)
    n.RefreshGold()
    for _,b in pairs(rows) do b:Hide() end
    for _,b in pairs(bound) do if b then b:Hide() end end
    W.native={}
    if not p then W.current=nil;return end
    for k,c in pairs(p.items) do
        if k=="aspect" or W.item(k) then anchor(rows[k] or make(k),p,c) end
        local spec=W.spec(k)
        local source=spec and spec.source
        local ids
        if k=="aspect" then ids=hawk
        elseif source and source.unit=="target" then ids=source.ids
        elseif (k=="left" or k=="rake") and n.active=="DRUID" then ids=set(n.Druid.ranks[k=="left" and "Rip" or "Rake"]) end
        if ids and not n.preview then
            local holder=native(k,ids,k=="aspect")
            if holder then anchor(holder,p,c,true) end
        end
    end
    for b,v in pairs(edges) do
        local cell=p.items[v.key]
        if cell then n.SizeGold(b,cell.size) end
        b:SetShown(raised(v.key,v.mismatch))
    end
end
local function draw(b,tex,dim,st,dur,hi)
    if not tex then b:Hide();return end
    b.art:SetTexture(tex);b.art:SetDesaturated(dim==true)
    b.hl:SetShown(hi==true)
    if dur then
        if b.st~=st or b.dur~=dur then b.cd:SetCooldown(st,dur) end
    elseif b.dur or b.itemFault==true then b.cd:Clear() end
    b.st,b.dur=st,dur;b:Show()
end
-- An interrupted cooldown submission can leave a sweep on the widget even
-- when the cached times were never written. Clear both before reusing it.
local function paintItem(b,texture,state,st,dur,high)
    if not texture then b:Hide();return end
    local ok=pcall(draw,b,texture,state=="cd",st,dur,high)
    if ok then b.itemFault=false;return end
    b:Hide()
    b.st,b.dur=nil,nil
    pcall(b.hl.Hide,b.hl)
    pcall(b.cd.Clear,b.cd)
    if b.itemFault~=true then n.Record.note("watch","fault") end
    b.itemFault=true
end
local function sampleAspect()
    if aspectState.db~=n.db then forget() end
    local s,now=aspectState,A.Now()
    if s.sample and now>=s.sample and now-s.sample<.1 then return s.kind,s.id end
    s.sample=now
    local list=n.PublicAuraIndex("player","HELPFUL|PLAYER")
    local present
    for id in pairs(list) do
        if hawk[id] or other[id] then
            if present then s.empty=nil;s.kind="conflict";return s.kind end
            present=id
        end
    end
    s.id=present
    if present then
        if s.after and s.updated and now>=s.after then s.after=nil end
        s.empty=nil
        s.kind=hawk[present] and "hawk" or "wrong"
    elseif not list.complete then
        s.empty=nil;s.kind="restricted"
    elseif s.after and (not s.updated or now<s.after) then
        s.empty=nil;s.kind="pending"
    elseif not s.empty or now<s.empty then
        s.empty=now;s.kind="pending"
    elseif now-s.empty>=.1 then
        s.after=nil;s.kind="missing"
    end
    return s.kind,present
end

local function aspect(b,allow,preview)
    local holder=bound.aspect
    local alert=D.mode(n.db,"aspectLook")=="alert"
    local use=allow and not preview and W.aspectKnown and (not alert or W.hawkKnown)
        and call(IsMounted)==false and call(UnitOnTaxi,"player")==false and call(HasFullControl)==true
    local state,id
    if use then state,id=sampleAspect()
    else aspectState.empty=nil;aspectState.sample=nil end
    local native=state=="restricted" and holder
    if holder then holder:SetShown(native~=nil and native~=false) end
    if state=="restricted" then W.aspectLimit=native and "positive" or "unknown"
    elseif state=="conflict" then W.aspectLimit="unknown"
    elseif use then W.aspectLimit=nil end
    if W.aspectLimit then W.lastAspectLimit=W.aspectLimit end
    if preview then
        state,id=alert and "missing" or "hawk",13165
    elseif not use or not D.accepts(n.db,"aspect",state) then b:Hide();return end
    local missing=state=="missing"
    local wrong=state=="wrong"
    b.badge:SetShown(alert)
    if alert then
        b.badge:SetText(n.db.cueLabels and b:GetWidth()>=26 and (wrong and "换鹰" or "开鹰") or (wrong and "换" or "!"))
    end
    draw(b,A.SpellAPI("GetSpellTexture",id or 13165) or 132159,missing,nil,nil,raised("aspect",wrong or missing))
end
local function paint(view,visible,preview,context)
    if not n.cue or not W.current or not next(rows) and not next(bound) then return end
    local alive=call(UnitIsDeadOrGhost,"player")==false
    context=context or n.Visibility.context()
    for k,holder in pairs(bound) do
        if holder and k~="aspect" then
            local show=not preview and visible and alive and view and not view[k] and n.Visibility.open(n.db,k,context) and n.cue.items[k]
                and W.enabled(k,n.db,W.current) and (W.spec(k).source and W.spec(k).source.ids~=nil or view.top1 and view.top1.id==768)
                and call(UnitCanAttack,"player","target")==true and call(UnitIsDeadOrGhost,"target")==false
            holder:SetShown(show==true)
            W.native[k]=show==true
        end
    end
    for k,b in pairs(rows) do
        if not n.cue.items[k] then b:Hide()
        elseif k=="aspect" then
            aspect(b,visible and alive and n.Visibility.open(n.db,k,context),preview)
        elseif preview or (visible and alive and n.db.cooldowns~=false and n.Visibility.open(n.db,k,context)) then
            local id=W.current[k].id
            local state,_,st,dur=W.itemState(id)
            if preview or (state and (not D.rule(k) or D.accepts(n.db,k,state))) then
                local texture=call(C_Item and C_Item.GetItemIconByID,id) or (preview and 134400)
                paintItem(b,texture,state,st,dur,(preview or state=="ready") and raised(k))
            else b:Hide() end
        else b:Hide() end
    end
end
local function guarded(fn,...)
    if not pcall(fn,...) then
        if not W.error then n.Record.note("watch","fault") end
        W.error=true
        for _,b in pairs(rows) do b:Hide() end
        for _,b in pairs(bound) do if b then b:Hide() end end
        W.native={}
    end
end
function W.place(p)
    if not n.LayoutLockedByCombat() then W.error=nil;guarded(place,p) end
end
function W.paint(...)
    if not W.error then guarded(paint,...) end
end
