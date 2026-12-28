# 可重建地形源输入

`index.json` 和 34 个关卡 JSON 保存原 MED 的层序、图块编号及几何。`paint/` 为 14 张重绘源图集，`masks/` 为原始几何透明掩码，PNG 通过 Git LFS 保存。`catalog.json`、`mapping.json` 保存图块边界和图集映射；`inputs.json` 声明构建所需 65 个输入的哈希。

从项目根执行 `node tools/build_terrain.mjs`，缺失或改变的输入会导致构建失败。缓存位于 `_work/terrain/`，键包含源内容、地图层数据、烘焙器代码、Godot 版本及编码参数。整图和 LOD/传输分块均为派生物，不提交 Git。`--dev` 将当前生成的资源连接到开发工程的受忽略目录。

源图或导入关卡有意变更后，审阅变更并执行 `node tools/terrain_sources.mjs --write` 更新哈希。导入 MED 的入口为 `tools/hd/remaster_map_sources.mjs --meds <目录> --set <目录>`。构建不需要原光盘文件，也不下载派生资产包。

连续地表使用已重绘的草、土和浅砾图集。烘焙时按世界坐标从平地内部连续取样，沿用图块轮廓与原有分辨率。岸线、道路、城墙和结构物保留原方向。移动与放置仍以关卡数据为准。

刘备第一关东北侧的石路有一格三层全空。烘焙只在北缘检查这种缺格，左右和下方相邻平地的材质一致时才延续同一张高清图集。内部悬崖留空和已有结构保持原样，原始 MED 与通行格保持不变。`node tools/test_terrain_pipeline.mjs` 会用有缺口和无缺口的样图逐档比较三种地形精度，并检查内部留空。

城门、转角与木栅栏由 `tools/gd/build_gate_terrain.gd` 继承同一烘焙流程。运行 `node tools/build_gate_terrain.mjs --check` 会在 `_work/gate-terrain/` 下另建暂存目录，核对全部贴图、轮廓与木栅栏透明间隙。可用 `--engine` 指定 Godot 程序路径。运行 `node tools/test_wall_coverage.mjs` 会校验地图覆盖、门洞坐标、重叠、轮廓投影与无遮挡间隙；当尺寸/哈希只能从 Git LFS 指针取得时，它使用 `tools/inputs/palisade_spans.json`（352 列，绑定原掩码 OID 的 SHA-256）复现同一校验。

清单 `manifest.json` 的 `wallDepth` 为逐列前景遮挡索引，当前覆盖 **31 张地图**：`maps` 只列 18 张城门/砌体图，`wallDepth` 另包含 13 张仅木栅栏图。26 张地图共烘焙 4,225 处木栅栏（按层 12 的真实轮廓分列，同一立柱的多段栏杆共用柱脚深度，透明栏杆间隙保留为无遮挡）。每条记录仍为世界横坐标、纵坐标起点、纵坐标终点（不含）、排序深度、纹理编号；砌体列深度为墙脚，栅栏列深度为共用支撑脚。编号 −1 复用地形分块，非负编号引用同关卡的 `corners` 数组。门洞由 `maps` 中的 `wallProfile` 单独负责。调整门洞、转角或栅栏时需同步更新这些轮廓，避免单位从旧墙面穿出。

运行 `node tools/compare_terrain_rebuild.mjs` 核对当前烘焙结果。旧清单 `tools/inputs/terrain_equivalence.sha256` 及配套 JSON 记录历史字节、文件顺序、地图尺寸和分块几何。当前图面按旧清单的路径顺序逐图计算摘要，每一行是小写分块 SHA-256、制表符、工程内路径及 LF。结果必须匹配 `tools/inputs/terrain_surface_v2.json`，同时核对几何、LOD 和清单引用。仅在复核旧版存档时使用 `--historical --generated <旧烘焙目录>`。

`README.md` 是维护说明，不是烘焙输入。删除 Git 跟踪的派生物不会改写 Git/LFS 历史，也不会删除本地派生文件。
