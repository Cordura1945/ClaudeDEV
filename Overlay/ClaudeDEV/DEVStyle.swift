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
enum DEVStyle {
    static let canvas = Color.devDynamic(light: 0xF5F6F8, dark: 0x11151D)
    static let surface = Color.devDynamic(light: 0xFFFFFF, dark: 0x1B2230)
    static let accent = Color.devDynamic(light: 0x166B66, dark: 0x81DBCA)
    static let line = Color.devDynamic(light: 0xDEE3E8, dark: 0x303C4B)
    static let amber = Color.devDynamic(light: 0x9D5507, dark: 0xF4B774)
}
extension View {
    func devCard() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(DEVStyle.line, lineWidth: 1))
    }
}
