import AVFoundation
import AudioToolbox
import CoreAudio

// Read the default output's controls only. Reconnect on a route change without
// treating the new device's initial level as a volume adjustment.
final class OutputVolume {
  private let system = AudioObjectID(kAudioObjectSystemObject)
  private var device = AudioObjectID(kAudioObjectUnknown)
  private var controls = [AudioObjectPropertyAddress]()
  private var level: Float32?
  private var route = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
    mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  var changed: ((Bool) -> Void)?
  var silence: (() -> Void)?
  private(set) var audible = true
  private lazy var routeChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
    self?.connect()
  }
  private lazy var valueChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
    self?.sample()
  }

  private func read(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> UInt32? {
    var key = address
    var value: UInt32 = 0
    var size: UInt32 = 4
    guard AudioObjectHasProperty(object, &key),
      AudioObjectGetPropertyData(object, &key, 0, nil, &size, &value) == noErr
    else { return nil }
    return value
  }

  func start() {
    AudioObjectAddPropertyListenerBlock(system, &route, .main, routeChanged)
    connect()
  }

  func stop() {
    AudioObjectRemovePropertyListenerBlock(system, &route, .main, routeChanged)
    disconnect()
  }

  private func disconnect() {
    for var key in controls {
      AudioObjectRemovePropertyListenerBlock(device, &key, .main, valueChanged)
    }
    controls.removeAll()
    silence?()
    audible = true
    level = nil
  }

  private func connect() {
    disconnect()
    guard let id = read(system, route), id != kAudioObjectUnknown else { return }
    device = id
    func observe(_ selector: AudioObjectPropertySelector, _ channel: UInt32 = 0) {
      var key = AudioObjectPropertyAddress(
        mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: channel)
      if read(id, key) != nil,
        AudioObjectAddPropertyListenerBlock(id, &key, .main, valueChanged) == noErr
      {
        controls.append(key)
      }
    }
    observe(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
    observe(kAudioDevicePropertyVolumeScalar)
    observe(kAudioDevicePropertyVolumeScalar, 1)
    observe(kAudioDevicePropertyVolumeScalar, 2)
    observe(kAudioDevicePropertyMute)
    sample()
  }

  private func sample() {
    guard read(system, route) == device else { return }
    var master: Float32?
    var channels = [Float32]()
    var muted = false
    for key in controls {
      guard let bits = read(device, key) else { continue }
      if key.mSelector == kAudioDevicePropertyMute {
        muted = bits != 0
      } else if key.mElement == 0 {
        if master == nil { master = Float32(bitPattern: bits) }
      } else {
        channels.append(Float32(bitPattern: bits))
      }
    }
    let value = master ?? channels.max()
    audible = !muted && (value ?? 1) > 0
    if !audible { silence?() }
    guard let current = value, current.isFinite else { return }
    let old = level
    level = current
    guard let old, abs(old - current) > 0.0001 else { return }
    changed?(current > old)
  }
}

struct Pet {
  let key: String
  let chinese, english: String
  var title: String { localized(chinese, english) }
  let up: String
  let count: Int
  let down: String
  let happy: String

  init(
    _ key: String, _ chinese: String, _ english: String, _ up: String, _ count: Int, _ down: String,
    _ happy: String
  ) {
    self.key = key
    self.chinese = chinese
    self.english = english
    self.up = up
    self.count = count
    self.down = down
    self.happy = happy
  }

  static let all = [
    Pet("black", "黑猫", "Black Cat", "meow", 4, "mew", "purr"),
    Pet("orange", "橘猫", "Orange Cat", "meow", 4, "mew", "purr"),
    Pet("calico", "三花猫", "Calico Cat", "meow", 4, "mew", "purr"),
    Pet("dog", "棕色小狗", "Brown Dog", "bark", 4, "boof", "pant"),
    Pet("pug", "巴哥犬", "Pug", "arf", 3, "boof", "pant"),
    Pet("dachshund", "腊肠犬", "Dachshund", "ruff", 3, "boof", "pant"),
    Pet("golden", "金毛", "Golden Retriever", "wuf", 3, "boof", "pant"),
    Pet("hamster", "金丝熊", "Golden Hamster", "squeak", 4, "peep", "nibble"),
    Pet("rabbit", "灰兔", "Gray Rabbit", "thump", 3, "thumplow", "munch"),
  ]
}

final class PetSounds {
  private var voice: AVAudioPlayer?
  private var happy: AVAudioPlayer?
  private var lastCall = -Double.infinity

  static func player(_ name: String) -> AVAudioPlayer? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "Sounds")
    else { return nil }
    return try? AVAudioPlayer(contentsOf: url)
  }

  func call(_ pet: Pet, up: Bool) {
    let now = ProcessInfo.processInfo.systemUptime
    guard now - lastCall >= (up ? 0.7 : 0.35) else { return }
    lastCall = now
    let name =
      up
      ? pet.up + String(Int.random(in: 1...pet.count))
      : pet.down + String(Int.random(in: 1...2))
    voice?.stop()
    voice = Self.player(name)
    voice?.volume = 0.65
    voice?.play()
  }

  func turn(_ pet: Pet) {
    happy?.stop()
    happy = Self.player(pet.happy)
    if let happy, happy.duration > 0 { happy.numberOfLoops = Int(2.6 / happy.duration) }
    happy?.volume = 0.45
    happy?.play()
  }

  func endTurn() {
    happy?.stop()
    happy = nil
  }

  func stop() {
    endTurn()
    voice?.stop()
    voice = nil
    lastCall = -Double.infinity
  }
}
