import Foundation

struct OriginalCachePruner {
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    func prune(
        directories: [URL],
        preserving referencedURLs: [URL],
        olderThan cutoff: Date
    ) {
        let preservedPaths = Set(
            referencedURLs
                .filter(\.isFileURL)
                .map { $0.standardizedFileURL.path }
        )

        for directory in directories {
            guard let files = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey]
            ) else {
                continue
            }

            for file in files {
                let path = file.standardizedFileURL.path
                guard !preservedPaths.contains(path) else { continue }

                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                if modified < cutoff {
                    try? fileManager.removeItem(at: file)
                }
            }
        }
    }
}

enum WallpaperFileValidator {
    static func isReadableRegularFile(
        _ url: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        guard url.isFileURL, fileManager.isReadableFile(atPath: url.path) else {
            return false
        }

        var isDirectory = ObjCBool(false)
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }
}

enum GeneratedWallpaperPaths {
    static func contains(_ candidate: URL, in directory: URL) -> Bool {
        guard candidate.isFileURL, directory.isFileURL else { return false }

        let directoryPath = directory.standardizedFileURL.path
        let candidatePath = candidate.standardizedFileURL.path
        return candidatePath.hasPrefix(directoryPath + "/")
    }

    static func safeSourceName(for source: URL) -> String {
        let sourceName = source.deletingPathExtension().lastPathComponent
        let sanitized = sourceName
            .unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
            .reduce(into: "") { $0.append($1) }
        return String(sanitized.prefix(42))
    }
}

enum WallpaperCurrentness {
    static func isCurrent(
        expected: WallpaperIdentity,
        storeIdentity: WallpaperIdentity?,
        workspaceURL: URL?,
        generatedDirectory: URL
    ) -> Bool {
        if let storeIdentity,
           !isGenerated(storeIdentity, generatedDirectory: generatedDirectory) {
            return storeIdentity.stableIdentifier == expected.stableIdentifier
        }

        guard let workspaceURL else {
            // An unreadable private store and no public fallback is uncertainty, not proof
            // that a background render still belongs to the current wallpaper.
            return false
        }

        if GeneratedWallpaperPaths.contains(workspaceURL, in: generatedDirectory) {
            // The app's own wallpaper is still applied and neither display/Space nor the
            // generation revision changed. The saved original remains the current source.
            return true
        }

        return WallpaperIdentity.file(workspaceURL).stableIdentifier == expected.stableIdentifier
    }

    private static func isGenerated(
        _ identity: WallpaperIdentity,
        generatedDirectory: URL
    ) -> Bool {
        guard let url = identity.fileURL else { return false }
        return GeneratedWallpaperPaths.contains(url, in: generatedDirectory)
    }
}

enum WallpaperRefreshPolicy {
    static func shouldRefresh(
        workspaceURL: URL?,
        storeIdentity: WallpaperIdentity?,
        savedSourceIdentity: String?,
        savedURL: URL?,
        generatedDirectory: URL,
        hasMatchingStoredGeneratedFile: Bool = true
    ) -> Bool {
        guard let workspaceURL else { return true }
        guard GeneratedWallpaperPaths.contains(workspaceURL, in: generatedDirectory) else {
            return true
        }

        guard hasMatchingStoredGeneratedFile else {
            return true
        }

        guard let storeIdentity else {
            return false
        }

        if let fileURL = storeIdentity.fileURL,
           GeneratedWallpaperPaths.contains(fileURL, in: generatedDirectory) {
            return false
        }

        let savedIdentity = savedSourceIdentity
            ?? savedURL.map { WallpaperIdentity.file($0).stableIdentifier }
        return savedIdentity != storeIdentity.stableIdentifier
    }
}

enum WallpaperRestorePolicy {
    /// Never replace a newer wallpaper chosen outside WandelBar, whether still or video.
    static func shouldAbandonStoredOriginal(
        currentIsGenerated: Bool,
        unsupportedReason: String?
    ) -> Bool {
        !currentIsGenerated
    }
}

enum GeneratedWallpaperRecovery {
    static func storedDesktop(
        matching generatedURL: URL,
        displayIDs: [String],
        in saved: [String: StoredDesktop]
    ) -> StoredDesktop? {
        let generatedPath = generatedURL.standardizedFileURL.path
        let uniqueDisplayIDs = Set(displayIDs)

        if let sameDisplay = saved.first(where: { key, desktop in
            belongsToDisplay(key: key, displayIDs: uniqueDisplayIDs)
                && matchesGeneratedPath(desktop.generatedPath, expectedPath: generatedPath)
        })?.value {
            return sameDisplay
        }

        // When a secondary display connects, macOS often initializes its wallpaper from
        // SystemDefault or Space.Default, which points to the primary display's active
        // WandelBar render. Falling back across displays recovers the shared original.
        return saved
            .sorted { $0.key < $1.key }
            .first { _, desktop in
                matchesGeneratedPath(desktop.generatedPath, expectedPath: generatedPath)
            }?.value
    }

    static func recoverStoredDesktop(
        generatedURLs: [URL],
        displayIDs: [String],
        spaceUUID: String?,
        fallbackStoredDesktop: StoredDesktop?,
        generatedDirectory: URL,
        in saved: [String: StoredDesktop],
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> StoredDesktop? {
        func isUsableOriginal(_ desktop: StoredDesktop) -> Bool {
            guard let url = desktop.url else { return false }
            return !GeneratedWallpaperPaths.contains(url, in: generatedDirectory)
        }
        func isExistingUsableOriginal(_ desktop: StoredDesktop) -> Bool {
            guard isUsableOriginal(desktop), let url = desktop.url else { return false }
            return !url.isFileURL || fileExists(url.path)
        }

        let uniqueDisplayIDs = Set(displayIDs)
        let candidatePaths = generatedURLs.map { $0.standardizedFileURL.path }

        for expectedPath in candidatePaths {
            if let sameDisplay = saved.first(where: { key, desktop in
                belongsToDisplay(key: key, displayIDs: uniqueDisplayIDs)
                    && matchesGeneratedPath(desktop.generatedPath, expectedPath: expectedPath)
                    && isUsableOriginal(desktop)
            })?.value {
                return sameDisplay
            }
        }

        let sortedSaved = saved.sorted { $0.key < $1.key }

        for expectedPath in candidatePaths {
            if let crossDisplay = sortedSaved.first(where: { _, desktop in
                matchesGeneratedPath(desktop.generatedPath, expectedPath: expectedPath)
                    && isUsableOriginal(desktop)
            })?.value {
                return crossDisplay
            }
        }

        if let fallbackStoredDesktop, isUsableOriginal(fallbackStoredDesktop) {
            return fallbackStoredDesktop
        }

        // If an unplugged display kept a retired WandelBar render in Index.plist whose
        // generatedPath has since been replaced, match a surviving stored original by the
        // sanitized source stem embedded in the generated filename, then by shared Space.
        for generatedURL in generatedURLs {
            let fileName = generatedURL.deletingPathExtension().lastPathComponent
            let matchingByStem = sortedSaved.filter { _, desktop in
                guard isExistingUsableOriginal(desktop), let originalURL = desktop.url else {
                    return false
                }
                let stem = GeneratedWallpaperPaths.safeSourceName(for: originalURL)
                return !stem.isEmpty && fileName.contains("-\(stem)-")
            }
            if let spaceUUID,
               let sameSpaceStem = matchingByStem.first(where: { key, _ in
                   key.hasSuffix("::\(spaceUUID)")
               })?.value {
                return sameSpaceStem
            }
            if let firstStem = matchingByStem.first?.value {
                return firstStem
            }
        }

        if let spaceUUID,
           let sameSpaceOtherDisplay = sortedSaved.first(where: { key, desktop in
               key.hasSuffix("::\(spaceUUID)") && isExistingUsableOriginal(desktop)
           })?.value {
            return sameSpaceOtherDisplay
        }

        return nil
    }

    private static func belongsToDisplay(key: String, displayIDs: Set<String>) -> Bool {
        displayIDs.contains(key)
            || displayIDs.contains { key.hasPrefix($0 + "::") }
    }

    private static func matchesGeneratedPath(_ storedPath: String?, expectedPath: String) -> Bool {
        guard let storedPath else { return false }
        return URL(fileURLWithPath: storedPath).standardizedFileURL.path == expectedPath
    }
}
