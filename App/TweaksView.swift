import SwiftUI

struct TweaksView: View {
  @ObservedObject private var access = AccessController.shared
  @ObservedObject private var remote = RemoteCallModel.shared
  @StateObject private var runner = TweakRunner()
  @State private var showRespring = false

  var body: some View {
    List {
      Section {
        if !access.isReady {
          Button {
            access.prepare()
          } label: {
            Label(access.isWorking ? "Preparing access…" : "Prepare Access",
                  systemImage: "bolt.fill")
          }
          .disabled(access.isWorking || !DeviceGate.isSupported)
          if access.isWorking { ProgressView(value: access.progress) }
          Text(access.message).font(.caption).foregroundStyle(.secondary)
        } else {
          Label("Kernel access ready", systemImage: "checkmark.seal.fill")
            .foregroundStyle(L1ghtTheme.mint)
        }

        HStack(spacing: 10) {
          Image(systemName: remote.ready ? "wand.and.stars" : "wand.and.stars.inverse")
            .foregroundStyle(remote.ready ? L1ghtTheme.mint : L1ghtTheme.accent)
          VStack(alignment: .leading, spacing: 2) {
            Text("SpringBoard RemoteCall").font(.headline)
            Text(remote.status).font(.caption).foregroundStyle(.secondary)
          }
        }
        LabeledContent("Profile", value: remote.hasProfile ? remote.profile : "No profile loaded")
        HStack {
          Button {
            remote.start()
          } label: {
            Label(remote.ready ? "Session Ready" : "Open Session",
                  systemImage: "link.circle.fill")
          }
          .disabled(remote.busy || remote.ready || !access.isReady)
          Spacer()
          Button(role: .destructive) {
            remote.stop()
          } label: {
            Label("Close Session", systemImage: "xmark.circle")
          }
          .disabled(remote.busy || !remote.ready)
        }
        Button(role: .destructive) {
          showRespring = true
        } label: {
          Label("Respring SpringBoard", systemImage: "arrow.clockwise")
        }
        .disabled(remote.busy || !remote.ready)
        if !runner.message.isEmpty {
          Text(runner.message).font(.caption).foregroundStyle(.secondary)
        }
        if runner.busy { ProgressView() }
      } header: {
        Text("RemoteCall")
      } footer: {
        Text("Tweaks apply into SpringBoard through TaskRop RemoteCall backed by kernel read/write. iOS 27.0–27.2.1 uses the universal RemoteCall offsets table for every device/build in the 24A/24B window; the session is opened on demand when you apply a tweak. Respring restores non-persistent tweaks.")
      }

      Section("L1ght Originals") {
        NavigationLink {
          CylinderRebornView()
        } label: {
          tweakRow("Cylinder Reborn",
                   "3D Cube, Page Turn, Fade, Zoom and Wave Home Screen transitions",
                   icon: "cube.transparent")
        }
        NavigationLink {
          Dock3DView()
        } label: {
          tweakRow("Dock 3D",
                   "Perspective-tilted Dock with depth",
                   icon: "dock.rectangle")
        }
        NavigationLink {
          MobileGooseView()
        } label: {
          tweakRow("MobileGoose",
                   "Walking goose overlay with random turns and HONK bubbles",
                   icon: "bird.fill")
        }
      }

      Section("Cyanide Tweaks") {
        NavigationLink {
          HomeTweaksView()
        } label: {
          tweakRow("Home Screen",
                   "DarkSword switches, Layout Extras, Dock & Grid, SpringBoard Materials",
                   icon: "square.grid.2x2")
        }
        NavigationLink {
          AppSwitcherTweaksView()
        } label: {
          tweakRow("App Switcher & Multitasking",
                   "Grid App Switcher, Floating Dock, Auto-Close Cards, Locked Previews",
                   icon: "rectangle.stack")
        }
        NavigationLink {
          StatusBarTweaksView()
        } label: {
          tweakRow("Status Bar",
                   "StatBar, NSBar network speed, NiceBar Lite text slots",
                   icon: "cellularbars")
        }
        NavigationLink {
          SystemTweaksView()
        } label: {
          tweakRow("System & Power",
                   "Gravity Lite, Powercuff, Drag Coefficient, Silent Automations",
                   icon: "gearshape.2")
        }
      }

      Section {
        Text("Applied tweaks run inside SpringBoard until it restarts; a respring returns to stock. Kernel access and each tweak report exact failures in the Log tab.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .navigationTitle("Tweaks")
    .alert("Respring SpringBoard?", isPresented: $showRespring) {
      Button("Cancel", role: .cancel) {}
      Button("Respring", role: .destructive) {
        runner.run("Respring") { L1ghtRemoteCallRespring(0.4) }
      }
    } message: {
      Text("SpringBoard will relaunch. Live tweaks and non-persistent patches are cleared.")
    }
  }

  private func tweakRow(_ title: String, _ detail: String, icon: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(L1ghtTheme.accent)
        .frame(width: 30)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.body)
        Text(detail).font(.caption).foregroundStyle(.secondary)
          .lineLimit(2)
      }
    }
  }
}
