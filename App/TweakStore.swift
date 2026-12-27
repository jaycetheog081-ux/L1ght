import Combine
import Foundation

@MainActor
final class TweakStore: ObservableObject {
  @Published private(set) var records: [TweakRecord] = []
  @Published private(set) var message = "Loading the feature flag catalog…"
  @Published private(set) var liveDomainCount = 0
  @Published private(set) var isBusy = false
  @Published private(set) var needsOwnershipRepair = false

  private struct Snapshot { let data: Data? }
  private var snapshots: [String: Snapshot] = [:]

  func refresh() {
    do {
      let (definitions, liveCount) = TweakCatalog.load()
      liveDomainCount = liveCount
      let canReadOverrides = AccessController.shared.isReady && DeviceGate.isSupported
      let overrideFiles = canReadOverrides ? try TweakStorage.readOverrides() : [:]
      var parsedOverrides: [String: [String: [String: Any]]] = [:]
      for (domain, data) in overrideFiles {
        parsedOverrides[domain] = try TweakCatalog.parseDomain(data)
      }
      snapshots = overrideFiles.mapValues { Snapshot(data: $0) }
      let allDomains = Set(definitions.keys).union(parsedOverrides.keys)
      var result: [TweakRecord] = []
      for domain in allDomains.sorted() {
        let source = definitions[domain] ?? [:]
        let overrides = parsedOverrides[domain] ?? [:]
        for name in Set(source.keys).union(overrides.keys).sorted() {
          let sourceFields = source[name] ?? [:]
          let overrideFields = overrides[name] ?? [:]
          let state: OverrideState
          if !canReadOverrides { state = .unread }
          else if let value = TweakCatalog.bool(overrideFields["Enabled"]) {
            state = value ? .on : .off
          } else { state = .inherited }
          result.append(TweakRecord(
            key: TweakID(domain: domain, name: name),
            defaultEnabled: TweakCatalog.bool(sourceFields["Enabled"]),
            developmentPhase: sourceFields["DevelopmentPhase"] as? String,
            override: state,
            isDefinedBySystem: source[name] != nil))
        }
      }
      records = result
      needsOwnershipRepair = TweakStorage.hasOwnershipReceipts
      if !DeviceGate.isSupported {
        message = DeviceGate.unsupportedReason ?? "This device is not supported."
      } else if needsOwnershipRepair {
        message = "A directory ownership receipt needs repair before any flag can change."
      } else if !canReadOverrides {
        message = "Catalog loaded. Prepare access to read and change overrides."
      } else {
        message = "\(result.count) flags across \(allDomains.count) domains. Restart affected apps or the device after changing a flag."
      }
    } catch {
      records = []
      snapshots = [:]
      message = "Refresh failed: \(error.localizedDescription)"
    }
  }

  func set(_ id: TweakID, enabled: Bool?) {
    guard !isBusy else { return }
    guard AccessController.shared.isReady else {
      message = "Prepare access first"
      return
    }
    guard records.contains(where: { $0.key == id }) else {
      message = "Flag is not in the current catalog"
      return
    }
    let expected = snapshots[id.domain]?.data
    let domain = id.domain
    let name = id.name
    isBusy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try TweakStorage.update(id, expected: expected, enabled: enabled) }
      DispatchQueue.main.async {
        guard let self else { return }
        self.isBusy = false
        self.refresh()
        switch result {
        case .success:
          self.message = "\(domain)/\(name): \(enabled.map { $0 ? "forced on" : "forced off" } ?? "using default")."
        case .failure(let error):
          self.message = "Change failed: \(error.localizedDescription)"
        }
      }
    }
  }

  @discardableResult
  func addCustomTweak(domain: String, name: String, enabled: Bool) -> Bool {
    guard !isBusy else { return false }
    guard AccessController.shared.isReady else {
      message = "Prepare access before adding a custom flag."
      return false
    }
    guard !TweakStorage.hasOwnershipReceipts else {
      message = "Repair directory ownership before adding a custom flag."
      return false
    }
    guard TweakCatalog.validComponent(domain) else {
      message = "Invalid domain. Use letters, digits, '.', '-', or '_' (max 200 characters)."
      return false
    }
    guard TweakCatalog.validFlagName(name) else {
      message = "Invalid flag name (max 512 characters, no control characters)."
      return false
    }
    let id = TweakID(domain: domain, name: name)
    guard !records.contains(where: { $0.key == id }) else {
      message = "\(domain)/\(name) is already in the list."
      return false
    }
    let expected = snapshots[domain]?.data
    isBusy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result {
        try TweakStorage.update(id, expected: expected, enabled: enabled)
      }
      DispatchQueue.main.async {
        guard let self else { return }
        self.isBusy = false
        self.refresh()
        switch result {
        case .success:
          self.message = "Custom flag \(domain)/\(name): \(enabled ? "forced on" : "forced off")."
        case .failure(let error):
          self.message = "Add failed: \(error.localizedDescription)"
        }
      }
    }
    return true
  }

  func repairOwnership() {
    guard !isBusy else { return }
    guard AccessController.shared.isReady else {
      message = "Prepare access before repairing ownership."
      return
    }
    isBusy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try TweakStorage.repairOwnership() }
      DispatchQueue.main.async {
        guard let self else { return }
        self.isBusy = false
        self.refresh()
        switch result {
        case .success:
          self.message = "Directory ownership restored."
        case .failure(let error):
          self.message = "Ownership repair failed: \(error.localizedDescription)"
        }
      }
    }
  }
}
