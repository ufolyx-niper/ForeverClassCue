-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","TargetScan",function(...)
local _,ns=...
local api=ns.ReadAPI
function ns.ResetTargets(hard)
    ns.targetScan=nil
    if hard~=false then ns.targetEstimate=ns.TargetEstimator and ns.TargetEstimator.New() or nil end
end
function ns.EffectiveTargets(s)
    local mode=ns.singleLock and 1 or ns.db.targets
    if mode~=0 then
        ns.targetStatus={count=mode,effective=mode,code="manual",reason="手动"};return mode
    end
    local T=ns.TargetEstimator
    if not T then ns.targetStatus={count=0,effective=1,reason="请完全退出并重启游戏，加载自动目标模块"};return 1 end
    ns.targetEstimate=ns.targetEstimate or T.New()
    if not s.inCombat or not s.playerAlive then ns.ResetTargets() end
    if not s.inCombat or not s.target or s.targetInCombat~=true or s.scanBlocked or (s.ranged~=true and s.melee~=true) then
        ns.targetScan=nil
        local kept=T.Suspend(ns.targetEstimate,s.now)
        -- A live target that is readably not fighting is not part of the pack.
        local code=not s.inCombat and "idle" or s.scanBlocked and "scan" or not s.target and "notarget"
            or s.targetInCombat==false and "unengaged" or s.targetInCombat~=true and "combat" or "range"
        if code=="idle" or code=="scan" or code=="unengaged" then kept=1 end
        local reason=not s.target and (s.targetReason or "目标无效") or not s.inCombat and "玩家未进入战斗"
            or s.targetInCombat~=true and "目标交战未确认" or s.scanBlocked and "技能扫描中" or "目标射程未确认"
        ns.targetStatus={count=0,effective=kept,code=code,reason=reason..(kept>1 and "，暂时保留上次数量" or "，回退单体")};return kept
    end
    local probes={};local ranged=ns.known.arcane or ns.known.auto
    if ranged then probes[#probes+1]=ranged end
    for _,key in ipairs({"raptor","mongoose","strider"}) do if ns.known[key] then probes[#probes+1]=ns.known[key] end end
    local checkIsolation=false
    local c=api.TargetSample(ns,T,ns.targetEstimate,s.now,probes,checkIsolation)
    s.targetIsolated=c.targetIsolated==true
    ns.targetStatus=c
    return c.effective
end
function ns.TargetStatusText()
    local t=ns.targetStatus or {count=0,effective=1,reason="等待采样"}
    return (ns.singleLock and "临时单体" or ns.db.targets==0 and "自动估算" or "手动").." / 确认 "..t.count..(t.count>=6 and "+" or "")
        .." / 当前策略 "..t.effective.." / "..t.reason
        ..((t.unknown or 0)>0 and " / 未确认 "..t.unknown or "")..(t.partial and " / 部分采样" or "")..(t.victims and " / 正在攻击本队 "..t.victims or "")
end

end)
