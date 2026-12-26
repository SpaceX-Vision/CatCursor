import Cocoa
import ServiceManagement

enum Pet: String, CaseIterable {
  case black, orange, dog, pug, dachshund, hamster, rabbit

  var title: String {
    switch self {
    case .black: return "黑猫"
    case .orange: return "橘猫"
    case .dog: return "棕色小狗"
    case .pug: return "巴哥犬"
    case .dachshund: return "腊肠犬"
    case .hamster: return "金色仓鼠"
    case .rabbit: return "灰兔"
    }
  }
}

extension App: NSMenuDelegate {
  // Login items can also change outside CatCursor, in System Settings.
  func menuNeedsUpdate(_ menu: NSMenu) {
    refreshLoginItem()
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    refreshLoginItem()
  }

  func refreshLoginItem() {
    let login = SMAppService.mainApp.status
    let title = login == .requiresApproval ? "登录时自启动（需系统批准…）" : "登录时自启动"
    let state: NSControl.StateValue = login == .enabled ? .on : .off
    let item = status.menu?.items.first { $0.action == #selector(toggleLogin) }
    item?.title = title
    item?.state = state
    loginButton.title = title
    loginButton.state = state
  }

  @objc func toggleLogin() {
    let service = SMAppService.mainApp
    defer { refreshLoginItem() }
    do {
      switch service.status {
      case .enabled:
        try service.unregister()
      case .requiresApproval:
        SMAppService.openSystemSettingsLoginItems()
      default:
        try service.register()
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
      }
    } catch {
      if service.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
        return
      }
      let alert = NSAlert()
      alert.messageText = "无法更改自启动设置"
      alert.informativeText = error.localizedDescription
      alert.addButton(withTitle: "好")
      alert.addButton(withTitle: "打开登录项")
      if alert.runModal() == .alertSecondButtonReturn { SMAppService.openSystemSettingsLoginItems() }
    }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    // The animation panel can be visible even when the settings window is closed.
    showSettings()
    return false
  }

  @objc func showSettings() {
    refreshLoginItem()
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow.makeKeyAndOrderFront(nil)
  }

  @objc func toggleIcon(_ button: NSButton) {
    status.isVisible = button.state == .on
    defaults.set(!status.isVisible, forKey: "hideMenuBarIcon")
  }

  @objc func changePet(_ control: NSPopUpButton) {
    pet = Pet.allCases[control.indexOfSelectedItem]
    defaults.set(pet.rawValue, forKey: "coat")
    previous = nil
    move()
  }

  @objc func changeSize(_ control: NSSegmentedControl) {
    defaults.set(Double(control.tag(forSegment: control.selectedSegment)) / 100, forKey: "scale")
    previous = nil
  }

  func makeSettingsWindow() -> NSWindow {
    let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
    window.title = "猫猫光标设置"
    window.isReleasedWhenClosed = false
    window.collectionBehavior = .moveToActiveSpace

    let pets = NSPopUpButton()
    pets.addItems(withTitles: Pet.allCases.map(\.title))
    pets.selectItem(withTitle: pet.title)
    pets.setAccessibilityLabel("宠物")
    pets.target = self
    pets.action = #selector(changePet(_:))

    let sizes = NSSegmentedControl(labels: ["小", "中", "大"], trackingMode: .selectOne,
                                   target: self, action: #selector(changeSize(_:)))
    for (i, percent) in [55, 78, 116].enumerated() {
      sizes.setTag(percent, forSegment: i)
      if scale == Double(percent) / 100 { sizes.selectedSegment = i }
    }
    let pointer = NSPopUpButton()
    pointer.addItems(withTitles: PointerMode.allCases.map(\.title))
    pointer.selectItem(withTitle: pointerMode.title)
    pointer.target = self
    pointer.action = #selector(selectPointer(_:))

    opacityLabel.alignment = .right
    opacityLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
    let opacityRow = NSStackView(views: [opacitySlider, opacityLabel])
    let grid = NSGridView(views: [
      [NSTextField(labelWithString: "宠物"), pets],
      [NSTextField(labelWithString: "大小"), sizes],
      [NSTextField(labelWithString: "不透明度"), opacityRow],
      [NSTextField(labelWithString: "指针"), pointer],
    ])
    grid.column(at: 0).xPlacement = .trailing
    grid.column(at: 1).xPlacement = .fill
    grid.yPlacement = .center
    grid.rowSpacing = 12
    grid.columnSpacing = 16

    let power = NSButton(checkboxWithTitle: "低占用模式（60 帧）", target: self, action: #selector(toggleRate))
    power.state = lowPower ? .on : .off
    let icon = NSButton(checkboxWithTitle: "在菜单栏显示猫咪图标", target: self, action: #selector(toggleIcon(_:)))
    icon.state = status.isVisible ? .on : .off
    let hint = NSTextField(labelWithString: "隐藏图标后，再次打开「猫猫光标」即可进入设置。")
    hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    hint.textColor = .secondaryLabelColor
    let quitButton = NSButton(title: "退出猫猫光标", target: self, action: #selector(quit))
    let buttons = NSStackView(views: [pauseButton, NSView(), quitButton])
    let divider = NSBox()
    divider.boxType = .separator
    let stack = NSStackView(views: [grid, divider, power, loginButton, icon, hint, buttons])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 12
    stack.setCustomSpacing(4, after: icon)
    stack.setCustomSpacing(20, after: hint)
    stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
    for view in [grid, divider, buttons] {
      view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -48).isActive = true
    }
    window.contentView = stack
    window.setContentSize(stack.fittingSize)
    window.center()
    return window
  }
}
