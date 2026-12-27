import SwiftUI

struct HomeTweaksView: View {
  @StateObject private var runner = TweakRunner()
  @ObservedObject private var access = AccessController.shared

  @State private var darkSword: [Int: Bool] = [0: false, 1: false, 2: false, 3: false, 4: false, 5: false]
  @State private var extraLeft = 0.0
  @State private var extraRight = 0.0
  @State private var extraTop = 0.0
  @State private var extraBottom = 0.0
  @State private var dockLeft = 0.0
  @State private var dockRight = 0.0
  @State private var homeScale = 1.0
  @State private var dockScale = 1.0

  @State private var dockIcons = 4
  @State private var homeCols = 4
  @State private var homeRows = 6
  @State private var hideLabels = false
  @State private var arrangePages = false

  @State private var clearDock = false
  @State private var clearFolders = false
  @State private var clearCC = false

  private struct DarkTweak: Identifiable {
    let id: Int
    let name: String
    let detail: String
  }

  private let darkTweaks = [
    DarkTweak(id: 0, name: "Disable App Library", detail: "Remove the App Library page from the Home Screen"),
    DarkTweak(id: 1, name: "Disable Icon Fly-In", detail: "Skip the icon fly-in animation after unlock"),
    DarkTweak(id: 2, name: "Hide New App Dots", detail: "Clear blue new-app dots and suppress new ones"),
    DarkTweak(id: 3, name: "Zero Wake Animation", detail: "Remove the wake animation latency"),
    DarkTweak(id: 4, name: "Zero Backlight Fade", detail: "Remove the display fade-in/fade-out"),
    DarkTweak(id: 5, name: "Double Tap to Lock", detail: "Double-tap the Home Screen to lock the device"),
  ]

  var body: some View {
    List {
      Section {
        Text(runner.message.isEmpty ? "Apply one tweak at a time; each reports its exact result." : runner.message)
          .font(.caption).foregroundStyle(.secondary)
        if runner.busy { ProgressView() }
      } header: {
        Text("Home Screen Tweaks")
      }

      Section("DarkSword SpringBoard Patches") {
        ForEach(darkTweaks) { item in
          Toggle(isOn: darkBinding(item.id)) {
            VStack(alignment: .leading, spacing: 2) {
              Text(item.name)
              Text(item.detail).font(.caption).foregroundStyle(.secondary)
            }
          }
          .disabled(runner.busy || !access.isReady)
        }
      }

      Section("Layout Extras (DarkSword-Tweaks port)") {
        sliderRow("Home left padding", value: $extraLeft, range: -20...40)
        sliderRow("Home right padding", value: $extraRight, range: -20...40)
        sliderRow("Home top padding", value: $extraTop, range: -20...60)
        sliderRow("Home bottom padding", value: $extraBottom, range: -20...60)
        sliderRow("Dock left padding", value: $dockLeft, range: -16...40)
        sliderRow("Dock right padding", value: $dockRight, range: -16...40)
        sliderRow("Home icon scale", value: $homeScale, range: 0.8...1.2, format: "%.2f")
        sliderRow("Dock icon scale", value: $dockScale, range: 0.8...1.2, format: "%.2f")
        HStack {
          Button {
            let values = (extraLeft, extraRight, extraTop, extraBottom, dockLeft, dockRight, homeScale, dockScale)
            runner.run("Apply Layout Extras") {
              L1ghtRemoteCallApplyLayout(values.0, values.1, values.2, values.3,
                                         values.4, values.5, values.6, values.7)
            }
          } label: {
            Label("Apply Layout", systemImage: "rectangle.3.group")
          }
          .disabled(runner.busy || !access.isReady)
          Spacer()
          Button(role: .destructive) {
            runner.run("Restore Layout") {
              L1ghtRemoteCallRestoreLayout()
            }
          } label: {
            Label("Restore", systemImage: "arrow.uturn.backward")
          }
          .disabled(runner.busy || !access.isReady)
        }
      }

      Section("Dock & Grid (SBCustomizer)") {
        Stepper("Dock icons: \(dockIcons)", value: $dockIcons, in: 4...7)
        Stepper("Home columns: \(homeCols)", value: $homeCols, in: 3...6)
        Stepper("Home rows: \(homeRows)", value: $homeRows, in: 4...8)
        Toggle("Hide icon labels", isOn: $hideLabels)
        Toggle("Rearrange pages to fit", isOn: $arrangePages)
        Button {
          let values = (dockIcons, homeCols, homeRows, hideLabels, arrangePages)
          runner.run("Apply Dock & Grid") {
            L1ghtRemoteCallApplySBCustomizer(Int32(values.0), Int32(values.1), Int32(values.2),
                                             values.3, values.4, 24, 24, false, nil)
          }
        } label: {
          Label("Apply Dock & Grid", systemImage: "square.grid.3x3")
        }
        .disabled(runner.busy || !access.isReady)
      }

      Section("SpringBoard Materials (Lara port)") {
        Toggle("Clear Dock background", isOn: $clearDock)
        Toggle("Clear Folder backgrounds", isOn: $clearFolders)
        Toggle("Clear Control Center blur", isOn: $clearCC)
        Button {
          let values = (clearDock, clearFolders, clearCC)
          runner.run("Apply SpringBoard Materials") {
            L1ghtRemoteCallApplyMaterials(values.0, values.1, values.2)
          }
        } label: {
          Label("Apply Materials", systemImage: "square.on.square")
        }
        .disabled(runner.busy || !access.isReady)
      }
    }
    .navigationTitle("Home Screen")
    .onAppear { refreshPending() }
  }

  private func darkBinding(_ id: Int) -> Binding<Bool> {
    Binding(
      get: { darkSword[id] ?? false },
      set: { newValue in
        darkSword[id] = newValue
        let name = darkTweaks.first(where: { $0.id == id })?.name ?? "DarkSword \(id)"
        runner.run(name) {
          L1ghtRemoteCallApplyDarkSword(id, newValue)
        }
      }
    )
  }

  private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String = "%.0f") -> some View {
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

  private func refreshPending() {
    for item in darkTweaks {
      darkSword[item.id] = L1ghtRemoteCallDarkSwordPending(item.id)
    }
  }
}
