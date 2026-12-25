import SwiftUI

enum Theme {
    static let background = Color(red: 0.043, green: 0.055, blue: 0.078)
    static let card = Color(red: 0.082, green: 0.102, blue: 0.141)
    static let cardSoft = Color(red: 0.11, green: 0.14, blue: 0.19)
    static let stroke = Color.white.opacity(0.07)
    static let accent = Color(red: 0.23, green: 0.51, blue: 0.96)
    static let green = Color(red: 0.16, green: 0.78, blue: 0.55)
    static let orange = Color(red: 0.96, green: 0.68, blue: 0.20)
    static let red = Color(red: 0.94, green: 0.40, blue: 0.40)
    static let cyan = Color(red: 0.36, green: 0.78, blue: 0.98)
    static let violet = Color(red: 0.56, green: 0.55, blue: 0.98)
    static let textSecondary = Color(red: 0.62, green: 0.67, blue: 0.75)
    static let console = Color(red: 0.02, green: 0.027, blue: 0.043)
}

extension View {
    func cardBackground(cornerRadius: CGFloat = 16) -> some View {
        self
            .background(Theme.card, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            )
    }
}
