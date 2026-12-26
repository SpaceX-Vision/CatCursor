<p align="center"><img src="Assets/AppIcon.png" width="136" alt="黑猫伸爪推着一团金色毛线"></p>
<h1 align="center">猫猫光标</h1>

> **隐私声明**
>
> 猫猫光标是一款本地光标动画工具，不提供远程控制功能，也不会让他人通过它访问你的电脑。应用只在本机处理鼠标位置、点击和滚动信息，用来显示动画和标记点击位置。应用不会将鼠标轨迹保存到磁盘或上传。

<p align="center">一只追着鼠标跑的小猫，住在 Windows 系统托盘或 macOS 菜单栏。</p>
<p align="center"><a href="https://github.com/SpaceX-Vision/CatCursor/releases/latest">下载最新版</a> · <a href="#从源码构建">从源码构建</a> · <a href="LICENSE">MIT 许可</a></p>

移动鼠标，小猫会追着指针走，离得远了就跑起来。停一会儿，它会坐下、趴下，最后睡着。使用激光红点时，**红点中心就是点击位置**，不用等小猫追上来。

## 关注我的抖音

<a href="Assets/douyin.jpg"><img src="Assets/douyin.jpg" width="180" alt="抖音二维码，扫码关注 @F-16C Viper"></a>

用抖音扫码关注 **@F-16C Viper**，也可以直接搜索抖音号 `Space_Shuttle`。

## 小黑盒讨论帖

**[欢迎大家来小黑盒讨论帖交流使用心得 →](https://api.xiaoheihe.cn/v3/bbs/app/api/web/share?h_camp=link&h_src=YXBwX3NoYXJl&link_id=9e2c7311d09b&new_post_share_style_v2=1)**

你更喜欢黑猫还是橘猫？来晒晒你的桌面，也欢迎留言告诉我，你还想看到小猫做什么动作。

## Windows v1.2.0 性能大幅提升

Windows 版改用 C++ 和 Win32，只更新小猫和毛线球所在的两个小窗口。与 v1.1.0 相比，同机连续移动测试中，**私有提交内存减少约 98%，CPU 占用降低约 96%**。运行时无需 WebView2 或 .NET。

| 同一条模拟鼠标路径 | v1.1.0 | v1.2.0 |
| --- | ---: | ---: |
| 私有提交内存 | 543.1 MiB | 9.4 MiB |
| 工作集之和 | 606.1 MiB | 29.6 MiB |
| CPU 占用（一个逻辑核心为 100%） | 77.8% | 3.1% |
| 进程数（含指针恢复进程） | 8 | 2 |

移动和互动最高 **60 FPS**，睡眠时降到 10 FPS，暂停后停止绘制。小猫保留追逐、拍爪、翻滚和推毛线球等动作。新版使用原模型预绘的多方向动画，转身和动作衔接与 Mac 版略有不同。

<details>
<summary>测试方法和 GPU 说明</summary>

在同一台 Windows x64 电脑上，两个版本分别注入相同的连续移动坐标，保留各自的刷新机制。启动约 6 秒后，对整个进程树每 0.5 秒采样一次，共 12 次。工作集之和可能重复计算共享页。结果为单机短测，实际占用随硬件、显示缩放和动作变化。

旧版进程树的 GPU 引擎忙碌时间合计约占采样时长的 20.1%。新版未检测到对应的进程 GPU 引擎计数器。该指标不含桌面窗口管理器，不能据此判断整卡利用率或声称 GPU 占用为零。

</details>

## 下载和安装

| 系统 | 下载 | 运行要求 |
| --- | --- | --- |
| Windows | [CatCursor-Windows-x64.zip](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-Windows-x64.zip) | Windows 10 2004 或更新版本、Windows 11，x64 |
| macOS | [CatCursor-macOS-arm64.zip](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-macOS-arm64.zip) | Apple 芯片，macOS 14 或更新版本 |

### Windows

1. **如果之前下载过 v1.2.0 附带的旧 Windows 包，请重新下载。** 退出旧版，解压后双击 `CatCursor.exe`。在文件属性的「详细信息」中可核对产品版本为 1.2.0。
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
3. 点击菜单栏的猫咪图标，打开「设置…」，在「宠物」中选择黑猫、橘猫、棕色小狗、巴哥犬、腊肠犬、金色仓鼠或灰兔。切换后立即生效，下次启动时保留选择。
   - 每种宠物都支持小、中、大三种尺寸。拖动「不透明度」滑块可将宠物调到 10% 至 100%，不影响红点和毛线球。
   - 应用不显示 Dock 图标。取消勾选「在菜单栏显示猫咪图标」即可隐藏菜单栏图标。**再次打开「猫猫光标.app」即可调出设置**，也可以在这里暂停、恢复或退出。
4. 新用户默认使用「系统指针（无红点）」，宠物跟随原生指针，保留选字、调整窗口大小等指针形状。也可选择「激光红点」或「系统指针和红点」。红点随鼠标事件更新，仍可能受窗口合成延迟影响。
5. 想降低占用时，勾选「低占用模式（60 帧）」。宠物的动画绘制和位置采样会限制在约 60 Hz，取消勾选可恢复最高 120 Hz。选择会在下次启动时保留。
6. 在菜单栏或设置窗口勾选「登录时自启动」，下次登录 Mac 时自动启动。若提示需要批准，请在系统设置的「登录项」中允许猫猫光标。取消勾选即可关闭自启动。

发布包使用临时签名，未经 Apple 公证。若 macOS 阻止打开，请先核对发布页的 SHA-256，或从源码构建。可在终端运行 `shasum -a 256`，在命令后加空格并拖入压缩包，再按回车。

#### 与 UU 远程等软件的兼容性

旧版猫猫光标会持续隐藏 macOS 系统指针。这种做法可能与远程桌面软件的指针同步发生冲突，导致你从另一台设备通过 UU 远程操作 Mac 时，**能点击，却无法移动光标**。

从 v1.2.0 起，猫猫光标会在本机判断鼠标事件来自哪个应用，并检查 UU 远程是否显示了全屏控制窗口。在「激光红点」模式下检测到远程操作时，猫猫光标会停止隐藏系统箭头，猫咪和红点仍会跟随鼠标。这个判断不需要读取屏幕画面。

仅在后台运行 UU 远程不会触发兼容模式。远程操作结束后，移动 Mac 的鼠标或使用触控板即可恢复自动隐藏。如果你使用的远程桌面软件未被识别，可在设置中选择「系统指针（无红点）」或「系统指针和红点」。

## 和小猫互动

| 操作 | 效果 |
| --- | --- |
| 单击左键、右键或中键 | 小猫用对应的爪子拍一下 |
| 按住左键拖动 | 红点暂时隐藏，小猫推起毛线球。松手后红点立即恢复，毛线球滚动淡出 |
| 滚动或快速来回移动鼠标 | 看看小猫会做什么动作 |
| 悬停在托盘或菜单栏图标上 | 查看近期动画帧率，Mac 版还显示最长帧间隔 |

需要精确选字或调整窗口时，在菜单中暂停并恢复系统指针。选择「恢复猫猫光标」即可继续。退出应用也会恢复系统指针。

## 工作方式与隐私

Windows 版使用 Win32 和 Windows 图像处理组件（WIC），按需解码动画帧。透明窗口允许鼠标事件穿透。应用只在本地处理鼠标事件，不保存或上传鼠标轨迹，不写入系统指针方案。猫咪颜色和尺寸保存在 `%LOCALAPPDATA%\CatCursor\preferences.txt`。自绘指针、独占全屏应用或安全桌面可能仍显示原指针。

以下说明适用于 macOS 版。

macOS 版使用 Swift、AppKit 和 Core Graphics。Swift 根据指针位置计算移动方向和动作，插值三维骨架和各部位的椭球参数，再通过投影、距离场融合和等值线提取绘制轮廓。宠物和毛线球各用一个小型透明窗口实时绘制。窗口允许鼠标事件穿透，文件拖动、文字选择仍由下方应用处理。应用离线运行，不记录鼠标轨迹到磁盘，不上传数据，不修改系统文件。

macOS 版的构建和运行都无需 WebKit、JavaScriptCore 或 Node.js。七种宠物共用六套骨架，黑猫和橘猫共用猫的动作。关键帧之间的插值、局部花纹和特效与旧版可能有差异。

指针更新目标最高 120 Hz，实际动画帧率随屏幕和系统负载变化。静止和睡眠时降低重绘频率。后台隐藏指针使用非公开系统接口，系统升级后可能回退到系统箭头。部分全屏应用可能短暂显示原指针。

## 从源码构建

### Windows 构建

安装 Visual Studio 2022（含 C++ 桌面开发工具及 Windows SDK）、Node.js 和 npm，在项目根目录用 PowerShell 运行以下命令。构建脚本会生成 `dist/CatCursor-Windows-x64.zip` 并显示 SHA-256。

```powershell
.\Windows\build.ps1
```

退出正在运行的猫猫光标，在可写目录运行以下命令。程序会模拟约 10 秒的移动、拖动和翻滚，将动画帧数、平均帧率和最短调度间隔写入当前目录的 `benchmark.txt`，不会替换系统指针。

```powershell
Start-Process .\dist\native\CatCursor.exe -ArgumentList '--benchmark' -Wait
Get-Content .\benchmark.txt
```

### macOS 构建

安装 Xcode 或包含 Swift 的命令行工具，在项目根目录运行以下命令。使用 Xcode 26 或更新版本时会编译分层应用图标，只有命令行工具时会生成带标准留白的 `.icns`。

```sh
zsh build.sh
open "dist/猫猫光标.app"
```

构建脚本使用本机架构，在 `dist/` 中生成应用和压缩包，无需开发者证书。构建后运行 `zsh Tests/run.sh` 可检查所有宠物的动作、原生绘制、毛线球物理和应用依赖。先退出正在运行的猫猫光标，再分别运行以下命令测试指针恢复和模拟拖拽帧率。测试结束后应用会自动退出。

```sh
"dist/猫猫光标.app/Contents/MacOS/CatCursor" --self-test
"dist/猫猫光标.app/Contents/MacOS/CatCursor" --benchmark-drag
```

#### 与原版对照测试

安装 Node.js 后可选运行 `zsh Tests/run.sh --reference`。它通过 `Resources/cat.js` 获取原版二次曲线路径，对照 Swift 输出的控制点和闭合轮廓。测试覆盖七种宠物、十四种动作的全部导出关键帧，每段动作的朝向旋转一周，另测三个固定角度与相位组合。两组路径都交由 Core Graphics 绘制，逐像素对比三档尺寸在 2× 下的本体与描边覆盖率。它不检查所有过渡帧、毛色、表情或特效。常规构建、运行和 `zsh Tests/run.sh` 都不调用 Node.js。

#### 动作数据来源

`Assets/Poses/` 保存从仓库已有的 `Resources/cat.js` 导出的关节坐标、部位形状和花纹参数，原版 [Cat Cursor](https://cat-cursor-xi.vercel.app/) 由 [Bitan Paul](https://x.com/bitan_builds) 创作。只有在更新原始动作数据时才需要用 Node.js 运行 `node Tools/export-poses.cjs`。仓库中的 JavaScript 还用于 Windows 资源制作和旧版 Windows 项目。原作者对动画资源的再分发许可尚待确认。

## 更新日志

### v1.2.0 · Windows 原生版性能大幅提升，macOS 改善远程桌面兼容性

- Windows 改用 C++ 和 Win32，动画上限为 60 FPS。同机连续移动测试中，私有提交内存由 543.1 MiB 降至 9.4 MiB。

- 修复旧版隐藏系统指针时与 UU 远程的冲突。远程操作期间保留系统箭头、猫咪和激光红点，已验证移动、单击和拖拽。
- 新增「始终保留系统指针」，供无法自动识别的远程工具使用。
- 新增「低占用模式（60 帧）」，减少动画绘制和指针采样，合并重复拖动事件。暂停时停止刷新。

### v1.1.0 · Windows 版

- 新增 Windows x64 托盘版、指针恢复机制和双平台安装说明。

### v1.0.0 · macOS 首发

- 支持黑猫和橘猫、三档大小、红点定位、拖动毛线球和菜单栏暂停。
