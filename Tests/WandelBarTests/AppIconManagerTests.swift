import AppKit
import Foundation
import Testing
@testable import WandelBar

@Test func allThirteenBundledAppIconsExistAndHaveTransparentCorners() throws {
    #expect(AppIconOption.all.count == 13)
    #expect(AppIconOption.defaultOption.id == "midnight")
    #expect(AppIconOption.defaultOption.name == "Midnight")
    #expect(AppIconOption.all.first == .defaultOption)
    #expect(Set(AppIconOption.all.map(\.id)).count == 13)
    #expect(Set(AppIconOption.all.map(\.name)).count == 13)

    for option in AppIconOption.all {
        let url = try #require(
            AppIconManager.bundledImageURL(for: option),
            "Missing bundled icon for \(option.id)"
        )
        let image = try #require(NSImage(contentsOf: url), "Unreadable icon for \(option.id)")
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(cg.width == 1024 && cg.height == 1024, "Unexpected dimensions for \(option.id)")

        var cornerPixel = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(
            CGContext(
                data: &cornerPixel,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.draw(cg, in: CGRect(x: -2, y: -2, width: cg.width, height: cg.height))
        #expect(cornerPixel[3] == 0, "Expected transparent outer corner on \(option.id)")
    }
}

@MainActor
@Test func appIconManagerPersistsSelectionAndRestoresDefaultCleanly() {
    let suite = "WandelBarTests.AppIconManager.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    var appliedAppIcons: [Bool] = []
    var appliedBundleIcons: [Bool] = []

    let manager = AppIconManager(
        defaults: defaults,
        storageKey: "selectedIcon",
        applyApplicationIcon: { appliedAppIcons.append($0 != nil) },
        applyBundleIcon: { appliedBundleIcons.append($0 != nil) }
    )

    #expect(manager.selectedOption == .defaultOption)

    manager.applyStoredSelection()
    #expect(appliedAppIcons == [false])
    #expect(appliedBundleIcons.isEmpty)

    manager.select(id: "prism")
    #expect(manager.selectedOption.id == "prism")
    #expect(defaults.string(forKey: "selectedIcon") == "prism")
    #expect(appliedAppIcons == [false, true])
    #expect(appliedBundleIcons == [true])

    let reloaded = AppIconManager(
        defaults: defaults,
        storageKey: "selectedIcon",
        applyApplicationIcon: { appliedAppIcons.append($0 != nil) },
        applyBundleIcon: { appliedBundleIcons.append($0 != nil) }
    )
    #expect(reloaded.selectedOption.id == "prism")
    reloaded.applyStoredSelection()
    #expect(appliedAppIcons == [false, true, true])
    #expect(appliedBundleIcons == [true, true])

    reloaded.resetToDefault()
    #expect(reloaded.selectedOption == .defaultOption)
    #expect(defaults.string(forKey: "selectedIcon") == nil)
    #expect(appliedAppIcons == [false, true, true, false])
    #expect(appliedBundleIcons == [true, true, false])
}
