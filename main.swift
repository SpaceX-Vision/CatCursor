import Cocoa

// A background menu bar app otherwise gets success even while the arrow stays visible.
func enableBackgroundCursor() -> Bool {
  let handle = dlopen(nil, 0)
  guard let get = dlsym(handle, "CGSMainConnectionID"),
    let set = dlsym(handle, "CGSSetConnectionProperty")
  else { return false }
  let id = unsafeBitCast(get, to: (@convention(c) () -> Int32).self)()
  let property = unsafeBitCast(
    set, to: (@convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32).self)
  return property(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
}

// Inspect only the sender of mouse input. A running remote application by
// itself is not evidence that a person is controlling this Mac.
struct RemoteInput {
  private var lastPID: pid_t = -1
  private var lastName = ""
  private var remoteSender = false
  private(set) var awaitingInput = true
  private var lastRemote = -Double.infinity
  private var uuOverlay = false
  private(set) var active = false

  static func isRemote(_ name: String) -> Bool {
    let source = name.lowercased()
    let names = [
      "uuremoteserver", "uuremoteservice", "uuremote", "sunlogin", "rustdesk",
      "todesk", "teamviewer", "anydesk", "screensharingd", "screensharingagent",
      "ardagent", "remoting_host", "parsecd", "splashtop", "srserver", "jumpdesktopconnect",
    ]
    return names.contains { source.hasPrefix($0) }
  }

  mutating func inspect(_ event: NSEvent) {
    guard let cg = event.cgEvent else { return }
    let pid = pid_t(truncatingIfNeeded: cg.getIntegerValueField(.eventSourceUnixProcessID))
    if lastPID != pid {
      lastPID = pid
      lastName = ""
      if pid > 0 {
        var buffer = [CChar](repeating: 0, count: 1024)
        let count = proc_name(pid, &buffer, UInt32(buffer.count))
        if count > 0 {
          lastName = String(cString: buffer)
        } else {
          lastName =
            NSRunningApplication(processIdentifier: pid)?.executableURL?.lastPathComponent ?? ""
        }
      }
      remoteSender = pid > 0 && Self.isRemote(lastName)
    }
    let hardware =
      !remoteSender && (active || awaitingInput)
      && (pid == 0 || lastName == "WindowServer"
        || CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 0.1)
      && (event.type == .mouseMoved || event.type == .leftMouseDragged)
      && (event.deltaX != 0 || event.deltaY != 0)
    input(remote: remoteSender, local: hardware, now: event.timestamp)
  }

  mutating func input(remote: Bool, local: Bool, now: TimeInterval) {
    if remote || local { awaitingInput = false }
    if remote {
      active = true
      lastRemote = now
    } else if local && now - lastRemote > 0.5 {
      active = false
    }
  }

  // UU's host overlay appears on connection, even before the first mouse event.
  // Only react to its rising edge so a physical mouse can take over again.
  mutating func checkUU() {
    guard
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
        as? [[String: Any]]
    else { return }
    let present = windows.contains { w in
      guard w[kCGWindowOwnerName as String] as? String == "UURemoteServer",
        let level = w[kCGWindowLayer as String] as? Int,
        level >= Int(CGWindowLevelForKey(.cursorWindow)),
        let bounds = w[kCGWindowBounds as String] as? [String: CGFloat],
        let width = bounds["Width"], let height = bounds["Height"]
      else { return false }
      return NSScreen.screens.contains {
        width >= $0.frame.width - 1 && height >= $0.frame.height - 1
      }
    }
    if present && !uuOverlay { active = true }
    uuOverlay = present
  }
}

func overlay(_ rect: NSRect, level: Int) -> NSPanel {
  let panel = NSPanel(
    contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  panel.backgroundColor = .clear
  panel.isOpaque = false
  panel.hasShadow = false
  panel.hidesOnDeactivate = false
  panel.ignoresMouseEvents = true
  panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
  panel.level = .init(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) + level)
  panel.animationBehavior = .none
  return panel
}

final class Laser: NSView {
  override func draw(_ dirtyRect: NSRect) {
    let red = NSColor(srgbRed: 1, green: 0.045, blue: 0.08, alpha: 1)
    NSGradient(starting: red.withAlphaComponent(0.8), ending: red.withAlphaComponent(0))!
      .draw(in: NSBezierPath(ovalIn: bounds), relativeCenterPosition: .zero)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: bounds.insetBy(dx: 7, dy: 7)).fill()
    red.setFill()
    NSBezierPath(ovalIn: bounds.insetBy(dx: 8.5, dy: 8.5)).fill()
    NSColor.white.withAlphaComponent(0.85).setFill()
    NSBezierPath(ovalIn: bounds.insetBy(dx: 11, dy: 11)).fill()
  }
}

enum PointerMode: String, CaseIterable {
  case system, laser, both

  var title: String {
    switch self {
    case .system: return "系统指针（无红点）"
    case .laser: return "激光红点"
    case .both: return "系统指针和红点"
    }
  }
}

final class App: NSObject, NSApplicationDelegate {
  let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let dot = overlay(NSRect(x: 0, y: 0, width: 24, height: 24), level: 0)
  let panel = overlay(NSRect(x: 0, y: 0, width: 320, height: 320), level: -2)
  let ball = overlay(NSRect(x: 0, y: 0, width: 224, height: 224), level: -1)
  let sprite = SpriteView()
  let ballSprite = SpriteView()
  var animator: Animator?
  var yarn: Yarn?
  var currentPet: Pet?
  var lastDraw = -Double.infinity
  var statsStart = 0.0
  var cachedRig: Rig?
  let benchmark = CommandLine.arguments.contains("--benchmark")
  lazy var supported = enableBackgroundCursor()
  var remote = RemoteInput()
  var sessionTimer: Timer?
  // Wait for the first physical movement rather than hiding an already
  // remote user's pointer during launch, before the first event arrives.
  var keepPointer: Bool { pointerMode != .laser || remote.active || remote.awaitingInput }
  lazy var pointerMode: PointerMode = {
    if let mode = PointerMode(rawValue: defaults.string(forKey: "pointerMode") ?? "") {
      return mode
    }
    // Preserve the old explicit preference when upgrading.
    if let keep = defaults.object(forKey: "keepPointer") as? Bool {
      return keep ? .both : .laser
    }
    return .system
  }()
  lazy var lowPower =
    defaults.bool(forKey: "lowPower") || CommandLine.arguments.contains("--low-power")
  var lastRefresh = -Double.infinity
  var lastMode = false

  func updatePointerMode() {
    guard keepPointer != lastMode else { return }
    lastMode = keepPointer
    if keepPointer { releaseCursor() }
    previous = nil
    menu()
  }

  func releaseCursor() {
    if hidden {
      CGDisplayShowCursor(0)
      hidden = false
    }
  }

  func configureRate() {
    timer?.preferredFrameRateRange =
      lowPower
      ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
      : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    statsStart = 0
    lastRefresh = -Double.infinity
  }

  @objc func toggleRate() {
    lowPower.toggle()
    defaults.set(lowPower, forKey: "lowPower")
    configureRate()
    menu()
  }
  @objc func selectPointer(_ item: NSPopUpButton) {
    pointerMode = PointerMode.allCases[item.indexOfSelectedItem]
    defaults.set(pointerMode.rawValue, forKey: "pointerMode")
    updatePointerMode()
    previous = nil
    move()
    menu()
  }
  let visible = dlsym(dlopen(nil, 0), "CGCursorIsVisible").map {
    unsafeBitCast($0, to: (@convention(c) () -> Bool).self)
  }
  var nextCheck: TimeInterval = 0
  var hidden = false, paused = false
  var screen: NSRect?
  var previous: NSPoint?
  var pressOrigin: NSPoint?
  var dragging = false
  var timer: CADisplayLink?
  var monitors = [Any]()
  let defaults = UserDefaults.standard
  // Keep the existing preference key for black and orange cat users.
  lazy var pet = Pet(rawValue: defaults.string(forKey: "coat") ?? "") ?? .black
  lazy var scale = min(1.16, max(0.55, defaults.double(forKey: "scale")))
  var opacity: Int { min(100, max(10, defaults.integer(forKey: "opacity"))) }
  func applyOpacity() {
    // The yarn and laser have independent layers and should remain visible.
    panel.alphaValue = Double(opacity) / 100
  }
  @objc func changeOpacity(_ slider: NSSlider) {
    defaults.set(Int(slider.doubleValue.rounded()), forKey: "opacity")
    opacityLabel.stringValue = "\(opacity)%"
    applyOpacity()
  }

  lazy var opacityLabel = NSTextField(labelWithString: "\(opacity)%")
  lazy var opacitySlider: NSSlider = {
    let slider = NSSlider(value: Double(opacity), minValue: 10, maxValue: 100,
                          target: self, action: #selector(changeOpacity(_:)))
    slider.isContinuous = true
    slider.setAccessibilityLabel("宠物不透明度")
    slider.widthAnchor.constraint(equalToConstant: 140).isActive = true
    return slider
  }()

  func applicationDidFinishLaunching(_ note: Notification) {
    defaults.register(defaults: ["scale": 0.78, "opacity": 100])
    status.isVisible = !defaults.bool(forKey: "hideMenuBarIcon")
    status.button?.image =
      NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "猫猫光标")
      ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "猫猫光标")
    remote.checkUU()
    lastMode = keepPointer
    sessionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      guard let self, !self.paused, !self.keepPointer,
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.netease.uuremote")
          .isEmpty
      else { return }
      self.remote.checkUU()
      self.updatePointerMode()
    }
    menu()
    dot.contentView = Laser(frame: dot.contentView!.bounds)
    panel.contentView = sprite
    ball.contentView = ballSprite
    applyOpacity()
    move()
    let mask: NSEvent.EventTypeMask = [
      .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown,
      .rightMouseDragged, .otherMouseDragged,
      .otherMouseDown,
      .scrollWheel,
    ]
    if let global = NSEvent.addGlobalMonitorForEvents(
      matching: mask, handler: { [weak self] e in self?.event(e) })
    {
      monitors.append(global)
    }
    if let local = NSEvent.addLocalMonitorForEvents(
      matching: mask,
      handler: { [weak self] e in
        self?.event(e)
        return e
      })
    {
      monitors.append(local)
    }
    let clock = panel.displayLink(target: self, selector: #selector(refresh(_:)))
    timer = clock
    configureRate()
    clock.isPaused = paused
    clock.add(to: .main, forMode: .common)
    if CommandLine.arguments.contains("--self-test") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.selfTest() }
      return
    }
    let event = NSAppleEventManager.shared().currentAppleEvent
    if !status.isVisible && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem {
      showSettings()
    }
  }
  let benchmarkDrag = CommandLine.arguments.contains("--benchmark-drag")
  @objc func refresh(_ clock: CADisplayLink) {
    if lowPower && clock.timestamp - lastRefresh < 1.0 / 60 - 0.002 { return }
    lastRefresh = clock.timestamp
    if statsStart == 0 { statsStart = clock.timestamp + 0.5 }
    if clock.timestamp <= statsStart {
      sprite.resetStats()
    } else if clock.timestamp - statsStart >= 3 {
      let fps = Double(sprite.frames) / (clock.timestamp - statsStart)
      let ms = sprite.worstInterval * 1000
      status.button?.toolTip = String(format: "宠物动画 · %.1f FPS · 最长帧间隔 %.1f ms", fps, ms)
      if benchmarkDrag || benchmark {
        print(String(format: "fps %.1f worstMs %.1f", fps, ms))
        quit()
        return
      }
      statsStart = 0
    }
    if benchmarkDrag {
      let t = clock.timestamp
      move(testPoint: NSPoint(x: 650 + 220 * sin(t * 3), y: 480 + 100 * cos(t * 2)), testLeft: true)
    } else {
      move()
    }
  }
  lazy var settingsWindow = makeSettingsWindow()
  lazy var loginButton = NSButton(checkboxWithTitle: "登录时自启动", target: self, action: #selector(toggleLogin))
  lazy var pauseButton = NSButton(title: pauseTitle, target: self, action: #selector(toggle))
  var pauseTitle: String { paused ? "恢复猫猫光标" : "暂停猫猫光标" }

  func menu() {
    let m = NSMenu()
    func item(_ title: String, _ action: Selector) {
      m.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }
    m.delegate = self
    item("设置…", #selector(showSettings))
    item("登录时自启动", #selector(toggleLogin))
    item(pauseTitle, #selector(toggle))
    pauseButton.title = pauseTitle
    if remote.active {
      m.addItem(withTitle: "远程输入 · 已保留系统指针", action: nil, keyEquivalent: "")
    } else if !keepPointer && !supported {
      m.addItem(withTitle: "此系统保留原指针", action: nil, keyEquivalent: "")
    }
    m.addItem(.separator())
    item("退出猫猫光标", #selector(quit))
    status.menu = m
  }

  @objc func quit() { NSApp.terminate(nil) }
  @objc func toggle() {
    paused.toggle()
    timer?.isPaused = paused
    if paused {
      restore()
    } else {
      remote.checkUU()
      updatePointerMode()
      move()
    }
    menu()
  }
  func restore() {
    releaseCursor()
    dot.orderOut(nil)
    panel.orderOut(nil)
    previous = nil
    pressOrigin = nil
    dragging = false
    screen = nil
    ball.orderOut(nil)
    animator = nil
    yarn = nil
    statsStart = 0
  }
  func applicationWillTerminate(_ notification: Notification) {
    sessionTimer?.invalidate()
    timer?.invalidate()
    monitors.forEach(NSEvent.removeMonitor)
    restore()
  }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    screen = nil
    previous = nil
  }
  func event(_ e: NSEvent) {
    let before = remote.active
    remote.inspect(e)
    if keepPointer != lastMode { updatePointerMode() } else if before != remote.active { menu() }
    guard !paused else { return }
    switch e.type {
    case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
      // Move only the laser on input. Advance the pet on the display link.
      if dot.isVisible { positionLaser(at: NSEvent.mouseLocation) }
      return
    case .scrollWheel: move(.roll)
    case .leftMouseUp: move()
    case .leftMouseDown: move(e.modifierFlags.contains(.control) ? .pawRight : .pawLeft)
    case .rightMouseDown: move(.pawRight)
    default: move(.pawBoth)
    }
  }
  func positionLaser(at p: NSPoint) {
    let origin = NSPoint(x: p.x - 12, y: p.y - 12)
    if dot.frame.origin != origin { dot.setFrameOrigin(origin) }
  }
  func move(
    _ action: Motion? = nil, testPoint: NSPoint? = nil,
    testLeft: Bool? = nil
  ) {
    guard !paused else { return }
    // Other apps can reveal the system cursor when changing its shape.
    // Release our previous hide before renewing it to keep counts balanced.
    let now = ProcessInfo.processInfo.systemUptime
    if !keepPointer && hidden && now >= nextCheck {
      nextCheck = now + 0.008
      if visible?() == true {
        CGDisplayShowCursor(0)
        hidden = CGDisplayHideCursor(0) == .success
      }
    }
    let p = testPoint ?? NSEvent.mouseLocation
    let left = testLeft ?? (NSEvent.pressedMouseButtons & 1 != 0)
    let wasDragging = dragging
    if left {
      if let start = pressOrigin {
        if hypot(p.x - start.x, p.y - start.y) >= 3 { dragging = true }
      } else {
        pressOrigin = p
      }
    } else {
      dragging = false
      pressOrigin = nil
    }
    let changed = p != previous || action != nil || dragging != wasDragging
    previous = p
    if pointerMode == .system || dragging {
      if dot.isVisible { dot.orderOut(nil) }
    } else {
      positionLaser(at: p)
      if !dot.isVisible { dot.orderFrontRegardless() }
    }
    if screen?.contains(p) != true {
      guard let frame = NSScreen.screens.first(where: { $0.frame.contains(p) })?.frame
        ?? screen ?? NSScreen.main?.frame else { return }
      if frame != screen {
        screen = frame
        animator = nil
        yarn = nil
      }
    }
    guard let screen else { return }
    let point = Point(p.x - screen.minX, screen.maxY - p.y)
    let bounds = Point(screen.width, screen.height)
    if animator == nil || currentPet != pet {
      do {
        if cachedRig == nil || currentPet?.rigName != pet.rigName {
          let directory = Bundle.main.resourceURL!.appendingPathComponent("Poses")
          cachedRig = try Rig.load(pet.rigName, from: directory)
        }
        guard let rig = cachedRig else { return }
        animator = Animator(rig: rig, point: point, now: now, scale: scale * rig.scale)
        currentPet = pet
      } catch {
        NSLog("CatCursor: %@", error.localizedDescription)
        paused = true
        timer?.isPaused = true
        restore()
        menu()
        status.button?.toolTip = "无法加载宠物动画"
        return
      }
    }
    if !keepPointer && supported && !hidden { hidden = CGDisplayHideCursor(0) == .success }

    // Continue sampling the cursor, but redraw stationary poses less frequently.
    if !changed && yarn == nil && !benchmark {
      let interval: Double
      switch animator?.motion {
      case .sleep: interval = 1.0 / 12
      case .sit, .idle: interval = 1.0 / 30
      default: interval = 0
      }
      if now - lastDraw < interval - 0.001 { return }
    }
    lastDraw = now
    if let action { animator?.play(action, now: now) }
    guard let rig = cachedRig else { return }
    let size = scale * rig.scale
    animator?.advance(to: point, now: now, bounds: bounds, scale: size, dragging: dragging)
    guard let petFrame = animator else { return }
    let camera = Camera(petFrame.yaw)
    sprite.show(at: petFrame.position, on: screen) { [pet] brush in
      brush.ctx.scaleBy(x: size, y: size)
      PetDrawing(pet: pet, rig: petFrame.rig, pose: petFrame.pose, camera: camera,
                 time: now, brush: brush).draw()
    }

    var grip: Point?
    if dragging {
      if !wasDragging || yarn == nil { yarn = Yarn(point: point, scale: size, now: now) }
      let paws = (petFrame.pose.leg(0).last! + petFrame.pose.leg(1).last!) * 0.5
      let contact = camera.project(paws) + Point(camera.sine, camera.cosine * Camera.sinElevation) * 11
      let offset = petFrame.position + contact * size - point
      // Keep the ball near the click position even on sudden jumps or at screen edges.
      grip = point + offset * min(1, 10 * size / max(0.001, offset.length))
    }
    yarn?.advance(grip: grip, now: now, bounds: bounds)
    if let ballFrame = yarn, ballFrame.opacity > 0 {
      let depth = dragging && camera.cosine < -0.45 ? -1 : 1
      let level = NSWindow.Level(rawValue: panel.level.rawValue + depth)
      if ball.level != level { ball.level = level }
      ball.alphaValue = ballFrame.opacity
      ballSprite.show(at: ballFrame.center, on: screen) { ballFrame.draw($0) }
    } else {
      yarn = nil
      if ball.isVisible { ball.orderOut(nil) }
    }
  }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
