import SwiftUI

struct ContentView: View {
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    TabView {
      NavigationStack { HomeView() }
        .tabItem { Label("Home", systemImage: "sun.max.fill") }
      NavigationStack { TweaksView() }
        .tabItem { Label("Tweaks", systemImage: "slider.horizontal.3") }
      NavigationStack { KernelConsoleView() }
        .tabItem { Label("Kernel", systemImage: "memorychip") }
      NavigationStack { LogView() }
        .tabItem { Label("Log", systemImage: "text.alignleft") }
    }
    .tint(L1ghtTheme.accent)
    .onAppear {
      L1ghtKeepAlive.shared.start()
      L1ghtLifecycle.shared.didBecomeActive()
    }
    .onChange(of: scenePhase) { _, phase in
      switch phase {
      case .active:
        L1ghtLifecycle.shared.didBecomeActive()
      case .background:
        L1ghtLifecycle.shared.didEnterBackground()
      default:
        break
      }
    }
  }
}
