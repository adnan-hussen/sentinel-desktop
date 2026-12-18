import AppKit
import ApplicationServices

/// Listen for app returns and exposed selection/focus changes. No input is intercepted.
@MainActor final class AppReadEvents {
    private struct Registration { let observer: AXObserver; let root: AXUIElement; let elements: [AXUIElement] }
    private var registrations: [pid_t: Registration] = [:]
    private var activation: NSObjectProtocol?
    private var debounce: [pid_t: Task<Void, Never>] = [:]
    private var onChange: ((pid_t) -> Void)?
    private let names = [kAXFocusedWindowChangedNotification, kAXFocusedUIElementChangedNotification,
                         kAXSelectedChildrenChangedNotification, kAXSelectedRowsChangedNotification,
                         kAXWindowCreatedNotification]

    func start(onChange: @escaping (pid_t) -> Void) {
        stop(); self.onChange = onChange
        activation = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                Task { @MainActor in self?.changed(app.processIdentifier) }
            }
    }
    func update(pids: Set<pid_t>) {
        for pid in Array(registrations.keys) where !pids.contains(pid) { remove(pid) }
        for pid in pids where registrations[pid] == nil {
            var observer: AXObserver?
            let callback: AXObserverCallback = { _, element, _, context in
                guard let context else { return }
                var pid: pid_t = 0
                guard AXUIElementGetPid(element, &pid) == .success else { return }
                let watcher = Unmanaged<AppReadEvents>.fromOpaque(context).takeUnretainedValue()
                Task { @MainActor in watcher.changed(pid) }
            }
            guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { continue }
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.05)
            var elements = [root]
            // Some apps emit selection events on their table/outline instead of the app root.
            var budget = 100
            collect(root, into: &elements, budget: &budget, depth: 0, deadline: Date().addingTimeInterval(0.2))
            for element in elements {
                for name in names {
                    _ = AXObserverAddNotification(observer, element, name as CFString,
                        Unmanaged.passUnretained(self).toOpaque())
                }
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            registrations[pid] = Registration(observer: observer, root: root, elements: elements)
        }
    }
    private func collect(_ element: AXUIElement, into result: inout [AXUIElement], budget: inout Int, depth: Int, deadline: Date) {
        guard budget > 0, depth < 10, Date() < deadline else { return }
        budget -= 1
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if let role = role as? String, ["AXWindow", "AXTable", "AXOutline", "AXList"].contains(role) { result.append(element) }
        for name in [kAXWindowsAttribute, kAXChildrenAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
               let children = value as? [AXUIElement] {
                for child in children { collect(child, into: &result, budget: &budget, depth: depth + 1, deadline: deadline) }
            }
        }
    }
    private func changed(_ pid: pid_t) {
        guard registrations[pid] != nil else { return }
        debounce[pid]?.cancel()
        debounce[pid] = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.onChange?(pid); self.debounce[pid] = nil
        }
    }
    private func remove(_ pid: pid_t) {
        debounce.removeValue(forKey: pid)?.cancel()
        guard let registration = registrations.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(registration.observer), .commonModes)
        for element in registration.elements {
            for name in names { AXObserverRemoveNotification(registration.observer, element, name as CFString) }
        }
    }
    func stop() {
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }; activation = nil
        for pid in Array(registrations.keys) { remove(pid) }
        onChange = nil
    }
}
