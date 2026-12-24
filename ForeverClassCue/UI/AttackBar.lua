-- SPDX-License-Identifier: GPL-2.0-only
-- A shared main-hand row. The class hosting the row owns its position and
-- may place it under another timer. No recommendations read this frame.
local _,n=...
local Timer,A=n.AttackTimer,n.ReadAPI

function n.MainHandRow(root)
    local bar=CreateFrame("StatusBar",nil,root)
    bar:EnableMouse(false);bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0,1);bar:SetStatusBarColor(.46,.82,.63);bar:Hide()
    local bg=bar:CreateTexture(nil,"BACKGROUND")
    bg:SetAllPoints(bar);bg:SetColorTexture(0,0,0,.65)
    local label=bar:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    label:SetTextColor(1,1,1)
    local row={bar=bar,label=label}
    function row.layout(w,h,font,inside,step)
        bar:SetSize(w,h);bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT",root,"TOPLEFT",0,-step)
        local path,_,flags=label:GetFont()
        if path then label:SetFont(path,font,flags) end
        label:ClearAllPoints()
        if inside then label:SetPoint("CENTER",bar,"CENTER",0,0)
        else label:SetPoint("TOP",bar,"BOTTOM",0,-2) end
    end
    local previous
    function row.paint(fill,left,showText)
        bar:SetValue(fill)
        local value=showText and string.format("主手 %.1f",left) or ""
        if previous~=value then previous=value;label:SetText(value) end
        bar:Show()
    end
    return row
end

-- Standalone use by a live adapter. Only a verified PLAYER_SWING starts a
-- cycle. Clock capture is independent of whether combat has started yet.
function n.BuildAttackBar()
    local root=CreateFrame("Frame",nil,UIParent)
    n.attackRoot=root
    root:Hide();root:SetMovable(true);root:SetClampedToScreen(true);root:SetUserPlaced(false)
    root:RegisterForDrag("LeftButton");root:EnableMouse(false)
    local row=n.MainHandRow(root)
    local clock,dragging={},false
    local driver=CreateFrame("Frame")
    n.attackDriver=driver
    local function hide()
        row.bar:Hide();root:Hide()
    end
    local function cancel()
        Timer.clear(clock)
        driver:SetScript("OnUpdate",nil)
        hide()
    end
    local function paint()
        local d=n.db
        if not d.attackBar or n.liveFault or n.liveSuspended or not n.cue then cancel();return end
        local fill,left=Timer.view(clock,A.Now())
        if not fill then driver:SetScript("OnUpdate",nil) end
        if n.preview and not n.LayoutLockedByCombat() then
            fill,left=.4,1.6
        elseif not d.cueEnabled or not fill or (d.attackCombat and A.Call(InCombatLockdown)~=true)
                or A.Call(UnitIsDeadOrGhost,"player")~=false then
            hide();return
        end
        row.paint(fill,left,d.attackText)
        if not root:IsShown() then root:Show() end
    end
    local function update()
        if not pcall(paint) then cancel();n.attackFault=true end
    end
    local function changed(_,event,a,b)
        if not n.db or not n.db.attackBar or n.liveFault or n.liveSuspended then cancel();return end
        if event=="PLAYER_SWING" then
            local kind,seconds=Timer.event(a,b)
            if kind=="main" then
                Timer.begin(clock,A.Now(),seconds,A.Call(UnitAttackSpeed,"player"))
                if clock.start then driver:SetScript("OnUpdate",update) end
            elseif not kind then Timer.clear(clock) end
        elseif event=="UNIT_ATTACK_SPEED" then
            Timer.speedChanged(clock,A.Call(UnitAttackSpeed,"player"))
        elseif event=="PLAYER_EQUIPMENT_CHANGED" then
            local slot=n.Clean(a)
            if slot==nil or slot==16 then Timer.clear(clock) end
        elseif event~="PLAYER_REGEN_DISABLED" and event~="PLAYER_REGEN_ENABLED" then
            Timer.clear(clock)
        end
        update()
    end
    driver:SetScript("OnEvent",function(...)
        if not pcall(changed,...) then cancel();n.attackFault=true end
    end)
    local function register()
        for _,e in ipairs({"PLAYER_SWING","PLAYER_TARGET_CHANGED","PLAYER_DEAD","PLAYER_ENTERING_WORLD",
                "PLAYER_EQUIPMENT_CHANGED","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED"}) do
            if driver:RegisterEvent(e)==false then return false end
        end
        return driver:RegisterUnitEvent("UNIT_ATTACK_SPEED","player")~=false
    end
    local ok,registered=pcall(register)
    if not ok or not registered then
        driver:SetScript("OnEvent",nil)
        n.attackFault=true
    end
    local function layout()
        local d,p=n.db,n.cue
        if not p or n.LayoutLockedByCombat() then return end
        local font=d.attackFont
        local inside=d.attackHeight>=font+2
        local h=Timer.dimensions(d.attackHeight,font,inside,false)
        root:SetScale(p.q);root:SetSize(d.attackWidth,h)
        row.layout(d.attackWidth,d.attackHeight,font,inside,0)
        local mx=math.max(0,(UIParent:GetWidth()/2-12*p.k)/p.q-d.attackWidth/2)
        local my=math.max(0,(UIParent:GetHeight()/2-12*p.k)/p.q-h/2)
        root:ClearAllPoints()
        root:SetPoint("CENTER",UIParent,"CENTER",n.Layout.Limit(d.attackX*p.k/p.q,-mx,mx),
            n.Layout.Limit(d.attackY*p.k/p.q,-my,my))
        root:EnableMouse(n.positioning==true and d.attackBar)
        root:SetFrameStrata(n.preview and "DIALOG" or "MEDIUM")
        update()
    end
    local function stop(save)
        if not dragging then return end
        dragging=false
        root:StopMovingOrSizing();root:SetUserPlaced(false)
        if save and n.positioning and not n.LayoutLockedByCombat() then
            local x,y=root:GetCenter()
            local cx,cy=UIParent:GetCenter()
            local ratio=root:GetEffectiveScale()/UIParent:GetEffectiveScale()
            if x and y and cx and cy then
                n.db.attackX=n.Layout.Limit((x*ratio-cx)/n.cue.k,-4000,4000)
                n.db.attackY=n.Layout.Limit((y*ratio-cy)/n.cue.k,-4000,4000)
            end
            layout();n.RefreshEditControls()
        end
    end
    root:SetScript("OnDragStart",function()
        if n.positioning and not n.LayoutLockedByCombat() and n.db.attackBar then dragging=true;root:StartMoving() end
    end)
    root:SetScript("OnDragStop",function()stop(true)end)
    return {layout=layout,stop=stop,cancel=cancel,row=row}
end
