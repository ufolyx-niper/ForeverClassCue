-- SPDX-License-Identifier: GPL-2.0-only
-- Separate edit session: no writes to character layout, rotation or prep while dragging.
local _,n=...
local T,S=n.TeamDebuffs,n.Skin
local panel,preview,warning,handles,controls,host,page
local names={auto="按职业与专精",physical="物理",spell="法术",mixed="混合",custom="自选",
    off="关闭",all="所有敌对目标",group="组队或团队",raid="仅团队"}
local function point(f,x,y)
    f:SetPoint("TOPLEFT",panel,"TOPLEFT",x,-y)
    return f
end
local function label(text,x,y,w,font)
    return point(S.Text(panel,text,w,font),x,y)
end
local function stop()
    if not T.dragging then return end
    T.dragging=false
    preview:StopMovingOrSizing();preview:SetUserPlaced(false)
end
local function render()
    if not T.edit then return end
    local v=T.edit
    for _,c in pairs(controls) do c.Update() end
    local keys=T.list(v,true)
    local g=T.geometry(v,#keys,keys[1]=="major")
    if not g then preview:Hide();return end
    T.anchor(preview,g)
    for i,cell in ipairs(handles) do
        local key=keys[i]
        cell.frame:SetShown(key~=nil)
        if key then
            cell.frame:ClearAllPoints();cell.frame:SetSize(v.size,v.size)
            cell.frame:SetPoint("TOPLEFT",preview,"TOPLEFT",(i-1)*(v.size+v.gap),0)
            local icon=n.ReadAPI.Call(C_Spell and C_Spell.GetSpellTexture,T.icons[key])
            cell.art:SetTexture(icon or 134400)
            g.formatNumber(cell.time,g,false)
            g.formatNumber(cell.count,g,true)
            cell.time:SetText(key=="magic" and "4m" or key=="major" and "24" or key=="curse" and "48" or "32")
            cell.count:SetText(key=="major" and "3" or "")
        end
    end
    preview:SetShown(#keys>0)
    warning:SetText(g.conflict and "位置可能重叠或超出边界，请拖动示例。" or
        g.small and "当前窗口过小，请放大窗口或图标。" or
        g.adjusted and "为保留层数与计时，已临时放大本栏。" or
        (#keys==0 and "请至少选择一组。" or "示例 · 拖动图标可移动整排，关闭时预览混合布局。"))
end
function T.finish(commit)
    if not T.edit then return end
    stop()
    local v=T.edit
    T.edit=nil
    if preview then preview:Hide() end
    if panel then panel:Hide() end
    S.CloseDropdowns()
    if T.home and n.optionsWindow then
        n.optionsWindow:ClearAllPoints()
        n.optionsWindow:SetPoint(unpack(T.home))
        T.home=nil
    end
    if commit and not n.LayoutLockedByCombat() and not n.preview and T.editKey==T.key
        and T.profile==n.Profiles.current then T.save(v) end
    T.refresh()
    if page then page.layout() end
    if T.launch then T.launch:SetText("调整") end
end
local function build()
    panel=S.Panel(host,nil,"card")
    panel:SetSize(410,504);panel:SetPoint("TOPLEFT",host,"TOPLEFT",12,0)
    panel:SetScript("OnHide",function() T.finish(false) end)
    T.panel=panel
    preview=CreateFrame("Frame",nil,UIParent);T.preview=preview
    preview:SetMovable(true);preview:EnableMouse(true);preview:RegisterForDrag("LeftButton")
    preview:SetFrameStrata("DIALOG")
    preview:SetScript("OnDragStart",function()
        if T.edit and not n.LayoutLockedByCombat() then T.dragging=true;preview:StartMoving() end
    end)
    preview:SetScript("OnDragStop",function()
        if not T.dragging then return end
        stop()
        if not T.edit or n.LayoutLockedByCombat() then return end
        local x,y=preview:GetCenter()
        local cx,cy=UIParent:GetCenter()
        local keys=T.list(T.edit,true)
        local g=T.geometry(T.edit,#keys,keys[1]=="major")
        if g and x and y and cx and cy then
            T.edit.x=(x*g.q-cx)/g.k-g.w*g.q/g.k/2
            T.edit.y=(cy-y*g.q)/g.k-g.h*g.q/g.k/2
            render()
        end
    end)
    handles={}
    for i=1,4 do
        local f=CreateFrame("Frame",nil,preview);f:EnableMouse(false)
        local art=f:CreateTexture(nil,"ARTWORK");art:SetAllPoints(f);art:SetTexCoord(.08,.92,.08,.92)
        local time=f:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");time:SetPoint("BOTTOM",0,1)
        local count=f:CreateFontString(nil,"OVERLAY","GameFontNormalSmall");count:SetPoint("TOPRIGHT",-2,-1)
        handles[i]={frame=f,art=art,time=time,count=count}
    end
    controls={};T.controls=controls
    label("目标团队减益（试验）",16,14,370,"GameFontNormalLarge")
    label("只显示当前目标的实际光环，来源不限。空位不表示缺失。",16,44,378)
    local function field(key)
        return function()return (T.edit or {})[key] end,function(value)
            if T.edit and not n.LayoutLockedByCombat() then
                if key=="mode" then T.edit.modeEdited=true end
                T.edit[key]=value;render()
            end
        end
    end
    local function pick(key,title,values,y)
        local get,set=field(key)
        label(title,16,y+5,125,"GameFontNormal")
        controls[key]=point(S.Dropdown(panel,{w=236,get=get,set=set,values=function()return values end,
            show=function(value)return names[value] or "" end}),152,y)
    end
    pick("mode","观察类型",{"auto","physical","spell","mixed","custom","off"},72)
    pick("scope","显示范围",{"group","raid","all"},103)
    local function toggle(key,title,x,y,w)
        local get,set=field(key)
        controls[key]=point(S.Toggle(panel,title,get,set,w,26),x,y)
    end
    label("自选项目",16,141,110,"GameFontNormal")
    toggle("major","主减甲",16,159,114);toggle("minor","次减甲",140,159,114);toggle("magic","元素诅咒",264,159,124)
    toggle("split","分开显示精灵之火与鲁莽诅咒",16,189,370)
    toggle("trial","测试同格接替（合并时生效）",16,218,370)
    label("未开启接替测试时，合并栏只观察精灵之火。",16,247,380)
    local function slider(key,title,lo,hi,step,y)
        local get,set=field(key)
        label(title,16,y+2,120,"GameFontNormal")
        controls[key]=point(S.Slider(panel,{w=182,lo=lo,hi=hi,step=step,get=get,set=set,
            fmt=key=="scale" and "%d%%" or "%d"}),146,y)
    end
    slider("size","图标大小",24,54,1,276)
    slider("gap","图标间距",0,16,1,306)
    slider("scale","整排缩放",75,150,5,336)
    label("观察偏好按角色主系保存。位置跟随本机方案，不随分享码传递。",16,370,378)
    warning=label("",16,403,378,"GameFontNormal")
    T.defaults=point(S.Button(panel,"恢复默认",104,function()T.edit=T.settings(true);render()end),16,451)
    T.cancel=point(S.Button(panel,"取消",100,function()T.finish(false)end),166,451)
    T.confirm=point(S.Button(panel,"保存",108,function()T.finish(true)end),282,451)
end
function T.open()
    if not T.key or n.preview or n.LayoutLockedByCombat() or T.edit then return end
    if not host or not n.optionsWindow or not n.optionsWindow:IsShown() then
        if not n.OpenOptions or not n.OpenOptions() then return end
    end
    if n.optionsView then
        local index=n.prepOnly and not n.ManaDisplay.supports(n.active) and 1 or 2
        if n.optionsView.page()~=index then n.optionsView.showPage(index) end
    end
    if not host then return end
    T.edit=T.settings();T.profile=n.Profiles.current;T.editKey=T.key
    if not panel then build() end
    page.layout();T.launch:SetText("收起")
    local w=n.optionsWindow
    if w and w.GetPoint and w:GetPoint(1) then
        local point,relative,anchor,x,y=w:GetPoint(1)
        T.home={point,relative or UIParent,anchor or point,x or 0,y or 0}
        w:ClearAllPoints();w:SetPoint("LEFT",UIParent,"LEFT",12,0)
    end
    T.root:Hide();T.visible=false
    local scroll=page.scroll or page.frame
    if page.teamHeading then scroll:SetVerticalScroll(math.max(0,-page.teamHeading.y-5))
    elseif T.card.y then scroll:SetVerticalScroll(math.max(0,T.card.y-30)) end
    scroll.UpdateBar()
    panel:Show();render()
end
function T.entry(pg)
    local c=pg.section("目标团队减益（试验）")
    local line=c.row(42)
    T.card=c;page=pg
    if pg.items then pg.teamHeading=pg.items[#pg.items-1] end
    host=c.row(510,function()return T.edit~=nil end)
    T.launch=S.Button(line,"调整",134,function()
        if T.edit then T.finish(false);return end
        if not pcall(T.open) then
            T.finish(false)
            print("Forever Class Cue 目标团队减益设置暂不可用。")
        end
    end)
    T.launch:SetPoint("LEFT",12,0)
    S.Text(line,"主减甲、次减甲和元素诅咒",366):SetPoint("LEFT",158,0)
end
