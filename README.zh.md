<p align="center">
  <img src="assets/cmdchest.png" alt="Cmdchest logo" width="160" height="160">
</p>

<h1 align="center">Cmdchest</h1>

<p align="center"><strong>一次点击。297 个 Windows 工具。12 种语言。</strong><br>
一个本机 Windows 工具箱，可修复、清理、保护和调整您的 PC — 无需安装、无需遥测、无需猜测。</p>

<p align="center">
  <a href="README.ar.md">العربية</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.zh.md">简体中文</a> ·
  <a href="README.hi.md">हिन्दी</a> ·
  <a href="README.pt.md">Português</a> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.ja.md">日本語</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6?style=flat-square">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-PowerShell%20%2B%20WPF-2B59E0?style=flat-square">
  <img alt="Tools" src="https://img.shields.io/badge/tools-297-16A394?style=flat-square">
  <img alt="Languages" src="https://img.shields.io/badge/languages-12-7B5CE0?style=flat-square">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-2A9D6B?style=flat-square">
</p>

<p align="center">
  <img src="assets/screenshot.png" alt="Cmdchest 主窗口：左侧是分类列表，中间是工具卡片，底部是实时输出控制台" width="860">
</p>

---

## Cmdchest是什么？

Cmdchest 是一款单一的 Windows 桌面应用程序，它将 **297 种精心挑选的维护工具**放在一个干净、可搜索的窗口中。您无需在控制面板页面、注册表路径和随机论坛上找到的长命令中寻找，而是选择一张卡，按**运行**，然后实时观看结果。

每个工具都被编写为真实、透明的命令。您可以在卡上读取、复制或将其导出为 `.bat` 文件。没有什么是隐藏的。

## 为什么它脱颖而出

- **18 个类别的 297 种工具** — 修复、磁盘、网络、清理、安全、膨胀、调整、应用程序、文件、备份、生产力、电源等。
- **内置安全模型** — 每个工具都标记为安全、小心或有风险。有风险的工具要求确认、显示注释，并且通常提供撤消工具。可选的还原点在更改之前提供保护。
- **真正的管理员处理** — Cmdchest 在启动时请求管理员权限，如果您拒绝，则通过一键重新启动按钮退回到清晰的只读模式。
- **实时输出控制台** — 长时间运行的工具实时流式传输其输出，带有经过计时器、进度条、停止按钮、复制、清除和日志导出。
- **收藏夹和自定义命令** — 固定您使用的工具，添加您自己的命令，并将您的收藏夹导出为便携式 `.bat` 菜单。
- **12 种语言，完全从右到左支持** — 英语、阿拉伯语、西班牙语、法语、德语、中文、印地语、葡萄牙语、俄语、日语、印度尼西亚语和土耳其语。
- **零依赖性，零遥测** - 一个小型可执行文件，设计为离线，没有任何电话回家。
- **社区调整，清晰标记** - 可选的第三方调整标有其来源，并且可以完全隐藏。

## 特色导览

| 类别 | 它给你什么 |
| --- | --- |
| 快速修复 | 最常见的 Windows 问题，一键解决 |
| 窗户维修 | DISM、SFC、还原点、打印机、音频、启动配置 |
| 磁盘和存储 | 驱动器运行状况、错误扫描、TRIM/碎片整理、空间分析 |
| 网络和互联网 | DNS、Winsock、代理重置、ping、跟踪路由、Wi-Fi 密码 |
| 清理和速度 | 临时文件、启动应用程序、内存/CPU 占用、电源计划 |
| 安全和隐私 | Defender、防火墙、BitLocker、端口、帐户、主机阻止 |
| 膨胀和隐私 | 删除预装的应用程序，禁用遥测、广告、召回、副驾驶 |
| Windows 调整 | 资源管理器、任务栏、性能调整 - 每个都带有撤消功能 |
| 系统信息和健康状况 | 硬件摘要、电池/能源报告、可靠性日志 |
| 应用程序（winget） | 更新、搜索、安装和导出您的应用程序列表 |
| 文件和文件夹 | 排序、存档、重复数据删除、批量重命名、zip、计划备份 |
| Windows 工具和设置 | 每个管理控制台和设置页面的直接快捷方式 |
| 生产力和功率 | 笔记、计时器、工作区启动器、关机、睡眠、锁定 |

## 开始使用

1. 从该存储库下载 **`Cmdchest.exe`**。
2. 双击它并接受管理员提示。
3. 找到一个工具，按 **运行**，然后读取实时输出。

Windows SmartScreen 可能会警告新的、未签名的可执行文件。选择**更多信息→仍然运行**。

更喜欢剧本？运行 `Launch_Cmdchest.bat` 或：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\Cmdchest.ps1
```

## 它是如何建造的

```
Cmdchest.exe (C# launcher, embedded icon + version info)
   └─ extracts payload once to %LOCALAPPDATA%\Cmdchest\app
        ├─ Cmdchest.ps1        PowerShell + WPF application (UI, catalog, runner)
        ├─ locales/*.json      Translation packs (10 machine-assisted locales)
        ├─ cmdchest.ico        Application icon
        └─ cmdchest-transparent.png
```

- **UI：** WPF 具有自定义 XAML 布局、基于卡片的目录、深色侧边栏、风险颜色系统、RTL 切换。
- **引擎：** PowerShell 5.1 — `System.Diagnostics.Process` 具有异步输出队列、实时流式传输、进程树停止。
- **本地化：** 内置英语和阿拉伯语；其他语言是在运行时加载的数据驱动的 JSON 包，每个字符串回退到英语。
- **目录：** 紧凑的特定于域的 `T` 帮助程序注册每个工具的名称、描述、命令、运行模式、风险、计时、注释、提示和撤消。
- **导出：** 工具可以作为独立的 `.bat` 文件发出（包括长脚本的 PowerShell `-EncodedCommand` 包装）。
- **资产：** 徽标处理为透明的应用内标记和多尺寸 `.ico`。

### 从源代码构建

```powershell
# 1. Rebuild the executable (uses the .NET Framework C# compiler)
python build\build_exe.py

# 2. Optional: regenerate locale packs
$env:CMDOUT_STRINGS="$PWD\build\strings.json"
powershell -NoProfile -ExecutionPolicy Bypass -File Cmdchest.ps1 -NoElevate -DumpStrings
python build\translate.py
```

## 对于招聘人员和招聘经理

Cmdchest 是端到端产品工程的紧凑展示：

- **系统思考** — 流程编排、提升、UAC 回退、安全流程树终止、stdout/stderr 处理。
- **安全心态** — 明确的风险层、确认门、恢复点、撤消路径、无网络调用或遥测、透明命令。
- **产品和用户体验工艺** — 297 种工具分为 18 个类别、实时控制台、搜索、收藏夹、自定义命令、可访问的风险图例。
- **国际化** — 12 种语言，包括 RTL 布局、数据驱动的语言环境包、优雅的回退。
- **打包和交付** - 一种本机启动器，嵌入有效负载和图标，按需提取，并作为一个可执行文件发布。

## 执照

麻省理工学院 — 参见 [LICENSE](LICENSE)。
