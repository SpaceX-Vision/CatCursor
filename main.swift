import Cocoa
import WebKit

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

final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
  let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let dot = overlay(NSRect(x: 0, y: 0, width: 24, height: 24), level: 0)
  let panel = overlay(.zero, level: -1)
  let web: WKWebView = {
    let config = WKWebViewConfiguration()
    // WebKit otherwise limits canvas requestAnimationFrame to about 60 Hz.
    // This preference belongs to this WKWebView only.
    let prefs = config.preferences
    let api = WKPreferences.self as AnyObject
    let features = NSSelectorFromString("_features")
    let setter = NSSelectorFromString("_setEnabled:forFeature:")
    if api.responds(to: features), prefs.responds(to: setter),
      let list = api.perform(features)?.takeUnretainedValue() as? [NSObject],
      let cap = list.first(where: {
        $0.responds(to: NSSelectorFromString("key"))
          && $0.value(forKey: "key") as? String == "PreferPageRenderingUpdatesNear60FPSEnabled"
      })
    {
      typealias SetFeature = @convention(c) (NSObject, Selector, Bool, NSObject) -> Void
      unsafeBitCast(prefs.method(for: setter), to: SetFeature.self)(prefs, setter, false, cap)
    }
    return WKWebView(frame: .zero, configuration: config)
  }()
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
    if ready { web.evaluateJavaScript("setLowPower(\(lowPower))") }
    lastRefresh = -Double.infinity
  }

  @objc func toggleRate() {
    lowPower.toggle()
    defaults.set(lowPower, forKey: "lowPower")
    configureRate()
    menu()
  }
  @objc func selectPointer(_ item: NSMenuItem) {
    pointerMode = PointerMode.allCases[item.tag]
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
  var hidden = false, paused = false, ready = false, drawn = false
  var screen: NSRect?
  var previous: NSPoint?
  var pressOrigin: NSPoint?
  var dragging = false
  var timer: CADisplayLink?
  var monitors = [Any]()
  let defaults = UserDefaults.standard
  var coat: String { defaults.string(forKey: "coat") ?? "black" }
  var scale: Double { defaults.double(forKey: "scale") }
  var opacity: Int { min(100, max(10, defaults.integer(forKey: "opacity"))) }
  func applyOpacity() {
    // The yarn and laser have independent layers and should remain visible.
    if ready { web.evaluateJavaScript("canvas.style.opacity = '\(Double(opacity) / 100)'") }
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
    slider.setAccessibilityLabel("猫咪不透明度")
    slider.widthAnchor.constraint(equalToConstant: 140).isActive = true
    return slider
  }()

  func applicationDidFinishLaunching(_ note: Notification) {
    defaults.register(defaults: ["scale": 0.78, "opacity": 100])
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
    web.setValue(false, forKey: "drawsBackground")
    web.configuration.userContentController.add(self, name: "status")
    web.navigationDelegate = self
    panel.contentView = web
    let url = Bundle.main.url(forResource: "index", withExtension: "html")!
    web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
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
    clock.add(to: .main, forMode: .common)
  }
  let benchmarkDrag = CommandLine.arguments.contains("--benchmark-drag")
  @objc func refresh(_ clock: CADisplayLink) {
    if lowPower && clock.timestamp - lastRefresh < 1.0 / 60 - 0.002 { return }
    lastRefresh = clock.timestamp
    if benchmarkDrag {
      let t = clock.timestamp
      move(testPoint: NSPoint(x: 650 + 220 * sin(t * 3), y: 480 + 100 * cos(t * 2)), testLeft: true)
    } else {
      move()
    }
  }
  func menu() {
    let m = NSMenu()
    func item(_ title: String, _ action: Selector, _ tag: Int = 0, _ checked: Bool = false) {
      let i = m.addItem(withTitle: title, action: action, keyEquivalent: "")
      i.target = self
      i.tag = tag
      i.state = checked ? .on : .off
    }
    item(paused ? "恢复猫猫光标" : "暂停并恢复系统光标", #selector(toggle))
    item("低占用模式（60 帧）", #selector(toggleRate), 0, lowPower)
    m.addItem(.separator())
    for (index, mode) in PointerMode.allCases.enumerated() {
      item(mode.title, #selector(selectPointer(_:)), index, pointerMode == mode)
    }
    if remote.active {
      m.addItem(withTitle: "远程输入 · 已保留系统指针", action: nil, keyEquivalent: "")
    }
    if !keepPointer && !supported {
      m.addItem(withTitle: "此系统保留原指针", action: nil, keyEquivalent: "")
    }
    m.addItem(.separator())
    item("黑猫", #selector(color(_:)), 0, coat == "black")
    item("橘猫", #selector(color(_:)), 1, coat == "orange")
    m.addItem(.separator())
    for (n, title) in [(55, "小"), (78, "中"), (116, "大")] {
      item(title, #selector(size(_:)), n, scale == Double(n) / 100)
    }
    m.addItem(.separator())
    let opacityItem = NSMenuItem()
    let controls = NSStackView(views: [NSTextField(labelWithString: "不透明度"), opacitySlider, opacityLabel])
    controls.edgeInsets = NSEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
    controls.setFrameSize(controls.fittingSize)
    opacityItem.view = controls
    m.addItem(opacityItem)
    m.addItem(.separator())
    item("退出猫猫光标", #selector(quit))
    status.menu = m
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func color(_ item: NSMenuItem) {
    defaults.set(item.tag == 0 ? "black" : "orange", forKey: "coat")
    previous = nil
    menu()
  }
  @objc func size(_ item: NSMenuItem) {
    defaults.set(Double(item.tag) / 100, forKey: "scale")
    previous = nil
    menu()
  }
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
    if ready { web.evaluateJavaScript("stopCat()") }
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
      // Move only the laser on input. Keep expensive WebKit updates on the display link.
      if dot.isVisible { positionLaser(at: NSEvent.mouseLocation) }
      return
    case .scrollWheel: move("scroll", e.scrollingDeltaX, -e.scrollingDeltaY)
    case .leftMouseUp: move()
    case .leftMouseDown: move(e.modifierFlags.contains(.control) ? "right" : "left")
    case .rightMouseDown: move("right")
    default: move("both")
    }
  }
  func positionLaser(at p: NSPoint) {
    let origin = NSPoint(x: p.x - 12, y: p.y - 12)
    if dot.frame.origin != origin { dot.setFrameOrigin(origin) }
  }
  func move(
    _ action: String = "", _ dx: CGFloat = 0, _ dy: CGFloat = 0, testPoint: NSPoint? = nil,
    testLeft: Bool? = nil
  ) {
    guard ready, !paused else { return }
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
    guard p != previous || !action.isEmpty || dragging != wasDragging else { return }
    previous = p
    if pointerMode == .system || dragging {
      if dot.isVisible { dot.orderOut(nil) }
    } else {
      positionLaser(at: p)
      if !dot.isVisible { dot.orderFrontRegardless() }
    }
    if drawn && !keepPointer && supported && !hidden { hidden = CGDisplayHideCursor(0) == .success }
    guard
      let frame = NSScreen.screens.first(where: { $0.frame.contains(p) })?.frame ?? screen
        ?? NSScreen.main?.frame
    else { return }
    if screen != frame {
      screen = frame
      panel.setFrame(frame, display: true)
      panel.orderFrontRegardless()
      web.evaluateJavaScript("stopCat()")
    }
    let command = dragging ? "drag" : (wasDragging ? "drop" : action)
    web.evaluateJavaScript(
      "input(\(p.x-frame.minX),\(frame.maxY-p.y),'\(coat)',\(scale),'\(command)',\(dx),\(dy))"
    ) { [weak self] _, error in
      if let error { self?.fail(error.localizedDescription) }
    }
  }
  func fail(_ error: String) {
    NSLog("CatCursor: %@", error)
    paused = true
    restore()
    menu()
    status.button?.toolTip = error
  }
  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    if let info = message.body as? String, info.hasPrefix("fps ") {
      status.button?.toolTip =
        "猫咪动画 · " + info.replacingOccurrences(of: "worstMs", with: "最长帧间隔 (ms)")
      if benchmarkDrag || CommandLine.arguments.contains("--benchmark") {
        print(info)
        quit()
      }
      return
    }
    switch message.body as? String {
    case "ready":
      ready = true
      applyOpacity()
      configureRate()
      move()
    case "drawn":
      drawn = true
      previous = nil
      move()
      if CommandLine.arguments.contains("--self-test") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          self.web.evaluateJavaScript("Number(getComputedStyle(canvas).opacity)") { value, _ in
            print("opacity", self.opacity, value as? Double == Double(self.opacity) / 100)
          }
          let laser = self.pointerMode != .system
          let active = self.hidden != self.keepPointer && self.dot.isVisible == laser
          let cursor = self.visible?() == self.keepPointer
          self.toggle()
          let restored = !self.dot.isVisible && !self.panel.isVisible && !self.hidden && self.visible?() == true
          self.toggle()
          let resumed =
            self.dot.isVisible == laser && self.panel.isVisible && self.hidden != self.keepPointer
          print("remote", self.remote.active, "mode", active, "cursor", cursor,
                "pause", restored, "resume", resumed && self.visible?() == self.keepPointer)
          self.timer?.invalidate()
          self.monitors.forEach(NSEvent.removeMonitor)
          self.monitors.removeAll()
          // Start the simulated drag near the cat, independent of the real pointer.
          self.web.evaluateJavaScript("stopCat()")
          let p = NSPoint(x: 400, y: 480)
          let q = NSPoint(x: 450, y: 480)
          self.move("left", testPoint: p, testLeft: true)
          let click = self.dot.isVisible == laser
          if laser, let event = NSEvent.mouseEvent(
            with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
          {
            self.event(event)
            let current = NSEvent.mouseLocation
            print("laser before next frame", abs(self.dot.frame.midX - current.x) < 1
              && abs(self.dot.frame.midY - current.y) < 1 && self.previous == p)
          }
          self.move(testPoint: q, testLeft: true)
          let drag = !self.dot.isVisible && self.dragging
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.web.evaluateJavaScript("held && grabbed && !ballCanvas.hidden && !!yarn") {
              value, error in
              print("click", click, "drag", drag, "yarn", value as? Bool == true)
              self.move(testPoint: q, testLeft: false)
              print("laser restored", self.dot.isVisible == laser && !self.dragging)
              DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                self.web.evaluateJavaScript("!held && !yarn && ballCanvas.hidden") { result, _ in
                  print("fade", result as? Bool == true)
                  self.quit()
                }
              }
            }
          }
        }
      }
    default: fail(String(describing: message.body))
    }
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready = false
    drawn = false
    restore()
    webView.reload()
  }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
