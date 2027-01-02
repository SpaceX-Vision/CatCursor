[简体中文](README.md) · **English**

**Artwork**　[@bitan_builds](https://x.com/bitan_builds)

<p align="center"><img src="Assets/AppIcon.png" width="136" alt="A black cat nudging a golden ball of yarn"></p>
<h1 align="center">CatCursor</h1>

> **Privacy**
>
> CatCursor draws an animated pet on your Mac. It has no remote control features and gives nobody access to your computer. Mouse position, clicks, scrolling, and output volume and mute changes are processed locally. The app never records audio, requests microphone access, or saves or uploads your mouse movements. It contacts GitHub at launch and once an hour to check for stable releases. These requests contain no mouse events, volume readings, or preferences.

<p align="center">A little cat that lives in your Mac menu bar and follows your pointer.</p>
<p align="center"><a href="https://github.com/SpaceX-Vision/CatCursor/releases/latest">Download</a> · <a href="#build-from-source">Build from source</a> · <a href="LICENSE">MIT license</a></p>

Move the mouse and your cat will chase the red dot. Stop and it will sit down, curl up, and fall asleep. **The center of the dot marks where you click**, even while the cat is catching up.

## Contents

- [Follow me on Douyin](#follow-me-on-douyin)
- [Community discussion](#community-discussion)
- [Download and install](#download-and-install)
  - [If Apple cannot verify CatCursor on first launch](#if-apple-cannot-verify-catcursor-on-first-launch)
  - [Install and configure](#install-and-configure)
- [Windows community projects](#windows-community-projects)
- [Remote desktop compatibility](#remote-desktop-compatibility)
- [Play with your pet](#play-with-your-pet)
- [How it works](#how-it-works)
- [Build from source](#build-from-source)
- [Changelog](#changelog)

## Follow me on Douyin

<a href="Assets/douyin.jpg"><img src="Assets/douyin.jpg" width="180" alt="Scan to follow @F-16C Viper on Douyin"></a>

Scan the code in Douyin to follow **@F-16C Viper**, or search for `Space_Shuttle`.

## Community discussion

**[Join the discussion on Xiaoheihe →](https://api.xiaoheihe.cn/v3/bbs/app/api/web/share?h_camp=link&h_src=YXBwX3NoYXJl&link_id=9e2c7311d09b&new_post_share_style_v2=1)**

Black cat or orange cat? Share your desktop and tell us what you would like your pet to do next.

## Download and install

CatCursor supports **macOS 14 or later** on Apple silicon and Intel Macs. Open the Apple menu and choose **About This Mac** to identify your processor.

| About This Mac | Download |
| --- | --- |
| Apple M-series chip | [Apple silicon (arm64)](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-macOS-arm64.zip) |
| Intel processor | [Intel (x86_64)](https://github.com/SpaceX-Vision/CatCursor/releases/latest/download/CatCursor-macOS-x86_64.zip) |

### If Apple cannot verify CatCursor on first launch

This release is ad hoc signed and has not been notarized by Apple. Click **Done** to dismiss the warning and keep the app.

1. Confirm the ZIP came from [this project's GitHub Releases](https://github.com/SpaceX-Vision/CatCursor/releases). In Terminal, type `shasum -a 256`, add a space, drag in the downloaded **ZIP file**, and press Return. Compare the entire hash with the SHA-256 listed for your version and processor.
2. **Only if you trust the source and the hashes match**, go to Apple menu → **System Settings → Privacy & Security**. Scroll to **Security** and click **Open** or **Open Anyway** next to **猫猫光标**.
3. Authenticate if prompted and confirm. The button is usually available for about an hour after a launch attempt. If it is missing, try opening **猫猫光标.app** from Applications again, then return to Privacy & Security.

Stop if the hashes differ or macOS says the app is damaged or will harm your computer. Leave system security protections enabled. [Apple’s instructions](https://support.apple.com/en-us/guide/mac-help/mh40616/mac)

### Install and configure

1. Quit any previous version from the menu bar.
2. Unzip the download, drag **猫猫光标.app** to Applications, and open it.
3. **Switch to English** by clicking the cat in the menu bar, opening **设置…** (Settings), and choosing **English** under **语言 / Language**. The default is Simplified Chinese. Your choice is saved.
4. Pick a pet from the menu and choose a size in Settings. If the yarn obscures text while you drag to select it, lower **Pet and Yarn Opacity** (10% to 100%). The red dot stays at full brightness.
5. **Laser Dot** is the default. Choose **System Pointer** or **System Pointer and Laser Dot** to keep the text and resize cursors. Users who previously kept the system pointer will see both.
6. Animation runs at up to 120 FPS, or 60 FPS in Low Power Mode. A sleeping pet runs at 10 FPS in either mode. Moving the mouse immediately restores the active limit.
7. **Open at Login** is off by default. macOS may ask you to approve it in System Settings. CatCursor has no Dock icon. If you hide the menu bar icon, reopen the app to access settings, pause, or quit.

**Updates** · Starting with v1.4.0, CatCursor checks for a stable release at launch and hourly while running. Choose **View Release on GitHub** to download the correct ZIP, quit the old version, and replace the app. **Remind Me Later** checks again in one hour.

## Windows community projects

| Author | Repository | Features |
| --- | --- | --- |
| [@snowmanwa](https://github.com/snowmanwa) | [ChasePaw](https://github.com/snowmanwa/ChasePaw) | Windows 10 version 2004 or later and Windows 11, with native x64 and ARM64 builds. Native real-time rendering with Rust + Win32 + Direct2D and no Electron, WebView2, or pre-rendered animation frames. Fifteen animated animals and seventeen original pointer themes, laser chasing and yarn-ball play, optional local baking or on-demand exact frame caching to reduce load, with Auto (up to 120 FPS), 60 FPS, and 30 FPS frame-rate limits. |
| [@ICLiuLi](https://github.com/ICLiuLi) | [Meowse · CatCursor](https://github.com/ICLiuLi/CatCursor4Win) | Windows 10 version 2004 or later and Windows 11 (x64). Standard mode runs at up to 60 FPS and slows down at rest. High-performance mode supports up to 120 FPS. The base edition includes black and orange cats. The full edition adds three breeds with distinct resting animations. |

This repository maintains and distributes the macOS app. Windows developers are welcome to [submit a README pull request](https://github.com/SpaceX-Vision/CatCursor/edit/main/README.md) to share their own projects.

**Only fully open-source projects qualify.** Provide public source code, an open-source license, and reproducible build instructions. Users must be able to build the complete app with the available code and assets. Binary-only releases, partial source drops, and projects requiring private core components do not qualify.

Follow the table format and include supported versions and key features. Link to the license and build instructions in your PR. Please report third-party issues to the corresponding maintainers.

## Remote desktop compatibility

Older versions continuously hid the system pointer. This could interfere with pointer synchronization in UU Remote and similar tools, leaving remote users able to click but unable to move the pointer.

Since v1.2.0, CatCursor checks the source of mouse events and the presence of the UU Remote overlay locally, without capturing screen images. During remote input it keeps the system pointer visible alongside the pet and the dot.

Running UU Remote in the background alone does not trigger this behavior. Move the local mouse or trackpad after the session to resume automatic hiding. For unrecognized remote tools, choose **System Pointer** or **System Pointer and Laser Dot** in Settings.

## Play with your pet

| Action | What happens |
| --- | --- |
| Left, right, or middle click | Your pet swats with one or both paws. |
| Drag with the left button | The dot hides while your pet pushes a ball of yarn. Release to restore the dot as the ball rolls away and fades. |
| Scroll or shake quickly | Your pet rolls or spins and tumbles. |
| Shake gently from side to side | Your pet turns happily. |
| Raise or lower the output volume | Your pet reacts with different animations and sounds. Turn off Animal Sounds to keep only the animation. Some external devices do not support system volume control. |
| Hover over the menu bar icon | See recent FPS and the longest frame interval. |

For precise text selection or resizing, pause from the menu. Choose **Resume CatCursor** to continue. Quitting also restores the system pointer. Opening Notification Center temporarily hides the laser dot and restores the system pointer; closing it restores the previous pointer mode.

## How it works

Swift, AppKit, and Core Graphics handle the interface, pointer, and drawing. JavaScriptCore runs the bundled animation scripts locally with the hardened runtime and JIT enabled. No remote scripts or web pages are loaded into the app. Clicks and drags pass through to the app underneath. Animations and sounds work offline. CatCursor does not modify system files. GitHub receives standard network information such as your IP address when the app checks for updates.

The dot follows mouse events. Frame rates depend on display refresh rate and system load. Background cursor hiding relies on private system interfaces. A macOS update or a full-screen app may cause the system pointer to reappear.

## Build from source

Install Xcode or the Swift command line tools. Run the following in the repository root.

```sh
zsh build.sh
```

By default the build keeps only `dist/CatCursor-macOS-<architecture>.zip` for the host architecture. No developer certificate is required. Temporary app bundles are removed to avoid duplicates in Spotlight.

Set `CATCURSOR_ARCH` to cross-compile. Both archives can coexist.

```sh
CATCURSOR_ARCH=x86_64 zsh build.sh
CATCURSOR_ARCH=arm64 zsh build.sh
```

For local testing, quit the running app and use `--keep-app`. Run each test separately. The app quits after each run. You can move the debug app to the Trash afterward.

```sh
zsh build.sh --keep-app
"dist/猫猫光标.app/Contents/MacOS/CatCursor" --self-test
"dist/猫猫光标.app/Contents/MacOS/CatCursor" --benchmark-drag
```

## Changelog

### v1.4.4 · Restore the system pointer in Notification Center

- Fixed missing Close and other hover buttons on notifications while using Laser Dot. Opening Notification Center temporarily hides the laser dot and restores the system pointer; closing it restores the previous pointer mode. Thanks to [@paaboo2013](https://github.com/paaboo2013) for reporting [#31](https://github.com/SpaceX-Vision/CatCursor/issues/31).

### v1.4.3 · Fixed flicker and duplicate pets at display edges

- Fixed a second pet briefly appearing on an external display when the pointer moved along or rested near the screen boundary. Each display now draws only its portion of the pet and yarn, using shared desktop coordinates.
- Thanks to [@LoopRest](https://github.com/LoopRest) for the video and for [verifying the fix with the external display above, below, to the left and to the right of the built-in display](https://github.com/SpaceX-Vision/CatCursor/issues/27#issuecomment-8179770242).

### v1.4.2 · Tracking across displays and during direction changes

- Fixed pets getting stuck halfway between two points during repeated back-and-forth movement. They now follow the pointer through both gentle and fast shake animations.
- The animation no longer resets at display boundaries. Yarn drags now continue across displays. Thanks to [@LoopRest](https://github.com/LoopRest) for reporting [#27](https://github.com/SpaceX-Vision/CatCursor/issues/27).

### v1.4.1 · Clearer text selection

- The yarn now matches your pet’s opacity while dragging. The red dot stays at full brightness. Thanks for the feedback in [#26](https://github.com/SpaceX-Vision/CatCursor/issues/26).

### v1.4.0 · Language and update notifications

- Switch between Simplified Chinese and English without restarting or losing your pet and pointer preferences.
- Check GitHub for stable releases at launch and hourly. Open the release page or get a reminder in an hour.

### v1.3.0 · Native rendering and eight pets

- Restored the system arrow when Control Center hides the overlay in edit mode. Thanks to [@2871422184](https://github.com/2871422184) for [#4](https://github.com/SpaceX-Vision/CatCursor/pull/4).
- Added native drawing, event-driven dot movement, and a 10 FPS sleep mode that returns to 60 or 120 FPS on movement.
- Added settings, opacity controls, three pointer modes, optional login launch, a hideable menu bar icon, and adjusted app icon padding. Thanks to [@SlimeNull](https://github.com/SlimeNull) for the ideas in [#12](https://github.com/SpaceX-Vision/CatCursor/pull/12).
- Added a brown dog, pug, dachshund, golden retriever, golden hamster, and gray rabbit, plus volume reactions, gentle shaking, and a sound toggle.

### v1.2.0 · Remote desktop and low power mode

- Fixed a pointer conflict with UU Remote. The system arrow stays visible during remote input.
- Added an option to keep the system pointer visible for other remote tools.
- Added a 60 FPS mode and stopped refreshes while paused.

### v1.0.0 · First macOS release

- Black and orange cats, three sizes, laser dot, yarn dragging, and pause from the menu bar.
