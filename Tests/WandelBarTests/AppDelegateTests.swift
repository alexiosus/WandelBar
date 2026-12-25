import AppKit
import Carbon
import Testing
@testable import WandelBar

@MainActor
@Test func reopeningApplicationShowsTheExistingPopover() {
    let presenter = RecordingMenuBarPopoverPresenter()
    let delegate = AppDelegate(menuBarPresenter: presenter)

    let shouldHandleNormally = delegate.applicationShouldHandleReopen(
        NSApplication.shared,
        hasVisibleWindows: false
    )

    #expect(!shouldHandleNormally)
    #expect(presenter.showPopoverCallCount == 1)
}

@Test func appLaunchOriginDistinguishesDirectUserOpenFromLoginItemLaunch() {
    #expect(!AppLaunchOrigin.isDirectUserOpen(appleEvent: nil))

    let directOpen = NSAppleEventDescriptor.appleEvent(
        withEventClass: AEEventClass(kCoreEventClass),
        eventID: AEEventID(kAEOpenApplication),
        targetDescriptor: nil,
        returnID: AEReturnID(kAutoGenerateReturnID),
        transactionID: AETransactionID(kAnyTransactionID)
    )
    #expect(AppLaunchOrigin.isDirectUserOpen(appleEvent: directOpen))

    let loginItemOpen = NSAppleEventDescriptor.appleEvent(
        withEventClass: AEEventClass(kCoreEventClass),
        eventID: AEEventID(kAEOpenApplication),
        targetDescriptor: nil,
        returnID: AEReturnID(kAutoGenerateReturnID),
        transactionID: AETransactionID(kAnyTransactionID)
    )
    loginItemOpen.setParam(
        NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)),
        forKeyword: AEKeyword(keyAEPropData)
    )
    #expect(!AppLaunchOrigin.isDirectUserOpen(appleEvent: loginItemOpen))

    let serviceOpen = NSAppleEventDescriptor.appleEvent(
        withEventClass: AEEventClass(kCoreEventClass),
        eventID: AEEventID(kAEOpenApplication),
        targetDescriptor: nil,
        returnID: AEReturnID(kAutoGenerateReturnID),
        transactionID: AETransactionID(kAnyTransactionID)
    )
    serviceOpen.setParam(
        NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsServiceItem)),
        forKeyword: AEKeyword(keyAEPropData)
    )
    #expect(!AppLaunchOrigin.isDirectUserOpen(appleEvent: serviceOpen))
}

@MainActor
@Test func popoverCoordinatorNotifiesWhenPopoverFinishesClosing() {
    let coordinator = PopoverAnimationCoordinator()
    var closeCount = 0
    coordinator.onDidClose = { closeCount += 1 }

    coordinator.popoverDidClose(
        Notification(name: NSPopover.didCloseNotification, object: NSPopover())
    )

    #expect(closeCount == 1)
}

@MainActor
private final class RecordingMenuBarPopoverPresenter: MenuBarPopoverPresenting {
    private(set) var showPopoverCallCount = 0

    func showPopover() {
        showPopoverCallCount += 1
    }
}
