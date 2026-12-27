import SwiftUI

enum L1ghtTheme {
  static let accent = Color(red: 0.20, green: 0.78, blue: 0.98)
  static let mint = Color(red: 0.35, green: 0.92, blue: 0.72)
  static let amber = Color(red: 1.00, green: 0.72, blue: 0.28)
  static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

extension View {
  func l1ghtCard() -> some View {
    self
      .padding(14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(L1ghtTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
  }
}
