import Combine
import SwiftUI

struct StatusBarTweaksView: View {
  @StateObject private var runner = TweakRunner()
  @ObservedObject private var access = AccessController.shared

  @State private var statCelsius = true
  @State private var statNet = true
  @State private var statCPU = false
  @State private var statLabels = true
  @State private var statNetworkOnly = false
  @State private var statActive = false

  @State private var nsPosition = 0
  @State private var nsActive = false

  @State private var niceText = "L1ght"
  @State private var niceSlot = 0
  @State private var niceCelsius = true

  private let ticker = Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()
  private let nsPositions = ["Top Left", "Bottom Left", "Top Right", "Bottom Right", "Center"]
  private let niceSlots = ["Top Left", "Top Right", "Bottom Left", "Bottom Right", "Bottom Center"]

  var body: some View {
    List {
      Section {
        if runner.busy { ProgressView() }
        Text(runner.message.isEmpty ? "Status bar overlays refresh through a live RemoteCall loop while enabled." : runner.message)
          .font(.caption).foregroundStyle(.secondary)
      }

      Section {
        Toggle("Celsius", isOn: $statCelsius)
        Toggle("Show network speed", isOn: $statNet)
        Toggle("Show CPU", isOn: $statCPU)
        Toggle("Show labels", isOn: $statLabels)
        Toggle("Network only", isOn: $statNetworkOnly)
        HStack {
          Button {
            let p = (statCelsius, statNet, statCPU, statLabels, statNetworkOnly)
            runner.run("StatBar") {
              L1ghtLiveStatBarStart(p.0, p.1, p.2, p.3, p.4)
            }
          } label: {
            Label(statActive ? "Restart StatBar" : "Apply StatBar", systemImage: "play.fill")
          }
          .disabled(runner.busy || !access.isReady)
          Spacer()
          Button(role: .destructive) {
            runner.run("Stop StatBar") { L1ghtLiveStatBarStop(); return true }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !statActive)
        }
      } header: {
        Text("StatBar")
      } footer: {
        Text("Cyanide StatBar port: battery temperature, free RAM, network speed and CPU readout in a dedicated SpringBoard status-bar window.")
      }

      Section {
        Picker("Position", selection: $nsPosition) {
          ForEach(0..<nsPositions.count, id: \.self) { index in
            Text(nsPositions[index]).tag(index)
          }
        }
        HStack {
          Button {
            let p = nsPosition
            runner.run("NSBar") { L1ghtLiveNSBarStart(p) }
          } label: {
            Label(nsActive ? "Restart NSBar" : "Apply NSBar", systemImage: "play.fill")
          }
          .disabled(runner.busy || !access.isReady)
          Spacer()
          Button(role: .destructive) {
            runner.run("Stop NSBar") { L1ghtLiveNSBarStop(); return true }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !nsActive)
        }
      } header: {
        Text("NSBar")
      } footer: {
        Text("Cyanide NSBar port: live download/upload speed pill positioned around the status bar.")
      }

      Section {
        TextField("Custom text", text: $niceText)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Picker("Slot", selection: $niceSlot) {
          ForEach(0..<niceSlots.count, id: \.self) { index in
            Text(niceSlots[index]).tag(index)
          }
        }
        Toggle("Celsius", isOn: $niceCelsius)
        HStack {
          Button {
            let p = (niceText, niceSlot, niceCelsius)
            runner.run("NiceBar Lite") {
              L1ghtRemoteCallApplyNiceBar(p.0, p.1, p.2)
            }
          } label: {
            Label("Apply NiceBar", systemImage: "play.fill")
          }
          .disabled(runner.busy || !access.isReady)
          Spacer()
          Button(role: .destructive) {
            runner.run("Stop NiceBar") { L1ghtRemoteCallStopNiceBar() }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !access.isReady)
        }
      } header: {
        Text("NiceBar Lite (custom text slot)")
      } footer: {
        Text("Cyanide NiceBar Lite port: the full slot engine is built in; this screen drives a single custom-text slot. The engine also provides time formats, weather text, battery temperature, free RAM, network speed, uptime, date, IP, disk and thermal state for future slot editors.")
      }
    }
    .navigationTitle("Status Bar")
    .onAppear { refresh() }
    .onReceive(ticker) { _ in refresh() }
  }

  private func refresh() {
    statActive = L1ghtLiveStatBarActive()
    nsActive = L1ghtLiveNSBarActive()
  }
}
