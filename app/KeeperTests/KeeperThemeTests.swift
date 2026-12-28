import SwiftUI
import XCTest
@testable import Keeper

final class KeeperThemeTests: XCTestCase {
    func testAccentTextPassesAAInBothAppearances() {
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio(KeeperContrast.accentLight, KeeperContrast.white), 4.5)
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio(KeeperContrast.accentDark, KeeperContrast.darkBackground), 4.5)
    }

    func testWarningTextPassesAAInBothAppearances() {
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio(KeeperContrast.warningLight, KeeperContrast.white), 4.5)
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio(KeeperContrast.warningDark, KeeperContrast.darkBackground), 4.5)
    }

    func testWhiteOnUserBubbleGradientPassesAA() {
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio(KeeperContrast.white, KeeperContrast.accentLight), 4.5)
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio(KeeperContrast.white, KeeperContrast.accentLiftRGB), 4.5)
    }

    func testPrimaryTextOnMaterialPillPassesAA() {
        // Top pill / notice sit on regularMaterial, not the 0.15 shade,
        // so backdrop behind the panel cannot drop text contrast.
        // Material approximates white in light, darkBackground in dark.
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio((0, 0, 0), KeeperContrast.white), 4.5)
        XCTAssertGreaterThanOrEqual(
            KeeperContrast.ratio(KeeperContrast.white, KeeperContrast.darkBackground), 4.5)
    }

    func testFloatingCardTextPassesAAWorstBackdrop() {
        // RA v0.3.2: chat column shade 0.15 over any backdrop, cards
        // and pills control background 0.94 over the shade. Text
        // never sits on the shade alone. Worst backdrops: pure
        // black and pure white, both appearances. System colors
        // measured on this Mac: window/control bg white light,
        // 0.118 gray dark; label alpha 0.847; secondary alpha
        // 0.498 light (3.9:1, fails, replaced by secondaryText
        // alpha 0.65), 0.549 dark.
        let cases: [(shade: (Double, Double, Double),
                     card: (Double, Double, Double),
                     text: (Double, Double, Double),
                     primaryAlpha: Double)] = [
            ((1, 1, 1), (1, 1, 1), (0, 0, 0), 0.847),          // light
            ((0.118, 0.118, 0.118), (0.118, 0.118, 0.118),
             (1, 1, 1), 0.847),                                  // dark
        ]
        for c in cases {
            for backdrop in [(0.0, 0.0, 0.0), (1.0, 1.0, 1.0)] {
                let shade = KeeperContrast.composite(
                    c.shade, alpha: KeeperTheme.panelShadeOpacity, over: backdrop)
                let card = KeeperContrast.composite(c.card, alpha: 0.94, over: shade)
                let primary = KeeperContrast.composite(
                    c.text, alpha: c.primaryAlpha, over: card)
                XCTAssertGreaterThanOrEqual(
                    KeeperContrast.ratio(primary, card), 4.5,
                    "primary on card, backdrop \(backdrop)")
                let secondary = KeeperContrast.composite(
                    c.text, alpha: 0.65, over: card)
                XCTAssertGreaterThanOrEqual(
                    KeeperContrast.ratio(secondary, card), 4.5,
                    "secondaryText on card, backdrop \(backdrop)")
                // Citation chip: control bg 0.82 over the keeper card.
                let chip = KeeperContrast.composite(c.card, alpha: 0.82, over: card)
                let chipText = KeeperContrast.composite(
                    c.text, alpha: c.primaryAlpha, over: chip)
                XCTAssertGreaterThanOrEqual(
                    KeeperContrast.ratio(chipText, chip), 4.5,
                    "citation text on chip, backdrop \(backdrop)")
            }
        }
    }

    func testOldDarkAccentAndLightOrangeFailedAA() {
        // Guards the M2 fix: these were the shipped values.
        XCTAssertLessThan(
            KeeperContrast.ratio(KeeperContrast.accentLight, KeeperContrast.darkBackground), 4.5)
        XCTAssertLessThan(
            KeeperContrast.ratio((1.0, 0.584, 0.0), KeeperContrast.white), 4.5)
    }
}


@MainActor
final class KeeperM2SnapshotTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let suite = "KeeperM2SnapshotTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    private func render<V: View>(_ view: V, name: String, dark: Bool, size: NSSize) throws {
        let dir = URL(fileURLWithPath: "/tmp/keeper-m2-shots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let hosting = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.appearance = hosting.appearance
        window.contentView = hosting
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        hosting.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: dir.appendingPathComponent(name))
        window.orderOut(nil)
        XCTAssertGreaterThan(png.count, 5000)
    }

    func testRenderM2SurfacesLightAndDark() throws {
        let vm = ConversationViewModel()
        let prefs = PermissionPreferences(defaults: defaults())
        let sight = WhatKeeperCannotSeeViewModel(
            preferences: prefs, checker: FullDiskAccessChecker(),
            watchLevelStatus: WatchLevelStatus())
        let chat = ChatSettingsViewModel(
            store: ChatSettingsStore(defaults: defaults()), keyStore: InMemoryBYOKKeyStore())
        let permission = PermissionAskViewModel(preferences: prefs) { _, _ in }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            try render(ConversationView(model: vm, mode: .floating),
                       name: "m2-mini-\(suffix).png", dark: dark, size: NSSize(width: 440, height: 420))
            try render(ConversationView(model: vm, mode: .full),
                       name: "m2-full-\(suffix).png", dark: dark, size: NSSize(width: 640, height: 560))
            try render(SettingsView(sightLimitsModel: sight, chatSettingsModel: chat, preferences: prefs),
                       name: "m2-settings-\(suffix).png", dark: dark, size: NSSize(width: 820, height: 600))
            try render(PermissionAskView(model: permission),
                       name: "m2-permission-\(suffix).png", dark: dark, size: NSSize(width: 680, height: 560))
        }
    }

    func testRenderMiniPanelShadeOverBackdrop() throws {
        // v0.3.1 proof: mini panel over a busy page behind it.
        // Shade covers whole frame, backdrop shows through softened.
        let vm = ConversationViewModel()
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            let backdrop = ZStack {
                (dark ? Color.black : Color.white)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(0..<24, id: \.self) { i in
                        Text("Chrome page line \(i) the quick brown fox jumps over")
                            .font(.title3)
                            .foregroundStyle(dark ? Color.white : Color.black)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(16)
                ConversationView(model: vm, mode: .floating)
                    .frame(width: 440, height: 420)
            }
            let dir = URL(fileURLWithPath: "/tmp/keeper-v031-shots")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let hosting = NSHostingView(rootView: backdrop.environment(\.colorScheme, dark ? .dark : .light))
            hosting.frame = NSRect(x: 0, y: 0, width: 560, height: 540)
            hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.appearance = hosting.appearance
            window.contentView = hosting
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            hosting.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try png.write(to: dir.appendingPathComponent("v031-mini-\(suffix).png"))
            window.orderOut(nil)
            XCTAssertGreaterThan(png.count, 5000)
        }
    }

    func testRenderMiniOwlOutsideOverBackdrop() throws {
        // v0.3.2 proof: owl outside chat window, window invisible,
        // chat column shade only, over a busy page behind.
        let vm = ConversationViewModel()
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            let backdrop = ZStack {
                (dark ? Color.black : Color.white)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(0..<24, id: \.self) { i in
                        Text("Chrome page line \(i) the quick brown fox jumps over")
                            .font(.title3)
                            .foregroundStyle(dark ? Color.white : Color.black)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(16)
                ConversationView(model: vm, mode: .floating)
                    .frame(width: 460, height: 460)
            }
            let dir = URL(fileURLWithPath: "/tmp/keeper-v032-shots")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let hosting = NSHostingView(rootView: backdrop.environment(\.colorScheme, dark ? .dark : .light))
            hosting.frame = NSRect(x: 0, y: 0, width: 580, height: 560)
            hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.appearance = hosting.appearance
            window.contentView = hosting
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            hosting.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try png.write(to: dir.appendingPathComponent("v032-mini-\(suffix).png"))
            window.orderOut(nil)
            XCTAssertGreaterThan(png.count, 5000)
        }
    }
}
