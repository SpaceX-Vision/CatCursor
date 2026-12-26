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
  let supported = enableBackgroundCursor()
  let visible = dlsym(dlopen(nil, 0), "CGCursorIsVisible").map {
    unsafeBitCast($0, to: (@convention(c) () -> Bool).self)
  }
  var nextCheck: TimeInterval = 0
  var hidden = false, paused = false, ready = false, drawn = false
  // System UI such as Control Center's edit mode or Mission Control hides every
  // window owned by other apps, including this cursor-level overlay. While that
  // lasts, fall back to the real pointer instead of hiding it behind an invisible overlay.
  var occluded = false
  var coveredSince: TimeInterval?
  var screen: NSRect?
  var previous: NSPoint?
  var pressOrigin: NSPoint?
  var dragging = false
  var timer: CADisplayLink?
  var monitors = [Any]()
  let defaults = UserDefaults.standard
  var coat: String { defaults.string(forKey: "coat") ?? "black" }
  var scale: Double { defaults.double(forKey: "scale") }
  func applicationDidFinishLaunching(_ note: Notification) {
    defaults.register(defaults: ["scale": 0.78])
    status.button?.image =
      NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "猫猫光标")
      ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "猫猫光标")
    menu()
    dot.contentView = Laser(frame: dot.contentView!.bounds)
    web.setValue(false, forKey: "drawsBackground")
    web.configuration.userContentController.add(self, name: "status")
    web.navigationDelegate = self
    panel.contentView = web
    let url = Bundle.main.url(forResource: "index", withExtension: "html")!
    web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    let mask: NSEvent.EventTypeMask = [
      .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown,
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
    clock.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    timer = clock
    clock.add(to: .main, forMode: .common)
  }
  let benchmarkDrag = CommandLine.arguments.contains("--benchmark-drag")
  @objc func refresh(_ clock: CADisplayLink) {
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
    if !supported { m.addItem(withTitle: "此系统保留原指针", action: nil, keyEquivalent: "") }
    m.addItem(.separator())
    item("黑猫", #selector(color(_:)), 0, coat == "black")
    item("橘猫", #selector(color(_:)), 1, coat == "orange")
    m.addItem(.separator())
    for (n, title) in [(55, "小"), (78, "中"), (116, "大")] {
      item(title, #selector(size(_:)), n, scale == Double(n) / 100)
    }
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
    if paused { restore() } else { move() }
    menu()
  }
  func restore() {
    if hidden {
      CGDisplayShowCursor(0)
      hidden = false
    }
    dot.orderOut(nil)
    panel.orderOut(nil)
    previous = nil
    pressOrigin = nil
    dragging = false
    screen = nil
    occluded = false
    coveredSince = nil
    if ready { web.evaluateJavaScript("stopCat()") }
  }
  func applicationWillTerminate(_ notification: Notification) {
    timer?.invalidate()
    monitors.forEach(NSEvent.removeMonitor)
    restore()
  }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    screen = nil
    previous = nil
  }
  func event(_ e: NSEvent) {
    switch e.type {
    case .scrollWheel: move("scroll", e.scrollingDeltaX, -e.scrollingDeltaY)
    case .leftMouseUp, .leftMouseDragged: move()
    case .leftMouseDown: move(e.modifierFlags.contains(.control) ? "right" : "left")
    case .rightMouseDown: move("right")
    default: move("both")
    }
  }
  func move(
    _ action: String = "", _ dx: CGFloat = 0, _ dy: CGFloat = 0, testPoint: NSPoint? = nil,
    testLeft: Bool? = nil
  ) {
    guard ready, !paused else { return }
    let now = ProcessInfo.processInfo.systemUptime
    // Window occlusion updates asynchronously right after ordering in, so only
    // treat the overlay as covered once it has stayed hidden for a few frames.
    if occluded {
      guard panel.occlusionState.contains(.visible) else { return }
      occluded = false
      coveredSince = nil
      previous = nil
      pressOrigin = nil
      dragging = false
      if drawn { web.evaluateJavaScript("stopCat()") }
    } else if !panel.occlusionState.contains(.visible) {
      let since = coveredSince ?? now
      coveredSince = since
      if now - since >= 0.1 {
        occluded = true
        if hidden {
          CGDisplayShowCursor(0)
          hidden = false
        }
        if drawn { web.evaluateJavaScript("stopCat()") }
        return
      }
    } else {
      coveredSince = nil
    }
    // Other apps can reveal the system cursor when changing its shape.
    // Release our previous hide before renewing it to keep counts balanced.
    if hidden && now >= nextCheck {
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
    dot.setFrameOrigin(NSPoint(x: p.x - 12, y: p.y - 12))
    if dragging {
      if dot.isVisible { dot.orderOut(nil) }
    } else if !dot.isVisible {
      dot.orderFrontRegardless()
    }
    if drawn && supported && !hidden { hidden = CGDisplayHideCursor(0) == .success }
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
      move()
    case "drawn":
      drawn = true
      previous = nil
      move()
      if CommandLine.arguments.contains("--self-test") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          let active = self.hidden && self.visible?() == false
          self.toggle()
          let restored = !self.dot.isVisible && !self.panel.isVisible && self.visible?() == true
          self.toggle()
          let resumed = self.dot.isVisible && self.panel.isVisible && self.visible?() == false
          print("hide", active, "pause", restored, "resume", resumed)
          self.timer?.invalidate()
          let p = NSPoint(x: 400, y: 480)
          let q = NSPoint(x: 450, y: 480)
          self.move("left", testPoint: p, testLeft: true)
          let click = self.dot.isVisible
          self.move(testPoint: q, testLeft: true)
          let drag = !self.dot.isVisible && self.dragging
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.web.evaluateJavaScript("held && grabbed && !ballCanvas.hidden && !!yarn") {
              value, error in
              print("click", click, "drag", drag, "yarn", value as? Bool == true)
              self.move(testPoint: q, testLeft: false)
              print("laser restored", self.dot.isVisible && !self.dragging)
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
