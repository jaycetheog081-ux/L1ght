import SwiftUI

struct ContentView: View {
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
    .onAppear { L1ghtKeepAlive.shared.start() }
  }
}
