<p align="center"><img src="Assets/AppIcon.png" width="136" alt="黑猫伸爪推着一团金色毛线"></p>
<h1 align="center">猫猫光标</h1>

> **隐私声明**
>
> 猫猫光标是一款本地光标动画工具，不提供远程控制功能，也不会让他人通过它访问你的电脑。应用只在本机处理鼠标位置、点击和滚动信息，用来显示动画和标记点击位置。应用不会将鼠标轨迹保存到磁盘或上传。


<p align="center">一只追着鼠标跑的小猫，住在 Windows 系统托盘或 macOS 菜单栏。</p>
<p align="center"><a href="https://github.com/SpaceX-Vision/CatCursor/releases/latest">下载最新版</a> · <a href="#从源码构建">从源码构建</a> · <a href="LICENSE">MIT 许可</a></p>

移动鼠标，小猫会追着红点走，离得远了就跑起来。停一会儿，它会坐下、趴下，最后睡着。**红点中心就是点击位置**，不用等小猫追上来。

## 下载和安装

| 系统 | 下载 | 运行要求 |
| --- | --- | --- |
| Windows | [CatCursor-Windows-x64.zip](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-Windows-x64.zip) | Windows 10 2004 或更新版本、Windows 11，x64，需 WebView2 运行时 |
| macOS | [CatCursor-macOS-arm64.zip](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-macOS-arm64.zip) | Apple 芯片，macOS 14 或更新版本 |

### Windows

1. 解压压缩包，双击 `CatCursor.exe`。应用自带 .NET。若提示缺少 WebView2，请安装 [Microsoft Edge WebView2 Evergreen 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)。
2. 右键单击任务栏通知区域的猫咪图标，选择黑猫、橘猫或小、中、大三档尺寸。找不到图标时，展开隐藏的托盘图标。
3. 双击托盘图标即可暂停或继续。要关闭程序，右键选择「退出」。

应用未进行代码签名。若 Windows 显示安全提示，请确认下载来源，并用 PowerShell 在下载目录运行 `Get-FileHash .\CatCursor-Windows-x64.zip`，与发布页的 SHA-256 核对。

**恢复系统指针**　程序会临时替换当前会话中的常用系统指针，拖动时隐藏红点。暂停或退出会重新加载当前指针方案。任务管理器里的第二个 CatCursor 进程负责在主程序意外退出时恢复指针。如果两个进程同时被终止，按 Win + R，输入 `main.cpl`，在「指针」选项卡重新应用原方案。也可以在程序所在目录打开 PowerShell，运行以下命令。

```powershell
.\CatCursor.exe --restore
```

### macOS

1. 在 [Releases](https://github.com/SpaceX-Vision/CatCursor/releases/latest) 下载 `CatCursor-macOS-arm64.zip`。预编译版适用于运行 macOS 14 或更新版本的 Apple 芯片 Mac。
2. 解压后把「猫猫光标.app」拖到「应用程序」，双击打开。
3. 点击菜单栏的猫咪图标，选择黑猫或橘猫，以及小、中、大三种尺寸。应用不显示 Dock 图标。
4. 想降低占用时，勾选「低占用模式（60 帧）」。动画绘制和指针采样都会限制在约 60 Hz，取消勾选可恢复最高 120 Hz。选择会在下次启动时保留。

发布包使用临时签名，未经 Apple 公证。若 macOS 阻止打开，请先核对发布页的 SHA-256，或从源码构建。可在终端运行 `shasum -a 256`，在命令后加空格并拖入压缩包，再按回车。

#### 与 UU 远程等软件的兼容性

旧版猫猫光标会持续隐藏 macOS 系统指针。这种做法可能与远程桌面软件的指针同步发生冲突，导致你从另一台设备通过 UU 远程操作 Mac 时，**能点击，却无法移动光标**。

从 v1.2.0 起，猫猫光标会在本机判断鼠标事件来自哪个应用，并检查 UU 远程是否显示了全屏控制窗口。检测到远程操作时，猫猫光标会停止隐藏系统箭头，猫咪和红点仍会跟随鼠标。这个判断不需要读取屏幕画面。

仅在后台运行 UU 远程不会触发兼容模式。远程操作结束后，移动 Mac 的鼠标或使用触控板即可恢复自动隐藏。如果你使用的远程桌面软件未被识别，可在猫咪菜单中勾选「始终保留系统指针」。

## 和小猫互动

| 操作 | 效果 |
| --- | --- |
| 单击左键、右键或中键 | 小猫用对应的爪子拍一下 |
| 按住左键拖动 | 红点暂时隐藏，小猫推起毛线球。松手后红点立即恢复，毛线球滚动淡出 |
| 滚动或快速来回移动鼠标 | 看看小猫会做什么动作 |
| 悬停在托盘或菜单栏图标上 | 查看近期动画帧率和最长帧间隔 |

需要精确选字或调整窗口时，在菜单中暂停并恢复系统指针。选择「恢复猫猫光标」即可继续。退出应用也会恢复系统指针。

## 工作方式与隐私

Windows 版使用 WPF 和 WebView2，在本地处理鼠标位置、按键和滚轮事件，与 Mac 版共用 `Resources/` 中的动画。透明窗口允许鼠标事件穿透。程序不保存或上传鼠标轨迹，不写入系统指针方案。设置和 WebView2 用户数据存放在 `%LOCALAPPDATA%\CatCursor`。自绘指针、独占全屏应用或安全桌面可能仍显示原指针。

以下说明适用于 macOS 版。

Swift 和 AppKit 负责菜单、指针位置和透明窗口，WebKit 在本地绘制猫咪与毛线球。窗口允许鼠标事件穿透，文件拖动、文字选择仍由下方应用处理。应用离线运行，不记录鼠标轨迹到磁盘，不上传数据，不修改系统文件。

指针更新目标最高 120 Hz，实际动画帧率随屏幕和系统负载变化。后台隐藏指针与高刷动画使用非公开系统接口，系统升级后可能回退到系统箭头或较低帧率。部分全屏应用可能短暂显示原指针。

## 从源码构建

### Windows 构建

安装 .NET 8 SDK 和 WebView2 运行时，在项目根目录用 PowerShell 运行以下命令。构建脚本会生成 `dist/CatCursor-Windows-x64.zip` 并显示 SHA-256。

```powershell
.\Windows\build.ps1
```

退出正在运行的猫猫光标，再运行自测。自测模拟按键、滚动与拖动，检查透明层和鼠标穿透设置，不替换系统指针。退出码 0 表示通过，日志位于 `%LOCALAPPDATA%\CatCursor\test.log`。

```powershell
(Start-Process .\dist\windows\CatCursor.exe -ArgumentList '--self-test' -Wait -PassThru).ExitCode
```

### macOS 构建

安装 Xcode 或包含 Swift 的命令行工具，在项目根目录运行以下命令。

```sh
zsh build.sh
open "dist/猫猫光标.app"
```

构建脚本使用本机架构，在 `dist/` 中生成应用和压缩包，无需开发者证书。先退出正在运行的猫猫光标，再分别运行以下命令测试指针恢复和模拟拖拽帧率。测试结束后应用会自动退出。

```sh
"dist/猫猫光标.app/Contents/MacOS/CatCursor" --self-test
"dist/猫猫光标.app/Contents/MacOS/CatCursor" --benchmark-drag
```

## 更新日志

### v1.2.0 · macOS 远程桌面兼容性修复与低占用模式

- 修复旧版隐藏系统指针时与 UU 远程的冲突。远程操作期间保留系统箭头、猫咪和激光红点，已验证移动、单击和拖拽。
- 新增「始终保留系统指针」，供无法自动识别的远程工具使用。
- 新增「低占用模式（60 帧）」，减少动画绘制和指针采样，合并重复拖动事件。暂停时停止刷新。
- Windows 版沿用 v1.1.0 的安装包，无需重新下载。

### v1.1.0 · Windows 版

- 新增 Windows x64 托盘版、指针恢复机制和双平台安装说明。

### v1.0.0 · macOS 首发

- 支持黑猫和橘猫、三档大小、红点定位、拖动毛线球和菜单栏暂停。
