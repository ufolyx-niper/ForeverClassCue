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

-- This signal is independent of the next action, even during a cast or GCD.
function ns.DistanceHint(s)
    if not s.target or not s.playerAlive or s.scanBlocked then return end
    local spells=s.spells or {}
    local arc,auto=spells.arcane,spells.auto
    -- A single explicit failure still merits an alert if the other
    -- probe is unavailable. Never derive a direction from conflicting reads.
    if s.ranged~=false then
        if s.ranged~=nil or not ((arc and arc.range==false) or (auto and auto.range==false)) then return end
        if (arc and arc.range==true) or (auto and auto.range==true) then return "调距离" end
    end
    local mark=spells.mark
    local far=s.longShot==true or (mark and mark.range==false and mark.wideProbe)
    if s.melee==true then return far and "调距离" or "后退" end
    if s.longShot==true or (far and s.melee==false) then return "靠近" end
    return "调距离"
end

local since,generation,lastBad,pulseAt,sounded,combatSince
function ns.DistanceWarning(s,visible)
    local now=s.now
    if not visible or not ns.db.rangeAlert or not now or not s.target or not s.playerAlive
        or s.scanBlocked or generation~=s.generation or (lastBad and now<lastBad) then
        since,lastBad,pulseAt,sounded,combatSince=nil,nil,nil,nil,nil
        generation=s.generation
    end
    if not visible or not ns.db.rangeAlert or not now then return end
    local hint=ns.DistanceHint(s)
    if not hint then since=nil;combatSince=nil;return end
    if not since and lastBad and now-lastBad>.4 then pulseAt=nil;sounded=nil end
    lastBad=now
    since=since or now
    if not s.inCombat then sounded=nil end
    if s.inCombat and ns.db.rangeSound then combatSince=combatSince or now else combatSince=nil end
    if now-since<.15 then return end
    pulseAt=pulseAt or now
    if combatSince and not sounded and now-combatSince>=1 then
        sounded=true
        pcall(PlaySound,8959,"SFX")
    end
    local age=now-pulseAt
    return hint,age<.16 or (age>=.32 and age<.48)
end

-- Read only out of combat. Never interpret an unreadable value as a missing buff.
local function read(fn,...)
    if type(fn)~="function" then return end
    local ok,a,b,c,d=pcall(fn,...)
    if ok then return ns.Clean(a),ns.Clean(b),ns.Clean(c),(ns.Clean(d)) end
end
local function buffs()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and read(C_Secrets.ShouldAurasBeSecret)~=false then return end
    local found={}
    for j=1,80 do
        local a=C_UnitAuras.GetAuraDataByIndex("player",j,"HELPFUL")
        if issecretvalue and issecretvalue(a) then return end
        if a==nil then return found end
        local id=ns.Clean(a.spellId)
        if type(id)~="number" then return end
        found[id]=true
    end
end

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
local function inRaid()
    local inside,kind=read(IsInInstance)
    return inside==true and kind=="raid" and read(IsInRaid)==true
end
local function item(slot)
    if not GetInventoryItemID then return "unknown" end
    local ok,id=pcall(GetInventoryItemID,"player",slot)
    if not ok or (issecretvalue and issecretvalue(id)) then return "unknown" end
    if type(id)=="number" and id>0 then return id end
    if id==nil and GetInventoryItemTexture then
        local good,tex=pcall(GetInventoryItemTexture,"player",slot)
        if good and not (issecretvalue and issecretvalue(tex)) and tex==nil then return "empty" end
    end
    return "unknown"
end

-- Item and spell icons from the Forever client. Fixed paths work before item cache warmup.
local icons={
    carrot="inv_misc_food_54",empty="inv_jewelry_trinketpvp_01",oil="inv_potion_99",
    mongoose="inv_potion_32",food="inv_misc_food_49",crit="inv_misc_food_01",
    might="inv_misc_monsterscales_07",flask="inv_potion_97",scorp="inv_misc_dust_02",
    air="spell_nature_invisibilitytotem",kings="spell_magic_magearmor",
    pack="spell_nature_unyeildingstamina",wild="spell_nature_regeneration",
}
local function problem(key,text,color)
    return {key=key,text=text,color=color or "ffda65"}
end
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
    if d.checkMongoose and not a[17538] then add("mongoose","猫鼬药剂") end
    if d.checkFood then
        if d.foodKind=="agi" then
            if not a[1248420] then add("food","敏捷食物") end
        elseif d.foodKind=="crit" then
            if not a[1249523] then add("crit","暴击食物") end
        elseif not a[1248420] and not a[1249523] then add("food","食物增益") end
    end
    if d.checkMight and not a[16329] then add("might","魂能之击") end
    if d.checkFlask and not a[17627] then add("flask","精炼智慧合剂") end
    if d.checkScorp and not a[10669] then add("scorp","蝎粉") end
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
        if manual then print("Forever Class Cue 仅在团队副本内检查增益") end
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
    local panel=CreateFrame("Frame",nil,anchor)
    panel:SetPoint("CENTER",anchor);panel:Hide()
    local hints={carrot="换回战斗饰品",empty="装备一件饰品",oil="为主手武器涂上法力之油",
        air="确认图腾已放置，并靠近图腾",kings="请圣骑士补上祝福",pack="靠近提供光环的德鲁伊",
        wild="请德鲁伊补上野性印记或野性赐福",food="食用敏捷或暴击食物并等待增益生效"}
    local function grid(parent,interactive)
        local cells={}
        for i=1,12 do
            local cell=CreateFrame("Frame",nil,parent)
            cell:SetMouseClickEnabled(false)
            if cell.SetMouseMotionEnabled then cell:SetMouseMotionEnabled(interactive)
            else cell:EnableMouseMotion(interactive) end
            local function layer(kind,margin)
                local t=cell:CreateTexture(nil,kind)
                t:SetPoint("TOPLEFT",cell,"TOPLEFT",margin,-margin)
                t:SetPoint("BOTTOMRIGHT",cell,"BOTTOMRIGHT",-margin,margin)
                return t
            end
            layer("BACKGROUND",0):SetColorTexture(.025,.035,.055,.96)
            cell.edge=layer("BORDER",1)
            cell.pic=layer("ARTWORK",2)
            cell.pic:SetTexCoord(.07,.93,.07,.93)
            if interactive then
                local function leave(self)
                    if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
                end
                cell:SetScript("OnEnter",function(self)
                    if GameTooltip and self.label and not ns.LayoutLockedByCombat() then
                        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                        GameTooltip:SetText(self.label,1,.96,.84)
                        if GameTooltip.AddLine then
                            GameTooltip:AddLine(hints[self.art] or "使用对应消耗品",.8,.85,.9)
                        end
                        GameTooltip:Show()
                    end
                end)
                cell:SetScript("OnLeave",leave);cell:SetScript("OnHide",leave)
            end
            cell:Hide()
            cells[i]=cell
        end
        parent.cells=cells
        parent:SetScript("OnHide",function()
            for _,cell in ipairs(cells) do cell:Hide() end
        end)
    end
    local function draw(parent,entries)
        local cells=parent.cells
        local count=math.min(#cells,#entries)
        if count==0 then parent:Hide();return end
        local size=ns.db.prepSize
        local pad=ns.cue and 3 or 4
        local step=size+pad
        local rows=math.ceil(count/6)
        parent:SetSize(math.min(count,6)*step-pad,rows*step-pad)
        for i,cell in ipairs(cells) do
            local v=entries[i]
            if not v then cell:Hide()
            else
                local row=math.floor((i-1)/6)
                local cols=math.min(count-row*6,6)
                local x=((i-1)%6-(cols-1)/2)*step
                local y=((rows-1)/2-row)*step
                if ns.cue and rows==1 then y=(size+2)/2 end
                if cell.label~=v.text or cell.side~=size or cell.dx~=x or cell.dy~=y or cell.art~=v.key then
                    cell:Hide()
                    cell.label,cell.side,cell.dx,cell.dy,cell.art=v.text,size,x,y,v.key
                    cell:SetSize(size,size);cell:ClearAllPoints()
                    cell:SetPoint("CENTER",parent,"CENTER",x,y)
                    if v.color=="ff6868" then cell.edge:SetColorTexture(1,.32,.32,1)
                    elseif v.color=="65cafa" then cell.edge:SetColorTexture(.32,.75,1,1)
                    else cell.edge:SetColorTexture(1,.76,.29,1) end
                    cell.pic:SetTexture("Interface\\Icons\\"..(icons[v.key] or "INV_Misc_QuestionMark"))
                end
                cell:Show()
            end
        end
        parent:Show()
    end
    grid(panel,true);ns.prepPanel=panel
    local preview=CreateFrame("Frame",nil,UIParent)
    ns.prepPreview=preview
    preview:SetMovable(true);preview:SetClampedToScreen(true);preview:SetUserPlaced(false)
    preview:SetFrameStrata("DIALOG");preview:RegisterForDrag("LeftButton");preview:Hide()
    grid(preview,false)
    local samples={problem("carrot","饰品","ff6868"),problem("mongoose","猫鼬"),
        problem("food","食物"),problem("wild","野性","65cafa")}
    local previewAir=CreateFrame("Frame",nil,preview)
    ns.previewAir=previewAir
    icon(previewAir)
    local gate,dragging,editing
    local function place(frame)
        local w,h=UIParent:GetWidth(),UIParent:GetHeight()
        local p=ns.cue
        frame:SetScale(p and p.q or 1)
        if p then
            local mx=(ns.db.prepSize*3+10)*p.q
            local my=(ns.db.prepSize+2)*p.q -- half of both rows including the gap
            -- The default follows the centred design canvas; manual drags
            -- and explicit imports keep actual top-left screen insets.
            local x,y=ns.db.prepX*p.k,ns.db.prepY*p.k
            if ns.db.prepAuto then
                x=x+(w-1920*p.k)/2
                y=y+(h-1080*p.k)/2
            end
            local left=math.max(mx+12*p.k,math.min(w-mx-12*p.k,x))
            local top=math.max(my+12*p.k,math.min(h-my-12*p.k,y+my/2))
            frame:ClearAllPoints()
            frame:SetPoint("CENTER",UIParent,"TOPLEFT",left/p.q,-top/p.q)
            return
        end
        local x=math.max(0,w/2-math.max(ns.db.airSize/2+12,ns.db.prepSize*3+10))
        local y=math.max(0,h/2-math.max(ns.db.airSize/2+12,ns.db.prepSize+2,ns.db.prepPanel and ns.db.airCombat and ns.db.prepSize/2+ns.db.airSize+22 or 0))
        frame:ClearAllPoints()
        frame:SetPoint("CENTER",UIParent,"CENTER",math.max(-x,math.min(x,ns.db.prepX)),math.max(-y,math.min(y,ns.db.prepY)))
    end
    local function refresh()
        local d=ns.db
        if not d or not d.enabled or editing or not inRaid() or read(UnitIsDeadOrGhost,"player")~=false then
            panel:Hide();air:Hide();return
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
            if not dragging then place(preview) end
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
    function ns.StopPrepDrag(save)
        if not dragging then return end
        preview:StopMovingOrSizing();preview:SetUserPlaced(false);dragging=false
        if save and not ns.LayoutLockedByCombat() then
            local x,y=preview:GetCenter()
            local px,py=UIParent:GetCenter()
            if x and y and px and py then
                x,y=ns.CenterToParent(x,y,preview:GetEffectiveScale(),UIParent:GetEffectiveScale(),px,py)
                if ns.cue then
                    local p=ns.cue
                    x=(x+UIParent:GetWidth()/2)/p.k
                    y=(UIParent:GetHeight()/2-y-(ns.db.prepSize+2)*p.q/2)/p.k
                end
                ns.db.prepAuto=false
                ns.db.prepX=math.max(-4000,math.min(4000,x))
                ns.db.prepY=math.max(-4000,math.min(4000,y))
            end
        end
        ns.ApplyPrep()
    end
    preview:SetScript("OnDragStart",function()
        if editing and not ns.db.locked and not ns.LayoutLockedByCombat() then dragging=true;preview:StartMoving() end
    end)
    preview:SetScript("OnDragStop",function() ns.StopPrepDrag(true) end)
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
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","READY_CHECK",
        "PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST","GROUP_ROSTER_UPDATE","PLAYER_MOUNT_DISPLAY_CHANGED",
        "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}) do pcall(f.RegisterEvent,f,event) end
    f:SetScript("OnEvent",function(_,event)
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
