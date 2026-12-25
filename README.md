<p align="center"><img src="Assets/AppIcon.png" width="136" alt="黑猫伸爪推着一团金色毛线"></p>
<h1 align="center">猫猫光标</h1>
<p align="center">一只追着鼠标跑的 macOS 菜单栏小猫。</p>
<p align="center"><a href="https://github.com/SpaceX-Vision/CatCursor/releases/latest">下载最新版</a> · <a href="#从源码构建">从源码构建</a> · <a href="LICENSE">MIT 许可</a></p>

移动鼠标，小猫会追着红点走，离得远了就跑起来。停一会儿，它会坐下、趴下，最后睡着。**红点中心就是点击位置**，不用等小猫追上来。

## 安装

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
| 悬停在菜单栏猫咪图标上 | 查看近期动画帧率和最长帧间隔 |

需要精确选字或调整窗口时，打开菜单选择「暂停并恢复系统光标」。选择「恢复猫猫光标」即可继续。退出应用也会恢复系统指针。

## 工作方式与隐私

Swift 和 AppKit 负责菜单、指针位置和透明窗口，WebKit 在本地绘制猫咪与毛线球。窗口允许鼠标事件穿透，文件拖动、文字选择仍由下方应用处理。应用离线运行，不记录鼠标轨迹到磁盘，不上传数据，不修改系统文件。

指针更新目标最高 120 Hz，实际动画帧率随屏幕和系统负载变化。后台隐藏指针与高刷动画使用非公开系统接口，系统升级后可能回退到系统箭头或较低帧率。部分全屏应用可能短暂显示原指针。

## 从源码构建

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
