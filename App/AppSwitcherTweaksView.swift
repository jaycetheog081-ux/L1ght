import SwiftUI

struct AppSwitcherTweaksView: View {
  @StateObject private var runner = TweakRunner()
  @ObservedObject private var access = AccessController.shared
  @State private var gridSwitcher = false
  @State private var floatingDock = false
  @State private var lockedPreviews = false
  @State private var autoCloseBundles = ""
  @State private var message = ""

  var body: some View {
    List {
      Section {
        if runner.busy { ProgressView() }
        Text(runner.message.isEmpty ? "All tweaks are applied to SpringBoard through RemoteCall." : runner.message)
          .font(.caption).foregroundStyle(.secondary)
      }

      Section {
        Toggle(isOn: Binding(
          get: { gridSwitcher },
          set: { newValue in
            gridSwitcher = newValue
            runner.run("Grid App Switcher") { L1ghtRemoteCallApplyGridSwitcher(newValue) }
          }
        )) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Grid App Switcher")
            Text("Show app cards in a grid instead of the carousel").font(.caption).foregroundStyle(.secondary)
          }
        }
        .disabled(runner.busy || !access.isReady)

        Toggle(isOn: Binding(
          get: { floatingDock },
          set: { newValue in
            floatingDock = newValue
            runner.run("Floating Dock") { L1ghtRemoteCallApplyFloatingDock(newValue) }
          }
        )) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Floating Dock")
            Text("Use the iPad-style floating Dock with App Library button on iPhone").font(.caption).foregroundStyle(.secondary)
          }
        }
        .disabled(runner.busy || !access.isReady)
      } header: {
        Text("App Switcher")
      }

      Section {
        Toggle(isOn: Binding(
          get: { lockedPreviews },
          set: { newValue in
            lockedPreviews = newValue
            runner.run("Locked App Previews") { L1ghtRemoteCallApplyLockedPreviews(newValue) }
          }
        )) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Show Locked App Previews")
            Text("Keep notification previews visible for apps locked with Require Face ID (opening still asks for Face ID)").font(.caption).foregroundStyle(.secondary)
          }
        }
        .disabled(runner.busy || !access.isReady)
      } header: {
        Text("Notification Previews")
      } footer: {
        Text("Turns off BBAppProtectionMonitor's locked-app preview suppression; the bulletin server saves the normal preview settings. Turning it off locks them again.")
      }

      Section {
        TextField("Bundle IDs, comma separated", text: $autoCloseBundles)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        HStack {
          Button {
            let ids = autoCloseBundles
              .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
              .map { String($0) }
              .filter { !$0.isEmpty }
            runner.run("Auto-Close Switcher Cards") { L1ghtRemoteCallApplyAutoClose(ids) }
          } label: {
            Label("Apply Auto-Close", systemImage: "rectangle.stack.badge.minus")
          }
          .disabled(runner.busy || !access.isReady || autoCloseBundles.trimmingCharacters(in: .whitespaces).isEmpty)
          Spacer()
          Button(role: .destructive) {
            runner.run("Stop Auto-Close") { L1ghtRemoteCallStopAutoClose() }
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
          .disabled(runner.busy || !access.isReady)
        }
      } header: {
        Text("Auto-Close Switcher Cards")
      } footer: {
        Text("When a listed app quits, SpringBoard removes its App Switcher card. Useful for launchers and push receivers that open another app and exit.")
      }
    }
    .navigationTitle("Switcher")
    .onAppear {
      floatingDock = L1ghtRemoteCallFloatingDockHasState()
      lockedPreviews = L1ghtRemoteCallLockedPreviewsPending()
    }
  }
}
