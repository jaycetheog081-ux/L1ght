import Combine
import SwiftUI

struct Dock3DView: View {
  @StateObject private var runner = TweakRunner()
  @State private var intensity = 0.65
  @State private var active = false
  private let ticker = Timer.publish(every: 0.6, on: .main, in: .common).autoconnect()

  var body: some View {
    List {
      Section {
        HStack(spacing: 12) {
          Image(systemName: active ? "dock.rectangle.fill" : "dock.rectangle")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(active ? L1ghtTheme.mint : L1ghtTheme.accent)
          VStack(alignment: .leading, spacing: 2) {
            Text("Dock 3D").font(.headline)
            Text(active ? "Running" : "Not active").font(.caption).foregroundStyle(.secondary)
          }
        }
        VStack(alignment: .leading) {
          Text("Tilt intensity \(IntensityText(intensity))")
            .font(.caption)
            .foregroundStyle(.secondary)
          Slider(value: $intensity, in: 0.2...1.0, step: 0.05)
            .disabled(active)
        }
        if runner.busy { ProgressView() }
        HStack {
          Button {
            runner.run("Dock 3D") {
              L1ghtDock3DStart(intensity)
            }
          } label: {
            Label(active ? "Restart" : "Apply Dock 3D", systemImage: "play.fill")
          }
          .disabled(runner.busy || !AccessController.shared.isReady)
          Spacer()
          Button(role: .destructive) {
            runner.run("Dock 3D stop") {
              L1ghtDock3DStop()
              return true
            }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !active)
        }
        Text(runner.message).font(.caption).foregroundStyle(.secondary)
      } footer: {
        Text("L1ght original (not part of Lara or Cyanide). Applies a perspective CATransform3D to the Dock's SBIconListView layer and re-applies it periodically so SpringBoard layout passes do not flatten it. Stop or respring restores the stock Dock.")
      }
    }
    .navigationTitle("Dock 3D")
    .onAppear { active = L1ghtDock3DActive() }
    .onReceive(ticker) { _ in
      let now = L1ghtDock3DActive()
      if active != now { active = now }
    }
  }
}

private func IntensityText(_ value: Double) -> String {
  String(format: "%.0f%%", value * 100.0)
}
