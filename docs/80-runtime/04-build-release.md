# 80.04 构建与发布

> 按步骤执行的操作手册见根目录 [release.md](../../release.md)。本章说明构建职责、产物契约与版本切换；测试工具见[测试与验收](05-testing.md)。

构建和发布只负责编译、导入导出和资源打包，不启动游戏执行实机验收。实机回归、确定性基线与性能检查是独立的按需活动，不是构建、安装或分卷的准入门禁。

## 1. 依赖与输入

构建依赖 Node.js 22、PowerShell 5.1 或 7、Godot 4.7.2 Windows x86_64 引擎和同版本导出模板。启动器使用 Windows .NET Framework 4 的 `csc.exe` 编译。引擎放在仓库根目录；模板可通过 `CHIBI_GODOT_TEMPLATES` 指定。

标准构建读取已提交的关卡 JSON、规则及 Git LFS 运行素材；视频不在 Git/LFS，构建机本地存在时随包。最小运行集由 `tools/inputs/runtime_assets.sha256` 声明。`-SkipData` 不读取地图源文件、绘画母版或研究工具。重新导出数据才需要 `_work/iso`、`_work/dec` 与 `_work/hd` 等本地生产输入。

## 2. 构建入口

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_release.ps1 -SkipData -NoPublish
```

| 参数 | 作用 |
|---|---|
| `-SkipData` | 复用现有 `data/*.json`，日常修改采用此方式 |
| `-NoPublish` | 只生成候选包，不改变当前版本 |
| `-SkipImport` | 仅为旧调用保留；新暂存工程仍会导入资源 |

`build_release.ps1` 转发到 `build_game.ps1`。构建在导出 EXE、PCK 和配套动态库后写入构建清单，然后直接进入可选的安装步骤；**不会启动候选包**，也不运行实机地图加载、发布回归、确定性基线、存档测试或性能检查。需要这些结果时单独运行 `tools/verify_candidate.ps1`。

## 3. 构建职责

1. 准备隔离的临时目录、用户目录和导出模板。
2. 按参数导出或复用关卡数据，核对运行资源白名单与全部输入的 SHA-256。
3. `stage_release.mjs` 创建独立暂存工程与 `release_inputs.json`，干净构建从对应提交读取脚本、场景、配置和测试脚本，并校验该提交的 LFS 指针。
4. `build_terrain.mjs` 验证 `source/terrain` 的版本化源输入，并按源内容、地图、烘焙器及编码参数重建或命中 `_work/terrain`；`dedupe_terrain.mjs` 合并同内容分块并重写引用。
5. 在新暂存工程中复用 `_work/build/import-cache` 里匹配的 Godot 导入结果，导入其余资源。
6. 按 `Windows HD Art` 导出 EXE、PCK 与配套 DLL，并写入 `portable.txt`。
7. `write_build_manifest.ps1` 补齐原生库声明文件并生成 `build-manifest.json`，记录 `verification="build-only"` 和产物哈希，不读取或生成 `verification.json`。
8. 按参数保留候选，或调用 `publish_release.ps1` 安装正式版本。构建不生成 `ChibiAcceptance.testpack`。

构建仍处理缺失输入、非零导出退出码、EXE/PCK 配套及原生依赖完整性等产物错误。构建成功只说明产物完成编译、导出和打包，不代表执行过实机验收。

地形缓存按地图复用，缓存命中时保留已指向同一内容的文件链接。图集、音频和字体按文件复用导入结果，检查素材、导入配置、引擎和生成件的哈希。暂存工程每次新建，Godot 仍扫描该工程。改动素材、导入配置或引擎会使相关结果失效，缺失或损坏的导入结果会重新生成。PCK 每次完整封装。构建、安装和分卷不读取验收结果，也不恢复已删除的验收证据；独立验收可在候选构建完成后按需运行。

构建、Windows CI、独立候选验收和清理在同一工作树中串行。资源导入和导出各有 30 分钟上限；独立验收的伴生包封装有 3 分钟上限。命令输出对应的日志路径及超时时距最后一条输出的时间。机械盘上同时进行其他磁盘密集工作会增加加载耗时，独立 SSD 工作树可用于复测。

## 4. 构建清单与发布

`build-manifest.json` 记录构建起点的提交、工作区改动标记、生成时间、引擎版本、构建模式（`build-only`）、验收记录状态，以及 EXE/PCK、DLL 和声明文件的哈希；默认清单的 `verificationSha256` 为空。干净构建的源文件快照与 LFS 指针校验结果记录在 `_work/build/stage-<构建ID>/release_inputs.json`，不在构建清单里。`publish_release.ps1` 核对清单、产物和原生依赖哈希；它不要求 `verification.json`、测试覆盖或性能结果，清单过期或产物变化仍会拒绝安装。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\publish_release.ps1 -Executable '<候选目录>\ChibiRTS.exe'
```

发布只依赖构建清单、运行产物、完整依赖与声明文件，不依赖运行日志、画面报告或实机验收。发布脚本确认产物未被修改、复制完整依赖与声明文件、编译或复用启动器，最后原子切换版本指针。`docs/`、测试日志与画面证据留在仓库或本地候选目录；默认发布的版本不含 `verification.json`。构建清单的 `dirty=true` 或 `commit` 与当前 `HEAD` 不一致时，发布脚本拒绝安装。

独立运行 `verify_candidate.ps1` 时，它会从对应暂存目录按需生成 `ChibiAcceptance.testpack` 并在候选目录保存 `verification.json`，同时在候选清单中记录 `verification="candidate-smoke"`。发布脚本和分卷脚本仍兼容已有这种可选记录的候选，但该记录不是新构建或发布的必备条件。

## 5. 产物契约

```text
release/
├── ChibiRTS.exe
├── current.json
├── current.json.bak
└── versions/<时间>_<提交>_<ID>/
    ├── ChibiRTS.exe
    ├── ChibiRTS.pck
    ├── *.dll
    ├── licenses/
    ├── LICENSE
    ├── NOTICE.md
    ├── release-info.json
    └── build-manifest.json
```

- 版本目录只放运行文件、原生依赖、许可证/声明与构建元数据；不含 `docs/`、测试日志或画面报告。
- 正式发布要求干净工作区：`build-manifest.json` 的 `dirty` 必须为 `false`，`commit` 必须等于发布时的 `HEAD`；否则先提交并重新构建。

- PCK 与 EXE 同名同目录，导出预设保持 `binary_format/embed_pck=false`。
- 包体大小不设上限；GitHub 发布资产按 900 MiB 分卷，本地版本目录不受此限制。
- 版本目录唯一且不可变；发布不覆盖或删除旧版本。
- `release-info.json` 使用 schema 5，记录构建与发布元数据。默认 `verification=build-only`，`verificationSha256` 为空且已验证地图、基线为空；只有候选另行完成独立验收时才记录 `candidate-smoke` 与对应摘要，不写入 `validated=true`。
- 文件复制、声明缺失或启动器替换失败时，旧指针保持不变。
- 启动器优先读取主指针，损坏时读取备份；运行中的旧游戏不会因指针切换而更换文件。

代码签名与 detached checksum 签名在当前发布策略中仍是可选项；SHA-256 用于完整性检查。`tools/sign_release_checksums.ps1` 提供分离签名的写入/验签夹具，正式发行若启用签名须配置证书并把签名纳入发布检查。不可变版本目录和原子指针切换继续执行。

## 6. 回滚与清理

回滚只恢复指针，操作命令见 [release.md](../../release.md#7-产物位置与回滚)。保留当前和备份指针引用的版本。清理仅针对已确认可重建且不再被引用的暂存、缓存和候选目录；素材母版、玩家存档和正式版本不参与自动清理。

清理入口是 `tools/cleanup_project.ps1`。先预览，确认后加 `-Execute`。清理与构建、Windows CI 和发布互斥，活动期间命令会报出占用。执行可清除暂存、候选、可重建导入缓存及测试沙箱，保留地形烘焙缓存、已安装版本、版本指针与 `dist/package`。`dist/archive` 是本地手工生成的分卷 7z 归档（如已生成），不归自动发布或清理脚本管理；其中保存的已安装版本可由本地 `release/versions` 与相同压缩参数重现。

## 7. 本地试玩与发布打包

GitHub Actions 只有一个 `ci` 工作流、四个作业：`contracts`（静态契约、克隆输入声明、工作流自检、PowerShell 解析）、`simulation`（确定性基线、34 图启动、存档套件）、`engine`（Godot 脚本套件、组合注册表、启动拒绝负例、地形管线）、`continuation`（四图续跑矩阵）。引擎自检、完整源码发布套件、缺表现资源恢复、热路径预算、Windows 启动器编译与打包安全套件只由本地 `tools/ci_windows.ps1 -FullRegression` 执行；`verify_candidate.ps1` 只做实际发行 PCK 的独立候选验收（全地图加载、release 套件、登记基线、存档隔离、三轮标准性能）。CI 不拉取美术母版。统一入口 `tools/release.ps1` 提供 `preview` 与 `release` 两个模式，只做构建、安装与分卷，不执行这些回归。

```powershell
# 试玩：构建并安装到 release/versions，允许未提交改动
powershell -NoProfile -ExecutionPolicy Bypass -File tools/release.ps1 -Mode preview

# 发布包：干净工作区构建后分卷到 dist/package
powershell -NoProfile -ExecutionPolicy Bypass -File tools/release.ps1 -Mode release -Tag v0.1.10
```

- `preview` 构建并写入 `release/versions/<时间>_<提交>_<ID>`，切换 `release/current.json`，双击 `release\ChibiRTS.exe` 即可试玩；`-SkipBuild` 只打印当前版本。它不启动游戏或执行测试。
- `release` 要求工作区干净、构建清单提交与 `origin` 上 `-Tag` 指向的提交一致；`tools/package_release.ps1` 先从构建清单和 `release-info.json` 核准文件集，再在独立目录复制/拆分并**生成** `release-files.json`、重组脚本、校验和与发布说明，成功后替换 `dist/package`。`dist/archive` 则是另行手工制作的通用分卷压缩归档，不是该脚本的自动输出。
- 发布资产采用扁平命名（例如 `licenses-ffmpeg-LICENSE-ffmpeg.txt`），避免 GitHub 资产名不能含路径的问题；所有资产都小于 1 GiB。
- 手动上传：

```powershell
gh release create v0.1.10 dist/package/* --title "三国赤壁 · 高清重制 v0.1.10" --notes-file dist/release-body.md --prerelease
# 已存在的 Release：
gh release upload v0.1.10 dist/package/* --clobber
```

- 下载包后先运行 `join-release.ps1` 合并分卷并校验 SHA256，再启动 `ChibiRTS.exe`。

发布和分卷当前不强制代码签名或 detached checksum 签名；若启用，`tools/sign_release_checksums.ps1` 负责写入/验签，完整性哈希及原子版本切换继续作为发布检查。

地形缓存键包含实际引擎二进制 SHA-256、源输入、烘焙脚本和编码参数。同版本号的不同引擎构建也必须重新烘焙。`tools/inputs/terrain_equivalence.sha256` 保留历史 JPEG 的 q78 传输哈希及文件顺序，配套 JSON 记录源输入身份、34 图几何摘要及 LOD 数量。连续地表使用 `tools/inputs/terrain_surface_v2.json` 的逐图摘要。它同时绑定历史路径清单与绘画源输入。重建必须核对每个文件的内容、引用、矩形及 LOD，不能用改写历史清单来接受画面变化。

`compare_terrain_rebuild.mjs --declarations` 检查两份清单完整性和源输入身份。正式构建在烘焙后运行不带该参数的比较，逐个验证 35,664 个分块及几何。复核早期烘焙包可指定 `--historical --generated <目录>`。修改地图源或编码参数需要单独评审其预期变化。

`tools/ci_windows.ps1` 固定执行打包目录安全、发布/回滚/锁及候选锁恢复测试。含非 ASCII 的 PowerShell 脚本使用带 BOM 的 UTF-8，CI 同时检查语法和 Windows PowerShell 5.1 编码兼容性。候选验证使用操作系统独占文件句柄，进程异常结束后自动释放；临时调试引擎采用唯一文件名，旧临时文件不会被误认成正在运行的验证，也不纳入发行哈希清单。


## 8. 原生模拟计算库

普通构建使用 LFS 中已校验的 `simulation/native/bin/ChibiSimulationMath.dll`，不要求玩家或日常构建机安装 C++ 编译器。修改原生算法时，先用 MSVC 2019 x64 与 CMake 运行 `python tools/native/sim_math/build.py`；依赖归档及 SHA-256 固定在 `dependency-lock.json`，生成目录位于 `_work/sim-math`。随后重新生成规则与资源清单，运行后端对照及未修改的确定性基线。详细步骤见[原生后端构建说明](../../tools/native/sim_math/README.md)。

暂存清单包含该库及 Godot C++ MIT 许可证。Godot 将库复制到发行 EXE/PCK 旁，原生依赖检查同时读取媒体和模拟库声明，缺库或额外库均拒绝；许可证复制到 `licenses/simulation-math/`，跟随产物哈希清单。源码身份与 DLL 中嵌入的指纹不一致时记录错误并保留脚本回退，不能把回退运行报告为原生性能结果。

独立候选验收的性能门禁默认使用经过哈希校验的正式导出模板，支持发行目录的根 DLL 布局。候选若选择记录机器验收结果，必须有连续三轮通过的标准性能证据；任一轮失败即停止生成通过证据。该门禁只属于独立验收，不改变构建或打包要求，也不更改 `dirty=false` 的发布要求。压力实时性结果独立记录。
