# 从源码打包与发布

本文按 Windows 环境说明源码准备、构建、版本安装与回滚。以下命令均在仓库根目录执行。

构建、安装和分卷只负责编译、导入导出与资源打包，不启动游戏执行实机测试。实机回归、确定性和性能验收是独立的可选环节，不参与打包或发布的准入门禁。

## 1. 准备源码和运行素材

首次获取项目：

```powershell
git lfs install
git clone <仓库地址>
Set-Location <仓库目录>
git lfs pull
```

已有工作区时，进入包含 `tools`、`godot` 和 `LICENSE` 的项目根目录，准备好本次要发布的源码与素材。正式构建使用该 Git 提交中的项目文件，LFS 运行素材按该提交中的指针校验，地形从声明的输入生成。构建清单记录 Git 提交和工作区状态。

标准打包使用仓库内的关卡 JSON、规则表及 Git LFS 运行素材，不需要原始光盘、REA、研究工具或绘画母版。

## 2. 准备构建工具

| 工具 | 放置方式 |
|---|---|
| Node.js 22 | 加入 PATH，可直接执行 `node` |
| PowerShell 5.1 或 7 | 使用 `powershell` 或 `pwsh` |
| Godot 4.7.2 Windows x86_64 | 将下列引擎文件放在仓库根目录（或通过 `CHIBI_GODOT_ENGINE`/PATH 提供同版引擎） |
| Godot 同版本 Windows x86_64 导出模板 | 安装到用户模板目录，或设置 `CHIBI_GODOT_TEMPLATES` |
| .NET Framework 4 C# 编译器 | Windows 的 `Microsoft.NET/Framework64/v4.0.30319/csc.exe`，用于生成启动器 |

引擎文件名：

```text
Godot_v4.7.2-stable_win64.exe
```

若模板放在自定义目录，在当前 PowerShell 窗口中设置：

```powershell
$env:CHIBI_GODOT_TEMPLATES = 'D:\Tools\Godot\export_templates\4.7.2.stable'
```

该目录包含 `windows_release_x86_64.exe` 等 Windows 模板文件。构建会将所需模板放入隔离的 `_work/build/roaming` 中。

## 3. 构建候选包

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_release.ps1 -SkipData -NoPublish
```

使用 PowerShell 7 时，可把 `powershell` 换成 `pwsh`。

脚本依次完成：

1. 创建隔离的临时目录与用户目录。
2. 读取已有 `godot/chibi_remake/data/*.json` 和运行资源清单。
3. 将源码、规则、UI、图集、音视频及原生扩展暂存到 `_work/build/stage-<构建ID>`。
4. 从版本化地形源输入重建或命中缓存，保留既有编码顺序，并合并重复内容。
5. 复用未变化的地形和 Godot 导入结果。暂存工程仍由 Godot 扫描，变化或缺失的资源重新导入。
6. 按 `Windows HD Art` 导出预设生成 EXE、独立 PCK 与配套 DLL。
7. 写入 `portable.txt`，补齐原生库声明文件，并生成只描述构建产物的 `build-manifest.json`（`verification="build-only"`）。

构建不会运行 `verify_candidate.ps1`、地图实机加载、回归、基线、存档测试或性能测试，也不会生成 `verification.json` 和 `ChibiAcceptance.testpack`。

成功后终端输出：

```text
Built candidate: D:\项目目录\_work\build\candidate-<构建ID>
```

请保留此处输出的准确目录。候选目录至少包含：

```text
candidate-<构建ID>/
├── ChibiRTS.exe
├── ChibiRTS.pck
├── portable.txt
├── build-manifest.json
├── export.log
├── *.dll
└── licenses/ffmpeg/
```

`-NoPublish` 只生成候选包，不改变 `release/current.json`。

过场素材：35 个 MP4 与 12 个共享 AVI 放在 `godot/chibi_remake/media/videos/`，**不进入 Git/LFS**，打包时随发布包分发；缺视频时运行时跳过播放。音乐、音效与美术由 Git LFS 跟踪。来源、自制方法与逐关时间点见 `docs/95-legal/01-legal.md` §7。

## 4. 安装为正式版本

将命令中的候选路径替换为上一步实际输出：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\publish_release.ps1 `
  -Executable 'D:\项目目录\_work\build\candidate-<构建ID>\ChibiRTS.exe'
```

发布脚本将运行产物复制到新的 `release/versions/<版本>`，随包写入构建清单，然后原子替换 `release/current.json`。此前的指针保存为 `release/current.json.bak`。旧版本目录与构建清单保留，已有的独立验收摘要按原样保留，运行日志留在候选目录。

构建和发布分开执行时，不要在两步之间更改候选包的 EXE、PCK、DLL 或声明文件；发布过程会根据构建清单确认文件仍为同一套产物。

## 5. 使用发布入口

```powershell
.\release\ChibiRTS.exe
```

该文件是启动器，读取 `current.json` 并进入当前版本。正在运行的游戏继续使用原版本，关闭后重新启动才使用新版本。

交付时携带完整的 `release` 目录，或携带某一个完整版本目录。EXE、同名 PCK、DLL 和 `licenses` 必须一起保留。

## 6. 常用命令变体

直接完成构建并安装正式版本：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_release.ps1 -SkipData
```

只生成候选包、不改变当前版本：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_release.ps1 -SkipData -NoPublish
```

需要从本地生产输入重新导出关卡时，准备好 `_work/iso/MEDS/*.MED` 及相关数据导入素材，然后去掉 `-SkipData`：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_release.ps1 -NoPublish
```

日常源码或 UI 修改使用 `-SkipData` 即可。暂存目录每次单独创建，资源导入自动完成。

## 7. 产物位置与回滚

```text
release/
├── ChibiRTS.exe                 统一启动器
├── current.json                 当前版本指针
├── current.json.bak             上一版本指针
└── versions/<时间>_<提交>_<ID>/
    ├── ChibiRTS.exe
    ├── ChibiRTS.pck
    ├── *.dll
    ├── licenses/
    ├── LICENSE
    ├── NOTICE.md
    ├── release-info.json        提交、构建时间、发布时间及产物哈希
    └── build-manifest.json      构建清单（日志不随包）
```

恢复上一版本指针：

```powershell
$releaseRoot = (Resolve-Path '.\release').Path
$rollbackTemp = Join-Path $releaseRoot 'current.rollback.tmp'
Copy-Item -LiteralPath (Join-Path $releaseRoot 'current.json.bak') -Destination $rollbackTemp
[IO.File]::Replace($rollbackTemp, (Join-Path $releaseRoot 'current.json'), (Join-Path $releaseRoot 'current.rollback.bak'), $true)
```

回滚后从统一启动器重新进入游戏。无需删除或覆盖任何版本目录。

## 8. 本地试玩与发布打包

GitHub Actions 的 `ci` 工作流检查静态契约、语法、引擎启动和存档续跑。Windows 发布安全回归入口为 `tools/ci_windows.ps1 -ReleaseSafetyOnly`。安装、分卷和上传在本地执行，实机性能验收独立按需运行。统一入口 `tools/release.ps1` 提供 `preview` 与 `release` 两个模式。

```powershell
# 试玩：构建并安装到 release/versions，允许未提交改动
powershell -NoProfile -ExecutionPolicy Bypass -File tools/release.ps1 -Mode preview

# 查看当前指针指向的版本
powershell -NoProfile -ExecutionPolicy Bypass -File tools/release.ps1 -Mode preview -SkipBuild

# 在准备发布的提交上创建标签并推送到 origin（仅在标签尚未创建时执行）
git tag -a v0.1.10 -m 'Release v0.1.10'
git push origin refs/tags/v0.1.10

# 构建并分卷，要求远程标签匹配构建提交
powershell -NoProfile -ExecutionPolicy Bypass -File tools/release.ps1 -Mode release -Tag v0.1.10

# 已有干净版本只重新分卷
powershell -NoProfile -ExecutionPolicy Bypass -File tools/release.ps1 -Mode release -SkipBuild -Tag v0.1.10
```

- `preview` 允许 `dirty=true`，构建完成后写入 `release/versions/<时间>_<提交>_<ID>` 并切换 `release/current.json`；双击 `release\ChibiRTS.exe` 即可试玩本次构建。
- `release` 要求干净工作区，且 `origin` 上的 `-Tag` 必须指向本次构建提交。分卷只使用构建清单中的交付文件和固定的许可证、发布元数据。分卷和校验全部成功后才替换 `dist/package`，新构建随后切换本地版本指针。发布说明与分卷保存在同一个目录。每个资产小于 1 GiB。
- 发布资产采用扁平命名，避免 GitHub 资产名不能含路径。手动上传：
- `dist/archive` 不属于上述自动发布链路；它保存手工制作的 7z 分卷归档（当前为 `ChibiRTS_v0.1.6_Windows_x64.7z.001`–`.003` 及校验/解压说明），不属于 `cleanup_project.ps1` 的自动清理目标，也不是可重复生成的发布清单资产。

```powershell
# 使用 release.ps1 输出的 UPLOAD 命令。该命令显式指定 origin 对应仓库及 --verify-tag。
```

下载包后先运行 `join-release.ps1` 合并并校验，再启动 `ChibiRTS.exe`。

## 9. 存档、验收包与签名

当前构建只读取新版 v1 存档。旧开发档不自动迁移，格式或规则不兼容时在读取界面显示“格式不支持或数据无效”。损坏主档与可用备份分别保留，清理隔离文件需要在存档界面确认。

构建候选不含 `verification.json` 和 `ChibiAcceptance.testpack`；安装和分卷只校验构建清单、产物哈希、依赖与声明。需要单独做实机验收时，可对已构建候选运行：

```powershell
powershell -NoProfile -File tools/verify_candidate.ps1 -Executable '<候选目录>\ChibiRTS.exe'
```

脚本会从对应构建暂存目录生成独立的 `ChibiAcceptance.testpack`，用实际 EXE 加载全部地图，再运行发行回归、确定性基线、存档隔离测试与连续三轮标准性能检查；结果写入 `_work/candidate-smoke/` 和候选的 `verification.json`。手工提供其他暂存目录时加 `-StageDirectory`。验收结论只记录在该候选的清单中（`verification="candidate-smoke"`），不是构建、安装或分卷的前置条件，也不随默认发布版本分发。

构建从 `project.godot` 取得 Windows 文件版本。默认分卷状态为未签名。维护者提供发布证书后，可为分卷校验清单生成分离签名，并用可信的证书指纹核验。

```powershell
pwsh -NoProfile -File tools/sign_release_checksums.ps1 -ChecksumFile dist/package/SHA256SUMS.txt -Thumbprint <发布证书指纹>
pwsh -NoProfile -File tools/sign_release_checksums.ps1 -ChecksumFile dist/package/SHA256SUMS.txt -Thumbprint <可信发布证书指纹> -Verify
```
