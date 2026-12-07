import SwiftUI
import ZeroDeckKit

extension Color {
    init(rgb: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255,
                  opacity: opacity)
    }

    static let deckBackground = Color(rgb: Palette.appBackground)
    static let deckLit = Color(rgb: Palette.litAccent)
    static let deckPanel = Color(rgb: 0x171922)
}
