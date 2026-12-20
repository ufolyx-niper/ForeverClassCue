-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Display",function(...)
local _,ns=...
local api=ns.ReadAPI
local Call,Now,SpellAPI=api.Call,api.Now,api.SpellAPI
function ns.SpellName(key)
    if key=="sniperTwo" then return "二级狙击" end
    local id=ns.known[key] or (ns.spells[key] and ns.spells[key][1])
    return (id and SpellAPI("GetSpellName",id)) or key or "等待"
end
function ns.SpellIcon(key)
    if key=="sniperTwo" then return SpellAPI("GetSpellTexture",ns.fillID) or SpellAPI("GetSpellTexture",1310786) or 134400 end
    local id=ns.known[key] or (ns.spells[key] and ns.spells[key][1])
    return (id and SpellAPI("GetSpellTexture",id)) or 134400
end
function ns.DrawCooldown(frame,key)
    local id=key and ns.known[key]
    if id and C_Spell and C_Spell.GetSpellCooldownDuration and frame.SetCooldownFromDurationObject then
        local object=SpellAPI("GetSpellCooldownDuration",id,false)
        if object then
            local ok=pcall(frame.SetCooldownFromDurationObject,frame,object)
            if ok then return end
        end
    end
    frame:Clear()
end
-- Colour: a mask for the wait until the player can act. Grey: a countdown.
-- Returns whether anything was drawn.
function ns.DrawMainCooldown(frame,key,s,out,preview)
    local now=s.now or Now()
    local shown,nativeNumbers=false,false
    local function Timer(kind,start,duration)
        if frame.hcfTimerKind~=kind or not frame.hcfTimerStart or math.abs(frame.hcfTimerStart+frame.hcfTimerSpan-start-duration)>.05 then
            frame.hcfTimerKind=kind;frame.hcfTimerStart=start;frame.hcfTimerSpan=duration
        end
        return pcall(frame.SetCooldown,frame,frame.hcfTimerStart,frame.hcfTimerSpan)
    end
    local function Native(object)
        frame.hcfTimerKind=nil
        return object~=nil and frame.SetCooldownFromDurationObject~=nil
            and pcall(frame.SetCooldownFromDurationObject,frame,object)
    end
    local p=s.spells and s.spells[key]
    if preview then shown=Timer("preview",now,2)
    elseif out.grey then
        if type(out.remaining)=="number" and out.remaining>0 then shown=Timer("grey:"..key,now,out.remaining)
        else
            shown=Native(p and p.ownDuration) or Native(SpellAPI("GetSpellCooldownDuration",ns.known[key],false))
            nativeNumbers=shown
        end
    elseif out.mask=="cast" and out.maskStart and out.maskDuration and out.maskDuration>0 then
        shown=Timer("cast",out.maskStart,out.maskDuration)
    elseif out.mask=="gcd" then
        -- The addon's own timing first: it is what decided the icon.
        if out.maskStart and out.maskDuration and out.maskDuration>0 then shown=Timer("gcd",out.maskStart,out.maskDuration)
        elseif frame.hcfTimerKind=="gcd" and frame.hcfTimerStart and frame.hcfTimerStart+frame.hcfTimerSpan>now then
            shown=true -- a sweep already running is left alone when one refresh lacks the timing
        else shown=Native(s.gcdDuration) end
    elseif out.mask=="own" and out.maskStart and out.maskDuration and out.maskDuration>0 then
        shown=Timer("own:"..key,out.maskStart,out.maskDuration)
    elseif out.mask=="spell" then
        shown=Native(SpellAPI("GetSpellCooldownDuration",ns.known[key],false))
    else frame.hcfTimerKind=nil end
    if not shown then frame:Clear() end
    frame:SetHideCountdownNumbers(not (nativeNumbers and ns.db.previewNumbers and not (ns.db.cueLabels and ns.db.mainSize<44)))
    return shown
end
function ns.SavePosition(x,y)
    ns.db.x=x;ns.db.y=y
end
function ns.LayoutLockedByCombat() return ns.enteringCombat==true or Call(InCombatLockdown)~=false end

end)
