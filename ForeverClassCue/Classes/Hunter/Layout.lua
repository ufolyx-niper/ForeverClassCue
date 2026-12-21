-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("HUNTER","Layout",function(...)
local _,ns=...

-- Only display keys are registered here. Spell priority stays in Rotation.
local schema={
    className="猎人",sides={"sting","mark"},
    rows={
        {label="状态与资源",keys={"track","mana","air"}},
        {label="爆发提醒",keys={"berserking","rapid","wrath","trueshot"}},
        {label="雄鹰计时条",keys={},bar=true,frame="hawkRoot",width="hawkWidth",height="hawkHeight"}
    },
    extras={
        {label="准备栏",frame="prepPreview",x="prepX",y="prepY",size="prepSize",auto=true},
        {label="自动射击条",frame="swingRoot",x="swingX",y="swingY",width="swingWidth",height="swingHeight"}
    },
    names={track="追踪",mana="补蓝",air="风之优雅",berserking="狂暴",rapid="急速射击",
        wrath="狂野怒火",trueshot="强击光环",sting="毒蛇钉刺",mark="猎人印记"},
    sideTexture=function(key) if key=="mark" then return ns.SpellIcon(key) end end,
}
ns.layoutSchema=schema
function ns.HunterLayout(p,d,w,h,slots,hasAura)
    local sizes={}
    if d.trackingReminder then sizes.track=d.trackingSize end
    if d.manaPotion or d.manaRune then sizes.mana=d.manaSize end
    if d.airCombat then sizes.air=d.airSize end
    if d.stingEnabled and not ns.stingConflict then sizes.sting=d.stingSize end
    if hasAura then sizes.trueshot=ns.Layout.burstSize end
    for _,k in ipairs(slots) do sizes[k]=k=="mark" and d.stingSize or ns.Layout.burstSize end
    local font=d.hawkFont
    local each=d.hawkHeight+(ns.BarTextInside(d.hawkHeight,font) and 0 or font+3)
    ns.Layout.Plan(schema,d.modules or ns.Layout.New(schema),sizes,p,d,w,h,
        d.hawkBars and d.hawkWidth or 0,d.hawkBars and 2*each+2 or 0)
    return p
end

function ns.IconSide(key,base)
    local p=ns.cue
    local cell=p and p.items and p.items[key]
    return cell and cell.size or base
end

-- No native aura holder is reparented. A detached frame keeps its screen
-- anchor while the ordinary, attached preview frames follow the movable HUD.
function ns.JointPoint(frame,p,lane,dx,dy,follow)
    local row=p.lanes[lane]
    if follow and ns.positioning and ns.hud and not (row and row.free) then
        frame:SetPoint("CENTER",ns.hud,"CENTER",dx,dy)
    else
        frame:SetPoint("CENTER",UIParent,"CENTER",p.x/p.q+dx,p.y/p.q+dy)
    end
end

end)
