# 基线变更记录

`tools/inputs/baselines.json` 是模拟确定性基线。**基线只能与这里的复核说明一起移动**——CI 的 `Require evidence for baseline changes` 作业要求：改动 baseline 的提交必须同时改本文件。

## 记录格式

```text
## YYYY-MM-DD 提交 <sha> · <改动原因>
- 改动：<哪些图的摘要变了>
- 复核：<谁、用什么证据确认这是预期变化>
- 影响：<哪些测试/发布门禁受影响>
```

## 当前基线文件校验和

`tools/inputs/baselines.json`（仓库内 LF 版本）SHA-256：`0b3af2ea2c422e3d3812986a96d156eb638bc7807f4c90a44bb1c504626e0c7c`

> CI 的 `Require evidence for baseline changes` 会校验本文件包含该值。

## 历史

## 2026-12-21 · 核对采集与工地通行规则

从 `e93e7e7` 复核双线首关指令。新版区分工人的货物和随行主将的经验，民居按指令逐座采集，施工队穿过地基时武将短暂等候。这些变化会影响存读后的战斗进程，规则标识更新为 `battle-rules-v6`，外层存档格式仍为 v9。存档需由对应规则的版本读取。

在 Godot 4.7.2 中将四张地图分别推进至 450 与 1,800 次更新。对当前战局取续玩快照，复制后仅在副本中换回 v5 规则标识。八个副本都能逐字复现旧完整摘要，原快照复算仍为新摘要。无输入测试保留所有单位整数摘要与 AI、战斗、经济、剧情、世界、总计六项摘要，仅更新完整快照校验值。下表展示前 12 位。

| 地图 | 更新次数 | 旧完整摘要 | 新完整摘要 |
| --- | ---: | --- | --- |
| chibic1 | 450 | b4cb892f6795 | b404473fb116 |
| chibic1 | 1800 | 7b9be3d14c9d | 6944e4c92cc3 |
| chibil1 | 450 | 90bfbd592e2a | 26731c112f7a |
| chibil1 | 1800 | b0a06b2e917c | 0ab203dfb17a |
| chibic10 | 450 | 8573c037cbdd | 12ae480edb14 |
| chibic10 | 1800 | 7908aca2fbb4 | 3e0c2980c86d |
| chibic17 | 450 | ce29f7a3a5fd | cd57a7c7904d |
| chibic17 | 1800 | b1aed8334194 | 9cf356c8a5f6 |

另由两线真实开局推进 31 次更新后重新生成 v9 存档，再连续推进 7 次更新核对续玩。解压两个新旧存档后，除保存时间、规则标识和对应校验值外，各字段一致。首关主动操作由 `test_first_battle_orders.gd` 单独覆盖。

## 2026-12-20 · 同步 51c2057 的战斗规则版本

提交 `51c2057` 把存档中的战斗规则版本从 `battle-rules-v4` 升至 `battle-rules-v5`，当时的完整快照基准仍沿用旧版本标识。存档格式仍为 v9。本次仅更新 8 项 `full` 及基准说明，保留 tick、单位整数摘要和 AI、战斗、经济、剧情、世界、总计 6 项摘要。

复核使用 [GitHub Actions 的 Linux 模拟记录](https://github.com/bamboosjtu/chibi_remake/actions/runs/50640233862) 与 Windows 本地的 Godot 4.7.2 独立运行结果。两端 8 组实际完整摘要一致。在 450、1800 次更新分别读取 `SaveService.continuation_snapshot`，用 `Game.save_checksum` 校验原快照，再对深拷贝单独替换 `simulation.rulesRevision`。采用 `e096c26` 中版本规则计算的旧标识，8 组均准确重现旧基准。两处新增可选字段 `researchSites` 和 `entryOfficers` 在这些检查点均为空且未写入。

下表列出完整摘要前 12 位。正式模拟及发布包验证按 64 位十六进制摘要逐项比较。

| 地图 | 战场更新 | 原完整摘要 | 新完整摘要 |
|---|---:|---|---|
| chibic1 | 450 | `117e9d5785a4` | `b4cb892f6795` |
| chibic1 | 1800 | `54011fe7e550` | `7b9be3d14c9d` |
| chibil1 | 450 | `f83e4b40bcab` | `90bfbd592e2a` |
| chibil1 | 1800 | `f538cafcbc88` | `b0a06b2e917c` |
| chibic10 | 450 | `ae70e006bfea` | `8573c037cbdd` |
| chibic10 | 1800 | `f93476e0360e` | `7908aca2fbb4` |
| chibic17 | 450 | `1f05c4f8dd00` | `ce29f7a3a5fd` |
| chibic17 | 1800 | `1fb9436e8e7e` | `b1aed8334194` |

## 2026-12-20 · 修正深水与陆地的通行边界

光盘程序在 0x45BD14 将行动者类别传入移动检查。在 0x45A473 至 0x45A4DF，地表类别判断通过后，对每个占地格再核对地形组和列号。只有组 3 列 C 是深水。两条线第 1 关的地图、整数、子系统和完整摘要不变。对照之前的地图版本，C10 和 C17 仅变更陆军通行、建筑放置与船只通行网格。

两轮独立模拟各跑 8 组，所有整数、六个分项和完整摘要均可重现。C10、C17 的 450 tick 只改变完整快照。1800 tick 两图的 world、total 以及整数改变，其余分项均与前一版相同。

| 地图 | tick | 旧整数 | 新整数 |
|---|---:|---:|---:|
| C10 | 1800 | 8426678202401752620 | 8179678449368939027 |
| C17 | 1800 | 363225301094451324 | 6245104121304110566 |

地图复算覆盖 25 张含深水地图、148,546 个通航格以及全部 392 艘预置船和 35 座船坞。新增条件同时检查同一格不会被船与地面部队共同使用。

## 2026-12-20 · e096c26 之后的双线部署、旗舰和战役状态核对

- 对照光盘的 MED 编组、军官表和库存修正入场官阶、资源与旗舰。C10 增加 2 个旗舰主将实体，C17 增加 4 个。C1 和 L1 的四组整数与所有子系统摘要保持不变。规则身份、地图及战役状态写入完整快照，八组完整摘要均更新。
- Godot 4.7.2 在独立目录分别跑完两轮 15 秒和 60 秒模拟。逐项比对地图、时长、tick、整数、六个子系统以及完整快照，八组都相同。另与只完成光盘部署校正、尚未调整先遣队和城门的记录交叉比较，八组整数和子系统也一致。
- 下表列出相对于 12 月 19 日首关核对版的全部整数变化。经济与任务子系统在八组中均无变化。

| 地图 | tick | 调整前 | 调整后 | 有变化的子系统摘要 |
|---|---:|---:|---:|---|
| C10 | 450 | 756393460821595832 | 4255282153976003440 | world、total |
| C10 | 1800 | 80482320890684679 | 8426678202401752620 | ai、combat、world、total |
| C17 | 450 | 4817841055524442326 | 7746760545862073045 | combat、world、total |
| C17 | 1800 | 4179184756481360859 | 363225301094451324 | combat、world、total |

发布检查继续逐项校验整数、子系统和完整摘要。双线首关的 v9 样本使用当前规则重新采集并核验第 31 和 38 tick。旧规则的东门样本继续用于拒收测试。

## 2026-12-19 · e096c26 之后的光盘版首关核对

- 改动：四图 450、1800 tick 的完整摘要变化。八组 SIMTEST 整数和各子系统摘要逐一复核相同。
- 依据：原版两线扣款与地图建筑登记表一致，原来在启动时被旧费用标签覆盖。规则目录的有效费用影响所有地图的身份。C1、L1 单位视野使用地图格数，民居按 MED 存量，另影响探索格和存档资源字段。初始存量为零的民居仍保持完好帧。
- 复核：Godot 4.7.2 直接运行 main.tscn。先比较整数摘要及全部子系统，只有两者均与历史基线相同才替换完整摘要。原版 C1 四处民居合计 2900 金，L1 下方民居 700 金。保留旧规则 v9 样本以验证拒收，另用新规则第 31 tick 的样本核对同图、跨图和第 38 tick 续跑。
- 影响：完整快照校验使用新摘要，保留原有不兼容存档的严格拒绝策略。

## 2026-11-22 提交 be0afab 之后（合并提交见下） · 进攻等待门槛改 0 基 + 武将目标 + 城门

- 改动：四图 15s/60s 的 SIMTEST 整数、`subsystems`（ai/combat/economy/scenario/total/world）**均未变化**；只有 `full` 摘要变化。
- 原因：`full` 覆盖规则身份；`unit_roles.json` 拆分 `workers/civilians/harvesters` 改变了身份。首波进攻在 2911 tick，晚于 1800 tick 采样窗口，所以模拟摘要本身不变。
- 注：AI 行为修正（0 基等级、武将目标、城门）在同一提交中，但本基线的采样窗口覆盖不到首波进攻。
- 复核：REA 反编译 `FUN_00471600`、`FUN_00464B40`、`FUN_00428810`；`FUN_00422330` 三个升级 case 写 `[side+0x4B8D29]=1/2/3` 证明等级 0 基。`test_ai_research` 新增二吕进犯断言（首轮不出击、玩家金过 15000 后下一轮出击）。
- 影响：候选冒烟的"两档确定性基线"与 GitHub `simulation` 作业改用新摘要；`release_tests.json` 未改。


- 2026-11-21 `864d405` 文档按模块重排：仅 `.gd` 注释中的 research 路径变化，未改规则值；`tools/inputs/baselines.json` 未变动。

## 2026-11-22 · 存档夹具重录

- 改动：`tools/inputs/save-v9-7ddf81a.json` → `tools/inputs/save-v9-c9d4be0.json`。
- 原因：v9 不做旧档兼容；`unit_roles.json` 拆分 `workers/civilians/harvesters` 改变了规则身份，旧夹具加载被拒（"存档规则与当前版本不匹配"）。
- 复核：用当前构建在 `chibic1`、`chibil1` 各录一份 v9 存档，按 `test_current_format` 的同一路径（写入槽位 → 载入 → 第 31/38 tick 续跑摘要）生成 `sha256`/`length`/`at31`/`at38`；`test_current_format` 通过。
- 影响：仅该测试；规则身份本身的正确性由 `rules_identity` 与 `test_rule_constants` 覆盖。

## 2026-11-22 · 二吕进犯东门阻挡与发行验收

- 东门旁两格 (32,174) 和 (33,176) 恢复原始城墙阻挡。其余地形和另外三张图的基线保持原值。
- 在审核版 Godot 4.7.2 重跑 chibil1 的 450 和 1800 tick。整数摘要和所有分段摘要一致。保存完整快照包含关卡内容校验值，因此更新这两个完整摘要。
- 用提交 463a5b4 重录并加载《二吕进犯》v9 当前格式夹具，核对加载及七 tick 续跑。除保存时间、校验和及关卡内容校验值外，新旧夹具字段逐一一致。《侦察新野》原夹具保留。

## 2026-11-22 · chibil1 east gate clearance

- Widened the existing east gate at (32,175) to enable complete travel by four-cell cavalry. The neighboring wall remains blocked.
- Re-recorded the 450- and 1800-tick full digests on Godot 4.7.2. The legacy digest and every subsystem digest match the previous baselines.
- Re-recorded only the chibil1 entry in the v9 test fixture. The chibic1 entry is byte-for-byte equal to the prior fixture.
