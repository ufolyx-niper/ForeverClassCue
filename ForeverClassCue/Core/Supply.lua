-- SPDX-License-Identifier: GPL-2.0-only
-- Select mutually exclusive deficit intervals. No inference from native
-- alpha, no spell payment and no inventory mutation from an effect ID.
local _,n=...
local S,D,A=n.Supply,n.SupplyData,n.ReadAPI
S.capacity=#D.potions+#D.gems+1
-- Cache only confirmed absence briefly. Positive items, cooldowns and
-- usability are rechecked even while a cast or channel is in progress.
local revision=0
function S.inventoryChanged() revision=revision+1 end
function S.choose(state,now,maximum,opt)
    if state.revision~=revision or not state.checked or now<state.checked or now-state.checked>=.1 then
        state.absent,state.revision,state.checked={},revision,now
    end
    local level=A.SupplyNumber(A.Call(UnitLevel,"player"))
    local function eligible(id,strict)
        local item=D.items[id]
        if item and level and level>0 and level<item.level then return false,false end
        if state.absent[id] then return false,false end
        local ready,blocked,empty=A.SupplyItem(id,strict)
        if empty then state.absent[id]=true end
        return ready,blocked
    end
    local pot,items,gems,runes,why
    if opt.potion then
        pot,why,items=S.group(D.potions,{potion=true},eligible)
    end
    local first
    if opt.gem or opt.rune then
        local list
        first,why,list=S.group(D.shared,{gem=opt.gem,rune=opt.rune,reserve=opt.reserve},eligible)
        gems={}
        for _,row in ipairs(list or {}) do
            if row.purpose=="gem" then gems[#gems+1]=row
            elseif not runes or row.id==opt.first then runes=row end
        end
    end
    if S.settling(state,now,pot and pot.id,first and first.id) then return nil,"settle" end
    local result={}
    local function append(row)
        if not row or row.minimum>maximum then return end
        local prev=result[#result]
        if prev and not S.bands(maximum,prev,row)[2] then return end
        result[#result+1]=row
    end
    local function add(list)
        for _,r in ipairs(list or {}) do append(r) end
    end
    -- If mana is protected, the original health gate can still clip a rune.
    -- Never let a protected health gate eclipse a safe gem.
    if runes then
        local max=A.SupplyNumber(A.Call(UnitHealthMax,"player"))
        local hp=A.SupplyNumber(A.Call(UnitHealth,"player"))
        if not max or max<2000 or (hp and (hp>max or hp<S.healthFloor(max,opt.floor)))
            or (not hp and (gems[1] or items and items[#items] and items[#items].minimum<runes.minimum)) then
            runes=nil
        end
    end
    -- A gem preference is meaningful only while a gem is available.
    -- Protect high-tier potions, then allow a safe rune above a smaller
    -- potion. Never mask a usable lower tier behind protected health.
    if runes and (opt.preferRune or not gems[1]) then
        for _,r in ipairs(items or {}) do if r.minimum>=runes.minimum then append(r) end end
        append(runes)
    end
    if opt.gemFirst then add(gems) end
    add(items)
    if not opt.gemFirst then add(gems) end
    append(runes)
    return result[1] and result or nil, result[1] and result[1].purpose or why or "off"
end

-- Explicit opt-in to replacing the mana readout, never energy or rage.
function S.resource(state,v,cfg,out,allowed)
    local mode=cfg.supplyMode
    if not mode or mode=="off" or not allowed or A.Call(UnitAffectingCombat,"player")~=true then
        state.supplyBag=nil
        return
    end
    if (mode=="raid" or mode=="raidRune") and not A.RaidBoss() then return end
    if A.Call(UnitPowerType,"player")~=0 then return end
    local maximum=A.SupplyNumber(A.Call(UnitPowerMax,"player",0))
    local current=A.SupplyNumber(A.Call(UnitPower,"player",0))
    if not maximum or maximum<=0 or current and current>maximum then return end
    state.supplyBag=state.supplyBag or {}
    if state.supplyUntil and v.now<state.supplyUntil then out.top2=nil;return end
    local rows=S.choose(state.supplyBag,v.now,maximum,{potion=true,reserve=true,
        rune=mode=="raidRune" or mode=="allRune",floor=80})
    out.top2=rows and {kind="bands",bands=rows,current=current,maximum=maximum,floor=80} or nil
end
