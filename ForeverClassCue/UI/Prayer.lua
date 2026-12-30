-- SPDX-License-Identifier: GPL-2.0-only
-- A native presentation layer. The host never receives aura state.
local _,n=...
local T=n.ManaDisplay
function T.bindPrayer()
if T.class~="PRIEST" then return end
local call=n.ReadAPI.Call
local ranks={1240827,1240826,401859}
local ids={[401877]=true,[1240848]=true,[1240849]=true}
for _,id in ipairs(ranks) do ids[id]=true end
local function known()
    T.unlearned=false
    local all=true
    for _,id in ipairs(ranks) do
        local p,b=call(IsPlayerSpell,id),call(C_SpellBook and C_SpellBook.IsSpellKnown,id)
        if p==true or b==true then return id end
        if p~=false and b~=false then all=false end
    end
    T.unlearned=all
end
local layers,labels={},{}
local function holder(label,entry)
    if entry.failed then return end
    local show=T.cfg and T.cfg.name
    if not show and not entry.written then return end
    if entry.written and not pcall(label.SetText,label,"") then
        entry.failed=true;T.nameFailed=true;return
    end
    entry.written=nil
    if show then
        local ok,raw=pcall(UnitName,entry.unit)
        if ok then
            if pcall(label.SetText,label,raw) then entry.written=true
            else T.nameFailed=true end
        end
    end
end
function T.names()
    for label,entry in pairs(labels) do holder(label,entry) end
end
local function sweep(parent)
    local cd=CreateFrame("Cooldown",nil,parent,"CooldownFrameTemplate")
    cd:SetAllPoints(parent);cd:EnableMouse(false)
    cd:SetDrawBling(false);cd:SetDrawEdge(false);cd:SetHideCountdownNumbers(true)
    return cd
end
local function init(b,unit,host)
    b:ClearAllPoints();b:SetPoint("CENTER",host,"CENTER");b:SetSize(44,44)
    if b.SetMouseClickEnabled then b:SetMouseClickEnabled(false) else b:EnableMouse(false) end
    if b.EnableMouseMotion then b:EnableMouseMotion(false)
    elseif b.SetMouseMotionEnabled then b:SetMouseMotionEnabled(false) end
    local tex=b:CreateTexture(nil,"ARTWORK")
    tex:SetAllPoints();tex:SetTexCoord(.07,.93,.07,.93)
    b:SetIcon(tex)
    local cd=sweep(b)
    if not n.Watch.bindAura(b,b.SetDurationCooldown,cd) then cd:Hide() end
    local text=CreateFrame("Frame",nil,b)
    text:SetAllPoints();text:SetFrameLevel(cd:GetFrameLevel()+2);text:EnableMouse(false)
    local number=text:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    number:SetPoint("CENTER",-3,3);number:SetTextColor(1,1,1)
    number:SetShadowOffset(1,-1);number:SetShadowColor(0,0,0,1)
    local fmt=call(C_StringUtil and C_StringUtil.CreateNumericRuleFormatter)
    if fmt and pcall(fmt.AddBreakpoint,fmt,{threshold=0,min=1,format="%d"}) then
        n.Watch.bindAura(b,b.SetApplicationCount,number,{formatter=fmt})
    else n.Watch.bindAura(b,b.SetApplicationCount,number) end
    local label=text:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    label:SetPoint("BOTTOMLEFT",1,1);label:SetWidth(29);label:SetJustifyH("LEFT")
    n.Skin.OneLine(label);labels[label]={unit=unit};holder(label,labels[label])
end
local function link(parent,unit)
    local box=CreateFrame("AuraContainer",nil,parent,"CustomAuraContainerTemplate")
    box:SetAllPoints();box:EnableMouse(false)
    box:AddAuraSlot("fcc-pom","HELPFUL|PLAYER",{
        candidateFilters={includeSpellIDs=ids},
        initializeFrame=function(b)
            if not pcall(init,b,unit,box) then T.coverFailed=true end
        end})
    box:SetUnit(unit);box:SetEnabled(true);box:Show()
end
local function covers(parent)
    if InCombatLockdown() or T.coverFailed or layers.party then return end
    call(C_AddOns and C_AddOns.LoadAddOn,"Blizzard_AuraContainer")
    for _,kind in ipairs({"party","raid"}) do
        local layer=CreateFrame("Frame",nil,parent)
        layer:SetAllPoints();layer:Hide();layer:EnableMouse(false)
        layers[kind]=layer
        if kind=="party" then link(layer,"player");link(layer,"pet") end
        for i=1,kind=="raid" and 40 or 4 do
            link(layer,kind..i)
            link(layer,kind.."pet"..i)
        end
    end
end
function T.newPrayer(root)
    local f=CreateFrame("Frame",nil,root)
    f:SetSize(46,46);f:Hide()
    local border=f:CreateTexture(nil,"BACKGROUND")
    border:SetAllPoints();border:SetColorTexture(.91,.72,.32,1)
    f.icon=f:CreateTexture(nil,"ARTWORK")
    f.icon:SetPoint("CENTER");f.icon:SetSize(44,44)
    f.icon:SetTexCoord(.07,.93,.07,.93);f.icon:SetDesaturated(true)
    f.cool=sweep(f)
    f.cover=CreateFrame("Frame",nil,f)
    f.cover:SetAllPoints();f.cover:SetFrameLevel(f.cool:GetFrameLevel()+2)
    f.small=CreateFrame("Frame",nil,f)
    f.small:SetPoint("BOTTOMRIGHT",-1,1);f.small:SetSize(14,14)
    f.small:SetFrameLevel(f.cover:GetFrameLevel()+14)
    f.ring=sweep(f.small)
    f.preview=f:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    f.preview:SetPoint("CENTER");f.preview:SetText("3");f.preview:Hide()
    T.pom=f
end
function T.prayerRefresh()
    local f=T.pom
    if not f then return end
    T.rank=T.holy and known() or nil
    if T.rank and T.cfg.pom and not InCombatLockdown() then
        if not pcall(covers,f.cover) then T.coverFailed=true end
    end
    if not pcall(T.names) then T.nameFailed=true end
    T.coolDirty=true
end
function T.drawPrayer(visible,preview)
    local f=T.pom
    if not f then return end
    if not visible or not T.holy or not (T.cfg.pom or preview) or not T.rank then f:Hide();return end
    f.icon:SetTexture(call(C_Spell and C_Spell.GetSpellTexture,T.rank) or 135944)
    f.preview:SetShown(preview)
    f.cover:SetShown(not preview and not T.coverFailed)
    local raid=call(IsInRaid)
    if layers.party then layers.party:SetShown(raid==false) end
    if layers.raid then layers.raid:SetShown(raid==true) end
    if T.coolDirty then
        T.coolDirty=false
        local obj=call(C_Spell and C_Spell.GetSpellCooldownDuration,T.rank,true)
        T.bigBound=n.Watch.duration(f.cool,obj)
        T.smallBound=n.Watch.duration(f.ring,obj)
    end
    f.cool:SetShown(not preview and T.bigBound==true)
    f.small:SetShown(not preview and T.smallBound==true)
    f:Show()
end

end
