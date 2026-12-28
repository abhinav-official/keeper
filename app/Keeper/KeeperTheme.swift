import AppKit
import SwiftUI

enum KeeperTheme {
    /// Product blue family. Text/tint must pass WCAG AA 4.5:1 in both
    /// appearances, so the tint is adaptive: #3B5A99 on light (6.76:1 on
    /// white), #7FA6E0 on dark (6.83:1 on #1C1C1F). Solid fills keep the
    /// brand blue; white on accentLift is 5.04:1.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.498, green: 0.651, blue: 0.878, alpha: 1)
            : NSColor(red: 0.231, green: 0.353, blue: 0.600, alpha: 1)
    })
    static let accentSolid = Color(red: 0.231, green: 0.353, blue: 0.600)
    static let accentDeep = Color(red: 0.176, green: 0.267, blue: 0.525)
    static let accentLift = Color(red: 0.294, green: 0.431, blue: 0.698)
    /// Warning text: #B45309 on light (5.02:1), #FF9F0A on dark (8.27:1).
    /// System orange is 2.20:1 on white and must not carry text.
    static let warning = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 1.0, green: 0.624, blue: 0.039, alpha: 1)
            : NSColor(red: 0.706, green: 0.325, blue: 0.035, alpha: 1)
    })

    /// Mini panel shade. Whole panel frame carries this alpha, so no
    /// pixel is fully clear: clear pixels let scroll and clicks fall
    /// through to the app behind (Chrome). 0.15 sits in the owner
    /// range 0.1 to 0.2, light shade in light mode, dark in dark.
    static let panelShadeOpacity: Double = 0.15
    /// Invisible capture alpha on panel background. Defines window
    /// shape for scroll/clicks without a visible box.
    static let panelCaptureAlpha: Double = 0.01
    static var panelShade: Color {
        Color(nsColor: .windowBackgroundColor).opacity(panelShadeOpacity)
    }

    static let gradient = LinearGradient(
        colors: [accentSolid, accentLift],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let prominentGradient = LinearGradient(
        colors: [accentLift, accentSolid],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// WCAG contrast math, unit-tested against the M2 thresholds.
enum KeeperContrast {
    static func ratio(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let l1 = max(luminance(a), luminance(b))
        let l2 = min(luminance(a), luminance(b))
        return (l1 + 0.05) / (l2 + 0.05)
    }
    static func luminance(_ rgb: (Double, Double, Double)) -> Double {
        func f(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * f(rgb.0) + 0.7152 * f(rgb.1) + 0.0722 * f(rgb.2)
    }
    // Measured pairs (sRGB)
    static let accentLight = (0.231, 0.353, 0.600)
    static let accentDark = (0.498, 0.651, 0.878)
    static let accentLiftRGB = (0.294, 0.431, 0.698)
    static let warningLight = (0.706, 0.325, 0.035)
    static let warningDark = (1.0, 0.624, 0.039)
    static let white = (1.0, 1.0, 1.0)
    static let darkBackground = (0.11, 0.11, 0.12)
}
