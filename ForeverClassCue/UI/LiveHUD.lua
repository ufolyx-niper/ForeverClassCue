-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
local S,L=n.Skin,n.Layout
local tints={placeholder={.52,.58,.66},next={.75,.85,1},wait={.57,.62,.7},missing={1,.68,.28},action={1,.80,.24},opportunity={.35,.95,1},ready={.45,.88,.60},
    present={.42,.58,.66},cooldown={.30,.32,.37},native={.30,.32,.37}}
local function sizeText(f,size)
    local path=f:GetFont()
    if path then f:SetFont(path,size,"OUTLINE") end
end
local function icon(parent,key)
    local b=CreateFrame("Frame",nil,parent)
    b.watchKey=key
    b:EnableMouse(false)
    local back=b:CreateTexture(nil,"BACKGROUND")
    back:SetAllPoints();back:SetColorTexture(.03,.045,.055,.88)
    b.bg=back
    b.icon=b:CreateTexture(nil,"ARTWORK")
    b.icon:SetAllPoints();b.icon:SetTexCoord(.08,.92,.08,.92)
    b.cd=CreateFrame("Cooldown",nil,b,"CooldownFrameTemplate")
    b.cd:SetAllPoints(b);b.cd:EnableMouse(false);b.cd:SetHideCountdownNumbers(true)
    local overlay=CreateFrame("Frame",nil,b)
    overlay:SetAllPoints(b);overlay:EnableMouse(false)
    overlay:SetFrameLevel((b.cd:GetFrameLevel() or 0)+2)
    b.edge=S.Edge(overlay,S.C.accent)
    b.gold=false
    if n.Watch.spec(key) then
        b.gold=n.GoldBorder(b)
        b.gold:Hide()
    end
    b.caption=overlay:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    b.caption:SetPoint("BOTTOM",overlay,"BOTTOM",0,1)
    b.count=overlay:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    b.count:SetPoint("TOPRIGHT",overlay,"TOPRIGHT",-1,-1)
    b.count:SetTextColor(1,.92,.50)
    b.flag=overlay:CreateTexture(nil,"ARTWORK")
    b.flag:SetPoint("TOPLEFT",overlay,"TOPLEFT",1,-1)
    b:Hide()
    return b
end
local function geometry(mask)
    local d=n.db
    local w,h=UIParent:GetWidth(),UIParent:GetHeight()
    if not w or not h or w<1 or h<1 then return end
    local k=math.min(w/1920,h/1080)
    local side=(d.mainSize+d.stingSize)/2+d.cueSpacing
    local p={k=k,q=k*d.jointScale/100,x=d.x*k,y=d.y*k,sting=-side,mark=side,side=d.stingSize,hawkY=-68}
    local sizes={left=d.stingSize,right=d.stingSize}
    for _,key in ipairs(n.layoutSchema.rows[1].keys) do sizes[key]=d.topSize end
    for _,key in ipairs(n.layoutSchema.rows[2].keys) do sizes[key]=L.burstSize end
    if mask then for k in pairs(sizes) do if k~="left" and k~="right" and not mask[k] then sizes[k]=nil end end end
    L.Plan(n.layoutSchema,d.modules,sizes,p,d,w,h,0,0)
    if not p.custom then
        local x,y=w/2-12*k,h/2-12*k
        p.q=math.max(.001,math.min(p.q,x/p.bounds.side,2*y/(p.bounds.top+p.bounds.bottom)))
        p.x=L.Limit(p.x,-x+p.bounds.side*p.q,x-p.bounds.side*p.q)
        p.y=L.Limit(p.y,-y+p.bounds.bottom*p.q,y-p.bounds.top*p.q)
    end
    p.items.main={x=0,y=0,lane=-1,size=d.mainSize}
    return p
end
function n.BuildLiveHUD(a,state)
    local root=CreateFrame("Frame",nil,UIParent)
    n.hud=root
    root:SetMovable(true);root:EnableMouse(false)
    local cells,anchors={},{}
    n.liveCells=cells
    for _,k in ipairs({"main","left","right","rake","top1","top2","top3","bottom1","bottom2","bottom3","bottom4"}) do
        cells[k]=icon(root,k)
    end
    local native,example,choice
    local layers={}
    n.choiceLayers=layers
    -- The client owns both aura containers. Their extent drives clipping
    -- only. No descendant of an aura button is accessed after init.
    local function gate(holder,parent,name,unit,ids,filter,present)
        local box=CreateFrame("AuraContainer",nil,holder,"CustomAuraContainerTemplate")
        box:SetPoint("TOPLEFT",holder,"TOPLEFT",-1,0)
        box:AddAuraGroup(name,filter,{
            candidateFilters={includeSpellIDs=ids},maxFrameCount=1,
            layout={elementWidth=47,elementHeight=46},
            initializeFrame=function(button)
                button:SetSize(47,46);button:SetMouseClickEnabled(false);button:EnableMouseMotion(false)
            end,
        })
        box:SetUnit(unit);box:SetEnabled(true);box:Show()
        local clip=CreateFrame("Frame",nil,parent,"DisableUntrustedLayoutScriptsTemplate")
        clip:EnableMouse(false);clip:SetClipsChildren(true)
        -- Group width 1 (empty) or 47 (occupied). Boundaries relative
        -- to holder are [0,0]/[0,46] for presence and the reverse for absence.
        if present then
            clip:SetPoint("TOPLEFT",holder,"TOPLEFT",0,0)
            clip:SetPoint("BOTTOMRIGHT",box,"TOPRIGHT",0,-46)
        else
            clip:SetPoint("TOPLEFT",box,"TOPRIGHT",0,0)
            clip:SetPoint("BOTTOMRIGHT",holder,"BOTTOMRIGHT",0,0)
        end
        return clip
    end
    local function layer(key,ids)
        local holder=CreateFrame("Frame",nil,choice)
        holder:Hide();holder:SetAllPoints(choice);holder:EnableMouse(false)
        local clip=gate(holder,holder,"fcc-"..key.."-judgement","player",ids,"HELPFUL|PLAYER",true)
        if key=="upkeep" then clip=gate(holder,clip,"fcc-existing-judgement","target",a.effectFilter,"HARMFUL|PLAYER",false) end
        local b=icon(clip,"conditional")
        b:SetAllPoints(holder);b.capacity=12;b.caption:SetWidth(45)
        b.bg:SetColorTexture(.03,.045,.055,1)
        sizeText(b.caption,11);sizeText(b.count,11)
        layers[key]={holder=holder,cell=b}
    end
    local function buildChoice()
        choice=CreateFrame("Frame",nil,root)
        choice:EnableMouse(false);choice:Hide()
        choice:SetFrameLevel((cells.main:GetFrameLevel() or 0)+24)
        choice:SetPoint("CENTER",cells.main,"CENTER");choice:SetSize(46,46)
        n.choiceRoot=choice
        pcall(layer,"damage",a.damageFilter)
        n.maintenanceBound=pcall(layer,"upkeep",a.upkeepFilter)
        return layers.damage~=nil or layers.upkeep~=nil
    end
    local nativeKey=a.nativeSlot or "top1"
    if a.mount then
        native=CreateFrame("Frame",nil,root);native:EnableMouse(false);native:Hide()
        anchors[nativeKey]=native
    end
    -- Same 46-unit crop as the conditional icon, opposite direction.
    -- Keep this separate from choice: it neither reads nor selects a spell.
    local function buildMissing()
        local holder=CreateFrame("Frame",nil,native)
        holder:Hide();holder:EnableMouse(false)
        holder:SetSize(46,46);holder:SetPoint("CENTER",native,"CENTER")
        local clip=gate(holder,holder,"fcc-missing-seal","player",a.sealFilter,"HELPFUL",false)
        local b=icon(clip,nativeKey)
        b:SetAllPoints(holder);b.caption:SetWidth(45)
        if b.gold then n.SizeGold(b.gold,46,true) end
        return {cell=b,holder=holder}
    end
    local function layoutMissing(size)
        local m=n.sealFallback or buildMissing()
        m.holder:SetScale(size/46)
        local font=math.max(9,math.min(14,math.floor(size*.30)))
        m.cell.capacity=math.floor((size-1)/font)*3
        sizeText(m.cell.caption,font*46/size)
        n.sealFallback=m
    end
    local function bind()
        if not native or n.LayoutLockedByCombat() or n.preview then return end
        local ok,res=pcall(a.mount,state,anchors)
        n.liveBound=ok and res==true
    end
    n.MountLive=bind
    function n.UnmountLive()
        if native then native:Hide() end
        if a.unmount and not n.LayoutLockedByCombat() then pcall(a.unmount,state) end
        n.liveBound=false
    end
    local function clear(b)
        if b.last then b.cd:Clear();b.last=nil end
        if b.gold then b.gold:Hide() end
        b.flag:Hide();b:Hide()
    end
    local function paint(b,v)
        if v and v.kind=="placeholder" then
            clear(b);b.icon:SetTexture(nil);b.caption:SetText(v.label)
            b.caption:Show();b.flag:Hide();b.count:Hide()
            S.Paint(b.caption,tints.placeholder);b:Show()
            return
        end
        if not v or not tints[v.kind] or type(v.id)~="number" or v.id<=0 then clear(b);return end
        local color=tints[v.kind]
        local action=v.kind=="action"
        if b.last~=v.id then
            local tex=n.ReadAPI.SpellAPI("GetSpellTexture",v.id)
            b.icon:SetTexture(tex or 134400)
            b.last=v.id
        end
        b.icon:SetDesaturated(v.kind=="cooldown" or v.kind=="missing" or v.kind=="wait")
        b.edge.Set(color)
        if b.gold then b.gold:SetShown(n.Watch.highlight(b.watchKey)) end
        b.flag:SetShown(action or v.kind=="opportunity")
        b.flag:SetSize(action and 6 or 3,action and 6 or 9)
        b.flag:SetColorTexture(color[1],color[2],color[3],1)
        local label=b.watchKey=="conditional" and v.kind~="action" and (v.kind=="wait" and "等待" or "下个") or v.label or ""
        b.caption:SetText(label)
        S.Paint(b.caption,color)
        b.caption:SetShown(n.db.cueLabels and label~="" and #label<=b.capacity)
        local seconds=v.seconds and v.seconds>0 and math.ceil(v.seconds)
        b.count:SetText(seconds and ((v.estimate and "~" or "")..tostring(seconds)) or v.rank and ("R"..v.rank) or v.count and tostring(v.count) or "")
        b.count:SetShown(seconds~=nil or v.count~=nil or v.rank~=nil)
        local show=v.kind=="cooldown" or v.kind=="native"
        local obj
        if v.kind=="next" and v.gcdID then obj=n.ReadAPI.SpellAPI("GetSpellCooldownDuration",v.gcdID,false)
        elseif show or (v.kind=="wait" and not v.castWait) then obj=n.ReadAPI.SpellAPI("GetSpellCooldownDuration",v.id,true) end
        if not (obj and b.cd.SetCooldownFromDurationObject and pcall(b.cd.SetCooldownFromDurationObject,b.cd,obj)) then
            b.cd:Clear()
            if v.kind=="next" then
                b.icon:SetDesaturated(true)
                b.edge.Set(tints.wait)
                b.count:Hide()
            end
        end
        b:Show()
    end
    local function showLayer(layer,slot)
        paint(layer.cell,slot)
        layer.holder:Show()
    end
    local function paintChoice(slot)
        n.choiceRequest="none"
        if not choice then return end
        if not slot then choice:Hide();return end
        if slot.id~=a.conditionalID then choice:Hide();return end
        local requested,failed=false,false
        for key,layer in pairs(layers) do
            if slot[key] and pcall(showLayer,layer,slot) then
                requested=true
            else
                layer.holder:Hide()
                if slot[key] then failed=true end
            end
        end
        n.choiceRequest=failed and (requested and "partial" or "failed") or (requested and "requested" or "none")
        choice:SetShown(requested)
    end
    function n.PaintLive(output,timing)
        local editing=n.preview
        local visible=editing or (n.db.cueEnabled and not n.liveFault)
        timing=timing or n.Visibility.context()
        local function allowed(key)
            return editing or visible and n.Visibility.open(n.db,key,timing)
        end
        local view=visible and (editing and (example or a.preview) or output) or nil
        paintChoice(n.nativeChoiceBound and allowed("main") and not editing and view and n.db.main
            and n.ReadAPI.Call(UnitAffectingCombat,"player")==true
            and n.ReadAPI.Call(UnitIsDeadOrGhost,"player")==false and view.conditional or nil)
        local aura=view and view[nativeKey]
        local overlay=false
        if native then
            overlay=n.liveBound and n.cue and n.cue.items[nativeKey] and allowed(nativeKey) and not editing and
                ((a.nativeSlot and n.db.seal and n.ReadAPI.Call(UnitIsDeadOrGhost,"player")==false
                    and (not aura or aura.kind~="missing")) or (not a.nativeSlot and aura and aura.kind=="native"))
            local m=n.sealFallback
            n.sealClip=false
            if m then
                local id=overlay and aura and aura.kind=="native" and aura.missingID
                if id and pcall(showLayer,m,{id=id,kind="missing",label="缺印"}) then
                    n.sealClip=true
                else
                    m.holder:Hide()
                end
            end
            native:SetShown(n.liveBound and overlay==true)
        end
        n.Watch.paint(view,visible,editing,timing)
        for k,b in pairs(cells) do
            local slot=view and view[k]
            if not allowed(k) or k==nativeKey and overlay or n.Watch.native[k] or not n.Watch.enabled(k,n.db,n.Watch.current) then clear(b)
            elseif n.cue and n.cue.items[k] then paint(b,slot)
            else clear(b) end
        end
    end
    local toolbar=S.Panel(UIParent,nil,"window")
    toolbar:SetSize(430,68);S.AnchorEditBar(toolbar);toolbar:SetFrameStrata("FULLSCREEN_DIALOG")
    toolbar:SetClampedToScreen(true);toolbar:Hide()
    toolbar.hint=S.Text(toolbar,"",412,"GameFontHighlightSmall","CENTER")
    toolbar.hint:SetPoint("BOTTOM",toolbar,"BOTTOM",0,9)
    n.editControls=toolbar
    function n.RefreshEditControls()
        if toolbar:IsShown() then
            local warning=n.cue and L.Warn(n.db,n.cue)
            local note=L.mergeNote(n.cue)
            toolbar.hint:SetText(n.editorHelp or (note and warning and not warning:find("重叠") and note) or warning or "")
        end
    end
    function n.ApplyUI()
        if n.LayoutLockedByCombat() then n.liveLayoutDue=true;return end
        local mask
        if a.layout then mask,example=a.layout(state,n.db) end
        local p=geometry(mask)
        if not p then n.liveLayoutDue=true;return end
        n.liveLayoutDue=nil;n.liveSuspended=nil;n.cue=p
        root:SetSize(n.db.mainSize,n.db.mainSize);root:SetScale(p.q)
        root:ClearAllPoints();root:SetPoint("CENTER",UIParent,"CENTER",p.x/p.q,p.y/p.q)
        for key,b in pairs(cells) do
            local slot=p.items[key]
            if slot then
                if b.gold then n.SizeGold(b.gold,slot.size) end
                b:SetSize(slot.size,slot.size);b:ClearAllPoints()
                if p.lanes[slot.lane] and p.lanes[slot.lane].free then
                    b:SetPoint("CENTER",UIParent,"CENTER",p.x/p.q+slot.x,p.y/p.q+slot.y)
                else b:SetPoint("CENTER",root,"CENTER",slot.x,slot.y) end
                local size=math.max(9,math.min(14,math.floor(slot.size*(key=="main" and .24 or .30))))
                b.capacity=math.floor((slot.size-1)/size)*3
                b.caption:SetWidth(slot.size-1)
                sizeText(b.caption,size);sizeText(b.count,size)
            end
        end
        if native and p.items[nativeKey] then
            local b=cells[nativeKey]
            native:SetSize(b:GetWidth(),b:GetHeight());native:ClearAllPoints()
            native:SetPoint("CENTER",b,"CENTER")
            bind()
            if a.sealFilter and n.liveBound and not pcall(layoutMissing,b:GetWidth()) then
                if n.sealFallback then n.sealFallback.holder:Hide() end
                n.sealFallback=nil
            end
        end
        n.Watch.place(p)
        if a.damageFilter and not choice then
            local ok,built=pcall(buildChoice)
            n.nativeChoiceBound=ok and built==true
        end
        if choice and n.nativeChoiceBound then choice:SetScale(n.db.mainSize/46) end
        root:EnableMouse(n.positioning==true)
        toolbar:SetScale(math.min(1,UIParent:GetWidth()/456))
        toolbar:SetShown(n.preview==true)
        n.Editor.Refresh();n.RefreshEditControls()
        n.PaintLive()
    end
    root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart",function()
        if not n.positioning or n.LayoutLockedByCombat() then return end
        n.dragging=true;root:StartMoving()
    end)
    local function stop()
        if not n.dragging then return end
        root:StopMovingOrSizing();n.dragging=nil
        if root.SetUserPlaced then root:SetUserPlaced(false) end
        if n.positioning and not n.LayoutLockedByCombat() then
            local x,y=root:GetCenter()
            if not x or not y then n.ApplyUI();return end
            local r=root:GetEffectiveScale()/UIParent:GetEffectiveScale()
            local cx,cy=UIParent:GetCenter()
            n.db.x=L.Limit((x*r-cx)/n.cue.k,-4000,4000)
            n.db.y=L.Limit((y*r-cy)/n.cue.k,-4000,4000)
            n.ApplyUI()
        end
    end
    root:SetScript("OnDragStop",stop)
    local snapshot
    function n.EditLive()
        if n.LayoutLockedByCombat() or n.preview then return end
        snapshot={}
        for k,v in pairs(n.db) do snapshot[k]=k=="modules" and L.Copy(v) or v end
        n.preview=true;n.positioning=true;n.db.locked=false
        if n.optionsWindow then n.optionsWindow:Hide() end
        n.ApplyUI()
    end
    function n.FinishLive(save)
        if not snapshot then return end
        if n.LayoutLockedByCombat() then save=false;n.liveSuspended=true end
        n.positioning=nil;stop()
        n.Editor.Close();toolbar:Hide();root:EnableMouse(false)
        if not save then n.db=snapshot end
        n.db.locked=true;n.preview=nil;snapshot=nil
        n.PaintLive();n.ApplyUI()
        if save then n.Profiles.Save() end
        n.RefreshOptions()
    end
    toolbar.done=S.Button(toolbar,"保存并锁定",146,function() n.FinishLive(true) end)
    toolbar.done:SetPoint("TOPLEFT",toolbar,"TOPLEFT",10,-9)
    toolbar.cancel=S.Button(toolbar,"取消",102,function() n.FinishLive(false) end)
    toolbar.cancel:SetPoint("LEFT",toolbar.done,"RIGHT",10,0)
    toolbar.reset=S.Button(toolbar,"恢复布局",140,function()
        if n.LayoutLockedByCombat() then return end
        local base=n.DefaultProfile()
        for _,key in ipairs({"x","y","jointScale","mainSize","cueSpacing","stingSize","burstSize","topSize","modules"}) do n.db[key]=base[key] end
        n.Watch.resetPlacement(n.db)
        n.ApplyUI()
    end)
    toolbar.reset:SetPoint("LEFT",toolbar.cancel,"RIGHT",10,0)
end
