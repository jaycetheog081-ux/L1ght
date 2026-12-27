import Combine
import Foundation
import SwiftUI

final class KernelConsoleModel: ObservableObject {
  @Published var active = false
  @Published var busy = false
  @Published var backend = "Not prepared"
  @Published var profile = "Not prepared"
  @Published var mode = "Idle"
  @Published var infoSummary = ""
  @Published var message = "Prepare Access, then start the kernel session."
  @Published var addressText = "0xfffffff00700c000"
  @Published var valueText = "0x0000000000000000"
  @Published var output = ""
  @Published var showWriteConfirm = false

  private var timer: Timer?

  init() {
    refresh()
    timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
      self?.refresh()
    }
    if let timer { RunLoop.main.add(timer, forMode: .common) }
  }

  deinit { timer?.invalidate() }

  func refresh() {
    let newActive = L1ghtKernelIsActive()
    let newBackend = L1ghtKernelBackendName()
    let newProfile = L1ghtKernelProfileDescription()
    let newInfo = L1ghtKernelIsActive() ? L1ghtKernelInfoSummary() : ""
    if active != newActive { active = newActive }
    if backend != newBackend { backend = newBackend }
    if profile != newProfile { profile = newProfile }
    if infoSummary != newInfo { infoSummary = newInfo }
    let newMode: String
    if newActive {
      newMode = DeviceGate.usesTerminus ? "Terminus session live" : "DarkSword live"
    } else if DeviceGate.usesTerminus && AccessController.shared.isReady {
      newMode = "Session stopped"
    } else if AccessController.shared.isReady {
      newMode = "Ready"
    } else {
      newMode = "Idle"
    }
    if mode != newMode { mode = newMode }
  }

  func start() {
    guard !busy else { return }
    busy = true
    message = "Starting kernel session…"
    append("Starting kernel session (\(backend))…")
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let status = L1ghtKernelSessionStart { line in
        DispatchQueue.main.async {
          self?.append("kernel: \(line)")
        }
      }
      DispatchQueue.main.async {
        guard let self else { return }
        self.busy = false
        if status == 0 {
          self.message = "Kernel session is active."
          self.append("Kernel session active.")
        } else {
          let detail = L1ghtTerminusLastError()
          self.message = "Kernel start failed (\(status)): \(detail)"
          self.append("Kernel start failed (\(status)): \(detail)")
        }
        self.refresh()
      }
    }
  }

  func stop() {
    guard !busy else { return }
    if !DeviceGate.usesTerminus {
      message = "DarkSword kernel R/W stays live until the app exits."
      return
    }
    L1ghtKernelSessionStop()
    message = "Kernel session stopped."
    append("Kernel session stopped.")
    refresh()
  }

  func probe() {
    guard !busy else { return }
    busy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let status = L1ghtKernelProbe()
      let detail = status == 0 ? "" : L1ghtTerminusLastError()
      DispatchQueue.main.async {
        guard let self else { return }
        self.busy = false
        if status == 0 {
          self.message = "Kernel R/W probe passed."
          self.append("Probe passed.")
        } else {
          self.message = "Probe failed (\(status)): \(detail)"
          self.append("Probe failed (\(status)): \(detail)")
        }
        self.refresh()
      }
    }
  }

  func read64() {
    guard let address = parseHex(addressText) else {
      message = "Invalid address: enter a hex value like 0xfffffff00700c000."
      return
    }
    var value: UInt64 = 0
    let status = L1ghtKernelRead64(address, &value)
    if status == 0 {
      let text = hex(value)
      valueText = text
      message = "Read \(text) from \(hex(address))."
      append("READ  \(hex(address)) = \(text)")
    } else {
      let detail = L1ghtTerminusLastError()
      message = "Read failed (\(status)): \(detail)"
      append("READ  \(hex(address)) failed (\(status)): \(detail)")
    }
    refresh()
  }

  func requestWrite() {
    guard !busy else { return }
    guard parseHex(addressText) != nil else {
      message = "Invalid address: enter a hex value like 0xfffffff00700c000."
      return
    }
    guard parseHex(valueText) != nil else {
      message = "Invalid value: enter a 64-bit hex value."
      return
    }
    showWriteConfirm = true
  }

  func performWrite() {
    guard !busy else { return }
    guard let address = parseHex(addressText), let value = parseHex(valueText) else {
      message = "Invalid address or value."
      return
    }
    busy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let status = L1ghtKernelWrite64(address, value)
      var readback: UInt64 = 0
      let readStatus = status == 0 ? L1ghtKernelRead64(address, &readback) : status
      let detail = L1ghtTerminusLastError()
      DispatchQueue.main.async {
        guard let self else { return }
        self.busy = false
        if status == 0 && readStatus == 0 {
          self.message = "Wrote \(self.hex(value)); readback \(self.hex(readback))."
          self.append("WRITE \(self.hex(address)) = \(self.hex(value)) readback \(self.hex(readback))")
        } else if status == 0 {
          self.message = "Wrote \(self.hex(value)) but readback failed (\(readStatus)): \(detail)"
          self.append("WRITE \(self.hex(address)) = \(self.hex(value)) readback failed \(readStatus): \(detail)")
        } else {
          self.message = "Write failed (\(status)): \(detail)"
          self.append("WRITE \(self.hex(address)) failed (\(status)): \(detail)")
        }
        self.refresh()
      }
    }
  }

  func clearOutput() {
    output = ""
  }

  private func append(_ line: String) {
    let stamp = Self.stampFormatter.string(from: Date())
    let entry = "[\(stamp)] \(line)"
    output += output.isEmpty ? entry : "\n\(entry)"
    L1ghtLog.shared.append(line)
  }

  private func parseHex(_ text: String) -> UInt64? {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if s.hasPrefix("0x") { s.removeFirst(2) }
    guard !s.isEmpty, s.count <= 16 else { return nil }
    return UInt64(s, radix: 16)
  }

  private func hex(_ value: UInt64) -> String {
    String(format: "0x%016llx", value)
  }

  private static let stampFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    return formatter
  }()
}

struct KernelConsoleView: View {
  @StateObject private var model = KernelConsoleModel()

  var body: some View {
    List {
      Section {
        HStack(spacing: 12) {
          Image(systemName: model.active ? "memorychip.fill" : "memorychip")
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(model.active ? L1ghtTheme.mint : L1ghtTheme.accent)
            .frame(width: 40, height: 40)
            .background((model.active ? L1ghtTheme.mint : L1ghtTheme.accent).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          VStack(alignment: .leading, spacing: 2) {
            Text(model.backend).font(.headline)
            Text(model.mode).font(.caption).foregroundStyle(.secondary)
          }
        }
        if model.busy { ProgressView() }
        Button {
          model.start()
        } label: {
          Label(model.active ? "Kernel Session Active" : "Start Kernel Session",
                systemImage: "bolt.fill")
        }
        .disabled(model.busy || model.active || !AccessController.shared.isReady)
        Button {
          model.probe()
        } label: {
          Label("Run Kernel R/W Probe", systemImage: "checkmark.shield.fill")
        }
        .disabled(model.busy || !model.active)
        Button(role: .destructive) {
          model.stop()
        } label: {
          Label("Stop Kernel Session", systemImage: "power")
        }
        .disabled(model.busy || !model.active || !DeviceGate.usesTerminus)
        Text(model.message)
          .font(.footnote)
          .foregroundStyle(.secondary)
      } header: {
        Text("Kernel R/W")
      } footer: {
        Text("Works on both universal backends. iOS 27 (Terminus): Terminus derives the exact kernel geometry from this build's kernelcache with KPF, resolves KASLR via the freed-page disclosure, and runs an ANE/socket kernel R/W session. iOS 17–26 (DarkSword/Lara): kernel R/W is already live after Prepare Access, with offsets resolved from the running build's kernelcache. No offsets are guessed for an unknown build.")
      }

      Section("Session") {
        LabeledContent("Backend", value: model.backend)
        LabeledContent("Profile", value: model.profile)
        if !model.infoSummary.isEmpty {
          Text(model.infoSummary)
            .font(.caption.monospaced())
            .textSelection(.enabled)
        }
      }

      Section {
        TextField("Address (hex)", text: $model.addressText)
          .font(.body.monospaced())
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        TextField("Value (64-bit hex)", text: $model.valueText)
          .font(.body.monospaced())
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        HStack {
          Button {
            model.read64()
          } label: {
            Label("Read 64", systemImage: "arrow.down.circle")
          }
          .disabled(model.busy || !model.active)
          Spacer()
          Button(role: .destructive) {
            model.requestWrite()
          } label: {
            Label("Write 64", systemImage: "arrow.up.circle")
          }
          .disabled(model.busy || !model.active)
        }
      } header: {
        Text("Memory")
      } footer: {
        Text("Kernel writes can corrupt memory and panic the device. L1ght reads the qword back after every write and reports the exact result.")
      }

      Section {
        if model.output.isEmpty {
          Text("No kernel operations yet.")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else {
          Text(model.output)
            .font(.caption2.monospaced())
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
          Button(role: .destructive) {
            model.clearOutput()
          } label: {
            Label("Clear Output", systemImage: "trash")
          }
        }
      } header: {
        Text("Activity")
      }
    }
    .navigationTitle("Kernel")
    .alert("Write kernel memory?", isPresented: $model.showWriteConfirm) {
      Button("Cancel", role: .cancel) {}
      Button("Write", role: .destructive) { model.performWrite() }
    } message: {
      Text("\(model.addressText) ← \(model.valueText)\n\nA wrong address can panic the device. Continue only if this address and value are intentional.")
    }
    .onAppear { model.refresh() }
  }
}
