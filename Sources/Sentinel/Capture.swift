import AppKit
import ApplicationServices
import ScreenCaptureKit
import Vision
import OSLog
import SentinelCore

struct CaptureTarget: Identifiable, Sendable {
    let id: String
    let source: String
    let bundleID: String
    let pid: Int32
    let title: String
    let windowID: UInt32?
    let axIndex: Int
}
struct CaptureReport {
    var items: [CapturedItem] = []
    var notificationStatus = "No readable selected-app notification is exposed right now"
    var windowStatus = "No selected app has an open window"
}

struct CaptureAccessReport: Sendable {
    let accessibility: Bool
    let screen: Bool
    let detail: String
}

actor CaptureService {
    private let logger = Logger(subsystem: "ae.sentinel.desktop", category: "CaptureScheduling")
    private var recent: [String: Date] = [:]
    private var lastOCR: [String: Date] = [:]
    private var lastAppText: [String: String] = [:]
    private var nextWindow = 0
    private var windowReads = WindowReadState()
    private var recheckRevision: [Int32: Int] = [:]
    private var consumedRevision: [String: Int] = [:]
    private var previousForeground: Int32?
    private var previousFocusedWindow: String?
    private var provenAccessibility = false
    private var provenScreen = false
    nonisolated static var accessibilityAllowed: Bool { AXIsProcessTrusted() }
    nonisolated static var screenAllowed: Bool { CGPreflightScreenCaptureAccess() }
    @MainActor static func selectedApplications(settings: AppSettings) -> [NSRunningApplication] {
        let ids = settings.enabledApps + (settings.enabledApps.contains("ru.keepcoder.Telegram") ? ["com.tdesktop.Telegram"] : [])
        return ids.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
    }
    @MainActor static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    @MainActor static func requestScreen() { _ = CGRequestScreenCaptureAccess() }
    func resetBaseline() {
        nextWindow = 0; windowReads.reset(); lastOCR.removeAll(); lastAppText.removeAll(); recent.removeAll()
        consumedRevision.removeAll(); recheckRevision.removeAll()
        previousForeground = nil; previousFocusedWindow = nil
    }
    func requestRecheck(pid: Int32) { recheckRevision[pid, default: 0] += 1 }

    func checkAccess(settings: AppSettings, probeScreen: Bool) async -> CaptureAccessReport {
        let rawAX = Self.accessibilityAllowed
        var appReadWorks = false
        let pids = await MainActor.run {
            Self.selectedApplications(settings: settings).map(\.processIdentifier)
        }
        for pid in pids {
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.2)
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &value) == .success {
                appReadWorks = true; break
            }
        }
        provenAccessibility = appReadWorks
        var screenWorks = Self.screenAllowed
        var screenFailure: String?
        if probeScreen {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                screenWorks = !content.displays.isEmpty
            } catch { screenWorks = false; screenFailure = error.localizedDescription }
        }
        provenScreen = screenWorks
        let ax = rawAX || appReadWorks
        var details = ["App text: \(ax ? "available" : "macOS denied access for this running build").",
                       "Screen text: \(screenWorks ? "available" : "macOS denied access for this running build")."]
        if !ax && !screenWorks {
            details.append("If both switches are already on in macOS Settings, they may refer to an older signed build. Remove and re-add this Sentinel app once, then reopen it.")
        }
        if let screenFailure { details.append("Screen check: " + screenFailure) }
        return CaptureAccessReport(accessibility: ax, screen: screenWorks, detail: details.joined(separator: " "))
    }

    func targets(settings: AppSettings) async -> [CaptureTarget] {
        let apps = SourceApp.all.filter { settings.enabledApps.contains($0.id) }
        let processes: [(String, Int32)] = await MainActor.run {
            Self.selectedApplications(settings: settings).compactMap {
                guard let id = $0.bundleIdentifier, apps.contains(where: { $0.matches(bundleID: id) }) else { return nil }
                return (id, $0.processIdentifier)
            }
        }
        let visible = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var output: [CaptureTarget] = []
        for (bundle, pid) in processes {
            guard let app = apps.first(where: { $0.matches(bundleID: bundle) }) else { continue }
            let cgWindows = visible.filter {
                ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid &&
                ($0[kCGWindowLayer as String] as? Int) == 0 &&
                (($0[kCGWindowBounds as String] as? [String: Any])?["Width"] as? Double ?? 0) > 180
            }
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.15)
            let axWindows = elements(root, kAXWindowsAttribute)
            for (index, window) in axWindows.enumerated() {
                let title = string(window, kAXTitleAttribute)
                let match = cgWindows.first { !title.isEmpty && ($0[kCGWindowName as String] as? String) == title }
                    ?? (axWindows.count == 1 ? cgWindows.first : nil)
                let cgID = (match?[kCGWindowNumber as String] as? NSNumber)?.uint32Value
                output.append(CaptureTarget(id: "\(pid)-ax-\(index)", source: app.name, bundleID: bundle,
                    pid: pid, title: title.isEmpty ? "\(app.name) window \(index + 1)" : title, windowID: cgID, axIndex: index))
            }
            if axWindows.isEmpty {
                for (index, window) in cgWindows.enumerated() {
                    let cgID = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value
                    output.append(CaptureTarget(id: "\(pid)-cg-\(cgID ?? 0)", source: app.name, bundleID: bundle,
                        pid: pid, title: window[kCGWindowName as String] as? String ?? "\(app.name) window \(index + 1)",
                        windowID: cgID, axIndex: index))
                }
            }
        }
        return output
    }

    func scan(settings: AppSettings) async -> CaptureReport {
        var report = CaptureReport()
        recent = recent.filter { Date().timeIntervalSince($0.value) < 86400 }
        let apps = SourceApp.all.filter { settings.enabledApps.contains($0.id) }
        guard !apps.isEmpty else { report.windowStatus = "Choose an app in Settings"; return report }
        if settings.readNotifications {
            if !Self.accessibilityAllowed && !provenAccessibility { report.notificationStatus = "macOS is not allowing this build to read notifications" }
            else {
                let pids = await MainActor.run {
                    ["com.apple.notificationcenterui", "com.apple.UserNotificationCenter"].flatMap {
                        NSRunningApplication.runningApplications(withBundleIdentifier: $0)
                    }.map(\.processIdentifier)
                }
                var candidates: [CapturedItem] = []
                for pid in pids {
                    let root = AXUIElementCreateApplication(pid)
                    AXUIElementSetMessagingTimeout(root, 0.15)
                    var budget = 0
                    candidates += notificationGroups(root, apps: apps, budget: &budget, deadline: Date().addingTimeInterval(0.8))
                }
                if !candidates.isEmpty { report.notificationStatus = "Read \(candidates.count) notification(s)" }
                for item in candidates where accept(item) { report.items.append(item) }
            }
        } else { report.notificationStatus = "Notification reading is off" }
        guard settings.readVisibleWindows || settings.useOCR else { report.windowStatus = "Window reading is off"; return report }
        let windows = await targets(settings: settings)
        windowReads.retain(windows: Set(windows.map(\.id)))
        let foreground = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        let returnedToApp = foreground != previousForeground
        previousForeground = foreground
        guard !windows.isEmpty else {
            previousFocusedWindow = nil
            report.windowStatus = Self.accessibilityAllowed || Self.screenAllowed
                ? "Open a selected app window, such as Outlook" : "Allow Accessibility or screen reading in Settings"
            return report
        }
        // Selected app windows are read even when Sentinel is in front; no first-read suppression.
        var focused = windows.first { $0.pid == foreground }
        if let pid = foreground, focused != nil {
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.1)
            if let window = element(root, kAXFocusedWindowAttribute) {
                let title = string(window, kAXTitleAttribute)
                if let match = windows.first(where: { $0.pid == pid && $0.title == title }) { focused = match }
            }
        }
        let returnedToWindow = focused?.id != previousFocusedWindow
        previousFocusedWindow = focused?.id
        var batch = focused.map { [$0] } ?? []
        // Always read the active window first; rotate spare capacity across other windows.
        for offset in 0..<windows.count where batch.count < 2 {
            let target = windows[(nextWindow + offset) % windows.count]
            if !batch.contains(where: { $0.id == target.id }) { batch.append(target) }
        }
        nextWindow = (nextWindow + 1) % windows.count
        var statuses: [String] = []
        for target in batch {
                let isFocused = target.id == focused?.id
                let revision = recheckRevision[target.pid, default: 0]
                let reopened = isFocused && (returnedToApp || returnedToWindow || consumedRevision[target.id, default: 0] != revision)
                var item: CapturedItem?
                var issues: [String] = []
                if settings.readVisibleWindows {
                    do { item = try readAccessible(target) }
                    catch { issues.append(error.localizedDescription) }
                }
                // Exposed toolbar text is not a reason to skip scheduled OCR.
                let appTextChanged = item.map { lastAppText[target.id] != $0.fingerprint } ?? false
                if let item { lastAppText[target.id] = item.fingerprint }
                let screenDue = reopened || appTextChanged || Date().timeIntervalSince(lastOCR[target.id] ?? .distantPast) >= (isFocused ? 3 : 12)
                if settings.useOCR && !screenDue {
                    // Do not alternate OCR and AX snapshots of the same view: different formatting
                    // would look like new content and continually queue duplicate AI work.
                    statuses.append("\(target.source): unchanged · screen check scheduled")
                    continue
                }
                if settings.useOCR && screenDue {
                    lastOCR[target.id] = Date()
                    do { item = try await readScreen(target) }
                    catch { issues.append(error.localizedDescription) }
                }
                if var item {
                    // A→B→A and OS focus/selection events must recheck A, even if it was checked earlier.
                    let fresh = windowReads.accept(window: target.id, fingerprint: item.fingerprint, reopened: reopened)
                    consumedRevision[target.id] = revision
                    item.windowKey = target.id; item.foregroundCapture = isFocused
                    if fresh { logger.notice("Window sent to AI; app=\(target.source, privacy: .public), reopened=\(reopened), foreground=\(isFocused), characters=\(item.text.count)") }
                    statuses.append("\(target.source): read \(item.text.count) characters\(fresh ? (reopened ? " · reopened, sent to AI again" : " · sent to AI") : " · unchanged")")
                    if fresh { report.items.append(item) }
                } else { statuses.append("\(target.source): " + (issues.isEmpty ? "No readable text. Try Choose a window and read screen text." : issues.joined(separator: " "))) }
                if item != nil && !issues.isEmpty { statuses.append(issues.joined(separator: " ")) }
        }
        report.windowStatus = statuses.joined(separator: "\n")
        return report
    }
    func read(_ target: CaptureTarget, screenText: Bool) async throws -> CapturedItem {
        if screenText { return try await readScreen(target) }
        return try readAccessible(target)
    }
    private func readAccessible(_ target: CaptureTarget) throws -> CapturedItem {
        let root = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(root, 0.15)
        var rawWindows: CFTypeRef?
        let access = AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &rawWindows)
        if access == .apiDisabled || (access != .success && !Self.accessibilityAllowed) {
            provenAccessibility = false
            throw SentinelError.message("macOS denied app-text access for this build (\(access.rawValue)). If Sentinel is already enabled in system settings, remove its old entry and add this app again, then reopen it.")
        }
        if access == .success { provenAccessibility = true }
        let windows = rawWindows as? [AXUIElement] ?? []
        let selected = windows.first { string($0, kAXTitleAttribute) == target.title }
            ?? (windows.indices.contains(target.axIndex) ? windows[target.axIndex] : nil)
            ?? element(root, kAXFocusedWindowAttribute) ?? element(root, kAXMainWindowAttribute)
        guard let selected else { throw SentinelError.message("The app did not expose this window. Try Read screen text instead.") }
        var budget = 0
        let text = texts(selected, budget: &budget, deadline: Date().addingTimeInterval(1)).joined(separator: "\n")
        guard text.count >= 12 else { throw SentinelError.message("No readable message text was exposed. Try Read screen text with the message open.") }
        return CapturedItem(source: target.source, method: "App window text", text: String(text.prefix(10000)))
    }
    private func readScreen(_ target: CaptureTarget) async throws -> CapturedItem {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            provenScreen = false
            throw SentinelError.message("Screen reading could not start: \(error.localizedDescription). If Sentinel is already enabled in macOS Settings, remove its old entry and add this app again, then reopen it.")
        }
        let candidates = content.windows.filter {
            $0.owningApplication?.processID == target.pid && $0.windowLayer == 0 && $0.frame.width > 180 && $0.frame.height > 100
        }
        let window = candidates.first(where: { $0.windowID == target.windowID })
            ?? candidates.first(where: { $0.title == target.title }) ?? (candidates.count == 1 ? candidates.first : nil)
        guard let window else { throw SentinelError.message("This window is closed, minimized, or unavailable. Restore it and choose it again.") }
        let config = SCStreamConfiguration()
        let scale = min(2.0, 2400 / window.frame.width, 2000 / window.frame.height)
        config.width = max(1, Int(window.frame.width * scale)); config.height = max(1, Int(window.frame.height * scale))
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
        provenScreen = true
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate; request.usesLanguageCorrection = false; request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        guard text.count >= 12 else { throw SentinelError.message("The window image contained too little readable text. Open the message and try again.") }
        return CapturedItem(source: target.source, method: "Chosen window · screen text", text: String(text.prefix(10000)))
    }
    private func accept(_ item: CapturedItem) -> Bool {
        guard recent[item.fingerprint] == nil else { return false }
        recent[item.fingerprint] = Date(); return true
    }
    private func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value
    }
    private func string(_ e: AXUIElement, _ name: String) -> String { attribute(e, name) as? String ?? "" }
    private func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(e, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private func elements(_ e: AXUIElement, _ name: String) -> [AXUIElement] { attribute(e, name) as? [AXUIElement] ?? [] }
    private func children(_ e: AXUIElement) -> [AXUIElement] {
        var seen = Set<CFHashCode>()
        // AXWindows must be included even when the root also exposes menus in AXChildren.
        return (elements(e, kAXWindowsAttribute) + elements(e, kAXVisibleChildrenAttribute) + elements(e, kAXChildrenAttribute))
            .filter { seen.insert(CFHash($0)).inserted }
    }
    private func texts(_ e: AXUIElement, budget: inout Int, deadline: Date, depth: Int = 0) -> [String] {
        guard budget < 650, depth < 25, Date() < deadline else { return [] }
        budget += 1
        if string(e, kAXSubroleAttribute) == kAXSecureTextFieldSubrole { return [] }
        var output: [String] = []
        for name in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let value = attribute(e, name) as? String {
                let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { output.append(String(clean.prefix(9000))) }
            }
        }
        for child in children(e).sorted(by: { rank($0) < rank($1) }) {
            output += texts(child, budget: &budget, deadline: deadline, depth: depth + 1)
        }
        var seen = Set<String>(); return output.filter { seen.insert($0).inserted }
    }
    private func rank(_ e: AXUIElement) -> Int {
        let role = string(e, kAXRoleAttribute)
        if ["AXWebArea", "AXTextArea", "AXStaticText", "AXScrollArea", "AXSplitGroup", "AXLayoutArea"].contains(role) { return 0 }
        return ["AXToolbar", "AXMenuBar", "AXButton"].contains(role) ? 2 : 1
    }
    private func notificationGroups(_ e: AXUIElement, apps: [SourceApp], budget: inout Int, deadline: Date, depth: Int = 0) -> [CapturedItem] {
        guard budget < 260, depth < 16, Date() < deadline else { return [] }
        budget += 1
        let descendants = children(e).flatMap { notificationGroups($0, apps: apps, budget: &budget, deadline: deadline, depth: depth + 1) }
        if !descendants.isEmpty { return descendants }
        guard [kAXGroupRole, kAXWindowRole, "AXNotification", "AXSystemDialog"].contains(string(e, kAXRoleAttribute)) else { return [] }
        var count = 0
        let values = texts(e, budget: &count, deadline: deadline)
        guard let source = CaptureRouting.notificationSource(labels: values, apps: apps), values.count >= 2, count < 180 else { return [] }
        return [CapturedItem(source: source.name, method: "Notification text", text: String(values.joined(separator: "\n").prefix(10000)))]
    }
}
