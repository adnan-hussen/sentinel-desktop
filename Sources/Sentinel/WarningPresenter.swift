import AppKit
import ApplicationServices
import SwiftUI
import QuartzCore
import OSLog
import SentinelCore

/// A warning floats over the current application without bringing Sentinel's dashboard forward.
@MainActor final class WarningPresenter: NSObject, NSWindowDelegate {
    private var panel: WarningPanel?
    private var incidentID: UUID?
    private var observers: [NSObjectProtocol] = []
    private let logger = Logger(subsystem: "ae.sentinel.desktop", category: "WarningPresentation")
    private var presentationGeneration = UUID()

    override init() {
        super.init()
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.followCurrentApplication() }
            })
        }
    }

    func show(_ incident: Incident, state: AppState) {
        if incidentID == incident.id, panel != nil { positionAndShow(); return }
        dismissAll()
        let created = WarningPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 620),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        created.title = "Sentinel · Check this message"
        created.titlebarAppearsTransparent = true
        created.isReleasedWhenClosed = false
        created.isFloatingPanel = true
        created.hidesOnDeactivate = false
        created.canHide = false
        created.becomesKeyOnlyIfNeeded = true
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications, .ignoresCycle]
        created.animationBehavior = .none
        created.isExcludedFromWindowsMenu = true
        created.delegate = self
        created.contentView = WarningHostingView(rootView: WarningView(incident: incident, state: state))
        panel = created; incidentID = incident.id
        positionAndShow()
        // Finish SwiftUI layout on the next turn without requiring a dashboard interaction.
        // The generation prevents a delayed presentation from reopening a dismissed/replaced warning.
        let generation = presentationGeneration
        for delay in [0.05, 0.25, 0.75] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.presentationGeneration == generation, self.panel != nil else { return }
                self.flushPresentation()
                self.logPresentation("automatic presentation check")
            }
        }
    }

    func dismiss(_ id: UUID) { if incidentID == id { dismissAll() } }
    func dismissAll() {
        presentationGeneration = UUID()
        let old = panel
        panel = nil; incidentID = nil
        old?.delegate = nil; old?.close()
    }
    func windowWillClose(_ notification: Notification) {
        presentationGeneration = UUID(); panel = nil; incidentID = nil
    }

    private func followCurrentApplication() {
        guard panel != nil else { return }
        // Clicking the warning's Review button is the only action that opens the dashboard.
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        positionAndShow()
    }

    private func positionAndShow() {
        guard let panel else { return }
        logger.notice("Warning presentation requested; applicationHidden=\(NSApp.isHidden), mainThread=\(Thread.isMainThread)")
        let screens = NSScreen.screens
        let focused = focusedWindowFrame()
        if let index = WarningPlacement.screenIndex(focusedWindow: focused, pointer: NSEvent.mouseLocation, screens: screens.map(\.frame)) {
            panel.setFrame(WarningPlacement.frame(visibleScreen: screens[index].visibleFrame, focusedWindow: focused), display: true)
        } else { panel.center() }
        flushPresentation()
        logPresentation("initial presentation")
    }

    private func flushPresentation() {
        guard let panel else { return }
        if NSApp.isHidden {
            // A newly ordered panel can remain suppressed by application-level hiding.
            // Unhide the process without activating it, keeping every dashboard window out.
            let otherWindows = NSApp.windows.filter { $0 !== panel }
            otherWindows.forEach { $0.orderOut(nil) }
            NSApp.unhideWithoutActivation()
            otherWindows.forEach { $0.orderOut(nil) }
        }
        panel.contentView?.needsLayout = true
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.orderFrontRegardless()
        panel.contentView?.needsDisplay = true
        panel.displayIfNeeded()
        // Commit the layer-backed hosting view even if no mouse/key event follows the AI result.
        CATransaction.flush()
    }

    private func logPresentation(_ stage: String) {
        guard let panel else { return }
        logger.notice("\(stage, privacy: .public): visible=\(panel.isVisible), activeSpace=\(panel.isOnActiveSpace), pixelsVisible=\(panel.occlusionState.contains(.visible)), applicationActive=\(NSApp.isActive), applicationHidden=\(NSApp.isHidden)")
    }

    private func focusedWindowFrame() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.1)
        var raw: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &raw) == .success,
           let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() {
            let window = raw as! AXUIElement
            var position: CFTypeRef?, size: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
               AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
               let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() {
                var point = CGPoint.zero, dimensions = CGSize.zero
                if AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(size as! AXValue, .cgSize, &dimensions) {
                    return appKitFrame(CGRect(origin: point, size: dimensions))
                }
            }
        }
        // Geometry only: this does not capture screen images or inspect other apps' content.
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in windows where (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == app.processIdentifier {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), frame.width > 100, frame.height > 100 else { continue }
            return appKitFrame(frame)
        }
        return nil
    }
    private func appKitFrame(_ frame: CGRect) -> CGRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }
}

@MainActor final class WarningPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
@MainActor final class WarningHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
