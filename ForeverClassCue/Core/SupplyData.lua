-- SPDX-License-Identifier: GPL-2.0-only
-- Forever 1.60.1.71619: ItemSparse -> ItemXItemEffect -> ItemEffect ->
-- SpellEffect. The category is not an availability timer. Always ask the client.
local _,ns=...
local D={items={},potions={},gems={},effects={},shared={}}
ns.SupplyData=D
local function add(id,kind,level,low,high,spell,create)
    local category=kind=="potion" and 4 or 1153
    D.items[id]={id=id,purpose=kind,level=level,low=low,high=high,
        spell=spell,create=create,category=category,categoryMS=120000,
        damageLow=kind=="rune" and 600 or nil,damageHigh=kind=="rune" and 1000 or nil}
    -- Multiple items may have the same spell. Only mark a settlement window.
    D.effects[spell]=true
    local list=category==4 and D.potions or D.shared
    list[#list+1]={id,kind,high}
    if create then D.gems[#D.gems+1]={id,high,create,spell} end
end
add(13444,"potion",49,1350,2250,17531)
add(13443,"potion",41,900,1500,17530)
add(6149,"potion",31,700,900,11903)
add(3827,"potion",22,455,585,2023)
add(3385,"potion",14,280,360,438)
add(2455,"potion",5,140,180,437)
add(8008,"gem",58,1000,1200,10058,10054)
add(8007,"gem",48,775,925,10057,10053)
add(5513,"gem",38,550,650,10052,3552)
add(5514,"gem",23,375,425,5405,759)
add(20520,"rune",0,900,1500,27869)
add(12662,"rune",0,900,1500,16666)
for _,id in ipairs({5509,5510,5511,5512,9421,19004,19005,19006,19007,19008,19009,
    19010,19011,19012,19013}) do D.shared[#D.shared+1]={id,"reserve"} end
for _,id in ipairs({1322,1703,7676,11951,11952,15723,17747,1970,4366,4381,4392,5205}) do
    D.shared[#D.shared+1]={id,"other"}
end
