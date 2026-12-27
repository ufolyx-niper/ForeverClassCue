-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...
ns.RegisterModule("MAGE","Capabilities",function()
    local M=ns.Mage
    M.monitors={
        {key="top1",label="寒冰指",effect="fingers",spell="IceLance",summary="寒冰指触发时高亮冰枪，不改变主位"},
        {key="top2",label="升温",effect="heat",spell="Pyroblast",summary="显示升温层数，三层高亮炎爆"},
        {key="top3",label="飞弹连射",effect="barrage",spell="ArcaneMissiles",summary="连射触发时高亮飞弹，引导时收起"},
        {key="left",label="奥冲层数",effect="charge",spell="ArcaneBlast",summary="奥冲层数与剩余时间，浅蓝为估时。跟随首页的目标条件时无目标也保留"},
    }
    local names={}
    for _,m in ipairs(M.monitors) do
        local charge=m.effect=="charge"
        if m.effect=="barrage" or m.effect=="fingers" then m.filter={[M.aura[m.effect]]=true} end
        m.group=charge and 3 or 1
        m.preset=charge and "resource" or "proc"
        m.aura=M.aura[m.effect]
        m.short=M.labels[m.spell]
        if m.effect=="heat" then m.threshold=3 end
        m.defaultGlow=not charge
        m.emphasis=m.effect=="heat" and "三层时" or "显示时"
        names[m.key]=m.label
    end
    local all={}
    for i,row in ipairs(M.monitors) do all[i]=row end
    for _,row in ipairs({
        {key="right",group=4,label="法力补给",preset="resource",timing="always",summary="战斗看物品，副本脱战看制备"},
        {key="bottom1",group=2,label="唤醒",preset="ready",summary="低蓝且站定时自行判断能否引导"},
    }) do
        row.emphasis="显示时"
        row.append=true
        names[row.key]=row.label
        all[#all+1]=row
    end
    ns.Watch.register("MAGE",all,function(cfg)
        -- Retain persisted wire keys. Use the centre resource slot for
        -- supply and move Heat to the side only in the default layout.
        local a,b=cfg.right,cfg.top2
        a.group,b.group=b.group,a.group
        a.rank,b.rank=b.rank,a.rank
    end)
    M.capabilities={castPlan=true,procs=M.monitors,positionHints=true,supplyBands=true,names=names,stackSlots={top1=true,top2=true,left=true},requireID=true,formRefresh=true,requireUnshifted=true,cycle=true,spellFacts=ns.SpellFacts}
end)
