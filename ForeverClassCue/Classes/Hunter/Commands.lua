-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Commands",function(...)
local _,ns=...
local api=ns.ReadAPI
local Now,SpellAPI=api.Now,api.SpellAPI
local function Say(text) print("|cff75c9ffForever Class Cue:|r "..text) end
function ns.HawkStatus()
    if not ns.HawkTracker then Say("请完全退出并重启游戏，加载新版雄鹰模块。");return end
    local t=ns.hawkState;if not t then return end
    Say("雄鹰阶段："..(t.phase==nil and "未知，等待实际施放或消失确认" or t.phase==2 and "下一发奥术" or "下一发雄鹰").." / "..t.reason)
    for i,h in ipairs(t.records) do Say("鹰 "..i.."："..h.source.." / "..string.format("%.1f",math.max(0,h.expires-Now())).." 秒 / 槽 "..(h.slot or "未知")) end
end
local function Yes(v)
    if v==nil then return "未知" end
    return v and "是" or "否"
end
local function Clocks(s)
    return "公共冷却 "..(s.gcdKnown and (s.gcd and "进行中" or "已结束") or "未知")
        .." / 施法中 "..Yes(s.casting).." / 移动 "..Yes(s.moving)
end
local function ShotText(s,key)
    local p=s.spells[key]
    if not p then return ns.SpellName(key).." 未学或未识别" end
    local cd=p.combinedActive==nil and "未知" or p.combinedActive and "进行中" or "已结束"
    return ns.SpellName(key).." / 射程内 "..Yes(p.range).." / 可用 "..Yes(p.usable).." / 蓝量不足 "..Yes(p.oom)
        .." / 自身冷却结束 "..Yes(p.ownClear)..(type(p.remaining)=="number" and string.format("（剩 %.1f 秒）",p.remaining) or "")
        .." / 含公共冷却 "..cd..(p.instant~=nil and (" / 瞬发 "..Yes(p.instant)) or "")
end
function ns.Command(message)
    if not ns.db then Say("需要 Forever 客户端上的猎人角色。");return end
    local cmd,arg=message:lower():match("^%s*(%S*)%s*(.-)%s*$")
    if ns.preview and (cmd=="burst" or cmd=="hide" or cmd=="show") then
        Say("先保存或取消布局，再改提醒");return
    end
    if cmd=="" or cmd=="config" or cmd=="options" then
        if ns.LayoutLockedByCombat() then Say("请脱战后打开设置。");return end
        if ns.OpenOptions then ns.OpenOptions() end;return
    elseif cmd=="toggle" then ForeverClassCue_ToggleSingle();return
    elseif cmd=="buffs" then ns.CheckPrep(true);return
    elseif cmd=="fill" then
        Say("二级狙击 · "..(ns.fillStatus or "等待首次采样"));return
    elseif cmd=="diag" then Say(ns.SniperCommand(arg));return
    elseif cmd=="probe" then
        if ns.ProbeReport then for _,line in ipairs(ns.ProbeReport()) do Say(line) end end
        return
    elseif cmd=="mode" or cmd=="weave" or cmd=="traps" or cmd=="stable" or cmd=="sample" then
        Say("该选项已在 2.0 移除。");return
    elseif cmd=="spec" and ns.specNames[arg] then ns.db.spec=arg;ns.ResetTracking()
    elseif cmd=="targets" and arg=="next" then ns.db.targets=({[0]=1,[1]=3,[3]=6,[6]=0})[ns.db.targets];ns.ResetTargets()
    elseif cmd=="targets" and arg=="auto" then ns.db.targets=0;ns.ResetTargets()
    elseif cmd=="targets" and (arg=="1" or arg=="3" or arg=="6") then ns.db.targets=tonumber(arg);ns.ResetTargets()
    elseif cmd=="burst" and (arg=="on" or arg=="off") then
        if ns.db.joint and ns.LayoutLockedByCombat() then Say("统一布局请在脱战后调整爆发栏");return end
        ns.db.cooldowns=arg=="on"
    elseif cmd=="volley" and (arg=="on" or arg=="off") then ns.db.aoeVolley=arg=="on"
    elseif cmd=="show" then ns.db.enabled=true
    elseif cmd=="hide" then ns.db.enabled=false
    elseif cmd=="lock" then
        if ns.LayoutLockedByCombat() then Say("请脱战后调整布局。");return end
        if ns.preview then Say("请先结束预览或定位。");return end
        ns.db.locked=not ns.db.locked
    elseif cmd=="reset" then
        if ns.LayoutLockedByCombat() then Say("请脱战后重置。");return end
        ns.OpenOptions();ns.resetArmed=true;ns.RefreshOptions();return
    elseif cmd=="scale" then
        Say("请用 /fcc 设置里的主图标/爆发图标大小，现已独立调整。");return
    elseif cmd=="pos" then
        local x,y=arg:match("^([+-]?%d+)%s+([+-]?%d+)$")
        if not ns.LayoutLockedByCombat() and x and y and math.abs(tonumber(x))<=4000 and math.abs(tonumber(y))<=4000 then ns.SavePosition(tonumber(x),tonumber(y)) end
    elseif cmd=="hawks" then ns.ReadHawkSlots(nil,true);ns.HawkStatus();return
    elseif cmd=="status" then
        local s=ns.Snapshot();local count=0;for _ in pairs(ns.known) do count=count+1 end
        Say(ns.version.." / "..(ns.specNames[s.spec] or "通用").." / 已学技能组 "..count)
        Say(ns.TargetStatusText())
        Say(Clocks(s))
        if not s.target then Say(s.targetReason.."，当前射程无法判断") end
        if ns.ManaStatus then Say("团本补蓝 "..ns.ManaStatus()) end
        local mark=ns.MarkCue(s)
        Say("印记 "..(mark=="missing" and "缺失" or mark=="soon" and "将到期" or "无提醒")
            ..(s.mark==nil and " / 减益与目标身份均不可读" or s.markEstimated and " / 按施放与读取记录" or " / 按目标减益"))
        if s.target then
            for _,key in ipairs(ns.RotationOrder(s)) do Say(ShotText(s,key)) end
        end
        Say("毒蛇补放提醒："..(s.stingQuietReason or "按原有目标条件判断"))
        Say("强化追踪："..(not ns.db.trackingReminder and "提醒已关闭" or not s.target and "没有有效目标"
            or s.nativeTrackingIcons and "目标类型受限，已交给原生控件显示"
            or s.trackingIcon and ("请开启 "..(SpellAPI("GetSpellName",ns.trackingCache.spell) or "对应追踪"))
            or not ns.trackingCache.talented and "天赋未确认" or "当前无需提醒或追踪信息不可读")
            ..(ns.db.joint and " / 位于主图标上方" or " / 位于主图标"..(ns.db.trackingSide=="left" and "左侧" or "右侧").."（屏幕边缘可换侧）"))
        if s.target then
            local memo={};for k,v in pairs(ns.RotationState()) do memo[k]=v end
            if memo.pin then local pin={};for k,v in pairs(memo.pin) do pin[k]=v end;memo.pin=pin end
            memo.usable={};for k,v in pairs(ns.RotationState().usable or {}) do memo.usable[k]=v end
            local nextAction=ns.Rotate(s,memo)
            Say("下一技能："..(nextAction.key and ns.SpellName(nextAction.key) or nextAction.text or "无")
                ..(nextAction.key and (nextAction.grey and " / 灰色" or " / 彩色") or "")
                ..(nextAction.remaining and string.format(" / 还需 %.1f 秒",nextAction.remaining) or "")
                ..(nextAction.mask and " / 遮罩 "..nextAction.mask or ""))
        end
        ns.HawkStatus()
        if ns.scanDegraded then Say("技能扫描部分受限：仅使用确认已学技能；可手动选择专精。") end
        Say("蓝量:"..(s.mana and "可读" or "受限").." 回蓝:"..(s.regen and "可读" or "受限")
            .." 技能状态:"..(s.readiness and "可读" or "不可读").." 射程:"..(s.ranged==nil and "未知" or "可读")
            .." 钉刺:"..(s.sting==nil and "未知" or s.stingEstimated and "估算" or "可读"))
        for _,key in ipairs(ns.burstOrder) do
            local p=s.spells[key]
            if p then Say(ns.SpellName(key).."："..(p.burstReason or "未知")
                ..(key=="wrath" and not s.pet and " / 无存活宠物" or "")) end
        end
        if #ns.missingEvents>0 then Say("未注册事件："..table.concat(ns.missingEvents,", ")) end
        if ns.lastError then Say("最近一次状态/界面更新失败；请 /reload 后再次检查。");end
        return
    else
        Say("/fcc 打开设置；/fcc spec auto|bm|mm|sv · targets auto|1|3|6|next · volley on|off · burst on|off")
        Say("/fcc fill 查看二级狙击判断")
        Say("/fcc diag start|status|mark|stop|clear · 狙击诊断")
        Say("/fcc toggle 切换单体锁定 · /fcc buffs 检查团本增益")
        Say("/fcc show|hide|lock|reset|status|probe · pos x y · /fcc help 查看命令")
        return
    end
    if cmd=="targets" then ns.singleLock=nil;ns.ClearRotation();ns.Snapshot();Say(ns.TargetStatusText()) end
    if ns.ApplyUI then ns.ApplyUI() end
    if ns.RefreshOptions then ns.RefreshOptions() end
end

end)
