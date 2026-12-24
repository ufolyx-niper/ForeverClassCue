-- SPDX-License-Identifier: GPL-2.0-only
-- FCC snapshot of public item facts. No dependency on another installed addon.
local _,n=...
local C={}
n.Consumables=C
-- RaidPack 0.6.2 begin
C.source={
    category={
        buff={12820,246948,13452,250341,250333,250329,250351,250350,250348,250337,9206,13445,13454,250343,21546,9264,6373,17708,10305,10306,10307,10308,10309,10310,250335,9187,250328,250338,250340,247755,9088},
        class={9421,274387,274388,17030,21177,17033,17028,17029,17034,17035,17036,17037,17038,17021,17026,17020,17031,17032,5140,6265,8952,8928,20844,8927,8985,11285,11284,18042,15997,12654},
        combat={13444,13446,250943,250937,13455,12662,20520,7676,13442,250949,250953,250951},
        eng={10646,18641,16040,260814},
        flask={13510,13511,13512,13513,274273,274274,274275,274276},
        food={12217,250072,250069,250070,250071,20452,13932,13934,250068,250081,250075,250066,250067,13933,13935,249870,249876,13928,21151,18284},
        quest={12460,12451,12450,12458,12459,12455,12457,11562,11563,11564,11565,11566,11567,8410,8411,8412,8423,8424},
        situ={13457,13456,13458,13459,13461,9172,3823,5634,250955,9224,250954},
        weapon={20747,20750,3824,3829,12404,12643,18262,277500,277501,277502}
    },
    classes={
        DRUID={
            kits={
                bear={{"sta",250329,"titans","health",13455},{},{}},
                caster={{"spell","arcane","power","mana","wizardoil","mageblood"},{},{}},
                cat={{"str","mongoose","mana","health",7676,12451,12460},{},{}},
                heal={{"heal","mageblood","wisdom","mana",250333,"manaoil"},{},{}}
            },
            roles={"cat","bear","heal","caster"},
            tree={"caster",false,"heal"}
        },
        HUNTER={
            kits={
                hunter={{"agi","mongoose","wisdom","mana","mageblood",12460},{"manaoil"},{12451}}
            },
            roles={"hunter"},
            tree={"hunter","hunter","hunter"}
        },
        MAGE={
            kits={
                caster={{"spell","arcane","power","mana","wizardoil","mageblood"},{6373},{}}
            },
            roles={"caster"},
            tree={"caster","caster","caster"}
        },
        PALADIN={
            kits={
                heal={{"heal","mageblood","wisdom","mana",250333,"manaoil"},{},{}},
                melee={{"spell","mongoose","mana","health","power","arcane",21546,3824,250937},{},{}},
                tank={{"sta",250329,"titans","health","mana",13455,"wizardoil"},{},{}}
            },
            roles={"heal","tank","melee"},
            tree={"heal","tank","melee"}
        },
        PRIEST={
            kits={
                caster={{"spell","arcane","power","mana","wizardoil","mageblood",9264},{},{}},
                heal={{"heal","mageblood","wisdom","mana",250333,"manaoil"},{},{}}
            },
            roles={"heal","caster"},
            tree={"heal","heal","caster"}
        },
        ROGUE={
            kits={
                melee={{"agi","mongoose","health",7676,12460,12451,250943},{},{}}
            },
            roles={"melee"},
            tree={"melee","melee","melee"}
        },
        SHAMAN={
            kits={
                caster={{"spell","arcane","power","mana","wizardoil","mageblood",250343},{},{}},
                enhance={{"int","mongoose","mana","health","power","arcane","mageblood",12451},{},{}},
                heal={{"heal","mageblood","wisdom","mana",250333,"manaoil"},{},{}},
                shamanTank={{"sta",250329,"titans","health","mana",13455},{},{}}
            },
            roles={"heal","enhance","shamanTank","caster"},
            tree={"caster",false,"heal"}
        },
        WARLOCK={
            kits={
                caster={{"spell","arcane","power","mana","health","wizardoil",9264},{},{6373}}
            },
            roles={"caster"},
            tree={"caster","caster","caster"}
        },
        WARRIOR={
            kits={
                melee={{"str","mongoose","health",13442,12451,12460},{},{}},
                tank={{"sta",250329,"titans","health",13455},{},{}}
            },
            roles={"melee","tank"},
            tree={"melee","melee","tank"}
        }
    },
    groups={
        agi={250072,250069},
        ap={13932,13934},
        arcane={13454},
        defense={13445},
        fire={13457},
        frost={13456},
        heal={249870},
        health={13446},
        int={250066,250067,250075},
        invis={9172},
        lesserinvis={3823},
        mageblood={250341},
        mana={13444},
        manaoil={20747},
        mongoose={13452},
        nature={13458},
        power={13512},
        spell={13933,13935},
        spirit={249876},
        sta={250068,250081},
        stone={12404},
        str={250070,250071,20452},
        titans={13510},
        wisdom={13511},
        wizardoil={20750}
    }
}
-- RaidPack end

-- Forever 1.60.1.71619. These are active effects, not item cooldown groups.
C.flasks={[13506]=17624,[13510]=17626,[13511]=17627,[13512]=17628,[13513]=17629,
    [274273]=1293740,[274274]=1293741,[274275]=1293742,[274276]=1293743}
C.food={agi=1248420,str=1248422,ap=1249519,sta=1248406,int=1248421,
    spell=1249520,heal=1249927,spirit=1249926,crit=1249523}
C.personal={[13452]=17538,[250341]=1250948,[250333]=1250926,[250329]=1250920,
    [13454]=17539,[12460]=16329,[12451]=16323,[8412]=10669,[250343]=1250972,
    [21546]=1310077,[9264]=11474,[6373]=7844}
-- Completed Well Fed proxies, excluding the candy family. See tools/raidpack.py.
C.xp={[1243969]=true}
for _,id in ipairs({19706,19708,19709,19710,19711,24799,24870,25694,25941,
    1225778,1225779,1225780,1225782,1248406,1248420,1248421,1248422,1248688,
    1249519,1249520,1249521,1249523,1249907,1249926,1249927,1294007,1302064,1319310}) do
    C.xp[id]=true
end

-- TraitNodeGroup IDs ordered by their left/middle/right node positions.
C.talents={HUNTER={11372,11371,11370},SHAMAN={11326,11363,11362},DRUID={11328,11347,11340},
    PALADIN={11486,11541,11559},ROGUE={11580,11573,11572},MAGE={11582,11594,11601},
    PRIEST={11608,11615,11622},WARLOCK={11629,11636,11637},WARRIOR={11650,11657,11670}}
C.stat={agi="敏捷",str="力量",sta="耐力",ap="攻强",int="智力",spell="法伤",
    heal="治疗",spirit="精神",crit="暴击",any="任一属性",auto="按职责"}
C.roleNames={auto="自动",hunter="猎人",caster="法系输出",melee="近战输出",tank="坦克",
    heal="治疗",cat="野性猫",bear="野性熊",enhance="增强输出",shamanTank="增强坦克"}
C.personalNames={[13452]="猫鼬药剂",[250341]="强效魔血药剂",[250333]="强效牧师药剂",
    [250329]="密集阵药剂",[13454]="强效奥法药剂",[12460]="魂能之击",[12451]="魂能之力",
    [8412]="蝎粉",[250343]="自然能量药剂",[21546]="神圣能量药剂",[9264]="暗影之力药剂",[6373]="火力药剂"}

function C.resolve(token,pref,tree)
    local row=C.source.classes[token]
    if not row then return end
    if pref=="shamantank" then pref="shamanTank" end
    local role=pref~="auto" and pref or (#row.roles==1 and row.roles[1] or row.tree[tree])
    local kit=row.kits[role]
    if not kit then return "any",nil end
    return kit[1][1],kit,role
end
function C.fed(found,stat)
    if not found then return end
    if stat=="any" then
        for _,id in pairs(C.food) do if found[id] then return true end end
    elseif stat=="either" then
        if found[C.food.agi] or found[C.food.crit] then return true end
    elseif C.food[stat] then
        if found[C.food[stat]] then return true end
    else return end
    if not found.unclassifiedFood then return false end
end
-- Apply only verified lasting effects. Stock, encounter potions, weapon
-- enchants and materials are never inferred from missing player auras.
function C.extras(found,kit,tree,add)
    if not kit then return end
    local function check(items)
        for _,key in ipairs(items) do
            local group=C.source.groups[key]
            local item=group and group[1] or key
            local id=C.personal[item]
            if id and not found[id] and not (item==12460 and found[17038])
                and not (item==12451 and found[11405]) then add(item,C.personalNames[item],id) end
        end
    end
    check(kit[1])
    if tree==2 or tree==3 then check(kit[tree]) end
end
