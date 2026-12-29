import SwiftUI

struct LogView: View {
  @ObservedObject private var log = L1ghtLog.shared

  var body: some View {
    ScrollView {
      Text(log.text + (L1ghtRemoteCallTranscript().isEmpty ? "" : "\n\n--- RemoteCall transcript ---\n" + L1ghtRemoteCallTranscript()))
        .font(.caption.monospaced())
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .padding(14)
    }
    .navigationTitle("Log")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button(role: .destructive) {
          log.clear()
        } label: {
          Label("Clear", systemImage: "trash")
        }
        .disabled(log.lines.isEmpty)
      }
    }
  }
}
