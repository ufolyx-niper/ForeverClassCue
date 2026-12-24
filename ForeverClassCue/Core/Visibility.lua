-- SPDX-License-Identifier: GPL-2.0-only
-- Timing is keyed by monitor, never by its current position. Old profile
-- fields are the baseline. Only intentional differences use the FCC5 envelope.
local _,n=...
local W,call=n.Watch,n.ReadAPI.Call
local D={fixed={}}
n.Visibility=D
local general={"always","target","combat"}
local standard={"follow","target","combat","always"}
local needsTarget={"follow","target","combat"}
local aura={"follow","target","combat","always","rest"}
local mark={"follow","target","combat","pull","engaged","never"}
-- Presentation policies are keyed by purpose, never inferred from a slot.
-- A class can supply another policy without adding switches to every monitor.
D.presets={
    action={timing="follow",states={action=true,next=true,wait=true}},
    maintain={timing="follow",states={present=true,missing=true,soon=true}},
    alert={timing="follow",states={missing=true,wrong=true}},
    resource={timing="follow",states={observed=true}},
    proc={timing="follow",states={active=true}},
    ready={timing="combat",states={ready=true}},
    rhythm={timing="follow",states={running=true}},
    prep={timing="rest",states={missing=true}},
}
local windows={target=needsTarget,engagement=mark,aura=aura}
local rules={}
function D.register(class,key,rule)
    local list=rules[class] or {}
    assert(not list[key] and (D.presets[rule.preset] or rule.accept))
    if rule.fixed then D.fixed[key]=rule.fixed end
    if rule.window then assert(windows[rule.window],"unknown visibility window") end
    local preset=D.presets[rule.preset]
    rule.timing=rule.timing or (preset and preset.timing)
    rule.states=rule.states or (preset and preset.states)
    list[key]=rule
    rules[class]=list
end
function D.rule(k)
    return rules[n.active] and rules[n.active][k]
end
local function global(d)
    return d.visibility or (d.combatOnly and "combat" or "target")
end
function D.choices(k)
    if type(k)~="string" then return end
    local key=k:match("^([a-z][%w]*)Look$")
    if key then
        local rule=D.rule(key)
        return rule and rule.options
    end
    if k=="prepRole" then
        local row=n.Consumables and n.Consumables.source.classes[n.active]
        if row and n.active~="HUNTER" then
            local result={"auto"}
            for _,role in ipairs(row.roles) do result[#result+1]=role:lower() end
            return result
        end
        return
    end
    if k=="raidFood" and n.active~="HUNTER" then
        return {"auto","any","agi","str","ap","sta","int","spell","heal","spirit","crit","off"}
    end
    if n.active~="HUNTER" and (k=="raidFlask" or k=="raidExtras" or k=="prepBar") then return {"on","off"} end
    if k=="xpFood" then return {"on","off"} end
    if k=="motion" then return {"loop","still"} end
    if k=="default" then return general end
    if k=="aspectGlow" and n.active=="HUNTER" then return {"other","plain","glow"} end
    if not W.spec(k) or D.fixed[k] then return end
    local rule=D.rule(k)
    if rule and rule.window then return windows[rule.window] end
    if k=="rake" or k=="left" then return needsTarget end
    return standard
end
local function legacy(d,k)
    local key=k:match("^([a-z][%w]*)Look$")
    if key then
        local rule=D.rule(key)
        return rule and rule.legacy
    end
    if k=="raidFood" or k=="prepRole" then return "auto" end
    if k=="raidExtras" then return "off" end
    if k=="xpFood" or k=="raidFlask" or k=="prepBar" then return "on" end
    if k=="motion" then return "loop" end
    if k=="default" then return global(d) end
    if k=="main" then return "follow" end
    if n.active=="MAGE" and (k=="right" or k=="bottom1") then return D.rule(k).timing end
    if k=="aspect" or k=="aspectGlow" then
        local cfg=d==n.db and W.current or W.read(d)
        if k=="aspectGlow" then
            if cfg.aspect.hi==1 then return "glow" end
            if cfg.aspect.hi==2 or cfg.mode~=0 then return "plain" end
            return "other"
        end
        return cfg.mode==2 and "combat" or "follow"
    end
    if k=="trueshot" then return d.trueshotVisibility=="both" and "always" or d.trueshotVisibility end
    if k=="mark" then
        if not d.markInCombat then return d.markOut and "pull" or "never" end
        if not d.markOut then return "engaged" end
    end
    if k=="mark" or k=="track" or k=="sting" then
        if d[k.."Visibility"]=="combat" then return "combat" end
        return d.visibility=="combat" and "target" or "follow"
    end
    if W.item(k) or n.burstOption and n.burstOption[k] or n.active=="SHAMAN" and k=="bottom1" then
        return d.burstVisibility or "combat"
    end
    return "follow"
end
function D.mode(d,k)
    return d.display and d.display[k] or legacy(d,k)
end
local function valid(k,value)
    for _,candidate in ipairs(D.choices(k) or {}) do if value==candidate then return true end end
    return false
end
function D.encode(d)
    if not d.display then return end
    local fields={}
    for k,v in pairs(d.display) do
        if valid(k,v) and v~=legacy(d,k) then fields[#fields+1]=k.."="..v end
    end
    table.sort(fields)
    if #fields>0 then return table.concat(fields,",") end
end
function D.decode(text)
    if type(text)~="string" or #text>512 or text=="" then return end
    local values,prev={},""
    for pair in (text..","):gmatch("([^,]*),") do
        local k,v=pair:match("^([a-z][%w]*)=([a-z]+)$")
        if not k or k<=prev then return end
        if n.active=="PALADIN" and k=="right" then
            local ok=false
            for _,mode in ipairs(standard) do if v==mode then ok=true end end
            if not ok then return end
        elseif valid(k,v) then values[k]=v
        else return end
        prev=k
    end
    return values
end
function D.assign(d,k,v)
    if not valid(k,v) then return false end
    local values=d.display or {}
    if v==legacy(d,k) then values[k]=nil else values[k]=v end
    d.display=next(values) and values or nil
    return true
end
function D.restoreReminder(key)
    if n.preview or n.LayoutLockedByCombat() or not D.rule(key) then return false end
    local d=n.db
    local cfg=W.read()
    local spec=W.spec(key)
    if not spec then return false end
    if W.item(key) and cfg[key].id==0 then return false end
    if not D.fixed[key] then D.assign(d,key,D.rule(key).timing) end
    if key=="aspect" then
        D.assign(d,"aspectLook","alert")
        D.assign(d,"aspectGlow","other")
    elseif W.item(key) then
        D.assign(d,key.."Look","ready")
    elseif D.rule(key).options then
        D.assign(d,key.."Look",D.rule(key).legacy)
    end
    if spec[5] then d[spec[5]]=n.defaults[spec[5]] end
    if not d.joint and n.burstOption and n.burstOption[key] then d.burstGlow=n.defaults.burstGlow end
    return W.change(key,"hi",0)
end
function D.set(k,v)
    if n.LayoutLockedByCombat() or n.preview or not D.assign(n.db,k,v) then return false end
    n.resetArmed=false;n.layoutArmed=nil;n.liveReset=nil
    n.Profiles.Save()
    n.ApplyUI()
    n.RefreshOptions()
    return true
end

-- Keep the old adapter contract for the two classes that gate their opener.
-- Never mutate the saved baseline. All other display preferences stay in the HUD.
function D.forClass(d)
    local mode=d.display and d.display.default
    if not mode or (mode=="combat")==d.combatOnly then return d end
    local opt={}
    for k,v in pairs(d) do opt[k]=v end
    opt.combatOnly=mode=="combat"
    return opt
end

-- Unknown evidence cannot grant a target, combat or out-of-combat condition.
function D.food(d,found)
    if D.mode(d,"xpFood")~="on" then return "off" end
    return n.ReadAPI.ExperienceFood(found)
end
function D.context()
    local enemy=call(UnitExists,"target")==true and call(UnitIsDeadOrGhost,"target")==false
        and call(UnitCanAttack,"player","target")==true
        and (n.active~="HUNTER" or call(UnitIsPlayer,"target")==false)
    return {target=enemy,inCombat=call(UnitAffectingCombat,"player")}
end
function D.open(d,k,s)
    local m=D.mode(d,k)
    local inherited=m=="follow" or k=="default"
    if m=="follow" then m=D.mode(d,"default") end
    if m=="target" then return s.target==true or inherited and s.support==true end
    if m=="combat" then return s.inCombat==true end
    if m=="rest" then return s.inCombat==false end
    if m=="pull" then return s.inCombat==false and s.targetInCombat==false end
    if m=="engaged" then return s.inCombat~=false or s.targetInCombat~=false end
    return m=="always"
end

-- Keep the stored source distinct from the text shown to the player.
function D.effective(d,k)
    local mode=D.mode(d,k)
    if mode=="follow" then return D.mode(d,"default"),true end
    return mode,false
end
function D.accepts(d,k,state)
    local rule=D.rule(k)
    if not rule or state==nil then return false end
    local value=rule.options and D.mode(d,k.."Look")
    if rule.accept then return rule.accept(state,value,rule.states)==true end
    return rule.states and rule.states[state]==true or false
end
