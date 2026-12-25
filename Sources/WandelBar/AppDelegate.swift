import AppKit
import Carbon
import SwiftUI

enum AppLaunchOrigin {
    static func isDirectUserOpen(appleEvent: NSAppleEventDescriptor?) -> Bool {
        guard let appleEvent,
              appleEvent.eventClass == kCoreEventClass,
              appleEvent.eventID == kAEOpenApplication else {
            return false
        }
        if let propData = appleEvent.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue,
           propData == keyAELaunchedAsLogInItem || propData == keyAELaunchedAsServiceItem {
            return false
        }
        return true
    }
}

@MainActor
protocol MenuBarPopoverPresenting: AnyObject {
    func showPopover()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller: WallpaperController
    private var menuBarPresenter: (any MenuBarPopoverPresenting)?

    init(
        controller: WallpaperController = WallpaperController(),
        menuBarPresenter: (any MenuBarPopoverPresenting)? = nil
    ) {
        self.controller = controller
        self.menuBarPresenter = menuBarPresenter
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppIconManager.shared.applyStoredSelection()
        let launchedDirectlyByUser = AppLaunchOrigin.isDirectUserOpen(
            appleEvent: NSAppleEventManager.shared().currentAppleEvent
        )
        if menuBarPresenter == nil {
            menuBarPresenter = MenuBarController(controller: controller)
        }
        controller.start()
        AppUpdater.shared.start()
        let shouldRevealOnLaunch = controller.isMenuBarIconHidden && launchedDirectlyByUser
        DispatchQueue.main.async { [weak self] in
            FirstLaunchMenuBarNotice.presentIfNeeded()
            if shouldRevealOnLaunch {
                self?.menuBarPresenter?.showPopover()
            }
        }
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if let dialog = sender.windows.first(where: {
            ($0.identifier?.rawValue == "WandelBar.dialog"
                || $0.identifier?.rawValue == "WandelBar.settings")
                && ($0.isVisible || $0.isMiniaturized)
        }) {
            if dialog.isMiniaturized { dialog.deminiaturize(nil) }
            dialog.makeKeyAndOrderFront(nil)
            sender.activate(ignoringOtherApps: true)
        } else {
            menuBarPresenter?.showPopover()
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }
}

/// Keeps the popover's arrow and top edge stationary while SwiftUI changes the
/// preferred content height. AppKit's default animation interpolates the complete
/// popover frame; disabling it only while shown avoids that jump without removing the
/// normal show and close animations.
@MainActor
final class PopoverAnimationCoordinator: NSObject, NSPopoverDelegate {
    var onDidClose: (() -> Void)?

    func attach(to popover: NSPopover) {
        popover.delegate = self
        popover.animates = true
    }

    func popoverDidShow(_ notification: Notification) {
        (notification.object as? NSPopover)?.animates = false
    }

    func popoverWillClose(_ notification: Notification) {
        (notification.object as? NSPopover)?.animates = true
    }

    func popoverDidClose(_ notification: Notification) {
        onDidClose?()
    }
}

@MainActor
private final class MenuBarController: NSObject, MenuBarPopoverPresenting, NSWindowDelegate {
    private let controller: WallpaperController
    private let statusItem: NSStatusItem
    private let popoverAnimationCoordinator = PopoverAnimationCoordinator()
    private let fallbackDockPresence = DialogDockPresence()
    private var fallbackSettingsWindow: NSWindow?
    private var revealTask: Task<Void, Never>?
    private var isRevealingForPopover = false
    private lazy var popoverModel = MenuBarPopoverModel(controller: controller)
    private lazy var dialogController = MenuBarDialogController(
        model: popoverModel,
        dismissPopover: { [weak self] in self?.closePopover() },
        restorePopover: { [weak self] in self?.showPopover() }
    )
    private lazy var popover: NSPopover = {
        let popover = NSPopover()
        popover.behavior = .transient
        let host = NSHostingController(rootView: MenuBarPopoverView(model: popoverModel))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popoverAnimationCoordinator.attach(to: popover)
        return popover
    }()

    init(controller: WallpaperController) {
        self.controller = controller
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        popoverAnimationCoordinator.onDidClose = { [weak self] in
            self?.syncStatusItemVisibility()
        }

        controller.onStateChanged = { [weak self] in
            self?.popoverModel.reloadFromController()
            self?.updateStatusIcon()
            self?.syncStatusItemVisibility()
        }

        popoverModel.dialogPresenter = dialogController
        popoverModel.onMenuBarIconHideConfirmed = { [weak self] in
            self?.hideStatusItemImmediately()
        }

        configureStatusItem()
        updateStatusIcon()
        syncStatusItemVisibility()
    }

    private func syncStatusItemVisibility() {
        if controller.isMenuBarIconHidden {
            if !popover.isShown && !isRevealingForPopover {
                statusItem.isVisible = false
            }
        } else {
            statusItem.isVisible = true
        }
    }

    private func hideStatusItemImmediately() {
        revealTask?.cancel()
        revealTask = nil
        isRevealingForPopover = false
        closeFallbackSettingsWindow()
        closePopover()
        statusItem.isVisible = false
    }

    private func closePopover() {
        closeFallbackSettingsWindow()
        if popover.isShown {
            popover.performClose(nil)
        }
        syncStatusItemVisibility()
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }

        button.image = MenuBarStatusIcon.image(for: controller.state)
        button.imagePosition = .imageOnly
        button.toolTip = controller.statusText
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }

        button.target = self
        button.action = #selector(togglePopover(_:))
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        handlePopoverPresentation(.menuBarClick)
    }

    func showPopover() {
        handlePopoverPresentation(.applicationReopen)
    }

    private func handlePopoverPresentation(_ trigger: PopoverPresentationTrigger) {
        if let settingsWindow = fallbackSettingsWindow,
           settingsWindow.isVisible || settingsWindow.isMiniaturized {
            if trigger == .menuBarClick {
                closeFallbackSettingsWindow()
            } else {
                if settingsWindow.isMiniaturized { settingsWindow.deminiaturize(nil) }
                settingsWindow.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
            return
        }

        guard let button = statusItem.button else { return }

        let action = PopoverPresentationPolicy.action(for: trigger, isShown: popover.isShown)
        if action == .close {
            popover.performClose(button)
            return
        }

        if !statusItem.isVisible {
            revealStatusItemAndPresentPopover()
            return
        }

        if trigger == .applicationReopen, !Self.isStatusButtonReadyForPopover(button) {
            presentFallbackSettingsWindow()
            return
        }

        presentPopover(from: button, action: action)
    }

    private func revealStatusItemAndPresentPopover() {
        revealTask?.cancel()
        isRevealingForPopover = true
        statusItem.isVisible = true

        revealTask = Task { @MainActor [weak self] in
            for _ in 0..<10 {
                guard let self, !Task.isCancelled else { return }
                if let button = self.statusItem.button,
                   Self.isStatusButtonReadyForPopover(button) {
                    self.isRevealingForPopover = false
                    self.revealTask = nil
                    self.presentPopover(from: button, action: .show)
                    return
                }
                try? await Task.sleep(for: .milliseconds(20))
            }

            guard let self, !Task.isCancelled else { return }
            self.isRevealingForPopover = false
            self.revealTask = nil
            self.syncStatusItemVisibility()
            self.presentFallbackSettingsWindow()
        }
    }

    private static func isStatusButtonReadyForPopover(_ button: NSStatusBarButton) -> Bool {
        guard let window = button.window else { return false }
        return window.frame.height > 0 && window.occlusionState.contains(.visible)
    }

    private func presentPopover(
        from button: NSStatusBarButton,
        action: PopoverPresentationAction
    ) {
        controller.setEditingScreen(button.window?.screen)
        controller.refreshWallpaperSupport()
        popoverModel.reloadFromController()
        NSApp.activate(ignoringOtherApps: true)
        if action == .show {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        focusPopoverWindow()
    }

    private func presentFallbackSettingsWindow() {
        controller.setEditingScreen(nil)
        controller.refreshWallpaperSupport()
        popoverModel.reloadFromController()

        fallbackSettingsWindow?.delegate = nil
        fallbackSettingsWindow?.close()

        let host = NSHostingController(rootView: MenuBarPopoverView(model: popoverModel))
        host.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: host)
        window.title = "WandelBar"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.identifier = NSUserInterfaceItemIdentifier("WandelBar.settings")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        fallbackSettingsWindow = window
        fallbackDockPresence.show(current: NSApp.activationPolicy()) {
            _ = NSApp.setActivationPolicy($0)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func closeFallbackSettingsWindow() {
        guard fallbackSettingsWindow != nil else { return }
        fallbackSettingsWindow?.delegate = nil
        fallbackSettingsWindow?.close()
        fallbackSettingsWindow = nil
        fallbackDockPresence.restore { _ = NSApp.setActivationPolicy($0) }
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === fallbackSettingsWindow else { return }
        fallbackSettingsWindow?.delegate = nil
        fallbackSettingsWindow = nil
        fallbackDockPresence.restore { _ = NSApp.setActivationPolicy($0) }
        syncStatusItemVisibility()
    }

    private func focusPopoverWindow() {
        DispatchQueue.main.async { [weak self] in
            self?.popover.contentViewController?.view.window?.makeKey()
        }
    }
}
