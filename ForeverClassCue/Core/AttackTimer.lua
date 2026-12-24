-- SPDX-License-Identifier: GPL-2.0-only
-- Independent observed cycles. No inference from combat, speed or target alone.
-- The owner decides which channel is visible, and how attacks interact.
local _,n=...
local T={}
n.AttackTimer=T
local types=Enum and Enum.PlayerSwingType or {}
local MAIN,OFF,RANGED=types.MainHand or 0,types.OffHand or 1,types.Ranged or 2

function T.event(duration,kind)
    kind=n.Clean(kind)
    if kind==MAIN then return "main",n.Clean(duration) end
    if kind==RANGED then return "ranged",n.Clean(duration) end
    if kind==OFF then return "off" end
end

local function valid(v) return type(v)=="number" and v>0 and v<60 end
function T.clear(clock)
    clock.start,clock.period,clock.speed=nil,nil,nil
end
function T.begin(clock,now,duration,speed)
    T.clear(clock)
    if not valid(duration) then return end
    clock.start,clock.period=now,duration
    if valid(speed) then clock.speed=speed end
end
function T.speedChanged(clock,speed)
    if not clock.start then return end
    -- An unrelated hand or a ranged haste change can cause the same event.
    if not valid(speed) or speed~=(clock.speed or clock.period) then T.clear(clock) end
end
function T.view(clock,now)
    if not clock.start then return end
    local elapsed=now-clock.start
    if elapsed<0 or elapsed>=clock.period then T.clear(clock);return end
    return elapsed/clock.period,clock.period-elapsed
end

-- Positions refer to the first row. Adding another row extends downward.
function T.dimensions(height,font,inside,dual)
    local row=inside and height or height+font+3
    local step=dual and row+3 or 0
    return row,step,row+step
end
