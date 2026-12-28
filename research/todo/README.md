# TODO

> 只保留**尚未解决**的事项。已核对一致或已修完的条目从这里删除，记录在 Git 历史与 `research/*/README.md` 的原版事实里。
> 原版证据只认 `CB.EXE`（SHA-256 `2db7cc102e6fde547ab05d77cfddabc2079f5bc9be9b6b59b17bf435c5798cb7`）与 `SET/*.EXP`、地图数据。

| 类别 | 文件 | 内容 |
|---|---|---|
| 机制 | [`mechanics.md`](mechanics.md) | 原版 AI 类型目标进入单位队列后如何解析为具体目标（行为档位 1 的四组数组、任务表 64/65 槽口径仍待统一） |
| 技术债 | [`tech-debt.md`](tech-debt.md) | 读档/恢复边界（地图范围与 pi、悬空 `targetUid`） |

## 非待办

[`baselines.md`](baselines.md) 是 `tools/inputs/baselines.json` 变更时必须同步的复核记录（CI `Require evidence for baseline changes` 校验），不是待办事项。

原版结论已明确、但现行重制实现不同或尚未接上的机制，集中记在[`research/待复核机制.md`](../待复核机制.md)，不属于原版研究未决项。
