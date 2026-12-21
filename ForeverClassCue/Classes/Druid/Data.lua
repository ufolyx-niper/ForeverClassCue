-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("DRUID","Data",function(_,ns)
local D={}
ns.Druid=D
D.defaults={role="auto",reserveInnervate=true,showInnervate=false}
D.combo={power=3,max=5,signal="ENERGY",
    builders={Shred=true,Rake=true,Claw=true},finishers={Rip=true,FerociousBite=true}}
D.slots={"form","power","combo","main","maintain","conditional","innervate"}
D.forms={[0]="human",[1]="cat",[3]="travel",[4]="aquatic",[5]="bear",[8]="dire",[31]="moonkin"}
D.power={human=0,moonkin=0,cat=3,bear=1,dire=1}

-- Forever 16001. Ordered spellbook ranks, never triggered hits or talent wrappers.
D.ranks={
    AbolishPoison={2893},
    AquaticForm={1066},
    Barkskin={22812},
    Bash={5211,6798,8983},
    BearForm={5487},
    CatForm={768},
    ChallengingRoar={5209},
    ChargeBear={16979},
    ChargeCat={414924},
    Claw={1082,3029,5201,9849,9850},
    Cower={8998,9000,9892},
    CurePoison={8946},
    Dash={1850,9821},
    DemoralizingRoar={99,1735,9490,9747,9898},
    DireBearForm={9634},
    Enrage={5229},
    EntanglingRoots={339,1062,5195,5196,9852,9853},
    FaerieFire={770,778,9749,9907},
    FerociousBite={1328618,22568,22827,22828,22829,31018},
    FrenziedRegeneration={22842},
    GiftOfTheWild={21849,21850},
    Growl={6795},
    HealingTouch={5185,5186,5187,5188,5189,6778,8903,9758,9888,9889,25297},
    Hibernate={2637,18657,18658},
    Hurricane={16914,17401,17402},
    Innervate={29166},
    InsectSwarm={5570,24974,24975,24976,24977},
    Lacerate={1328617,1328616,414644,1235826,1235827},
    MarkOfTheWild={1126,5232,6756,5234,8907,9884,9885},
    Maul={6807,6808,6809,8972,9745,9880,9881},
    Moonfire={8921,8924,8925,8926,8927,8928,8929,9833,9834,9835},
    MoonkinForm={24858},
    NaturesGrasp={16689,16810,16811,16812,16813,17329},
    NaturesSwiftness={17116},
    OmenOfClarity={16864},
    Pounce={9005,9823,9827},
    PrimalBite={407995,1238069,1238070},
    Prowl={5215,6783,9913},
    Rake={1822,1823,1824,9904},
    Ravage={6785,6787,9866,9867},
    Rebirth={20484,20739,20742,20747,20748},
    Regrowth={8936,8938,8939,8940,8941,9750,9856,9857,9858},
    Rejuvenation={774,1058,1430,2090,2091,3627,8910,9839,9840,9841,25299},
    RemoveCurse={2782},
    Revive={437138,1237948,1237949,1237950,1237951},
    Rip={1079,9492,9493,9752,9894,9896},
    ShiftingPower={1322605},
    Shred={5221,6800,8992,9829,9830},
    SootheAnimal={2908,8955,9901},
    Starfire={2912,8949,8950,8951,9875,9876,25298},
    Swiftmend={18562},
    Swipe={779,780,769,9754,9908},
    Thorns={467,782,1075,8914,9756,9910},
    Tranquility={740,8918,9862,9863},
    TravelForm={783},
    WildGrowth={408120,1238214,1238215},
    Wrath={5176,5177,5178,5179,5180,6780,8905,9912},
}
local rows={}
D.byID={}
for key,ranks in pairs(D.ranks) do
    for _,id in ipairs(ranks) do
        assert(not D.byID[id],key)
        D.byID[id]=key
    end
    -- Category 2182: invalidate both prior readings, do not infer a duration.
    local members={key}
    if key=="ChargeBear" then members[2]="ChargeCat" end
    if key=="ChargeCat" then members[2]="ChargeBear" end
    rows[#rows+1]={key,false,members,evidence=members[2] and "16001:2182" or "16001:rank"}
end
D.timers=ns.SharedCooldown(D.ranks,rows)
function D.natural(v)
    return ns.ReadAPI.Num(v) and v>=0 and v%1==0
end
end)
