<p align="center"><img src="Assets/AppIcon.png" width="136" alt="黑猫伸爪推着一团金色毛线"></p>
<h1 align="center">猫猫光标</h1>
<p align="center">一只追着鼠标跑的小猫，住在 Windows 系统托盘或 macOS 菜单栏。</p>
<p align="center"><a href="https://github.com/SpaceX-Vision/CatCursor/releases/latest">下载最新版</a> · <a href="#从源码构建">从源码构建</a> · <a href="LICENSE">MIT 许可</a></p>

移动鼠标，小猫会追着红点走，离得远了就跑起来。停一会儿，它会坐下、趴下，最后睡着。**红点中心就是点击位置**，不用等小猫追上来。

### Windows 1.3.0 更新

- 高速移动鼠标时，小猫会连续平滑追随，不再瞬移或出现明显跳帧。
- 如果鼠标移动过快，小猫连续 2 秒完全追不上，它会原地进入「无语」状态：两只眼睛变成水平横线，头顶三个带白色描边的黑点依次出现，组成省略号后一起淡出并循环。
- 鼠标停下，或出现点击、滚轮、快速左右划动等新动作时，小猫会平滑退出无语并继续追逐；原有的开心、旋转等动作也可以打断无语状态。
- 修复存在普通窗口或关闭窗口后，无法直接选择、双击、右键或拖拽桌面图标的问题。WebView2 的透明渲染窗口现在会完整穿透鼠标。

## 下载和安装

| 系统 | 下载 | 运行要求 |
| --- | --- | --- |
| Windows | [CatCursor-Windows-x64.zip](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-Windows-x64.zip) | Windows 10 2004 或更新版本、Windows 11，x64，需 WebView2 运行时 |
| macOS | [CatCursor-macOS-arm64.zip](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-macOS-arm64.zip) | Apple 芯片，macOS 14 或更新版本 |

### Windows

1. 解压压缩包，双击 `CatCursor.exe`。应用自带 .NET。若提示缺少 WebView2，请安装 [Microsoft Edge WebView2 Evergreen 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)。
2. 右键单击任务栏通知区域的猫咪图标，选择黑猫、橘猫或小、中、大三档尺寸。找不到图标时，展开隐藏的托盘图标。
3. 双击托盘图标即可暂停或继续。要关闭程序，右键选择「退出」。

只有当前鼠标位置使用外观确实不同的第三方应用自定义指针时，覆盖层才会自动收起并恢复原指针。Windows 标准指针以及外观一致的输入框 I 型文本光标不会触发收起；即使全屏或暂时隐藏鼠标也不会。鼠标移到窗口外、Alt+Tab 切回标准指针后，小猫会从离光标最近的屏幕角落外扑回来。

鼠标静止 2 秒后小猫会先坐下。右键托盘图标选择「入睡时间」，可以设置在坐下后再过 1 到 60 秒才进入睡觉状态；默认坐下后再等 1 秒。

等待入睡期间会按设置时间穿插坐姿舔爪和挠耳朵：

- 小于 5 秒：不触发。
- 5 到 9 秒：随机触发舔爪或挠耳朵一次。
- 10 秒以上：每个完整的 10 秒区间内随机触发一次。
- 同一个动画最多连续出现两次，之后必定切换为另一个。
- 到入睡时间时如果动画还没结束，会等动画完成并回到坐姿，再进入趴下和睡觉。
- 动画结束后使用约 0.4 秒平滑过渡回当前坐姿，避免直接闪回。

如果 Windows 或全屏程序把红点指针重置成普通指针，应用会自动检测并重新应用红点。

应用未进行代码签名。若 Windows 显示安全提示，请确认下载来源，并用 PowerShell 在下载目录运行 `Get-FileHash .\CatCursor-Windows-x64.zip`，与发布页的 SHA-256 核对。

**恢复系统指针**　程序会临时替换当前会话中的常用系统指针，拖动时隐藏红点。暂停或退出会重新加载当前指针方案。任务管理器里的第二个 CatCursor 进程负责在主程序意外退出时恢复指针。如果两个进程同时被终止，按 Win + R，输入 `main.cpl`，在「指针」选项卡重新应用原方案。也可以在程序所在目录打开 PowerShell，运行以下命令。

```powershell
.\CatCursor.exe --restore
```

### macOS

1. 在 [Releases](https://github.com/SpaceX-Vision/CatCursor/releases/latest) 下载 `CatCursor-macOS-arm64.zip`。预编译版适用于运行 macOS 14 或更新版本的 Apple 芯片 Mac。
2. 解压后把「猫猫光标.app」拖到「应用程序」，双击打开。
3. 点击菜单栏的猫咪图标，选择黑猫或橘猫，以及小、中、大三种尺寸。应用不显示 Dock 图标。

发布包使用临时签名，未经 Apple 公证。若 macOS 阻止打开，请先核对发布页的 SHA-256，或从源码构建。可在终端运行 `shasum -a 256`，在命令后加空格并拖入压缩包，再按回车。

## 和小猫互动

| 操作 | 效果 |
| --- | --- |
| 单击左键、右键或中键 | 小猫用对应的爪子拍一下 |
| 按住左键拖动 | 红点暂时隐藏，小猫推起毛线球。松手后红点立即恢复，毛线球滚动淡出 |
| 滚动或快速来回移动鼠标 | 看看小猫会做什么动作 |
| 悬停在托盘或菜单栏图标上 | 查看近期动画帧率和最长帧间隔 |

需要精确选字或调整窗口时，在菜单中暂停并恢复系统指针。选择「恢复猫猫光标」即可继续。退出应用也会恢复系统指针。

## 工作方式与隐私

Windows 版使用 WPF 和 WebView2，在本地处理鼠标位置、按键和滚轮事件，与 Mac 版共用 `Resources/` 中的动画。WPF 窗口和 WebView2 的透明渲染层都会允许鼠标事件穿透，桌面图标与文件拖拽仍由 Explorer 处理。程序不保存或上传鼠标轨迹，不写入系统指针方案。设置和 WebView2 用户数据存放在 `%LOCALAPPDATA%\CatCursor`。自绘指针、独占全屏应用或安全桌面可能仍显示原指针。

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
