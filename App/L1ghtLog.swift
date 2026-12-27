import Combine
import Foundation

final class L1ghtLog: ObservableObject {
  static let shared = L1ghtLog()

  @Published private(set) var lines: [String] = []
  private let limit = 600
  private let stampFormatter: DateFormatter

  private init() {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    stampFormatter = formatter
  }

  func append(_ message: String) {
    let line = String(message).trimmingCharacters(in: .newlines)
    guard !line.isEmpty else { return }
    let stamp = stampFormatter.string(from: Date())
    for part in line.split(separator: "\n", omittingEmptySubsequences: false) {
      lines.append("[\(stamp)] \(part)")
    }
    if lines.count > limit {
      lines.removeFirst(lines.count - limit)
    }
  }

  func clear() {
    lines.removeAll()
  }

  var text: String {
    lines.isEmpty ? "No entries yet." : lines.joined(separator: "\n")
  }
}
