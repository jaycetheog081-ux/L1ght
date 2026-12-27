import SwiftUI

struct SystemTweaksView: View {
  @StateObject private var runner = TweakRunner()
  @ObservedObject private var access = AccessController.shared

  @State private var gravityIncludeDock = true
  @State private var gravityMagnitude = 1.0
  @State private var gravityBounce = 0.35
  @State private var gravityFriction = 0.25
  @State private var gravityResistance = 0.15
  @State private var gravityActive = false

  @State private var powerLevel = 1
  @State private var dragCoefficient = 1.0
  @State private var silentHide = false
  @State private var silentStatus = "Not checked"

  private let powerLevels = ["off", "nominal", "light", "moderate", "heavy"]

  var body: some View {
    List {
      Section {
        if runner.busy { ProgressView() }
        Text(runner.message.isEmpty ? "These tweaks use the SpringBoard session or a dedicated daemon session." : runner.message)
          .font(.caption).foregroundStyle(.secondary)
      }

      Section {
        Toggle("Include Dock icons", isOn: $gravityIncludeDock)
        sliderRow("Magnitude", value: $gravityMagnitude, range: 0.2...2.0)
        sliderRow("Bounce", value: $gravityBounce, range: 0.0...1.0)
        sliderRow("Friction", value: $gravityFriction, range: 0.0...1.0)
        sliderRow("Resistance", value: $gravityResistance, range: 0.0...1.0)
        HStack {
          Button {
            let p = (gravityIncludeDock, gravityMagnitude, gravityBounce, gravityFriction, gravityResistance)
            gravityActive = true
            runner.run("Gravity Lite") {
              L1ghtRemoteCallApplyGravity(p.0, p.1, p.2, p.3, p.4)
            }
          } label: {
            Label(gravityActive ? "Restart Gravity" : "Apply Gravity Lite", systemImage: "play.fill")
          }
          .disabled(runner.busy || !access.isReady)
          Spacer()
          Button(role: .destructive) {
            gravityActive = false
            runner.run("Stop Gravity") { L1ghtRemoteCallStopGravity() }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !access.isReady)
        }
        Button {
          runner.run("Gravity Shake") { L1ghtRemoteCallGravityShake(1.4) }
        } label: {
          Label("Shake Icons", systemImage: "waveform.path")
        }
        .disabled(runner.busy || !access.isReady || !gravityActive)
      } header: {
        Text("Gravity Lite")
      } footer: {
        Text("Cyanide RemoteCall port of Gravity: icons gain UIDynamicAnimator physics inside SpringBoard; shake pulses a push force. Applied state ends on Clean Up or respring.")
      }

      Section {
        Picker("Thermal level", selection: $powerLevel) {
          ForEach(0..<powerLevels.count, id: \.self) { index in
            Text(powerLevels[index]).tag(index)
          }
        }
        Button {
          let level = powerLevels[powerLevel]
          runner.run("Powercuff") { L1ghtRemoteCallPowercuff(level) }
        } label: {
          Label("Apply Powercuff", systemImage: "thermometer.medium")
        }
        .disabled(runner.busy || !access.isReady)
      } header: {
        Text("Powercuff")
      } footer: {
        Text("Cyanide Powercuff port: attaches to thermalmonitord and puts CPMSHelper in a thermal simulation mode. It briefly closes the SpringBoard session; the next tweak reopens it. The effect is lost if thermalmonitord restarts.")
      }

      Section {
        sliderRow("Coefficient", value: $dragCoefficient, range: 0.25...2.0, format: "%.2f")
        Button {
          let value = dragCoefficient
          runner.run("Drag Coefficient") { L1ghtRemoteCallApplyDragCoefficient(value) }
        } label: {
          Label("Apply Drag Coefficient", systemImage: "speedometer")
        }
        .disabled(runner.busy || !access.isReady)
      } header: {
        Text("UI Animation Drag Coefficient")
      } footer: {
        Text("Cyanide DarkSword Drag port: patches _UIAnimationDragCoefficient in SpringBoard. Below 1.0 speeds up animations; above 1.0 slows them.")
      }

      Section {
        Toggle(isOn: Binding(
          get: { silentHide },
          set: { newValue in
            silentHide = newValue
            runner.run(newValue ? "Hide Shortcuts Notifications" : "Show Shortcuts Notifications") {
              let result = L1ghtRemoteCallSetSilentAutomations(newValue)
              return result == 0 || result == 1
            }
          }
        )) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Hide Automation Banners")
            Text("Suppress Shortcuts' 'Running your automation' notifications").font(.caption).foregroundStyle(.secondary)
          }
        }
        .disabled(runner.busy || !access.isReady)
        LabeledContent("Saved status", value: silentStatus)
      } header: {
        Text("Silent Automations")
      }

      Section {
        Button(role: .destructive) {
          runner.run("Respring") { L1ghtRemoteCallRespring(0.4) }
        } label: {
          Label("Respring SpringBoard", systemImage: "arrow.clockwise")
        }
        .disabled(runner.busy || !access.isReady)
      } footer: {
        Text("A respring clears non-persistent SpringBoard patches and restores stock UI until you apply again.")
      }
    }
    .navigationTitle("System & Power")
    .onAppear { refresh() }
  }

  private func refresh() {
    DispatchQueue.global(qos: .userInitiated).async {
      let status = Int(L1ghtRemoteCallSilentAutomationsStatus())
      DispatchQueue.main.async {
        silentStatus = Self.silentStatusText(status)
        if status == 1 { silentHide = true }
        if status == 2 { silentHide = false }
      }
    }
  }

  private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String = "%.2f") -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(title).font(.subheadline)
        Spacer()
        Text(String(format: format, value.wrappedValue))
          .font(.caption.monospaced())
          .foregroundStyle(.secondary)
      }
      Slider(value: value, in: range)
        .disabled(runner.busy || !access.isReady)
    }
  }

  private static func silentResultText(_ result: Int) -> String {
    switch result {
    case 0: return "Saved"
    case 1: return "Sent, waiting for SpringBoard to save"
    case 2: return "Unsupported on this iOS"
    default: return "Failed"
    }
  }

  private static func silentStatusText(_ status: Int) -> String {
    switch status {
    case 1: return "Hidden (denied)"
    case 2: return "Shown (authorized)"
    case -1: return "No saved section (default shown)"
    default: return "Status \(status)"
    }
  }
}
