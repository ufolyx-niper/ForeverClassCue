-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...
ns.RegisterModule("MAGE","Data",function()
    local M={}
    ns.Mage=M
    M.groups={11582,11594,11601}
    M.ranks={
        ArcaneExplosion={1449,8437,8438,8439,10201,10202},
        Flamestrike={2120,2121,8422,8423,10215,10216},
        Blizzard={10,6141,8427,10185,10186,10187},
        BlastWave={11113,13018,13019,13020,13021},
        Cone={120,8492,10159,10160,10161},
        Evocation={12051},
        ArcaneBlast={400574,1239696,1239697,1239699,1239700},
        ArcaneWrath={1326079,1326080,1326081,1326082},
        ArcaneMissiles={5143,5144,5145,8416,8417,10211,10212,25345},
        Fireball={133,143,145,3140,8400,8401,8402,10148,10149,10150,10151,25306},
        FireBlast={2136,2137,2138,8412,8413,10197,10199},
        Scorch={2948,8444,8445,8446,10205,10206,10207},
        Pyroblast={11366,12505,12522,12523,12524,12525,12526,18809},
        Frostbolt={116,205,837,7322,8406,8407,8408,10179,10180,10181,25304},
        IceLance={1312002,400640,1240044,1240045,1240046,1240047},
        FrostfireBolt={401502,1237312,1237313},
    }
    M.labels={ArcaneBlast="奥冲",ArcaneWrath="奥怒",ArcaneMissiles="飞弹",Fireball="火球",
        FireBlast="火冲",Scorch="灼烧",Pyroblast="炎爆",Frostbolt="冰箭",IceLance="冰枪",FrostfireBolt="霜火"}
    M.ignore={[7268]=true,[7269]=true,[7270]=true,[8419]=true,[8418]=true,[10273]=true,[10274]=true,[25346]=true}
    for _,id in ipairs({1279976,1279977,1279978,1279979,1279980,1279949,
        1279983,1279985,1279987,1279988,1279989,1279990}) do M.ignore[id]=true end
    M.gems=ns.SupplyData.gems
    M.recovery=ns.SupplyData.effects
    M.fill={Frostbolt=true,Fireball=true,Scorch=true,FrostfireBolt=true}
    -- Only normal hard casts can open a next-spell window. A channeled
    -- spell and a proc are never assumed to survive the current action.
    M.flow={dynamic={ArcaneBlast=true},cast={ArcaneWrath=true,ArcaneBlast=true,Pyroblast=true},preview={ArcaneWrath=true,ArcaneBlast=true},
        repeatable={ArcaneBlast=true},locked={IceLance=true,FireBlast=true},manual={[5019]=true}}
    for k in pairs(M.fill) do
        M.flow.cast[k],M.flow.preview[k],M.flow.repeatable[k]=true,true,true
    end
    M.aura={fingers=400670,heat=400625,barrage=400589,charge=400573,clear=12536,presence=12043}
    local native,instant={},{"FireBlast","IceLance"}
    local immediate={ArcaneExplosion=true,Cone=true,BlastWave=true}
    M.events,M.byID={},{}
    for key,ids in pairs(M.ranks) do
        M.events[key]=ids
        if key~="FireBlast" and key~="IceLance" and not immediate[key] then native[#native+1]=key end
    end
    -- Common manual actions have receipts but never enter the book of suggestions.
    M.events.Conjure={759,3552,10053,10054}
    -- Existing class receipts. Additional potion tiers are shared item
    -- effects, not new Mage spell ranks.
    M.events.Replenish={5405,10052,10057,10058,16666,17531,27869}
    M.events.Nova={122,865,6131,10230}
    M.events.Blink={1953}
    M.events.Sheep={118,12824,12825,12826}
    M.events.Presence={12043}
    M.events.Combustion={11129}
    M.events.Power={12042}
    M.events.Counter={2139}
    M.events.Snap={12472}
    for key,list in pairs(M.events) do for _,id in ipairs(list) do M.byID[id]=key end end
    M.global=ns.GlobalCooldown(M.events,{
        {keys=native,seconds=1.5,anchor="native",evidence="Forever 784897e category 133, cast or channel"},
        {keys={"ArcaneExplosion","Cone","BlastWave"},seconds=1.5,anchor="success",evidence="Forever 784897e instant"},
        {keys={"Conjure"},seconds=1.5,anchor="native",evidence="Forever 784897e creation"},
        {keys={"Replenish"},seconds=0,anchor="none",evidence="Item receipts only, not an ability"},
        {keys=instant,seconds=1.5,anchor="success",evidence="Forever 784897e category 133, instant"},
        {keys={"Nova","Blink","Sheep"},seconds=1.5,anchor="native",evidence="Forever 784897e category 133"},
        {keys={"Presence","Combustion","Counter","Power","Snap"},seconds=0,anchor="none",evidence="Forever 784897e no GCD"},
    })
    M.timers=ns.SharedCooldown(M.events,{
        {"FireBlast",8,instant,modifier={FireBlast="improvedFireBlast"},evidence="Forever 19; 11078 self only"},
        {"IceLance",8,instant,evidence="Forever category 19, base only"},
        {"BlastWave",45,{"BlastWave"},evidence="Forever 784897e base"},
        {"Cone",10,{"Cone"},evidence="Forever 784897e base"},
        {"Evocation",480,{"Evocation"},evidence="Forever 784897e base"},
        {"ArcaneWrath",6,{"ArcaneWrath"},evidence="Forever category 2601"},
        {"Presence",180,{"Presence","Combustion"},evidence="Forever category 1151"},
        {"Combustion",180,{"Combustion","Presence"},evidence="Forever category 1151"},
    })
end)
