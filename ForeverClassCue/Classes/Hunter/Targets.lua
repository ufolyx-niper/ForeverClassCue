-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Targets",function(...)
-- Confirmed lower-bound categories, not an exact count of AoE hits.
local _,ns=...
local T={};ns.TargetEstimator=T
local thresholds={2,3,4,6}
function T.New() return {effective=1,since={}} end
function T.Category(count)
    for i=#thresholds,1,-1 do
        if count>=thresholds[i] then return thresholds[i] end
    end
    return 1
end
function T.CancelUpgrade(t)
    for _,n in ipairs(thresholds) do t.since[n]=nil end
    t.isolatedSince=nil
end
-- How long a confirmed count outlives the evidence for it. Field 2026-12-16:
-- a target dying, a switch or a step into the dead zone dropped a pack of
-- five to "one" at once, and Multi-Shot was not offered for the next second.
local HOLD,CONFIRM,EPS=2,.5,.000001
local function Reset(t) t.effective=1;t.last=nil;t.low=nil;T.CancelUpgrade(t) end
-- No usable scan right now: the last confirmed count, for HOLD seconds after
-- the last scan that was one. Does not extend that time.
function T.Suspend(t,now)
    T.CancelUpgrade(t)
    if not t.last or now<t.last or now-t.last>HOLD+EPS then Reset(t) end
    return t.effective
end
function T.Observe(t,now,count,isolated)
    if not t.last or now<t.last or now-t.last>HOLD+EPS then Reset(t)
    elseif now-t.last>1.001 then T.CancelUpgrade(t) end
    t.last=now
    local category=T.Category(count)
    if category<t.effective then
        -- Down only when no scan in half a second saw more, and then to the most it saw.
        local low=t.low or {since=now,most=category}
        t.low=low;low.most=math.max(low.most,category)
        if now-low.since>=CONFIRM-EPS then
            t.effective=low.most;t.low=category<low.most and {since=now,most=category} or nil
        end
    else t.low=nil end
    for _,n in ipairs(thresholds) do
        if count>=n then
            t.since[n]=t.since[n] or now
            if now-t.since[n]>=CONFIRM-EPS then t.effective=math.max(t.effective,n) end
        else t.since[n]=nil end
    end
    if isolated and count==1 then t.isolatedSince=t.isolatedSince or now else t.isolatedSince=nil end
    return t.effective,t.isolatedSince~=nil and now-t.isolatedSince>=1-.000001
end

end)
