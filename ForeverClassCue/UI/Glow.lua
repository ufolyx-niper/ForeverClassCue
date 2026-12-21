-- SPDX-License-Identifier: MIT
-- One client proc loop per owner. Only its private parent clips the animation.
local _,n=...
local borders={}
n.glows={}
local function animate(frame)
    local loop=frame.ProcLoop
    if not loop.IsPlaying or not loop:IsPlaying() then loop:Play() end
end
local function stop(frame)
    frame.ProcLoop:Stop()
end
local function fallback(b)
    if b.proc then b.proc:Hide() end
    b.static:Show()
end
local function update(b,size,inside)
    local g=b.proc
    if not g then return end
    if b.side~=size then
        g:SetSize(size*1.4,size*1.4)
        b.side=size
    end
    if b.inside~=inside then
        b:SetClipsChildren(inside)
        b.inside=inside
    end
    if n.db and n.Visibility.mode(n.db,"motion")=="still" then fallback(b)
    else b.static:Hide();g:SetShown(not b.managed or b.lit) end
end
function n.SizeGold(b,size,inside)
    if not b or b.failed then return end
    if not pcall(update,b,size,inside~=false) then
        b.failed=true;n.glowUnavailable=true
        fallback(b)
    end
end
function n.RefreshGold()
    for _,b in ipairs(borders) do n.SizeGold(b,b.side,b.inside) end
end
function n.GoldBorder(owner,size,hidden)
    local b=CreateFrame("Frame",nil,owner)
    if hidden then b:Hide() end
    b.failed=false;b.proc=false;b.inside=false;b.side=0;b.managed=hidden==true;b.lit=false
    b:SetAllPoints(owner);b:EnableMouse(false)
    b:SetFrameLevel(owner:GetFrameLevel()+6)
    b.static=CreateFrame("Frame",nil,b)
    b.static:SetAllPoints(b);b.static:EnableMouse(false)
    n.Skin.Edge(b.static,{1,.78,.16})
    local ok=pcall(function()
        local g=CreateFrame("Frame",nil,b,"ActionButtonSpellAlertTemplate")
        b.proc=g;g:Hide();g:EnableMouse(false)
        assert(g.ProcLoop and g.ProcStartAnim and g.ProcStartFlipbook and g.ProcAltGlow)
        g.ProcStartFlipbook:Hide();g.ProcAltGlow:Hide()
        g.ProcStartAnim:Stop();g.ProcLoop:Stop()
        g:SetPoint("CENTER",b,"CENTER")
        g:SetScript("OnShow",function(frame)
            if not pcall(animate,frame) then b.failed=true;fallback(b) end
        end)
        g:SetScript("OnHide",function(frame)pcall(stop,frame)end)
        n.SizeGold(b,size or 28,true)
    end)
    if not ok then
        b.failed=true;n.glowUnavailable=true
        if b.proc then pcall(b.proc.Hide,b.proc) end
        b.static:Show()
    end
    borders[#borders+1]=b
    return b
end

function n.CreateGlow(owner,size)
    if n.glows[owner] then return n.glows[owner].frame end
    local b=n.GoldBorder(owner,size,true)
    n.glows[owner]={inner=b,frame=b.proc,enabled=false}
    return b.proc
end
function n.SetGlow(owner,enabled,size,key)
    local state=n.glows[owner]
    if not state then n.CreateGlow(owner,size);state=n.glows[owner] end
    local b=state.inner
    local clip=key and n.Layout.inBurst(key) or false
    if b.side~=size or b.inside~=clip then n.SizeGold(b,size,clip) end
    state.innerShown=clip and enabled==true
    if state.enabled~=(enabled==true) then
        state.enabled=enabled==true
        b.lit=state.enabled
        n.SizeGold(b,size,clip)
        b:SetShown(state.enabled)
    end
    return not b.failed
end
