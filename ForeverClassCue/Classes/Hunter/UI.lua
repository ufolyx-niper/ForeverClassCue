-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","UI",function(...)
-- Icon surface with optional native waiting numbers; optional short action and coverage labels.
local _,ns=...
local root,group,mainButton,icon,cd
local buttons,slots={},{}
local layout
local lastState,lastOutput={},{}
local displayedKey,displayedID,wasPreview
local renderFault=false
local trackingIcon,trackingEdge
local trackingView,trackingBar,trackingFill
local trackingCells,trackingGlows={},{}
local paintedIcons,trackingWidth
local function PrepareTrackingDisplay()
    trackingView=CreateFrame("Frame",nil,root)
    trackingView:Hide()
    trackingView:EnableMouse(false)
    trackingView:SetClipsChildren(true)
    trackingView:SetAllPoints(trackingIcon)
    trackingBar=CreateFrame("StatusBar",nil,trackingView)
    trackingBar:EnableMouse(false)
    trackingBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    trackingBar:SetReverseFill(true)
    trackingBar:SetMinMaxValues(0,16)
    trackingBar:SetAlpha(0)
    trackingFill=trackingBar:GetStatusBarTexture()
    assert(trackingFill)
    -- Cells belong to the viewport, independent of the invisible bar's alpha.
    for kind=1,7 do
        local cell=trackingView:CreateTexture(nil,"ARTWORK")
        cell:SetTexCoord(.08,.92,.08,.92)
        cell:Hide()
        trackingCells[kind]=cell
        local light=ns.GoldBorder(trackingView)
        light:Hide();light:ClearAllPoints();light:SetAllPoints(cell)
        trackingGlows[kind]=light
    end
end
local function SizeTrackingDisplay(size)
    -- Four units of blank space between adjacent images absorb pixel rounding.
    local pitch=size+4
    trackingBar:SetSize(16*pitch,size)
    trackingBar:SetPoint("TOPRIGHT",trackingView,"TOPRIGHT",4,0)
    for kind,cell in ipairs(trackingCells) do
        cell:SetSize(size,size)
        ns.SizeGold(trackingGlows[kind],size)
        cell:SetPoint("TOPLEFT",trackingFill,"TOPLEFT",(kind-1)*pitch,0)
    end
    trackingWidth=size
end
local function SetNativeValue(value)
    local side=ns.IconSide("track",ns.db.trackingSize)
    if trackingWidth~=side then SizeTrackingDisplay(side) end
    trackingBar:SetValue(value)
end
function ns.SetTrackingDisplayValue(value)
    if not trackingFill then return false end
    return pcall(SetNativeValue,value)
end
local function PaintTrackingCells(icons)
    if not trackingFill then return end
    if not icons then trackingView:Hide();return end
    for i,b in ipairs(trackingGlows) do b:SetShown(icons[i]~=nil and ns.Watch.highlight("track")) end
    if paintedIcons~=icons then
        for kind,cell in ipairs(trackingCells) do
            local texture=icons[kind]
            if texture then cell:SetTexture(texture) end
            cell:SetShown(texture~=nil)
        end
        paintedIcons=icons
    end
    trackingView:Show()
end
function ns.HideTracking()
    lastState.trackingIcon=nil;lastState.nativeTrackingIcons=nil
    if trackingView then trackingView:Hide() end
    if trackingIcon then trackingIcon:Hide() end
end
local names={arcane="奥射",aimed="瞄准",sniper="狙击",volley="乱射",multi="多重",hawk="雄鹰",
    raptor="猛禽",mongoose="猫鼬",strider="陆行鸟",immolation="献祭",explosive="爆炸"}
local function Label(owner,anchor)
    local label=owner:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local path=label:GetFont()
    if path then label:SetFont(path,13,"OUTLINE") end
    label:SetPoint("BOTTOM",anchor,"BOTTOM",0,1)
    label:Hide()
    return label
end
-- Hunter's Mark reminder gate. Whether the target carries a Mark (anyone's) is
-- decided by the game's own aura container, the mechanism of the sting
-- monitor: one invisible element, 1 px wide while the Mark is missing and the
-- full padded width while it is present. The reminder button sits in a clip
-- frame hanging off that element's right edge, so it can only be seen while
-- the target has no Mark. Field 2026-12-14: works in dungeons, where the
-- addon itself cannot read the target's debuffs.
local MARK_BASE,MARK_PAD=44,12
-- Keep unfinished parts private. MarkCue can rely on markHolder only after
-- the native group, clip and final button attachment have all succeeded.
local markParts={}
local function BuildMarkGate(b)
    local template="DisableUntrustedLayoutScriptsTemplate"
    C_AddOns.LoadAddOn("Blizzard_AuraContainer")
    local pending=markParts
    pending.holder=pending.holder or CreateFrame("Frame",nil,group,template)
    local holder=pending.holder
    holder:Hide();holder:SetSize(MARK_BASE,MARK_BASE)
    pending.gate=pending.gate or CreateFrame("AuraContainer",nil,holder,"CustomAuraContainerTemplate")
    local gate=pending.gate
    gate:ClearAllPoints()
    gate:SetPoint("TOPLEFT",holder,"TOPLEFT",-MARK_PAD,MARK_PAD)
    local ranks={};for _,id in ipairs(ns.spells.mark) do ranks[id]=true end
    local w,h=MARK_BASE+2*MARK_PAD+1,MARK_BASE+2*MARK_PAD
    if not pending.added then
        gate:AddAuraGroup("mark-present","HARMFUL",{
            candidateFilters={includeSpellIDs=ranks},maxFrameCount=1,
            layout={elementWidth=w,elementHeight=h},
            initializeFrame=function(button) button:SetSize(w,h);button:SetMouseClickEnabled(false);button:EnableMouseMotion(false) end,
        })
        pending.added=true
    end
    gate:SetUnit("target");gate:SetEnabled(true)
    pending.clip=pending.clip or CreateFrame("Frame",nil,holder,template)
    local clip=pending.clip
    clip:ClearAllPoints();clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT",gate,"TOPRIGHT",-1,0);clip:SetPoint("BOTTOMRIGHT",holder,"BOTTOMRIGHT",MARK_PAD,-MARK_PAD)
    -- Everything above can fail on an unsupported client; only then is the button moved.
    pending.moving=true
    b:SetParent(clip);b:ClearAllPoints();b:SetAllPoints(holder)
    holder:Show()
    ns.markHolder=holder;ns.markGate=gate;ns.markClip=clip
    ns.markGateFailed=nil;markParts=nil
    return true
end
function ns.MarkGateWidth()
    local gate=ns.markGate;if not gate then return "-" end
    local ok,w=pcall(gate.GetWidth,gate)
    if not ok or (issecretvalue and issecretvalue(w)) then return "s" end
    return type(w)=="number" and tostring(math.floor(w+.5)) or "?"
end
-- Draw chevrons with native lines, so the client font need not contain arrows.
-- Build hidden groups once. Partial construction stays hidden on older clients.
local rangeWords={["靠近"]="IN",["后退"]="OUT",["调距离"]="RANGE"}
local function BuildArrows(holder)
    local groups={}
    for _,word in ipairs({"IN","OUT","RANGE"}) do
        local g=CreateFrame("Frame",nil,holder)
        g:Hide();g:EnableMouse(false);g:SetSize(26,30)
        g:SetPoint("CENTER",holder,"CENTER",0,0)
        local function Chevron(dir,center)
            for layer=0,1 do
                for side=-1,1,2 do
                    local line=g:CreateLine(nil,"ARTWORK",nil,layer)
                    line:SetThickness(layer==0 and 6 or 3.5)
                    line:SetColorTexture(layer,layer,layer,1)
                    line:SetStartPoint("CENTER",g,side*9,center-dir*3.5)
                    line:SetEndPoint("CENTER",g,0,center+dir*4)
                end
            end
        end
        if word~="OUT" then Chevron(1,word=="IN" and 0 or 7.5) end
        if word~="IN" then Chevron(-1,word=="OUT" and 0 or -7.5) end
        groups[word]=g
    end
    return groups
end
local function RangeStyle()
    if ns.db.rangeStyle=="arrows" and not ns.rangeArrows then return "words" end
    return ns.db.rangeStyle
end
-- These indicator regions have a single writer. Never cache native aura
-- state, timers, glow playback, range calculations or event evidence.
local rangeMemory={}
local shown={}
local function indicator(region,want)
    want=not not want
    if shown[region]~=want then region:SetShown(want);shown[region]=want end
end
local function Render(periodic)
    if not periodic then shown={} end
    if not root then return end
    if ns.RefreshEditControls then ns.RefreshEditControls() end
    if ns.UpdateStingPreview then ns.UpdateStingPreview() end
    if ns.UpdatePrepPreview then ns.UpdatePrepPreview() end
    if ns.UpdateTrueshotPreview then ns.UpdateTrueshotPreview() end
    if periodic and ns.SyncTrueshotTarget then ns.SyncTrueshotTarget(lastState.target) end
    if not periodic and ns.UpdateHawkBars then ns.UpdateHawkBars() end
    if not periodic and ns.RefreshSwingBar then ns.RefreshSwingBar() end
    local preview=ns.preview==true
    local allowed=ns.db.enabled and not renderFault
    local visible=preview or (allowed and ns.ShouldShow(ns.db,lastState,false))
    local tracking=ns.db.trackingReminder and (preview or (allowed and ns.TrackVisible(ns.db,lastState)
        and (lastState.trackingIcon~=nil or lastState.nativeTrackingIcons~=nil)))
    local burst=preview or (allowed and ns.BurstVisible(ns.db,lastState))
    ns.Watch.paint(nil,allowed,preview,lastState)
    local mark,canMark=ns.MarkCue(lastState)
    if preview then mark="missing";canMark=true end
    local marking=preview or (allowed and mark~=nil and ns.Visibility.open(ns.db,"mark",lastState))
    root:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
    root:SetShown(visible or tracking)
    group:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
    group:SetShown((burst or marking) and #slots>0);group:EnableMouse(preview and not ns.cue)
    root:EnableMouse(preview)
    local warning,bright=ns.DistanceWarning(lastState,visible and not preview)
    if preview and ns.db.rangeAlert then warning="调距离" end
    local key=preview and "arcane" or lastOutput.key
    if key=="mark" or key=="sting" or key=="auto" then key=nil end
    -- A pinned shot can go out of range during a GCD. Suppress only that
    -- stale image, never a valid Hawk or Sniper Shot.
    local offered=key and lastState.spells and lastState.spells[key]
    if not preview and offered and offered.range==false and not ns.selfSpell[key] and key~="volley" then key=nil end
    -- Bridge only the start of a verified range loss. Leave DistanceHint,
    -- sound/pulse timing, the shot clocks and the recommendation untouched.
    local s=lastState
    if periodic and visible and not preview and s.inCombat and s.playerAlive and s.target
        and ns.db.rangeAlert and not s.scanBlocked and not s.casting then
        local prior=rangeMemory.key and s.spells and s.spells[rangeMemory.key]
        local fresh=key and offered and offered.range==true and not ns.selfSpell[key] and key~="volley"
        local lost=not key and prior and prior.range==false and ns.ReadAPI.Call(HasFullControl)==true
        if ns.RangeFeedback(rangeMemory,s.now,s.generation,s.actionSerial,fresh and key,lost) and not warning then
            warning=ns.DistanceHint(s) or "调距离"
        end
    else rangeMemory.key=nil end
    if preview then ns.shownDistance=nil else ns.shownDistance=warning end
    if not periodic and ns.RefreshMana then ns.RefreshMana() end
    local style=RangeStyle()
    local word=rangeWords[warning]
    indicator(ns.rangeHolder,word~=nil and style~="frame")
    indicator(ns.rangeText,word~=nil and style=="words")
    if ns.rangeArrows then
        for code,g in pairs(ns.rangeArrows) do indicator(g,style=="arrows" and word==code) end
    end
    for _,edge in ipairs(ns.rangeEdges) do
        indicator(edge,warning~=nil)
        if warning then edge:SetColorTexture(1,bright and .76 or .06,bright and .36 or .03,1) end
    end
    if ns.jointEdges then
        for _,edge in ipairs(ns.jointEdges) do indicator(edge,visible and ns.cue~=nil and key~=nil and not warning) end
    end
    indicator(ns.singleBadge,visible and ns.singleLock==true and key~=nil and not preview)
    if word and style=="words" then ns.rangeText:SetText(word) end
    mainButton:SetShown(visible and key~=nil);mainButton:EnableMouse(visible and key~=nil and not preview and not lastState.inCombat)
    -- Colour: press this next. Grey: nothing is ready by then, this is the soonest.
    local grey=not preview and lastOutput.grey==true
    local seconds=preview and 2 or grey and lastOutput.remaining or nil
    local digitSize=ns.FitFont(ns.db.previewFontSize)
    local digits=ns.db.previewNumbers and type(seconds)=="number" and seconds>0
    local caption=key and names[key] or (not preview and lastState.target and lastState.playerAlive and lastOutput.text) or nil
    if caption=="调距离" then caption=nil end
    local compact=ns.db.mainSize<44 and key and digits
    local showCaption=visible and not warning and ns.db.cueLabels and caption~=nil and not compact
    indicator(ns.actionLabel,showCaption)
    ns.lastDisplayReason=ns.CueCore.displayReason(ns.db.enabled,preview,lastState.scanBlocked,visible,key~=nil,
        warning and "range" or not lastState.target and "no-target" or showCaption and "caption" or "empty")
    if caption then
        ns.actionLabel:SetText(caption)
        if grey or not key then ns.actionLabel:SetTextColor(1,.84,.38) else ns.actionLabel:SetTextColor(1,1,1) end
    end
    if key then
        local id=ns.known[key]
        if key~=displayedKey or id~=displayedID or preview~=wasPreview then
            icon:SetTexture(ns.SpellIcon(key));displayedKey=key;displayedID=id
        end
        ns.DrawMainCooldown(cd,key,lastState,lastOutput,preview)
        -- Colour and grey carry the meaning on their own; the sweep is an extra.
        -- Field 2026-12-14: tying the colour to whether a sweep could be drawn
        -- made the icon flicker between colour and grey.
        icon:SetDesaturated(grey)
        if digits then
            ns.waitDigits:SetText(tostring(math.ceil(seconds)))
            if ns.waitDigits.hcfSize~=digitSize then
                local path,_,flags=ns.waitDigits:GetFont()
                if path then ns.waitDigits:SetFont(path,digitSize,flags);ns.waitDigits.hcfSize=digitSize end
            end
        end
        ns.waitDigits:SetShown(digits==true)
        local font=cd.GetCountdownFontString and cd:GetCountdownFontString()
        if font and font.GetFont and font.SetFont and (font~=cd.hcfFontObject or cd.hcfFontSize~=digitSize) then
            local path,_,flags=font:GetFont()
            if path and font:SetFont(path,digitSize,flags)~=false then
                cd.hcfFontObject=font;cd.hcfFontSize=digitSize
            end
        end
    else ns.waitDigits:Hide();cd:Clear();displayedKey=nil;displayedID=nil end
    PaintTrackingCells(tracking and not preview and ns.db.trackingReminder and lastState.nativeTrackingIcons)
    local texture=preview and 132328 or lastState.trackingIcon
    if tracking and texture then
        trackingIcon:SetTexture(texture);trackingIcon:Show()
    else trackingIcon:Hide() end
    if trackingEdge then trackingEdge:SetShown(tracking and texture~=nil and ns.Watch.highlight("track")) end
    if preview and not wasPreview then root:Raise() end
    wasPreview=preview
    local ready=burst and ns.BurstReady(lastState) or {}
    ready.mark=mark~=nil
    local enabled={};for _,k in ipairs(slots) do enabled[k]=true end
    for _,k in ipairs(ns.reminderOrder) do
        local b=buttons[k]
        local eligible=(k=="mark" and marking) or (k~="mark" and burst and (preview or ns.BurstVisible(ns.db,lastState,k)))
        local shown=eligible and enabled[k] and (preview or ready[k]==true) or false
        if ns.cue and not preview and not ns.known[k] then shown=false end
        if ns.cue and ns.positioning and k=="mark" then shown=false end
        -- The native missing-Mark clip is closed when a Mark is already on the
        -- target. A separate, non-glowing reminder uses readable timers only.
        local soon=k=="mark" and shown and mark=="soon"
        if k=="mark" then
            ns.markSoon:SetShown(soon and not lastState.markEstimated)
            if soon and not lastState.markEstimated then ns.markSoon.icon:SetTexture(ns.SpellIcon(k)) end
            if soon then shown=false end
        end
        b:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
        b:SetShown(shown);b:EnableMouse(shown and not preview and not lastState.inCombat)
        if shown then b.icon:SetTexture(ns.SpellIcon(k)) end
        if k=="mark" then
            b.icon:SetDesaturated(not canMark and not soon)
            ns.markLabel:SetShown(shown and ns.db.cueLabels)
            ns.soonLabel:SetShown(soon and ns.db.cueLabels and not lastState.markEstimated)
            local label=soon and ns.soonLabel or ns.markLabel
            if ns.compactMark then
                label:SetText(soon and "|cffffcb47补|r" or canMark and "|cffff6666缺|r" or "|cffffcc99缺|r")
            else
                label:SetText(soon and "|cffffcb47将到期|r" or canMark and "|cffff6666缺印记|r" or "|cffffcc99缺印记|r")
            end
            ns.SetGlow(b,shown and ns.Watch.highlight(k,ns.db.markGlow) and canMark,b.visualSize or ns.db.burstSize,k)
        elseif ns.burstOption[k] then ns.SetGlow(b,shown and ns.Watch.highlight(k,ns.db.burstGlow),b.visualSize or ns.db.burstSize,k) end
    end
end
local function PlaceSlots(p,locked)
    if not ns.groupDragging then
        local gl=ns.GroupLayout(ns.db,#slots,slots[#slots]=="mark")
        local gx,gy=ns.GroupOrigin(ns.db,ns.known)
        local x,y,scale,ax,ay=ns.GroupGeometry(gx,gy,UIParent:GetWidth(),UIParent:GetHeight(),gl)
        if p then x,y,scale,ax,ay=p.x,p.y,p.q,p.x/p.q,p.y/p.q;gl.width=140;gl.height=1 end
        -- Never move an existing native holder or its parent in combat.
        if locked and ns.markHolder then
            gl.firstOffset=ns.groupLayout.firstOffset
        else
            ns.groupLayout=gl
            ns.groupAppliedX=x;ns.groupAppliedY=y;ns.groupAppliedScale=scale
            group:SetSize(gl.width,gl.height);group:SetScale(scale);group:ClearAllPoints()
            group:SetPoint("CENTER",UIParent,"CENTER",ax,ay)
        end
        for i,k in ipairs(slots) do
            local b=buttons[k];local size=k=="mark" and gl.markSize or gl.size
            local offset=gl.firstOffset+gl.dir*((i-1)*gl.pitch+(k=="mark" and gl.markShift or 0))
            local oy=0
            if p then
                local cell=p.items[k]
                if cell then offset,oy,size=cell.x,cell.y,cell.size end
            end
            if k=="mark" and not (locked and ns.markHolder) then
                ns.markSoon:ClearAllPoints();ns.markSoon:SetSize(size,size)
                ns.markSoon:SetPoint("CENTER",group,"CENTER",offset,oy)
            end
            if k=="mark" and ns.markHolder then
                -- Fixed clip geometry inside the holder; the size is its scale.
                if not locked then
                    local scale=size/MARK_BASE
                    b.visualSize=MARK_BASE;ns.markHolder:SetScale(scale);ns.markHolder:ClearAllPoints()
                    ns.markHolder:SetPoint("CENTER",group,"CENTER",offset/scale,oy/scale)
                end
            else
                b.visualSize=size;b:SetSize(size,size);b:ClearAllPoints()
                if p and ns.positioning and k~="mark" then ns.JointPoint(b,p,p.items[k] and p.items[k].lane or 2,offset,oy,true)
                else b:SetPoint("CENTER",group,"CENTER",offset,oy) end
            end
        end
    end
end
function ns.RefreshCombatSlots()
    if not group or not root then return end
    -- Keep occupied slots frozen until regen. A combat reload has no
    -- pre-existing native group, so plain buttons may still recover.
    if ns.cue and ns.safeJoint then return end
    slots=ns.ReminderSlots(ns.db,ns.known)
    local p=ns.cue and ns.CueGeometry(ns.db,UIParent:GetWidth(),UIParent:GetHeight(),slots)
    if ns.cue then
        if not p then return end
        p.x,p.y,p.q=ns.cue.x,ns.cue.y,ns.cue.q
    end
    PlaceSlots(p,true)
end
function ns.ApplyUI()
    if not root then return end
    if ns.LayoutLockedByCombat() and ns.cue then
        ns.layoutRefreshPending=true
        if ns.RefreshTrueshotVisibility then pcall(ns.RefreshTrueshotVisibility) end
        return
    end
    ns.MigrateGroup()
    ns.Watch.learn()
    slots=ns.ReminderSlots(ns.db,ns.known or {})
    local p=ns.db.joint and ns.CueGeometry(ns.db,UIParent:GetWidth(),UIParent:GetHeight(),slots) or nil
    if ns.db.joint and not p then return end
    ns.cue=p
    ns.safeJoint=p~=nil and not ns.LayoutLockedByCombat()
    ns.UpdateFontScale()
    layout=ns.IconLayout(ns.db,0);ns.hudLayout=layout
    root:SetSize(layout.width,layout.height)
    local x,y,fit,ax,ay=ns.LayoutGeometry(ns.db,UIParent:GetWidth(),UIParent:GetHeight(),layout)
    if p then x,y,fit,ax,ay=p.x,p.y,p.q,p.x/p.q,p.y/p.q end
    ns.appliedX=x;ns.appliedY=y;ns.appliedScale=fit
    if not ns.dragging then root:SetScale(fit);root:ClearAllPoints();root:SetPoint("CENTER",UIParent,"CENTER",ax,ay) end
    mainButton:SetSize(ns.db.mainSize,ns.db.mainSize);mainButton:ClearAllPoints()
    mainButton:SetPoint("TOPLEFT",root,"TOPLEFT",layout.mainX,0)
    -- Reserve the mana slot above the band; at the top edge avoid the burst row.
    local size=ns.db.mainSize
    for i,t in ipairs(ns.jointEdges) do t:SetSize(i<3 and size or 1,i<3 and 1 or size) end
    local font=ns.FitFont(math.max(12,math.min(24,math.floor(size*.29))))
    -- Built once, never under combat lockdown (a login or reload in combat waits for the fight to end).
    if not ns.markHolder and buttons.mark and not ns.LayoutLockedByCombat() then
        local b=buttons.mark
        if not pcall(BuildMarkGate,b) then
            ns.markGateFailed=true
            if markParts.holder then pcall(markParts.holder.Hide,markParts.holder) end
            if markParts.gate then pcall(markParts.gate.SetEnabled,markParts.gate,false) end
            if markParts.moving then
                pcall(b.SetParent,b,group)
                pcall(b.ClearAllPoints,b)
                markParts.moving=nil
            end
        end
    end
    local markSide=p and ns.IconSide("mark",ns.db.stingSize) or ns.db.burstSize
    ns.compactMark=p and markSide*(ns.glyphScale or 1)<30
    for _,label in ipairs({ns.actionLabel,ns.markLabel,ns.soonLabel,ns.singleBadge}) do
        local name=label:GetFont()
        if name then
            local factor=label==ns.markLabel and ns.markHolder and markSide/MARK_BASE or 1
            label:SetFont(name,ns.FitFont(label==ns.singleBadge and 10 or 13,factor),"OUTLINE")
        end
    end
    local style=RangeStyle()
    local scale=math.max(.8,math.min(1.6,size/56))
    local width,height=font*4+6,font+6
    if style=="arrows" then
        width,height=26*scale,30*scale
        for _,g in pairs(ns.rangeArrows) do g:SetScale(scale) end
    end
    local shift=math.max(0,width/2-(UIParent:GetWidth()/2+x)/fit)
        -math.max(0,width/2-(UIParent:GetWidth()/2-x)/fit)
    ns.rangeHolder:SetSize(width,height);ns.rangeHolder:ClearAllPoints()
    local path=ns.rangeText:GetFont()
    if path then ns.rangeText:SetFont(path,font,"OUTLINE") end
    for j,edge in ipairs(ns.rangeEdges) do
        if j<=2 then edge:SetSize(size+6,3) else edge:SetSize(3,size) end
    end
    local side=ns.db.trackingSide
    local reach=(ns.db.mainSize/2+4+ns.db.trackingSize)*fit
    local halfWidth=UIParent:GetWidth()/2
    if side=="right" and x+reach>halfWidth then side="left"
    elseif side=="left" and x-reach < -halfWidth then side="right" end
    local space=UIParent:GetHeight()/2-y-size*fit/2
    local gap=math.max(ns.db.manaGap,(height+7)*fit)
    local need=(ns.db.manaPotion or ns.db.manaRune) and gap+ns.db.manaSize or (height+4)*fit
    ns.rangeManaGap=nil
    if p then
        ns.rangeHolder:SetPoint("CENTER",mainButton,"CENTER",-84,86)
    elseif space>=need then
        ns.rangeHolder:SetPoint("BOTTOM",mainButton,"TOP",shift,3)
        if style~="frame" then ns.rangeManaGap=gap end
    else
        local offset=6+ns.db.trackingSize
        local left=side=="right"
        if halfWidth+x<(size/2+width+6)*fit then left=false
        elseif halfWidth-x<(size/2+width+6)*fit then left=true end
        local pad=(left and side=="left" or not left and side=="right") and offset+4 or 6
        ns.rangeHolder:SetPoint(left and "RIGHT" or "LEFT",mainButton,left and "LEFT" or "RIGHT",left and -pad or pad,0)
    end
    local trackSize=ns.IconSide("track",ns.db.trackingSize)
    ns.SizeGold(trackingEdge,trackSize)
    trackingIcon:SetSize(trackSize,trackSize);trackingIcon:ClearAllPoints()
    if p then
        local cell=p.items.track
        if cell and p.lanes[cell.lane] and p.lanes[cell.lane].free then ns.JointPoint(trackingIcon,p,cell.lane,cell.x,cell.y,false)
        else trackingIcon:SetPoint("CENTER",mainButton,"CENTER",cell and cell.x or p.track,cell and cell.y or p.top) end
    elseif side=="right" then trackingIcon:SetPoint("LEFT",mainButton,"RIGHT",4,0)
    else trackingIcon:SetPoint("RIGHT",mainButton,"LEFT",-4,0) end
    PlaceSlots(p,false)
    ns.Watch.place(p,root)
    if ns.ApplySting then ns.ApplySting() end
    if ns.ApplyPrep then ns.ApplyPrep() end
    if ns.ApplyTrueshot then ns.ApplyTrueshot() end
    if ns.ApplyHawkBars then ns.ApplyHawkBars() end
    if ns.ApplySwingBar then ns.ApplySwingBar() end
    Render()
    if ns.Editor then ns.Editor.Refresh() end
end
local function AbortDrag()
    if ns.dragging then root:StopMovingOrSizing();root:SetUserPlaced(false);ns.dragging=false;ns.ApplyUI() end
    if ns.groupDragging then group:StopMovingOrSizing();group:SetUserPlaced(false);ns.groupDragging=false;ns.ApplyUI() end
end
function ns.EndPreview()
    -- The first caller may be a secondary event frame. No implicit commit.
    ns.ManaDisplay.finish(false)
    if ns.RollbackPosition then ns.RollbackPosition() else ns.preview=false end
    AbortDrag()
    if ns.StopStingDrag then ns.StopStingDrag(false) end
    if ns.StopPrepDrag then ns.StopPrepDrag(false) end
    if ns.StopTrueshotDrag then ns.StopTrueshotDrag(false) end
    if ns.StopHawkDrag then ns.StopHawkDrag(false) end
    if ns.StopSwingDrag then ns.StopSwingDrag(false) end
    Render()
end
function ns.FinishPreview()
    if not ns.preview then return false end
    if ns.LayoutLockedByCombat() then ns.EndPreview();return false end
    if not ns.positioning then ns.CancelPositionEdit();return false end
    if ns.Editor then ns.Editor.FinishDrag() end
    if ns.dragging then root:GetScript("OnDragStop")(root) end
    if ns.groupDragging then group:GetScript("OnDragStop")(group) end
    if ns.StopStingDrag then ns.StopStingDrag(true) end
    if ns.StopPrepDrag then ns.StopPrepDrag(true) end
    if ns.StopTrueshotDrag then ns.StopTrueshotDrag(true) end
    if ns.StopHawkDrag then ns.StopHawkDrag(true) end
    if ns.StopSwingDrag then ns.StopSwingDrag(true) end
    if not ns.CommitPositionEdit() then ns.EndPreview();return false end
    ns.ManaDisplay.finish(true)
    ns.EndPreview()
    if ns.cue then ns.ApplyUI() end
    if ns.Profiles.current then ns.Profiles.Save() end
    if ns.RefreshOptions then ns.RefreshOptions() end
    return true
end
function ns.TogglePreview()
    if ns.LayoutLockedByCombat() then ns.EndPreview();return false end
    if ns.positioning then return false end
    if ns.preview then ns.CancelPositionEdit()
    else
        ns.BeginPositionEdit(true)
        ns.db.locked=true;ns.preview=true;Render()
    end
    return true
end
local function OpenSettings() ns.Command("config") end
function ns.CreateUI()
    if root then return end
    root=CreateFrame("Frame","ForeverClassCueFrame",UIParent);ns.hud=root;ns.dragHandle=root
    root:SetMovable(true);root:SetUserPlaced(false);root:SetClampedToScreen(true);root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart",function()
        if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then ns.dragging=true;root:StartMoving() end
    end)
    root:SetScript("OnDragStop",function()
        if not ns.dragging then return end
        if ns.LayoutLockedByCombat() then AbortDrag();return end
        root:StopMovingOrSizing();root:SetUserPlaced(false);ns.dragging=false
        local x,y=root:GetCenter();local px,py=UIParent:GetCenter()
        if x and y and px and py then
            local dx,dy=ns.CenterToParent(x,y,root:GetEffectiveScale(),UIParent:GetEffectiveScale(),px,py)
            if ns.cue then ns.SavePosition(dx/ns.cue.k,dy/ns.cue.k) else ns.SavePosition(dx,dy+layout.mainOffset*ns.appliedScale) end
            ns.ApplyUI();if ns.RefreshOptions then ns.RefreshOptions() end
        end
    end)
    mainButton=CreateFrame("Button",nil,root);ns.mainButton=mainButton
    mainButton:RegisterForClicks("RightButtonUp");mainButton:SetScript("OnClick",OpenSettings)
    ns.jointEdges={}
    for i,side in ipairs({"TOP","BOTTOM","LEFT","RIGHT"}) do
        local t=mainButton:CreateTexture(nil,"OVERLAY")
        t:SetColorTexture(1,.82,.38,1);t:SetPoint(side);t:Hide()
        ns.jointEdges[i]=t
    end
    trackingIcon=root:CreateTexture(nil,"ARTWORK");ns.trackingIcon=trackingIcon;trackingIcon:Hide()
    local nativeReady=pcall(PrepareTrackingDisplay)
    if not nativeReady then trackingFill=nil end
    trackingEdge=ns.GoldBorder(root)
    trackingEdge:ClearAllPoints();trackingEdge:SetAllPoints(trackingIcon);trackingEdge:Hide()
    ns.trackingViewport=trackingView
    icon=mainButton:CreateTexture(nil,"ARTWORK");mainButton.icon=icon;icon:SetAllPoints(mainButton);icon:SetTexCoord(.08,.92,.08,.92)
    cd=CreateFrame("Cooldown",nil,mainButton,"CooldownFrameTemplate");cd:SetAllPoints(mainButton);ns.mainCooldown=cd
    local overlay=CreateFrame("Frame",nil,mainButton)
    overlay:SetAllPoints(mainButton)
    overlay:SetFrameLevel(cd:GetFrameLevel()+1)
    overlay:EnableMouse(false)
    local captionLayer=CreateFrame("Frame",nil,root)
    captionLayer:SetAllPoints(mainButton);captionLayer:EnableMouse(false)
    captionLayer:SetFrameLevel(overlay:GetFrameLevel()+1)
    ns.actionLabel=Label(captionLayer,mainButton)
    ns.rangeHolder=CreateFrame("Frame",nil,captionLayer)
    ns.rangeHolder:Hide();ns.rangeHolder:EnableMouse(false)
    local ok,groups=pcall(BuildArrows,ns.rangeHolder)
    if ok then ns.rangeArrows=groups end
    ns.rangeEdges={}
    for j,side in ipairs({"TOP","BOTTOM","LEFT","RIGHT"}) do
        local edge=captionLayer:CreateTexture(nil,"ARTWORK")
        edge:SetPoint(side,captionLayer,side,j==3 and -3 or j==4 and 3 or 0,j==1 and 3 or j==2 and -3 or 0)
        ns.rangeEdges[j]=edge
    end
    ns.rangeText=ns.rangeHolder:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    ns.rangeText:SetPoint("CENTER",ns.rangeHolder,"CENTER",0,0);ns.rangeText:SetTextColor(1,1,1)
    ns.singleBadge=captionLayer:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    ns.singleBadge:SetPoint("TOPLEFT",captionLayer,"TOPLEFT",1,-1)
    ns.singleBadge:SetTextColor(.4,1,1);ns.singleBadge:SetText("单")
    local digits=overlay:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    digits:SetPoint("CENTER",mainButton,"CENTER",0,4)
    digits:Hide()
    ns.waitDigits=digits
    cd:SetDrawSwipe(true)
    cd.noCooldownCount=true;cd:SetHideCountdownNumbers(true);cd:SetDrawEdge(false);cd:SetDrawBling(false)
    group=CreateFrame("Frame","ForeverClassCueBurstGroup",UIParent);ns.burstGroup=group
    group:SetMovable(true);group:SetUserPlaced(false);group:SetClampedToScreen(true);group:RegisterForDrag("LeftButton")
    group:SetScript("OnDragStart",function()
        if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() and not ns.cue then ns.groupDragging=true;group:StartMoving() end
    end)
    group:SetScript("OnDragStop",function()
        if not ns.groupDragging then return end
        if ns.LayoutLockedByCombat() then AbortDrag();return end
        group:StopMovingOrSizing();group:SetUserPlaced(false);ns.groupDragging=false
        local x,y=group:GetCenter();local px,py=UIParent:GetCenter()
        if x and y and px and py then
            x,y=ns.CenterToParent(x,y,group:GetEffectiveScale(),UIParent:GetEffectiveScale(),px,py)
            ns.db.burstX=math.max(-4000,math.min(4000,x+ns.groupLayout.firstOffset*ns.groupAppliedScale))
            ns.db.burstY=math.max(-4000,math.min(4000,y))
            ns.db.groupLayoutVersion=1 -- A deliberate drag overrides any still-pending automatic migration.
        end
        ns.ApplyUI();if ns.RefreshOptions then ns.RefreshOptions() end
    end)
    for _,key in ipairs(ns.reminderOrder) do
        local b
        if key=="mark" then
            local ok,made=pcall(CreateFrame,"Button",nil,group,"DisableUntrustedLayoutScriptsTemplate")
            b=ok and made or nil
        end
        b=b or CreateFrame("Button",nil,group);b:RegisterForClicks("RightButtonUp");b:SetScript("OnClick",OpenSettings)
        b.icon=b:CreateTexture(nil,"ARTWORK");b.icon:SetAllPoints(b);b.icon:SetTexCoord(.08,.92,.08,.92)
        ns.CreateGlow(b,ns.db.burstSize)
        if key=="mark" then
            local layer=CreateFrame("Frame",nil,b);layer:SetAllPoints(b);layer:EnableMouse(false)
            layer:SetFrameLevel(b:GetFrameLevel()+3)
            ns.markLabel=Label(layer,b)
        end
        b:Hide();buttons[key]=b
    end
    ns.markSoon=CreateFrame("Frame",nil,group)
    ns.markSoon:Hide();ns.markSoon:EnableMouse(false)
    ns.markSoon.icon=ns.markSoon:CreateTexture(nil,"ARTWORK")
    ns.markSoon.icon:SetAllPoints(ns.markSoon);ns.markSoon.icon:SetTexCoord(.08,.92,.08,.92)
    ns.soonLabel=Label(ns.markSoon,ns.markSoon)
    ns.burstButtons=buttons;ns.ApplyUI()
end
function ns.UpdateUI(s,out,periodic)
    lastState=s;lastOutput=out;renderFault=false
    if s.inCombat and ns.preview then ns.EndPreview() end
    Render(periodic)
end
function ns.ShowError()
    rangeMemory.key=nil;shown={}
    ns.shownDistance=nil
    renderFault=true;ns.lastDisplayReason="fault"
    if ns.preview then Render();return end
    lastOutput={}
    if root then
        root:Hide();group:Hide();mainButton:Hide();ns.waitDigits:Hide();cd:Clear()
        for key,b in pairs(buttons) do
            b:Hide();ns.SetGlow(b,false,b.visualSize or ns.db.burstSize)
        end
    end
end

end)
