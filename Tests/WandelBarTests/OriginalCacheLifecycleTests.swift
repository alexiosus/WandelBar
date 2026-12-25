import Foundation
import Testing
@testable import WandelBar

@Test func staleOriginalPruningPreservesReferencedFiles() throws {
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: directory) }

    let referenced = directory.appendingPathComponent("referenced.heic")
    let orphaned = directory.appendingPathComponent("orphaned.heic")
    let recent = directory.appendingPathComponent("recent.heic")
    for file in [referenced, orphaned, recent] {
        try Data("image".utf8).write(to: file)
    }

    let now = Date()
    let oldDate = now.addingTimeInterval(-30 * 24 * 60 * 60)
    try fileManager.setAttributes([.modificationDate: oldDate], ofItemAtPath: referenced.path)
    try fileManager.setAttributes([.modificationDate: oldDate], ofItemAtPath: orphaned.path)

    OriginalCachePruner(fileManager: fileManager).prune(
        directories: [directory],
        preserving: [referenced],
        olderThan: now.addingTimeInterval(-14 * 24 * 60 * 60)
    )

    #expect(fileManager.fileExists(atPath: referenced.path))
    #expect(!fileManager.fileExists(atPath: orphaned.path))
    #expect(fileManager.fileExists(atPath: recent.path))
}

@Test func missingWallpaperIsNotConsideredDirectlyReadable() throws {
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: directory) }

    let existing = directory.appendingPathComponent("wallpaper.heic")
    let missing = directory.appendingPathComponent("missing.heic")
    try Data("image".utf8).write(to: existing)

    #expect(WallpaperFileValidator.isReadableRegularFile(existing, fileManager: fileManager))
    #expect(!WallpaperFileValidator.isReadableRegularFile(missing, fileManager: fileManager))
    #expect(!WallpaperFileValidator.isReadableRegularFile(directory, fileManager: fileManager))
}

@Test func legacyPhotosCacheURLRecoversItsAssetIdentifier() {
    let cacheDirectory = URL(fileURLWithPath: "/tmp/WandelBar/Originals/Photos", isDirectory: true)
    let identifier = "8583E207-2FE2-437B-8D94-9A1082446039"
    let legacyURL = cacheDirectory.appendingPathComponent(identifier).appendingPathExtension("heic")
    let hashedURL = cacheDirectory
        .appendingPathComponent(String(repeating: "a", count: 64))
        .appendingPathExtension("heic")
    let unrelatedURL = URL(fileURLWithPath: "/tmp/elsewhere/\(identifier).heic")

    #expect(
        WallpaperStoreResolver.legacyPhotosAssetIdentifier(
            in: legacyURL,
            photosCacheDirectory: cacheDirectory
        ) == identifier
    )
    #expect(
        WallpaperStoreResolver.legacyPhotosAssetIdentifier(
            in: hashedURL,
            photosCacheDirectory: cacheDirectory
        ) == nil
    )
    #expect(
        WallpaperStoreResolver.legacyPhotosAssetIdentifier(
            in: unrelatedURL,
            photosCacheDirectory: cacheDirectory
        ) == nil
    )
}

@Test func generatedWallpaperContainmentRejectsDirectoryAndSiblingPrefixes() {
    let directory = URL(fileURLWithPath: "/tmp/WandelBar/Generated", isDirectory: true)
    let child = directory.appendingPathComponent("wallpaper.jpg")
    let siblingPrefix = URL(fileURLWithPath: "/tmp/WandelBar/Generated-Backup/wallpaper.jpg")
    let escaped = directory.appendingPathComponent("../outside.jpg").standardizedFileURL

    #expect(GeneratedWallpaperPaths.contains(child, in: directory))
    #expect(!GeneratedWallpaperPaths.contains(directory, in: directory))
    #expect(!GeneratedWallpaperPaths.contains(siblingPrefix, in: directory))
    #expect(!GeneratedWallpaperPaths.contains(escaped, in: directory))
}

@Test func staleRenderIsRejectedWhenPublicWorkspaceShowsANewWallpaper() {
    let generatedDirectory = URL(fileURLWithPath: "/tmp/WandelBar/Generated", isDirectory: true)
    let original = WallpaperIdentity.file(URL(fileURLWithPath: "/Pictures/original.jpg"))
    let replacement = URL(fileURLWithPath: "/Pictures/replacement.jpg")

    #expect(!WallpaperCurrentness.isCurrent(
        expected: original,
        storeIdentity: nil,
        workspaceURL: replacement,
        generatedDirectory: generatedDirectory
    ))
}

@Test func currentGeneratedWallpaperAllowsASettingsReapplyWhenStoreIsUnavailable() {
    let generatedDirectory = URL(fileURLWithPath: "/tmp/WandelBar/Generated", isDirectory: true)
    let generated = generatedDirectory.appendingPathComponent("current.jpg")

    #expect(WallpaperCurrentness.isCurrent(
        expected: .photosAsset("asset-a"),
        storeIdentity: nil,
        workspaceURL: generated,
        generatedDirectory: generatedDirectory
    ))
}

@Test func changedPhotosAssetTriggersRefreshWithoutExportingIt() {
    let generatedDirectory = URL(fileURLWithPath: "/tmp/WandelBar/Generated", isDirectory: true)
    let generated = generatedDirectory.appendingPathComponent("current.jpg")

    #expect(WallpaperRefreshPolicy.shouldRefresh(
        workspaceURL: generated,
        storeIdentity: .photosAsset("asset-b"),
        savedSourceIdentity: WallpaperIdentity.photosAsset("asset-a").stableIdentifier,
        savedURL: URL(fileURLWithPath: "/tmp/WandelBar/Originals/Photos/cached.heic"),
        generatedDirectory: generatedDirectory
    ))
}

@Test func wallpaperIdentityRoundTripsThroughPersistence() {
    let identities: [WallpaperIdentity] = [
        .file(URL(fileURLWithPath: "/Pictures/wallpaper image.jpg")),
        .photosAsset("8583E207-2FE2-437B-8D94-9A1082446039/L0/001")
    ]

    for identity in identities {
        #expect(WallpaperIdentity(stableIdentifier: identity.stableIdentifier) == identity)
    }
}

@Test func newSpaceRecoversOriginalFromTheVisibleGeneratedWallpaper() {
    let generatedURL = URL(fileURLWithPath: "/tmp/WandelBar/Generated/space-two.jpg")
    var spaceTwo = StoredDesktop.capture(
        url: URL(fileURLWithPath: "/Pictures/current-space-original.jpg"),
        options: DesktopOptionsSnapshot(options: [:]),
        sourceIdentity: .file(URL(fileURLWithPath: "/Pictures/current-space-original.jpg"))
    )
    spaceTwo.generatedPath = generatedURL.path

    var otherDisplay = StoredDesktop.capture(
        url: URL(fileURLWithPath: "/Pictures/other-display.jpg"),
        options: DesktopOptionsSnapshot(options: [:])
    )
    otherDisplay.generatedPath = generatedURL.path

    let recovered = GeneratedWallpaperRecovery.storedDesktop(
        matching: generatedURL,
        displayIDs: ["display", "legacy-display"],
        in: [
            "display::space-two": spaceTwo,
            "other-display::space-two": otherDisplay
        ]
    )

    #expect(recovered?.url?.path == "/Pictures/current-space-original.jpg")
}

@Test func turningOffKeepsAVideoWallpaperTheUserPickedLater() {
    // WandelBar's generated wallpaper is gone: the user switched to a video wallpaper
    // while it was on. Restoring the stored still would overwrite that choice.
    #expect(
        WallpaperRestorePolicy.shouldAbandonStoredOriginal(
            currentIsGenerated: false,
            unsupportedReason: "video wallpapers are not supported"
        )
    )
}

@Test func turningOffStillRestoresWhenWandelBarsWallpaperIsOnScreen() {
    #expect(
        !WallpaperRestorePolicy.shouldAbandonStoredOriginal(
            currentIsGenerated: true,
            unsupportedReason: "video wallpapers are not supported"
        )
    )
}

@Test func turningOffPreservesANewOrdinaryWallpaper() {
    #expect(WallpaperRestorePolicy.shouldAbandonStoredOriginal(
        currentIsGenerated: false, unsupportedReason: nil
    ))
}

@Test func externalDisplayRecoversOriginalFromPrimaryDisplaysGeneratedWallpaper() {
    let generatedDirectory = URL(fileURLWithPath: "/tmp/WandelBar/Generated", isDirectory: true)
    let inheritedGeneratedURL = generatedDirectory.appendingPathComponent(
        "display-primary-3024x1964-mountain-8061eb74-1965-48bf-bd35-4f20e78fb551.jpg"
    )
    let originalURL = URL(fileURLWithPath: "/Pictures/mountain.jpg")
    var primaryDesktop = StoredDesktop.capture(
        url: originalURL,
        options: DesktopOptionsSnapshot(options: [:]),
        sourceIdentity: .file(originalURL)
    )
    primaryDesktop.generatedPath = inheritedGeneratedURL.path

    let saved = ["primary-uuid::space-primary": primaryDesktop]

    let directRecovered = GeneratedWallpaperRecovery.storedDesktop(
        matching: inheritedGeneratedURL,
        displayIDs: ["external-uuid", "2"],
        in: saved
    )
    #expect(directRecovered?.url == originalURL)

    let fullRecovered = GeneratedWallpaperRecovery.recoverStoredDesktop(
        generatedURLs: [inheritedGeneratedURL],
        displayIDs: ["external-uuid", "2"],
        spaceUUID: "space-external",
        fallbackStoredDesktop: nil,
        generatedDirectory: generatedDirectory,
        in: saved
    )
    #expect(fullRecovered?.url == originalURL)
}

@Test func externalDisplayRecoversOriginalFromRetiredGeneratedWallpaperBySourceStem() {
    let generatedDirectory = URL(fileURLWithPath: "/tmp/WandelBar/Generated", isDirectory: true)
    let retiredGeneratedURL = generatedDirectory.appendingPathComponent(
        "display-primary-3024x1964-walpy-1782254997282-6fd3c98f-5338-4a4b-83e8-13c071c3f3d1.jpg"
    )
    let replacementGeneratedURL = generatedDirectory.appendingPathComponent(
        "display-primary-3024x1964-walpy-1782254997282-f6d15983-caf4-40ff-b224-4d8cd0e9191a.jpg"
    )
    let originalURL = URL(fileURLWithPath: "/Pictures/walpy_1782254997282.png")
    var primaryDesktop = StoredDesktop.capture(
        url: originalURL,
        options: DesktopOptionsSnapshot(options: [:]),
        sourceIdentity: .file(originalURL)
    )
    primaryDesktop.generatedPath = replacementGeneratedURL.path

    let recovered = GeneratedWallpaperRecovery.recoverStoredDesktop(
        generatedURLs: [retiredGeneratedURL],
        displayIDs: ["external-uuid", "2"],
        spaceUUID: "space-external",
        fallbackStoredDesktop: nil,
        generatedDirectory: generatedDirectory,
        in: ["primary-uuid::space-primary": primaryDesktop],
        fileExists: { $0 == originalURL.path }
    )

    #expect(recovered?.url == originalURL)
}

@Test func foreignGeneratedWallpaperTriggersRefreshWhenNotRecordedForDisplay() {
    let generatedDirectory = URL(fileURLWithPath: "/tmp/WandelBar/Generated", isDirectory: true)
    let inheritedGenerated = generatedDirectory.appendingPathComponent("primary-render.jpg")

    #expect(WallpaperRefreshPolicy.shouldRefresh(
        workspaceURL: inheritedGenerated,
        storeIdentity: .file(inheritedGenerated),
        savedSourceIdentity: nil,
        savedURL: nil,
        generatedDirectory: generatedDirectory,
        hasMatchingStoredGeneratedFile: false
    ))
}

@Test func preparedWallpaperSourceRecoversExternalDisplayInheritingPrimaryRender() throws {
    let fileManager = FileManager.default
    let appSupportWandelBar = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WandelBar", isDirectory: true)
    let scratchOriginals = appSupportWandelBar
        .appendingPathComponent("Originals/Test-\(UUID().uuidString)", isDirectory: true)
    let generatedDirectory = fileManager.temporaryDirectory
        .appendingPathComponent("WandelBarGenerated-\(UUID().uuidString)", isDirectory: true)
    try fileManager.createDirectory(at: scratchOriginals, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: generatedDirectory, withIntermediateDirectories: true)
    defer {
        try? fileManager.removeItem(at: scratchOriginals)
        try? fileManager.removeItem(at: generatedDirectory)
    }

    let originalURL = scratchOriginals.appendingPathComponent("wallpaper.png")
    let sampleURL = try #require(PresetSampleBackground.renderURL)
    try fileManager.copyItem(at: sampleURL, to: originalURL)

    let primaryGeneratedURL = generatedDirectory.appendingPathComponent(
        "display-primary-3024x1964-wallpaper-\(UUID().uuidString.lowercased()).jpg"
    )
    try fileManager.copyItem(at: sampleURL, to: primaryGeneratedURL)

    // Reproduce macOS writing the primary display's generated render into SystemDefault
    // inside Index.plist, then assigning it to a newly connected external display.
    let indexURL = generatedDirectory
        .deletingLastPathComponent()
        .appendingPathComponent("Index-\(UUID().uuidString).plist")
    defer { try? fileManager.removeItem(at: indexURL) }
    let choiceConfig = try PropertyListSerialization.data(
        fromPropertyList: [
            "type": "imageFile",
            "url": ["relative": primaryGeneratedURL.absoluteString]
        ],
        format: .binary,
        options: 0
    )
    let indexPlist: [String: Any] = [
        "SystemDefault": [
            "Desktop": [
                "Content": [
                    "Choices": [[
                        "Provider": "com.apple.wallpaper.choice.image",
                        "Files": [],
                        "Configuration": choiceConfig
                    ]]
                ]
            ]
        ]
    ]
    let indexData = try PropertyListSerialization.data(
        fromPropertyList: indexPlist,
        format: .binary,
        options: 0
    )
    try indexData.write(to: indexURL)

    var primaryStored = StoredDesktop.capture(
        url: originalURL,
        options: DesktopOptionsSnapshot(options: [:]),
        sourceIdentity: .file(originalURL)
    )
    primaryStored.generatedPath = primaryGeneratedURL.path

    let externalDisplay = DisplaySnapshot(
        id: "external-\(UUID().uuidString)",
        uuid: "external-\(UUID().uuidString)",
        localizedName: "External Display",
        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1416),
        backingScaleFactor: 2,
        statusBarThickness: 24
    )
    let input = ScreenInput(
        display: externalDisplay,
        spaceUUID: "new-external-space-\(UUID().uuidString)",
        workspaceURL: primaryGeneratedURL,
        options: DesktopOptionsSnapshot(options: [:]),
        settings: .default,
        textureURL: nil
    )

    let result = WallpaperController.preparedWallpaperSource(
        for: input,
        saved: ["primary-display::primary-space": primaryStored],
        resolver: WallpaperStoreResolver(
            indexURL: indexURL,
            generatedDirectory: generatedDirectory
        ),
        generatedDirectory: generatedDirectory
    )

    switch result {
    case .success(let prepared):
        #expect(prepared.originalURL.standardizedFileURL == originalURL.standardizedFileURL)
    case .failure(let error):
        Issue.record("Expected external display wallpaper recovery to succeed, got: \(error.localizedDescription)")
    }

    // Even if the inherited generated file in Index.plist was later deleted while the
    // external display was unplugged, resolver must not block on QuickLook and must still
    // recover the original wallpaper.
    try fileManager.removeItem(at: primaryGeneratedURL)
    let retiredResult = WallpaperController.preparedWallpaperSource(
        for: input,
        saved: ["primary-display::primary-space": primaryStored],
        resolver: WallpaperStoreResolver(
            indexURL: indexURL,
            generatedDirectory: generatedDirectory
        ),
        generatedDirectory: generatedDirectory
    )
    switch retiredResult {
    case .success(let prepared):
        #expect(prepared.originalURL.standardizedFileURL == originalURL.standardizedFileURL)
    case .failure(let error):
        Issue.record("Expected recovery from deleted generated entry in Index.plist to succeed, got: \(error.localizedDescription)")
    }
}
