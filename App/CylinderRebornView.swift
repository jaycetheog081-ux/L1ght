import Combine
import SwiftUI

struct CylinderRebornView: View {
  @StateObject private var runner = TweakRunner()
  @State private var style = 0
  @State private var active = false
  private let ticker = Timer.publish(every: 0.6, on: .main, in: .common).autoconnect()

  private struct CylinderStyle: Identifiable {
    let id: Int
    let name: String
    let detail: String
  }

  private let styles = [
    CylinderStyle(id: 0, name: "Cube", detail: "Pages fold around a 3D cube as you swipe"),
    CylinderStyle(id: 1, name: "Page Turn", detail: "Angled page-turn rotation with depth and fade"),
    CylinderStyle(id: 2, name: "Fade", detail: "Cross-fade pages with a subtle scale"),
    CylinderStyle(id: 3, name: "Zoom", detail: "Outgoing page shrinks away while the next zooms in"),
    CylinderStyle(id: 4, name: "Wave", detail: "Gentle 3D wave and vertical squash between pages"),
  ]

  var body: some View {
    List {
      Section {
        HStack(spacing: 12) {
          Image(systemName: active ? "cube.transparent.fill" : "cube.transparent")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(active ? L1ghtTheme.mint : L1ghtTheme.accent)
          VStack(alignment: .leading, spacing: 2) {
            Text("Cylinder Reborn").font(.headline)
            Text(active ? "Running" : "Not active").font(.caption).foregroundStyle(.secondary)
          }
        }
        Picker("Effect", selection: $style) {
          ForEach(styles) { item in
            Text(item.name).tag(item.id)
          }
        }
        .pickerStyle(.inline)
        Text(styles.first(where: { $0.id == style })?.detail ?? "")
          .font(.caption)
          .foregroundStyle(.secondary)
        if runner.busy { ProgressView() }
        HStack {
          Button {
            runner.run("Cylinder Reborn") {
              L1ghtCylinderRebornStart(style)
            }
          } label: {
            Label(active ? "Restart Effect" : "Start Effect", systemImage: "play.fill")
          }
          .disabled(runner.busy || !AccessController.shared.isReady)
          Spacer()
          Button(role: .destructive) {
            runner.run("Cylinder Reborn stop") {
              L1ghtCylinderRebornStop()
              return true
            }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !active)
        }
        Text(runner.message).font(.caption).foregroundStyle(.secondary)
      } footer: {
        Text("L1ght original (not part of Lara or Cyanide). A live RemoteCall loop reads the Home Screen scroll view and writes CATransform3D matrices and opacity onto each SBIconListView page layer. Stop or respring restores stock page scrolling.")
      }
    }
    .navigationTitle("Cylinder Reborn")
    .onAppear { active = L1ghtCylinderRebornActive() }
    .onReceive(ticker) { _ in
      let now = L1ghtCylinderRebornActive()
      if active != now { active = now }
    }
  }
}
