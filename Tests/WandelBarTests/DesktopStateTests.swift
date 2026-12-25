import AppKit
import Foundation
import Testing
@testable import WandelBar

@Test func storedDesktopDecodesLegacyDataWithoutSourceIdentity() throws {
    let data = Data(#"{"urlString":"file:///Pictures/wallpaper.jpg"}"#.utf8)

    let desktop = try JSONDecoder().decode(StoredDesktop.self, from: data)

    #expect(desktop.url?.path == "/Pictures/wallpaper.jpg")
    #expect(desktop.sourceIdentity == nil)
    #expect(desktop.generatedPath == nil)
}

@Test func capturedDesktopPersistsWallpaperIdentity() {
    let identity = WallpaperIdentity.photosAsset("asset-id")
    let desktop = StoredDesktop.capture(
        url: URL(fileURLWithPath: "/tmp/exported.heic"),
        options: DesktopOptionsSnapshot(options: [:]),
        sourceIdentity: identity
    )

    #expect(desktop.sourceIdentity == identity.stableIdentifier)
}

@Test func secondaryDisplayHasMenuBarOnlyWhenDisplaysHaveSeparateSpaces() {
    #expect(DisplaySnapshot.displayHasMenuBar(isPrimaryDisplay: true, screensHaveSeparateSpaces: true))
    #expect(DisplaySnapshot.displayHasMenuBar(isPrimaryDisplay: false, screensHaveSeparateSpaces: true))
    #expect(DisplaySnapshot.displayHasMenuBar(isPrimaryDisplay: true, screensHaveSeparateSpaces: false))
    #expect(!DisplaySnapshot.displayHasMenuBar(isPrimaryDisplay: false, screensHaveSeparateSpaces: false))
}

@Test func poisonedStretchDesktopOptionsHealToProportionalFillUnlessStoreExplicitlyStretches() {
    let poisonedWorkspace = DesktopOptionsSnapshot(
        imageScaling: Int(NSImageScaling.scaleAxesIndependently.rawValue),
        allowClipping: nil,
        fillColorData: nil
    )
    let fillStore = DesktopOptionsSnapshot(
        imageScaling: Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue),
        allowClipping: true,
        fillColorData: nil
    )
    let explicitStretchStore = DesktopOptionsSnapshot(
        imageScaling: Int(NSImageScaling.scaleAxesIndependently.rawValue),
        allowClipping: false,
        fillColorData: nil
    )

    let resolvedFill = DesktopOptionsSnapshot.resolve(
        storeOptions: fillStore,
        workspaceOptions: poisonedWorkspace
    )
    #expect(resolvedFill.imageScaling == Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue))
    #expect(resolvedFill.allowClipping == true)

    let resolvedWithoutStore = DesktopOptionsSnapshot.resolve(
        storeOptions: nil,
        workspaceOptions: poisonedWorkspace
    )
    #expect(resolvedWithoutStore.imageScaling == Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue))
    #expect(resolvedWithoutStore.allowClipping == true)

    let poisonedStored = StoredDesktop(
        urlString: "file:///Pictures/wallpaper.jpg",
        imageScaling: Int(NSImageScaling.scaleAxesIndependently.rawValue),
        allowClipping: nil,
        fillColorData: nil
    )
    let healed = poisonedStored.normalized(preferring: fillStore)
    #expect(healed.renderOptions.imageScaling == .scaleProportionallyUpOrDown)
    #expect(healed.renderOptions.allowClipping == true)

    let preservedExplicitStretch = poisonedStored.normalized(preferring: explicitStretchStore)
    #expect(preservedExplicitStretch.renderOptions.imageScaling == .scaleAxesIndependently)
}
