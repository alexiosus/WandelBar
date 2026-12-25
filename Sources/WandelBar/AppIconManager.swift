import AppKit
import Foundation
import SwiftUI

struct AppIconOption: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let resourceName: String
    let isDefault: Bool

    static let defaultOption = AppIconOption(
        id: "midnight",
        name: "Midnight",
        resourceName: "midnight",
        isDefault: true
    )

    static let all: [AppIconOption] = [
        defaultOption,
        AppIconOption(id: "daylight", name: "Daylight", resourceName: "daylight", isDefault: false),
        AppIconOption(id: "prism", name: "Prism", resourceName: "prism", isDefault: false),
        AppIconOption(id: "graphite", name: "Graphite", resourceName: "graphite", isDefault: false),
        AppIconOption(id: "azure", name: "Azure", resourceName: "azure", isDefault: false),
        AppIconOption(id: "crimson", name: "Crimson", resourceName: "crimson", isDefault: false),
        AppIconOption(id: "emerald", name: "Emerald", resourceName: "emerald", isDefault: false),
        AppIconOption(id: "mint", name: "Mint", resourceName: "mint", isDefault: false),
        AppIconOption(id: "neon", name: "Neon", resourceName: "neon", isDefault: false),
        AppIconOption(id: "sunset", name: "Sunset", resourceName: "sunset", isDefault: false),
        AppIconOption(id: "dawn", name: "Dawn", resourceName: "dawn", isDefault: false),
        AppIconOption(id: "copper", name: "Copper", resourceName: "copper", isDefault: false),
        AppIconOption(id: "amber", name: "Amber", resourceName: "amber", isDefault: false)
    ]

    static func option(id: String?) -> AppIconOption {
        guard let id, let match = all.first(where: { $0.id == id }) else {
            return defaultOption
        }
        return match
    }
}

@MainActor
final class AppIconManager: ObservableObject {
    static let shared = AppIconManager()
    static let defaultStorageKey = "WandelBar.appIcon.v1"

    @Published private(set) var selectedOption: AppIconOption

    private let defaults: UserDefaults
    private let storageKey: String
    private let resolveImageURL: (AppIconOption) -> URL?
    private let applyApplicationIcon: @MainActor (NSImage?) -> Void
    private let applyBundleIcon: @MainActor (NSImage?) -> Void
    private var imageCache: [String: NSImage] = [:]
    private var thumbnailCache: [String: NSImage] = [:]

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = AppIconManager.defaultStorageKey,
        resolveImageURL: @escaping (AppIconOption) -> URL? = AppIconManager.bundledImageURL,
        applyApplicationIcon: @escaping @MainActor (NSImage?) -> Void = { image in
            NSApplication.shared.applicationIconImage = image
        },
        applyBundleIcon: @escaping @MainActor (NSImage?) -> Void = AppIconManager.updateMainBundleCustomIcon
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.resolveImageURL = resolveImageURL
        self.applyApplicationIcon = applyApplicationIcon
        self.applyBundleIcon = applyBundleIcon
        self.selectedOption = AppIconOption.option(id: defaults.string(forKey: storageKey))
    }

    var options: [AppIconOption] {
        AppIconOption.all
    }

    var currentIconImage: NSImage {
        image(for: selectedOption) ?? NSApplication.shared.applicationIconImage
    }

    func image(for option: AppIconOption) -> NSImage? {
        if let cached = imageCache[option.id] {
            return cached
        }
        guard let url = resolveImageURL(option),
              let loaded = NSImage(contentsOf: url) else {
            return nil
        }
        loaded.size = NSSize(width: 512, height: 512)
        imageCache[option.id] = loaded
        return loaded
    }

    func thumbnail(for option: AppIconOption, pointSize: CGFloat = 76) -> NSImage? {
        let key = "\(option.id)-\(Int(pointSize))"
        if let cached = thumbnailCache[key] {
            return cached
        }
        guard let full = image(for: option) else { return nil }
        let targetSize = NSSize(width: pointSize, height: pointSize)
        let thumb = NSImage(size: targetSize, flipped: false) { rect in
            NSGraphicsContext.current?.imageInterpolation = .high
            full.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        thumbnailCache[key] = thumb
        return thumb
    }

    func select(_ option: AppIconOption) {
        select(id: option.id)
    }

    func select(id: String) {
        let resolved = AppIconOption.option(id: id)
        if resolved.isDefault {
            defaults.removeObject(forKey: storageKey)
        } else {
            defaults.set(resolved.id, forKey: storageKey)
        }
        selectedOption = resolved
        apply(resolved, clearBundleIconWhenDefault: true)
    }

    func resetToDefault() {
        select(.defaultOption)
    }

    func applyStoredSelection() {
        selectedOption = AppIconOption.option(id: defaults.string(forKey: storageKey))
        apply(selectedOption, clearBundleIconWhenDefault: false)
    }

    private func apply(_ option: AppIconOption, clearBundleIconWhenDefault: Bool) {
        if option.isDefault {
            applyApplicationIcon(nil)
            if clearBundleIconWhenDefault {
                applyBundleIcon(nil)
            }
            return
        }

        guard let iconImage = image(for: option) else { return }
        applyApplicationIcon(iconImage)
        applyBundleIcon(iconImage)
    }

    nonisolated static func bundledImageURL(for option: AppIconOption) -> URL? {
        if let mainURL = Bundle.main.url(
            forResource: option.resourceName,
            withExtension: "png",
            subdirectory: "AppIcons"
        ) {
            return mainURL
        }
        return Bundle.module.url(
            forResource: option.resourceName,
            withExtension: "png",
            subdirectory: "AppIcons"
        )
    }

    private static func updateMainBundleCustomIcon(_ image: NSImage?) {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        guard bundleURL.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: bundleURL.path) else {
            return
        }
        _ = NSWorkspace.shared.setIcon(image, forFile: bundleURL.path, options: [])
        NSWorkspace.shared.noteFileSystemChanged(bundleURL.path)
    }
}

struct AppIconPickerView: View {
    @ObservedObject var manager: AppIconManager
    var onDone: (() -> Void)?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 12),
        count: 4
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("App Icon")
                    .font(.title2.bold())
                Text("Choose an icon for WandelBar in Finder, Spotlight, and the Dock.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(manager.options) { option in
                        iconCard(for: option)
                    }
                }
                .padding(2)
            }
            .frame(height: 524)

            HStack {
                Button("Reset to Default") {
                    manager.resetToDefault()
                }
                .disabled(manager.selectedOption.isDefault)

                Spacer()

                if let onDone {
                    Button("Done", action: onDone)
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func iconCard(for option: AppIconOption) -> some View {
        let isSelected = manager.selectedOption.id == option.id

        return Button {
            manager.select(option)
        } label: {
            VStack(spacing: 6) {
                if let thumb = manager.thumbnail(for: option, pointSize: 76) {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 76, height: 76)
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.secondary.opacity(0.15))
                        .frame(width: 76, height: 76)
                }

                Text(option.name)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 2 : 1
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.isDefault ? "\(option.name), Default" : option.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
