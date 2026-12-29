# 原版《赤壁》源码研究

本目录只保存对 1997 年原版《三国赤壁》可执行文件、数据表与资源的逆向研究，以及支撑结论的提取数据和工具。研究基准为 `CB.EXE` SHA-256 `2db7cc102e6fde547ab05d77cfddabc2079f5bc9be9b6b59b17bf435c5798cb7`；未由原版证据确认的推断不得写成原版规则。

- **当前重制实现**见 [`docs/`](../docs/README.md)。
- **原版结论与当前实现不一致、或实现注释声称原版但证据未闭环的机制**见 [`research/待复核机制.md`](待复核机制.md)。
- **原版研究中尚未解决的问题**见 [`todo/README.md`](todo/README.md)；[`todo/baselines.md`](todo/baselines.md) 是重建基线时同步的复核记录，不是待办。

## 模块索引

| 模块 | 原版研究主题 | 入口 |
|---|---|---|
| 00 秘籍与隐藏键 | `eternal` 输入、F2–F11、隐藏键与地址证据 | [00-meta/README.md](00-meta/README.md) |
| 10 启动 | 关卡启动、菜单与开场衔接 | [10-startup/README.md](10-startup/README.md) |
| 20 武将、编队与成长 | 武将数据与品级、等级经验、阵法偏移、移动动画、判距与追击、人口上限、兵种/武将/道具属性 | [20-units](20-units/README.md)、[判距与追击试验](20-units/attack-range.md)、[20-exp-level](20-exp-level/README.md)、[20-formation](20-formation/README.md)、[20-movements](20-movements/README.md)、[20-population](20-population/README.md) |
| 30 战斗与计谋 | 遭遇/对战、九计谋与单挑 | [30-battle/README.md](30-battle/README.md)、[30-magics/README.md](30-magics/README.md) |
| 40 建筑与经济 | 建筑/建造前置、费用、生产/研究/出售、首关光盘实测 | [40-buildings/README.md](40-buildings/README.md)、[40-buildings/first-level-parity.md](40-buildings/first-level-parity.md)、[40-tech/README.md](40-tech/README.md) |
| 50 操作与界面 | 选择、命令、面板、光标、开局站位 | [50-commands/README.md](50-commands/README.md)、[50-cursor/README.md](50-cursor/README.md)、[50-ui/初始站位.md](50-ui/初始站位.md) |
| 60 AI | 每关敌方进攻参数、目标选择、等待门槛、先遣队/任务脚本与预警 | [60-ai/README.md](60-ai/README.md) |
| 未决与技术记录 | 局部接敌复杂状态与队列时序等待办、基线变更复核 | [todo/README.md](todo/README.md)、[todo/mechanics.md](todo/mechanics.md)、[todo/baselines.md](todo/baselines.md) |

## 使用约定

1. 研究页中的“原版”“代码确认”“反汇编”只指原版二进制/数据证据；“重制实现”只能作为对照，不能反过来证明原版行为。
2. 带“推断/待验证/待反汇编/运行期尚未逐帧核对”的内容保留证据等级，不因文档或实现采用了该方案就升级为原版事实。
3. 各模块的 `data/`、`assets/`、`tools/` 记录提取结果与复现入口；手改生成页面前先确认其生成器，避免覆盖已复核结论。
4. 新发现的原版机制写回相应模块并注明地址/数据表证据；已确认的实现差异只登记到 `research/待复核机制.md`，不要把重制行为写入原版规则。
