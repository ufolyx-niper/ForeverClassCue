-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Assist",function(...)
local _,ns=...
function ns.ToggleSingle()
    if not ns.db then return end
    ns.singleLock=not ns.singleLock
    ns.ResetTargets(true)
    ns.ClearRotation()
    ns.refreshShot=true
    print("|cff75c9ffForever Class Cue|r "..(ns.singleLock and "已锁定单体" or "已恢复原目标模式"))
end

function ns.DistanceHint(s)
    if not s.target or not s.playerAlive or s.scanBlocked then return end
    local spells=s.spells or {}
    local mark=spells.mark
    return ns.CueCore.distance(s.ranged,s.melee,s.longShot,
        mark and mark.range==false and mark.wideProbe,spells.arcane,spells.auto)
end

local warning=ns.DistancePulse()
function ns.DistanceWarning(s,visible)
    local hint,pulse,sound=warning(s,visible,ns.db.rangeAlert,ns.db.rangeSound,ns.DistanceHint)
    if sound then pcall(PlaySound,8959,"SFX") end
    return hint,pulse
end

-- Read only out of combat. Never interpret an unreadable value as a missing buff.
local function read(fn,...)
    if type(fn)~="function" then return end
    local ok,a,b,c,d=pcall(fn,...)
    if ok then return ns.Clean(a),ns.Clean(b),ns.Clean(c),(ns.Clean(d)) end
end
local buffs=ns.ReadAPI.PrepBuffs
local airIDs={[8836]=true,[10626]=true,[25360]=true}
local history={}
local function roster(airOnly)
    local alive,ids={},{DRUID={},PALADIN={}}
    local count=read(GetNumGroupMembers)
    if type(count)~="number" or count<1 or count>40 then return alive end
    for j=1,count do
        local unit="raid"..j
        local _,class=read(UnitClass,unit)
        if class=="SHAMAN" or (not airOnly and ids[class]) then
            if read(UnitIsConnected,unit)==true then
                if read(UnitIsDeadOrGhost,unit)==false then alive[class]=true end
                if ids[class] then
                    local guid=read(UnitGUID,unit)
                    if type(guid)=="string" then table.insert(ids[class],guid)
                    else ids[class].unknown=true end
                end
            end
        end
    end
    if airOnly then return alive end
    for class,list in pairs(ids) do
        table.sort(list)
        local key=not list.unknown and #list>0 and table.concat(list,",") or nil
        if not key or history[class]~=key then
            history[class]=key
            history[class=="DRUID" and "pack" or "kings"]=nil
        end
    end
    return alive
end
local inRaid=ns.Preparation.inRaid
local item=ns.ReadAPI.PrepSlot

local problem=ns.Preparation.problem
local dismountAt=0
local function collect()
    local d=ns.db
    local problems,unknown={},{}
    local function add(key,text,color)
        problems[#problems+1]=problem(key,text,color)
    end
    local function skip(text) unknown[#unknown+1]=text end
    if d.checkCarrot or d.checkEmpty then
        local mounted=read(IsMounted)
        local now=read(GetTime)
        if mounted~=false or not now or now<dismountAt then skip("饰品")
        else
            for slot=13,14 do
                local id=item(slot)
                local label="饰品"..(slot-12)
                if id=="unknown" then skip(label)
                elseif id=="empty" and d.checkEmpty then add("empty",label.."空栏","ff6868")
                elseif id==11122 and d.checkCarrot then add("carrot","换下棍子上的胡萝卜","ff6868") end
            end
        end
    end
    if d.checkOil then
        local enchanted,_,_,id=read(GetWeaponEnchantInfo)
        if enchanted==false or (enchanted==true and type(id)=="number" and id>0 and id~=2624 and id~=2625 and id~=2629) then
            add("oil","主手法力之油")
        elseif enchanted~=true or type(id)~="number" or id<=0 then skip("主手法力之油") end
    end
    local alive=roster()
    local ok,a=pcall(buffs)
    if not ok or not a then skip("角色增益");return problems,unknown end
    if d.checkMongoose and not a[ns.Consumables.personal[13452]] then add("mongoose","猫鼬药剂") end
    ns.Preparation.food(d,a,d.checkFood and d.foodKind or nil,problems,unknown)
    if d.checkMight and not a[ns.Consumables.personal[12460]] then add("might","魂能之击") end
    ns.Preparation.flask(a,d.checkFlask,problems)
    if d.checkScorp and not a[ns.Consumables.personal[8412]] then add("scorp","蝎粉") end
    local function group(enabled,has,class,key,label)
        if not enabled then return end
        if has then
            if (key=="pack" or key=="kings") and history[class] then history[key]=true end
        elseif not alive[class] or ((key=="pack" or key=="kings") and not history[key]) then skip(label)
        else add(key,label,"65cafa") end
    end
    group(d.checkAir,a[8836] or a[10626] or a[25360],"SHAMAN","air","风之优雅")
    group(d.checkKings,a[20217] or a[25898],"PALADIN","kings","王者祝福")
    group(d.checkPack,a[24932],"DRUID","pack","兽群领袖")
    group(d.checkWild,a[1126] or a[5232] or a[6756] or a[5234] or a[8907] or a[9884] or a[9885]
        or a[1310503] or a[21849] or a[21850],"DRUID","wild","野性印记")
    return problems,unknown
end
local function check(manual)
    if not ns.db or ns.LayoutLockedByCombat() or read(UnitIsDeadOrGhost,"player")~=false then return end
    if not inRaid() then
        if manual then
            local state=ns.Visibility.food(ns.db)
            local words={off="经验食物提醒已关闭",cap="已满 60 级，无需检查经验食物",inactive="当前不检查经验食物",
                unknown="经验食物未确认",missing="请补 5% 经验食物",present="经验食物已生效"}
            print("Forever Class Cue 团本增益仅在团队副本检查。"..words[state])
        end
        return
    end
    local missing,unknown=collect()
    for i,v in ipairs(missing) do missing[i]="|cff"..v.color..v.text.."|r" end
    if #missing>0 then print("|cff75c9ffForever Class Cue|r 请检查："..table.concat(missing,"、"))
    elseif manual and #unknown==0 then print("Forever Class Cue 当前检查项无提醒") end
    if manual and ns.db.airCombat and ns.airUnsupported then print("Forever Class Cue 战斗中的风之优雅图标不可用") end
    if manual and #unknown>0 then print("Forever Class Cue 未确认："..table.concat(unknown,"、")) end
end
function ns.CheckPrep(manual)
    if not pcall(check,manual) and manual then print("Forever Class Cue 增益检查不可用") end
end

-- The game draws the missing-aura icon; its state is never read back.
function ns.InitPrep()
    if ns.prepEvents then return end
    local f=CreateFrame("Frame")
    ns.prepEvents=f
    local anchor=CreateFrame("Frame",nil,UIParent)
    anchor:SetSize(1,1)
    local air=CreateFrame("Frame",nil,anchor,"DisableUntrustedLayoutScriptsTemplate")
    air:SetSize(40,40);air:SetPoint("CENTER",anchor);air:Hide()
    ns.airRoot=air
    local function icon(parent)
        local tex=parent:CreateTexture(nil,"ARTWORK")
        tex:SetAllPoints(parent)
        tex:SetTexture("Interface\\Icons\\Spell_Nature_InvisibilityTotem")
        tex:SetTexCoord(.08,.92,.08,.92)
        ns.CreateGlow(parent,40)
    end
    local panel,preview,draw,place,dragging=ns.Preparation.build(anchor)
    local samples={problem("carrot","饰品","ff6868"),problem("mongoose","猫鼬"),
        problem("food","食物"),problem("wild","野性","65cafa")}
    local previewAir=CreateFrame("Frame",nil,preview)
    ns.previewAir=previewAir
    icon(previewAir)
    local gate,editing
    local function refresh()
        local d=ns.db
        if not d or not d.enabled or editing or read(UnitIsDeadOrGhost,"player")~=false then
            panel:Hide();air:Hide();return
        end
        if not inRaid() then
            air:Hide()
            if d.prepPanel and not ns.LayoutLockedByCombat() and ns.Visibility.food(d)=="missing" then
                draw(panel,{problem("xp","5% 经验食物")})
            else panel:Hide() end
            return
        end
        if ns.LayoutLockedByCombat() then
            panel:Hide()
            air:SetShown(gate~=nil and d.airCombat and roster(true).SHAMAN==true)
            return
        end
        air:Hide()
        if not d.prepPanel then
            panel:Hide()
            if d.prepCheck and (d.checkKings or d.checkPack) then collect() end
            return
        end
        local missing=collect()
        draw(panel,missing)
    end
    local function safeRefresh()
        if not pcall(refresh) then panel:Hide();air:Hide() end
    end
    function ns.ApplyPrep()
        local d=ns.db
        if not ns.LayoutLockedByCombat() then
            if d.enabled and d.airCombat and not gate and not ns.airUnsupported and inRaid() then
                local ok,result=pcall(function()
                    C_AddOns.LoadAddOn("Blizzard_AuraContainer")
                    local ask=ns.BuildMissingAura(air,"grace-missing",airIDs,40,10)
                    icon(ask)
                    return ask
                end)
                if ok then gate=result else ns.airUnsupported=true end
            end
            place(anchor)
            if not dragging() then place(preview) end
            local size=ns.IconSide("air",d.airSize)
            previewAir:SetSize(size,size)
            air:ClearAllPoints()
            if ns.cue then
                local p=ns.cue
                local b=p.items.air
                air:SetPoint("CENTER",UIParent,"CENTER",(p.x/p.q+(b and b.x or p.air))*40/size,
                    (p.y/p.q+(b and b.y or p.top))*40/size)
            else air:SetPoint("CENTER",anchor) end
            air:SetScale(size/40)
        end
        if gate then ns.SetGlow(gate,d.airGlow,40,"air") end
        ns.UpdatePrepPreview(true)
    end
    function ns.UpdatePrepPreview(force)
        local show=ns.preview==true and not ns.LayoutLockedByCombat() and (ns.db.prepPanel or ns.db.airCombat)
        if show==editing and not force then return end
        editing=show
        previewAir:ClearAllPoints()
        if ns.cue then
            local b=ns.cue.items.air
            ns.JointPoint(previewAir,ns.cue,b and b.lane or 1,b and b.x or ns.cue.air,b and b.y or ns.cue.top,true)
        elseif ns.db.prepPanel then previewAir:SetPoint("BOTTOM",preview,"TOP",0,12)
        else previewAir:SetPoint("CENTER",preview) end
        previewAir:SetShown(show and ns.db.airCombat)
        if show and ns.db.prepPanel then draw(preview,samples)
        else
            for _,cell in ipairs(preview.cells) do cell:Hide() end
            preview:SetSize(ns.db.airSize,ns.db.airSize);preview:SetShown(show)
        end
        preview:EnableMouse(show and not ns.db.locked)
        ns.SetGlow(previewAir,show and ns.db.airCombat and ns.db.airGlow,ns.IconSide("air",ns.db.airSize),"air")
        safeRefresh()
    end
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if elapsed>=1 then
            elapsed=0
            if ns.db.enabled and ns.db.airCombat and not gate and not ns.airUnsupported
                and not ns.LayoutLockedByCombat() and inRaid() then ns.ApplyPrep()
            else safeRefresh() end
        end
    end)
    for _,event in ipairs({"PLAYER_LEVEL_UP","PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","READY_CHECK",
        "PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST","GROUP_ROSTER_UPDATE","PLAYER_MOUNT_DISPLAY_CHANGED",
        "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}) do pcall(f.RegisterEvent,f,event) end
    f:SetScript("OnEvent",function(_,event,value)
        if event=="PLAYER_LEVEL_UP" then ns.ReadAPI.LevelUp(value) end
        if event=="PLAYER_ENTERING_WORLD" or (event=="GROUP_ROSTER_UPDATE" and not inRaid()) then history={} end
        if event=="PLAYER_MOUNT_DISPLAY_CHANGED" then dismountAt=(read(GetTime) or 0)+1 end
        if event=="READY_CHECK" and ns.db.enabled and ns.db.prepCheck then ns.CheckPrep(false) end
        if event=="PLAYER_REGEN_DISABLED" then
            ns.StopPrepDrag(false);editing=false;preview:Hide();panel:Hide()
        end
        if event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_ENTERING_WORLD" or event=="DISPLAY_SIZE_CHANGED" or event=="UI_SCALE_CHANGED" then
            ns.ApplyPrep()
        else safeRefresh() end
    end)
    ns.ApplyPrep()
end

end)
