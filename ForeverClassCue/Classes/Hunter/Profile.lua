-- SPDX-License-Identifier: GPL-2.0-only
select(2,...).RegisterModule("HUNTER","Profile",function(...)
local _,ns=...

local P=ns.Profiles
local version={iconLayoutVersion=1,displayVersion=2,layoutVersion=2,displayPolicy=1,
    markCombatDefaultApplied=true,groupLayoutVersion=1,auxiliaryLayoutVersion=1}
local keys,position={},{}
for _,key in ipairs(ns.layoutKeys) do position[key]=true end
for k in pairs(ns.defaults) do if version[k]==nil and k~="probe" then keys[#keys+1]=k end end
table.sort(keys)
-- Keep the exact 1.0/1.1 wire order, including in edited FCC2 layouts.
local extra,base={allFights=true},{}
for _,k in ipairs(ns.fillKeys) do extra[k]=true end
for _,k in ipairs(keys) do if not extra[k] then base[#base+1]=k end end
local function normalize(input)
    local raw={}
    for _,k in ipairs(keys) do raw[k]=input[k] end
    for k,v in pairs(version) do raw[k]=v end
    return ns.Settings(raw)
end
local function fresh(joint)
    local d=normalize(ns.defaults)
    if joint then for k,v in pairs(ns.HunterPreset) do d[k]=v end end
    d.prepAuto=joint
    if joint then d.modules=ns.Layout.New(ns.layoutSchema) end
    d.joint=joint
    return d
end
local function valid(key,v)
    if type(v)~=type(ns.defaults[key]) then return false end
    local choices=ns.OptionRules.enums[key]
    if choices then
        for _,choice in ipairs(choices) do if v==choice then return true end end
        return false
    end
    if type(v)=="boolean" then return true end
    local bounds=ns.optionBounds[key]
    return type(v)=="number" and bounds and v>=bounds[1] and v<=bounds[2]
        and (ns.positionKeys[key] or math.floor(v)==v)
end
local function apply(d)
    ns.db=d
    ns.resetArmed=false; ns.singleLock=nil
    ns.ClearRotation()
    ns.ResetTargets()
    ns.InvalidateTracking(true)
    ns.ResetStingRetry()
    ns.UpdateUI({spells={}},{})
    ns.ScanSpells()
    ns.ApplyUI();ns.RefreshOptions()
    ns.refreshShot=true
end
local function describe(d)
    return "猎人 · "..ns.specNames[d.spec].." · "..(d.joint and "统一布局" or "独立布局")..
        " · 主图标 "..d.mainSize.." · "..(d.enabled and "提示开启" or "提示关闭")
end
function ns.LoadProfile()
    return P.Load({class="HUNTER",keys=keys,base=base,extension=ns.fillKeys,position=position,valid=valid,normalize=normalize,
        fresh=fresh,apply=apply,describe=describe})
end
function ns.DefaultProfile(joint) return fresh(joint) end

end)
