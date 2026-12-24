import SwiftUI
import UIKit

extension UIColor {
    convenience init(devHex: UInt32) {
        self.init(red: CGFloat((devHex >> 16) & 255) / 255, green: CGFloat((devHex >> 8) & 255) / 255, blue: CGFloat(devHex & 255) / 255, alpha: 1)
    }
}
extension Color {
    static func devDynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(devHex: dark) : UIColor(devHex: light) })
    }
}

/// Visual language of the user's Claudia project, applied only to the frontend.
enum DEVStyle {
    static let canvas = Color.devDynamic(light: 0xFAF9F5, dark: 0x1F1E1D)
    static let sidebar = Color.devDynamic(light: 0xF3F1EA, dark: 0x262624)
    static let surface = Color.devDynamic(light: 0xFFFFFF, dark: 0x30302E)
    static let bubble = Color.devDynamic(light: 0xEFECE3, dark: 0x393937)
    static let code = Color.devDynamic(light: 0xF4F2EC, dark: 0x262624)
    static let line = Color.devDynamic(light: 0xE3DFD4, dark: 0x45443F)
    static let ink = Color.devDynamic(light: 0x1F1E1D, dark: 0xF2F0E8)
    static let muted = Color.devDynamic(light: 0x6F6D66, dark: 0xA6A39A)
    static let accent = Color.devDynamic(light: 0xC96442, dark: 0xD97757)
    static let amber = Color.devDynamic(light: 0x9D5507, dark: 0xF4B774)
    static let danger = Color.devDynamic(light: 0xC0392B, dark: 0xF07167)
    static let added = Color.devDynamic(light: 0x2E8B57, dark: 0x5CD08A)
    static let shadow = Color.black.opacity(0.06)
    // The mark: cream as in the app icon on dark, a dark brown on light, where cream would vanish.
    static let markTop = Color.devDynamic(light: 0x6B5241, dark: 0xF6DDBF)
    static let markBottom = Color.devDynamic(light: 0x33261F, dark: 0xC8A379)
    static let markCodeTop = Color.devDynamic(light: 0xD87F57, dark: 0xD87F57)
    static let markCodeBottom = Color.devDynamic(light: 0xAA5431, dark: 0xAA5431)
}
extension View {
    func devCard() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(DEVStyle.line, lineWidth: 1))
    }
}
