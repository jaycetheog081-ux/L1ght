import Combine
import SwiftUI

struct MobileGooseView: View {
  @StateObject private var runner = TweakRunner()
  @State private var active = false
  private let ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

  var body: some View {
    List {
      Section {
        HStack(spacing: 12) {
          Text("🪿").font(.system(size: 34))
          VStack(alignment: .leading, spacing: 2) {
            Text("MobileGoose").font(.headline)
            Text(active ? "Goose is loose on SpringBoard" : "Not active")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        if runner.busy { ProgressView() }
        HStack {
          Button {
            runner.run("MobileGoose") {
              L1ghtMobileGooseStart()
            }
          } label: {
            Label(active ? "Restart Goose" : "Release the Goose", systemImage: "bird.fill")
          }
          .disabled(runner.busy || !AccessController.shared.isReady)
          Spacer()
          Button(role: .destructive) {
            runner.run("MobileGoose stop") {
              L1ghtMobileGooseStop()
              return true
            }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !active)
        }
        Text(runner.message).font(.caption).foregroundStyle(.secondary)
      } footer: {
        Text("Jailed RemoteCall port of pixelomer's MobileGoose. A transparent SpringBoard overlay window walks a goose around the screen with random turns and HONK bubbles. Stop or respring removes it.")
      }
    }
    .navigationTitle("MobileGoose")
    .onAppear { active = L1ghtMobileGooseActive() }
    .onReceive(ticker) { _ in
      let now = L1ghtMobileGooseActive()
      if active != now { active = now }
    }
  }
}
