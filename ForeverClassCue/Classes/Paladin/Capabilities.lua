-- SPDX-License-Identifier: GPL-2.0-only
local _,n=...
n.RegisterModule("PALADIN","Capabilities",function()
    local P=n.Paladin
    -- Wire order stays fixed. A slot can serve different abilities by duty.
    -- Native target auras belong to the player. They never authorize a cast.
    local target={unit="target",filter="HARMFUL|PLAYER",ids=P.judgements}
    local list={
        {key="top1",label="当前圣印",group=1,option="seal",preset="maintain",
            summary="查看圣印和剩余时间，缺印时提醒"},
        {key="top2",label="法力",group=1,option="mana",preset="resource",summary="查看法力百分比"},
        {key="top3",label="回响",group=1,option="echo",preset="resource",summary="查看回响层数"},
        {key="left",label="目标审判",group=3,option="effect",preset="maintain",source=target,
            window="target",summary="查看目标身上的审判或守望"},
        {key="judge",label="普通审判",group=4,preset="action",summary="基础或惩戒可穿插时提示，灰色只看冷却"},
        {key="bottom1",label="治疗计时",group=2,preset="rhythm",summary="查看备用治疗技能冷却"},
        {key="bottom2",label="保留审判 / 守望",group=2,preset="rhythm",summary="查看预留审判或守望冷却"},
        {key="bottom3",label="防护 / 驱散",group=2,preset="rhythm",summary="查看防护或驱散技能冷却"},
        {key="bottom4",label="独立技能",group=2,preset="rhythm",summary="查看独立技能冷却"},
    }
    local names={}
    for _,item in ipairs(list) do
        item.emphasis=item.key=="judge" and "可按时" or "显示时"
        names[item.key]=item.label
    end
    n.Watch.register("PALADIN",list)
    P.capabilities={
        cadence={HolyStrike=true},
        names=names, parallel={key="judge",ids={[20271]=true},recheck={[20271]="HolyStrike"}}, target=target, sealSlot="top1", mainHand=true,
        -- Aura bar updates do not swap this class's actions or resource.
        formRefresh=true, rangeFeedback=true, externalHealing={[439]=true},
        cycle=true, spellFacts=n.SpellFacts, rangeNames={[20271]=true},
    }
end)
