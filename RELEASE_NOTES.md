# Forever Class Cue 1.5.1

## English

- Mage basic single-target suggestions and cast previews no longer change when you start or stop moving.
- Mage ground-targeted area spells and Evocation still require you to stand still.
- Arcane uses a cautious estimate from your own confirmed casts when the Arcane Blast stack count is unavailable.
- Arcane times a known stack window at 18 seconds from the first stack, and later casts do not extend it.
- Arcane estimates can stay cautious until 18 seconds after your last successful Arcane Blast if the first stack was not seen.
- Arcane estimates may differ from your actual stacks. They are never displayed as real stacks or used to infer mana.
- Arcane suggestions normally favour Frostbolt at the stack cap. Missile Barrage keeps its separate cue and never calls for interrupting a cast.
- Arcane should no longer let a long wait for Arcane Wrath displace other suggestions while Arcane Blast is available.
- If Arcane Wrath cooldown timing is hidden, the addon does not assume the spell will be ready by the end of your cast.
- A grey waiting icon may acknowledge a key press, but it does not mean the spell is ready.
- Hunter layout editing is under /fcc > 外观 > 编辑布局. Use this menu instead of /fcc edit.
- The addon plans casts and never casts for you.
- These Mage changes have not yet been tested in the live game.

## 简体中文

- 法师单体提示和读条预告不再因走动切换技能。远程群体选点和唤醒仍要求站定。
- 读不到奥冲层数时，按本人成功施放的奥冲规划下一招。首层起算 18 秒，后续施法不续时。起点不明时可能保守到末次成功后约 18 秒。估算不作为实际层数或法力显示。
- 学会奥冲后，奥怒冷却还长时不再提前占用主位。按键后短暂的灰色等待只确认请求，不代表技能就绪。四层通常接寒冰箭。飞弹连射单独提醒，不要求打断当前读条。
- 猎人编辑布局请脱战输入 /fcc，在「外观」中选择「编辑布局」。
- 已用实战时序离线回放，新版尚待游戏内验证。
