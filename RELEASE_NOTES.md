# Forever Class Cue 1.6.0

## English

- Added experimental group debuff tracking for all nine classes. When grouped, defaults follow class and spec, healers start with no tracked groups and explicit choices are preserved. An empty slot does not prove a debuff is absent, and rotation suggestions are unaffected.
- Changed Arcane Mage suggestions outside mana conservation. Frostbolt no longer replaces Arcane Blast when cost or range is unknown or the evidence for waiting is weak. It can serve as a backup only when Arcane Blast is explicitly out of mana or range, Frostbolt is currently actionable and there is no Arcane suggestion. The primary suggestion can clear when no supported choice remains.
- Removed the extra Rank 2 Sniper Shot suggestion for Marksmanship Hunters who have learned Rank 3. The highest learned rank and the normal toggle are retained, and obsolete profile options are ignored. Before returning to an older build that includes weaving, restore a settings backup or disable weaving.

## 简体中文

- 新增目标团队减益监控（试验）。组队时默认按职业与专精显示，治疗默认不追踪。自定义布局同样启用，保留手动选择。空位不能证明目标缺少减益，监控不参与技能推荐。
- 调整奥法非节蓝阶段的寒冰箭提示。已确认奥冲和寒冰箭时，费用或射程未知、预告依据不足不再触发冰箭补位。只有奥冲明确缺蓝或超距、没有合适的奥术提示且冰箭当前可用时才补位。无合格动作时主位会暂时留空。第四发与四层节蓝规则不变。
- 射击猎学会三级狙击后，不再提示额外穿插二级。保留普通狙击开关和当前最高已学等级，忽略旧方案的穿插参数。若回退到带二级狙击穿插功能的旧版，请恢复升级前的存档或手动关闭旧版穿插功能。
