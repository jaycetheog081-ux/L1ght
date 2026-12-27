import Combine
import Foundation

final class RemoteCallModel: ObservableObject {
  static let shared = RemoteCallModel()

  @Published private(set) var ready = false
  @Published private(set) var busy = false
  @Published private(set) var status = "Idle"
  @Published private(set) var profile = ""
  @Published private(set) var hasProfile = false

  private var timer: Timer?

  private init() {
    refresh()
    timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
      self?.refresh()
    }
    if let timer { RunLoop.main.add(timer, forMode: .common) }
  }

  deinit { timer?.invalidate() }

  func refresh() {
    let newReady = L1ghtRemoteCallIsReady()
    let newBusy = L1ghtRemoteCallIsBusy()
    let newStatus = L1ghtRemoteCallStatus()
    let newProfile = L1ghtRemoteCallProfileDescription()
    let newHas = L1ghtRemoteCallHasProfile()
    if ready != newReady { ready = newReady }
    if busy != newBusy { busy = newBusy }
    if status != newStatus { status = newStatus }
    if profile != newProfile { profile = newProfile }
    if hasProfile != newHas { hasProfile = newHas }
  }

  func start() {
    L1ghtRemoteCallStart { [weak self] line in
      DispatchQueue.main.async {
        L1ghtLog.shared.append("RemoteCall: \(line)")
        self?.refresh()
      }
    }
    refresh()
  }

  func stop() {
    L1ghtLiveStopAll()
    L1ghtRemoteCallStop()
    refresh()
  }
}

final class TweakRunner: ObservableObject {
  @Published var busy = false
  @Published var message = ""

  func run(_ label: String, work: @escaping () -> Bool) {
    guard !busy else { return }
    busy = true
    message = "\(label)…"
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let ok = work()
      DispatchQueue.main.async {
        self?.busy = false
        self?.message = ok ? "\(label): done" : "\(label): failed — check Log"
        L1ghtLog.shared.append("\(label): \(ok ? "ok" : "failed")")
      }
    }
  }

  func note(_ text: String) {
    message = text
  }
}
