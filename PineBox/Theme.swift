import SwiftUI

/// 深色影院主题：近黑底色 + 琥珀点缀。
/// 图标一律使用 SF Symbols 矢量图标。
enum Theme {
    static let background = Color(red: 0.055, green: 0.06, blue: 0.075)      // #0E0F13
    static let surface = Color(red: 0.10, green: 0.11, blue: 0.14)           // 卡片
    static let surfaceElevated = Color(red: 0.14, green: 0.15, blue: 0.18)
    static let accent = Color(red: 0.96, green: 0.65, blue: 0.26)            // 琥珀橙
    static let accentSoft = Color(red: 0.96, green: 0.65, blue: 0.26).opacity(0.15)
    static let textPrimary = Color(red: 0.95, green: 0.95, blue: 0.96)
    static let textSecondary = Color(red: 0.55, green: 0.56, blue: 0.64)
    static let divider = Color.white.opacity(0.08)
    static let danger = Color(red: 0.90, green: 0.36, blue: 0.36)

    static let cornerRadius: CGFloat = 16

    static let cardGradient = LinearGradient(
        colors: [surface, Color(red: 0.12, green: 0.13, blue: 0.17)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let accentGradient = LinearGradient(
        colors: [accent, Color(red: 0.98, green: 0.78, blue: 0.45)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}
