import AppKit
import CoreGraphics

struct StoredDesktop: Codable, Sendable {
    var urlString: String
    var imageScaling: Int?
    var allowClipping: Bool?
    var fillColorData: Data?
    /// Stable identity from the wallpaper store. Unlike an exported Photos cache URL,
    /// this changes when the user selects a different source asset.
    var sourceIdentity: String?
    /// Filesystem path of the generated wallpaper currently applied for this entry, if any.
    var generatedPath: String?

    var url: URL? {
        URL(string: urlString)
    }

    var renderOptions: DesktopRenderOptions {
        DesktopRenderOptions(
            imageScaling: imageScaling.flatMap { NSImageScaling(rawValue: UInt($0)) } ?? .scaleProportionallyUpOrDown,
            allowClipping: allowClipping ?? true,
            fillColor: Self.unarchiveColor(from: fillColorData)
        )
    }

    var workspaceOptions: [NSWorkspace.DesktopImageOptionKey: Any] {
        var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]

        if let imageScaling {
            options[.imageScaling] = imageScaling
        }

        if let allowClipping {
            options[.allowClipping] = allowClipping
        }

        if let fillColor = Self.unarchiveColor(from: fillColorData) {
            options[.fillColor] = fillColor
        }

        return options
    }

    static func capture(
        url: URL,
        options: DesktopOptionsSnapshot,
        sourceIdentity: WallpaperIdentity? = nil
    ) -> StoredDesktop {
        StoredDesktop(
            urlString: url.absoluteString,
            imageScaling: options.imageScaling,
            allowClipping: options.allowClipping,
            fillColorData: options.fillColorData,
            sourceIdentity: sourceIdentity?.stableIdentifier
        )
    }

    /// Repairs entries poisoned by legacy `generatedWallpaperOptions` (`.scaleAxesIndependently`
    /// where `NSWorkspace` omitted `allowClipping`) unless the wallpaper store explicitly
    /// records `StretchToFillScreen`.
    func normalized(preferring storeOptions: DesktopOptionsSnapshot? = nil) -> StoredDesktop {
        var copy = self
        let stretchRaw = Int(NSImageScaling.scaleAxesIndependently.rawValue)
        let storeIsExplicitStretch = storeOptions?.imageScaling == stretchRaw
            && storeOptions?.allowClipping == false

        if copy.imageScaling == stretchRaw, copy.allowClipping == nil, !storeIsExplicitStretch {
            copy.imageScaling = storeOptions?.imageScaling
                ?? Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue)
            copy.allowClipping = storeOptions?.allowClipping ?? true
            if copy.fillColorData == nil {
                copy.fillColorData = storeOptions?.fillColorData
            }
        }
        return copy
    }

    static func archiveColor(_ color: NSColor?) -> Data? {
        guard let color else { return nil }
        return try? NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)
    }

    private static func unarchiveColor(from data: Data?) -> NSColor? {
        guard let data else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data)
    }
}

/// A `Sendable` snapshot of the AppKit desktop-image options, captured on the main
/// thread so wallpaper generation can run off the main thread.
struct DesktopOptionsSnapshot: Sendable {
    var imageScaling: Int?
    var allowClipping: Bool?
    var fillColorData: Data?

    init(
        imageScaling: Int? = nil,
        allowClipping: Bool? = nil,
        fillColorData: Data? = nil
    ) {
        self.imageScaling = imageScaling
        self.allowClipping = allowClipping
        self.fillColorData = fillColorData
    }

    init(options: [NSWorkspace.DesktopImageOptionKey: Any]) {
        imageScaling = (options[.imageScaling] as? NSNumber)?.intValue
        allowClipping = (options[.allowClipping] as? NSNumber)?.boolValue
        fillColorData = StoredDesktop.archiveColor(options[.fillColor] as? NSColor)
    }

    /// Resolves effective desktop placement options, preferring the wallpaper store's
    /// `EncodedOptionValues` over `NSWorkspace.desktopImageOptions(for:)` (which retains
    /// stale scaling values across System Settings wallpaper changes).
    static func resolve(
        storeOptions: DesktopOptionsSnapshot?,
        workspaceOptions: DesktopOptionsSnapshot
    ) -> DesktopOptionsSnapshot {
        if let storeOptions {
            return DesktopOptionsSnapshot(
                imageScaling: storeOptions.imageScaling ?? workspaceOptions.sanitized.imageScaling,
                allowClipping: storeOptions.allowClipping ?? workspaceOptions.sanitized.allowClipping,
                fillColorData: storeOptions.fillColorData ?? workspaceOptions.fillColorData
            )
        }
        return workspaceOptions.sanitized
    }

    var sanitized: DesktopOptionsSnapshot {
        let stretchRaw = Int(NSImageScaling.scaleAxesIndependently.rawValue)
        if imageScaling == stretchRaw, allowClipping == nil {
            return DesktopOptionsSnapshot(
                imageScaling: Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue),
                allowClipping: true,
                fillColorData: fillColorData
            )
        }
        return self
    }
}

struct DesktopRenderOptions {
    var imageScaling: NSImageScaling
    var allowClipping: Bool
    var fillColor: NSColor?
}

struct DisplaySnapshot: Sendable {
    var id: String
    var legacyID: String
    var uuid: String?
    var localizedName: String
    var frame: CGRect
    var visibleFrame: CGRect
    var backingScaleFactor: CGFloat
    var statusBarThickness: CGFloat
    var hasMenuBar: Bool

    static func displayHasMenuBar(
        isPrimaryDisplay: Bool,
        screensHaveSeparateSpaces: Bool
    ) -> Bool {
        screensHaveSeparateSpaces || isPrimaryDisplay
    }

    var pixelSize: CGSize {
        CGSize(
            width: max(1, round(frame.width * backingScaleFactor)),
            height: max(1, round(frame.height * backingScaleFactor))
        )
    }

    var menuBarHeightPoints: CGFloat {
        let visibleTopInset = max(0, frame.maxY - visibleFrame.maxY)
        return max(visibleTopInset, statusBarThickness, 24)
    }

    init(screen: NSScreen) {
        id = screen.displayIdentifier
        legacyID = screen.legacyDisplayIdentifier
        uuid = screen.displayUUID
        localizedName = screen.localizedName
        frame = screen.frame
        visibleFrame = screen.visibleFrame
        backingScaleFactor = screen.backingScaleFactor
        statusBarThickness = NSStatusBar.system.thickness
        hasMenuBar = Self.displayHasMenuBar(
            isPrimaryDisplay: screen.isPrimaryDisplay,
            screensHaveSeparateSpaces: NSScreen.screensHaveSeparateSpaces
        )
    }

    init(
        id: String,
        legacyID: String? = nil,
        uuid: String? = nil,
        localizedName: String,
        frame: CGRect,
        visibleFrame: CGRect? = nil,
        backingScaleFactor: CGFloat,
        statusBarThickness: CGFloat,
        hasMenuBar: Bool = true
    ) {
        self.id = id
        self.legacyID = legacyID ?? id
        self.uuid = uuid
        self.localizedName = localizedName
        self.frame = frame
        self.visibleFrame = visibleFrame ?? frame
        self.backingScaleFactor = backingScaleFactor
        self.statusBarThickness = statusBarThickness
        self.hasMenuBar = hasMenuBar
    }
}

extension NSScreen {
    var displayIdentifier: String {
        if let uuid = displayUUID {
            return uuid
        }

        return legacyDisplayIdentifier
    }

    var legacyDisplayIdentifier: String {
        if let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return String(number.uint32Value)
        }

        return "\(Int(frame.origin.x))x\(Int(frame.origin.y))-\(Int(frame.width))x\(Int(frame.height))"
    }

    var displayUUID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let unmanagedUUID = CGDisplayCreateUUIDFromDisplayID(number.uint32Value) else {
            return nil
        }

        let uuid = unmanagedUUID.takeRetainedValue()
        return CFUUIDCreateString(nil, uuid) as String
    }

    var isPrimaryDisplay: Bool {
        if let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return CGDisplayIsMain(number.uint32Value) != 0
        }

        return self === NSScreen.screens.first || frame.origin == .zero
    }
}
