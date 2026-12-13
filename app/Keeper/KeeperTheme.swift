import SwiftUI

enum KeeperTheme {
    /// Classic Facebook blue anchor (D-012 / D-013 product colour).
    static let accent = Color(red: 0.231, green: 0.353, blue: 0.600)
    static let accentDeep = Color(red: 0.176, green: 0.267, blue: 0.525)
    static let accentLift = Color(red: 0.294, green: 0.431, blue: 0.698)

    static let gradient = LinearGradient(
        colors: [accent, accentLift],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let prominentGradient = LinearGradient(
        colors: [accentLift, accent],
        startPoint: .top,
        endPoint: .bottom
    )
}
