-- SPDX-License-Identifier: GPL-2.0-only
local _, ns = ...
ns.RegisterModule("PALADIN", "Data", function()
    -- Active ranks in book order. See docs/classes/Paladin/技能用途.md.
    local ranks = {
        BlessingOfFreedom = {1044},
        BlessingOfKings = {20217},
        BlessingOfMight = {19740, 19834, 19835, 19836, 19837, 19838, 25291},
        BlessingOfProtection = {1022, 5599, 10278},
        BlessingOfSacrifice = {6940, 20729},
        BlessingOfWisdom = {19742, 19850, 19852, 19853, 19854, 25290},
        Cleanse = {4987},
        ConcentrationAura = {19746},
        Consecration = {26573, 20116, 20922, 20923, 20924},
        DevotionAura = {465, 10290, 643, 10291, 1032, 10292, 10293},
        DivineFavor = {20216},
        DivineIntervention = {19752},
        DivineProtection = {498, 5573},
        DivineShield = {642, 1020},
        Exorcism = {879, 5614, 5615, 10312, 10313, 10314},
        FireResistanceAura = {19891, 19899, 19900},
        FlashOfLight = {19750, 19939, 19940, 19941, 19942, 19943},
        FrostResistanceAura = {19888, 19897, 19898},
        GreaterBlessingOfKings = {25898},
        GreaterBlessingOfMight = {25782, 25916},
        GreaterBlessingOfWisdom = {25894, 25918},
        HammerOfJustice = {853, 5588, 5589, 10308},
        HammerOfWrath = {24275, 24274, 24239},
        HolyLight = {635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292},
        HolyShield = {20925, 20927, 20928, 1239570},
        HolyShock = {1311606, 20473, 20929, 20930},
        HolyStrike = {679, 678, 1866, 680, 2495, 5569, 10332, 10333},
        HolyWrath = {2812, 10318},
        Judgement = {20271},
        LayOnHands = {633, 2800, 10310},
        LightsVigil = {1310911, 1311590, 1311595},
        OathOfLight = {1328548},
        Purify = {1152},
        Redemption = {7328, 10322, 10324, 20772, 20773},
        Repentance = {20066},
        RetributionAura = {7294, 10298, 10299, 10300, 10301},
        RighteousFury = {25780},
        SealOfCommand = {20375, 20915, 20918, 20919, 20920},
        SealOfFury = {1311649, 1311656, 20163, 20419, 20421, 20422, 20423},
        SealOfJustice = {20164},
        SealOfLight = {20165, 20347, 20348, 20349},
        SealOfRighteousness = {21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293},
        SealOfWisdom = {20166, 20356, 20357},
        SealOfTheCrusader = {21082, 20162, 20305, 20306, 20307, 20308},
        SenseUndead = {5502},
        ShadowResistanceAura = {19876, 19895, 19896},
        SwiftJudgement = {1310994},
        TemplarsBulwark = {1311015},
        TurnUndead = {2878, 5627, 10326},
        VoiceOfTruth = {1310897},
    }
    local P = { ranks = ranks, family = {}, seals = {} }
    ns.Paladin = P
    P.global=ns.GlobalCooldown(ranks,{
        {seconds=1.5,anchor="native",evidence="Forever 784897e, 1500ms / 133",
            keys={
                "BlessingOfFreedom","BlessingOfKings","BlessingOfMight","BlessingOfProtection",
                "BlessingOfSacrifice","BlessingOfWisdom","Cleanse","ConcentrationAura",
                "DevotionAura","DivineIntervention","DivineProtection","DivineShield",
                "FireResistanceAura","FlashOfLight","FrostResistanceAura","GreaterBlessingOfKings",
                "GreaterBlessingOfMight","GreaterBlessingOfWisdom","HammerOfJustice","HolyLight",
                "HolyWrath","LayOnHands","LightsVigil","OathOfLight",
                "Purify","Redemption","Repentance","RetributionAura",
                "RighteousFury","SenseUndead","ShadowResistanceAura","TurnUndead",
            }},
        {seconds=1.5,anchor="success",evidence="Forever 784897e, 1500ms / 133",
            keys={
                "Consecration","Exorcism","HolyShield","HolyShock",
                "HolyStrike","SealOfCommand","SealOfFury","SealOfJustice",
                "SealOfLight","SealOfRighteousness","SealOfWisdom","SealOfTheCrusader",
            }},
        {seconds=0,anchor="none",evidence="Forever 784897e, 0ms / 0",
            keys={
                "DivineFavor","SwiftJudgement","TemplarsBulwark","VoiceOfTruth",
            }},
        {seconds=1,anchor="success",evidence="Forever 784897e, 1000ms / 133",
            keys={
                "HammerOfWrath",
            }},
        {seconds=0,anchor="none",during=true,evidence="Forever 784897e, 0ms / 0; test.5 GCD casts",
            keys={
                "Judgement",
            }},
    })
    local rows = {}
    for key, ids in pairs(ranks) do
        for _, id in ipairs(ids) do
            assert(not P.family[id], key)
            P.family[id] = key
            if key:match("^SealOf") then P.seals[id] = true end
        end
        -- A paid cast invalidates readiness. No fixed expiry is assumed.
        local row = {key, false, {key}, evidence = "Forever 16001 active rank"}
        if key == "DivineShield" or key == "DivineProtection" then
            row[3] = {"DivineShield", "DivineProtection"}
            row.evidence = "Forever 16001 category 37"
        end
        if key=="HolyStrike" or key=="Judgement" then
            row[2]=10
            row.modifier=key
            row.evidence="Forever 16001 base 10s; 1328551 / 25956"
        end
        rows[#rows + 1] = row
    end
    P.cooldowns = ns.SharedCooldown(ranks, rows)
    assert(not next(P.cooldowns.invalid))

    local function set(ids)
        local out = {}
        for _, id in ipairs(ids) do out[id] = true end
        return out
    end
    P.echoes = set({1311703, 1311704, 1311701, 1311705, 1328198, 1328206})
    P.judgements = set({21183, 20188, 20300, 20301, 20302, 20303,
        20186, 20354, 20355, 20185, 20344, 20345, 20346, 20184})
    -- The seal's dummy effect (not an adjacent spellbook rank).
    P.upkeep={
        [21082]=21183,[20162]=20188,[20305]=20300,[20306]=20301,[20307]=20302,[20308]=20303,
        [20165]=20185,[20347]=20344,[20348]=20345,[20349]=20346,
        [20166]=20186,[20356]=20354,[20357]=20355,
    }
    P.vigils = set({1310909, 1311593, 1311597})

    function P.book(read)
        return ns.CueCore.confirmed(ranks, function(id)
            local value = ns.ReadAPI.Call(read, id)
            if type(value) == "boolean" then return value end
        end)
    end
end)
