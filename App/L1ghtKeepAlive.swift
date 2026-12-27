import AVFoundation
import Foundation

/// Plays a silent loopback WAV so live tweak loops (Cylinder Reborn, Dock 3D,
/// StatBar, NSBar) keep running while L1ght is backgrounded on the Home Screen.
final class L1ghtKeepAlive {
  static let shared = L1ghtKeepAlive()

  private var player: AVAudioPlayer?
  private var running = false

  private init() {}

  func start() {
    guard !running else { return }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, options: [.mixWithOthers])
      try session.setActive(true)
      let url = try Self.ensureSilenceWAV()
      let player = try AVAudioPlayer(contentsOf: url)
      player.numberOfLoops = -1
      player.volume = 0
      player.prepareToPlay()
      guard player.play() else {
        L1ghtLog.shared.append("KeepAlive: audio player refused to start")
        try? session.setActive(false)
        return
      }
      self.player = player
      running = true
      L1ghtLog.shared.append("KeepAlive: silent background audio active")
    } catch {
      L1ghtLog.shared.append("KeepAlive failed: \(error.localizedDescription)")
    }
  }

  var isRunning: Bool { running }

  private static func ensureSilenceWAV() throws -> URL {
    let fm = FileManager.default
    let caches = try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let url = caches.appendingPathComponent("l1ght_silence.wav")
    if fm.fileExists(atPath: url.path) { return url }

    let sampleRate: UInt32 = 44100
    let channels: UInt16 = 1
    let bits: UInt16 = 16
    let blockAlign = channels * (bits / 8)
    let dataSize = sampleRate * UInt32(blockAlign)
    let byteRate = sampleRate * UInt32(blockAlign)

    var data = Data(capacity: 44 + Int(dataSize))
    func append(_ ascii: String) {
      data.append(contentsOf: Array(ascii.utf8))
    }
    func appendU16(_ value: UInt16) {
      var le = value.littleEndian
      Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
    func appendU32(_ value: UInt32) {
      var le = value.littleEndian
      Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    append("RIFF")
    appendU32(36 + dataSize)
    append("WAVE")
    append("fmt ")
    appendU32(16)
    appendU16(1)
    appendU16(channels)
    appendU32(sampleRate)
    appendU32(byteRate)
    appendU16(blockAlign)
    appendU16(bits)
    append("data")
    appendU32(dataSize)
    data.append(Data(count: Int(dataSize)))
    try data.write(to: url, options: .atomic)
    return url
  }
}
