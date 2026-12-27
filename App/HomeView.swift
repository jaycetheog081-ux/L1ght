import Combine
import Foundation
import SwiftUI

struct HomeView: View {
  @ObservedObject private var access = AccessController.shared
  @ObservedObject private var log = L1ghtLog.shared
  @ObservedObject private var remote = RemoteCallModel.shared

  @State private var kernelBackend = "Not prepared"
  @State private var kernelActive = false
  @State private var kernelProfile = "Not prepared"
  @State private var kernelBase: UInt64 = 0
  @State private var kernelSlide: UInt64 = 0

  private let ticker = Timer.publish(every: 0.6, on: .main, in: .common).autoconnect()

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 10) {
            Image(systemName: "sun.max.fill")
              .font(.system(size: 26, weight: .semibold))
              .foregroundStyle(L1ghtTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
              Text("L1ght").font(.title2.weight(.bold))
              Text("Universal iOS kernel tweak console")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
          HStack(spacing: 8) {
            badge(DeviceGate.backendLabel, color: DeviceGate.isSupported ? L1ghtTheme.mint : L1ghtTheme.amber)
            badge(access.isReady ? "Access ready" : "Access not ready",
                  color: access.isReady ? L1ghtTheme.mint : L1ghtTheme.amber)
          }
          Text(DeviceGate.deviceLabel)
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
        .padding(.vertical, 4)
      }

      Section {
        if !access.isReady {
          Button {
            access.prepare()
          } label: {
            Label(access.isWorking ? "Preparing access…" : "Prepare Access",
                  systemImage: "bolt.fill")
          }
          .disabled(access.isWorking || !DeviceGate.isSupported)
          if access.isWorking {
            ProgressView(value: access.progress)
              .tint(L1ghtTheme.accent)
          }
        } else {
          Label("Access ready", systemImage: "checkmark.seal.fill")
            .foregroundStyle(L1ghtTheme.mint)
        }
        Text(access.message)
          .font(.footnote)
          .foregroundStyle(.secondary)
        if let reason = DeviceGate.unsupportedReason {
          Text(reason)
            .font(.footnote)
            .foregroundStyle(L1ghtTheme.amber)
        }
      } header: {
        Text("Access")
      } footer: {
        Text("L1ght selects the backend automatically: Terminus ANE KRW on iOS 27.0–27.2.1 (24A/24B, all devices in the window, exact-build kernelcache + KPF profile) or DarkSword/Lara on iOS 17.0–18.7.1 and 26.0–26.0.1 (arm64e, excluding A19/A19 Pro and M5). Close any debugger before preparing access.")
      }

      Section("Device") {
        LabeledContent("Machine", value: DeviceGate.machine ?? "—")
        LabeledContent("OS", value: "\(DeviceGate.osVersionString) (\(DeviceGate.build ?? "—"))")
        LabeledContent("Backend", value: DeviceGate.backendLabel)
        LabeledContent("Gate", value: DeviceGate.isSupported ? "Supported" : "Unsupported")
      }

      Section("Capabilities") {
        LabeledContent("RemoteCall tweaks", value: access.isReady ? (remote.ready ? "Session ready" : "Ready to open session") : "Prepare access")
        LabeledContent("Kernel R/W", value: kernelStatusText)
        LabeledContent("Kernel backend", value: kernelBackend)
        LabeledContent("Profile", value: kernelProfile)
        if kernelActive {
          LabeledContent("Kernel base", value: hex(kernelBase))
          LabeledContent("Kernel slide", value: hex(kernelSlide))
        }
      }

      Section {
        Text(log.lines.last ?? "No log entries yet.")
          .font(.caption.monospaced())
          .foregroundStyle(.secondary)
          .lineLimit(4)
      } header: {
        Text("Latest activity")
      } footer: {
        Text("Credits: Cyanide and Lara tweak research (RemoteCall, DarkSword, SBCustomizer, Layout Extras, StatBar, NSBar, NiceBar Lite, Gravity Lite, Powercuff, Floating Dock, Locked Previews, Silent Automations, SB Materials), Terminus + FilzaJailed27 ANE kernel R/W and dynamic profiles, plus L1ght originals Cylinder Reborn and Dock 3D.")
      }
    }
    .navigationTitle("L1ght")
    .onAppear { refresh() }
    .onReceive(ticker) { _ in refresh() }
  }

  private var kernelStatusText: String {
    if kernelActive { return "Active" }
    if DeviceGate.usesTerminus && access.isReady { return "Session stopped" }
    if DeviceGate.usesDarkSword && access.isReady { return "Ready on demand" }
    return "Prepare access"
  }

  private func refresh() {
    kernelBackend = L1ghtKernelBackendName()
    kernelActive = L1ghtKernelIsActive()
    kernelProfile = L1ghtKernelProfileDescription()
    kernelBase = L1ghtKernelBaseAddress()
    kernelSlide = L1ghtKernelSlideValue()
  }

  private func hex(_ value: UInt64) -> String {
    String(format: "0x%016llx", value)
  }

  private func badge(_ text: String, color: Color) -> some View {
    Text(text)
      .font(.caption2.weight(.semibold))
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(color.opacity(0.16), in: Capsule())
      .foregroundStyle(color)
  }
}
