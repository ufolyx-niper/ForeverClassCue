-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("HUNTER","Capabilities",function(_,n)
-- Entries describe uses, not spells. A source can be reused by multiple uses.
-- Stable wire order is independent of where a player drops an icon.
local function targetEffect(family,filter)
    return {unit="target",family=family,filter=filter,limit=40}
end
local function burst(key,label)
    return {key=key,label=label,group=2,option=assert(n.burstOption[key]),
        preset="ready",summary="冷却结束才提醒",emphasis="就绪时"}
end
local function aspect(state,mode,states)
    if mode=="current" then return state=="hawk" or state=="wrong" end
    return states[state]
end
-- Optional preference, not an icon. Keep all historical FCC4 slots unchanged.
n.Visibility.register("HUNTER","mainHand",{preset="rhythm",options={"off","on"},legacy="off"})
function n.MainHandEnabled(d)
    return d.display~=nil and n.Visibility.mode(d,"mainHandLook")=="on"
end
function n.AttackRows(d)
    local melee=n.MainHandEnabled(d)
    local font=n.FitFont(d.swingFont)
    return n.AttackTimer.dimensions(d.swingHeight,font,n.BarTextInside(d.swingHeight,font),melee and d.swingBar)
end
n.Visibility.register("HUNTER","main",{preset="action",summary="显示下一招"})
n.Watch.register("HUNTER",{
    {key="sting",label="毒蛇钉刺",group=3,option="stingEnabled",glow="stingGlow",
        source=targetEffect("sting","HARMFUL|PLAYER"),window="target",
        preset="maintain",summary="毒蛇还在时显示转圈",emphasis="需要补时"},
    {key="mark",label="猎人印记",group=4,option="markReminder",glow="markGlow",
        source=targetEffect("mark","HARMFUL"),window="engagement",
        preset="maintain",summary="缺少或快结束时提醒",emphasis="缺少且可补时"},
    {key="track",label="强化追踪",group=1,option="trackingReminder",window="target",
        preset="alert",summary="追踪不符时提醒",emphasis="追踪不符时"},
    {key="mana",label="大蓝与符文",group=1,fixed="团本首领战",
        preset="resource",summary="需要补蓝时提醒",emphasis="需要补蓝时"},
    {key="air",label="风之优雅",group=1,option="airCombat",glow="airGlow",fixed="团本战斗",
        preset="alert",summary="缺少风之优雅时提醒",emphasis="缺少时"},
    burst("berserking","狂暴"),burst("rapid","急速射击"),burst("wrath","狂野怒火"),
    {key="trueshot",label="强击光环",group=2,option="trueshotReminder",glow="trueshotGlow",
        window="aura",timing="always",preset="alert",summary="缺少才提醒，休息区脱战时隐藏",emphasis="缺少时"},
    {key="aspect",label="雄鹰守护",group=1,preset="alert",summary="没开或开错才提醒",emphasis="提醒时",
        options={"alert","current"},legacy="alert",accept=aspect},
},function(cfg,known)
    if known then
        cfg.track.group=cfg.mark.group
        cfg.track.rank=28
        cfg.aspect.rank=1
    end
end)
end)
