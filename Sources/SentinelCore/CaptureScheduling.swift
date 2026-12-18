import Foundation

/// Capture scheduling only: this never decides whether content is malicious.
public struct WindowReadState {
    private var last: [String: String] = [:]
    public init() {}
    public mutating func reset() { last.removeAll() }
    public mutating func accept(window: String, fingerprint: String, reopened: Bool) -> Bool {
        let changed = last[window] != fingerprint
        last[window] = fingerprint
        return reopened || changed
    }
    public mutating func retain(windows: Set<String>) { last = last.filter { windows.contains($0.key) } }
}

public enum CheckScheduling {
    /// Retain the latest view of each window and put user-visible work ahead of background work.
    public static func enqueue(_ item: CapturedItem, into queue: inout [CapturedItem], limit: Int = 12) -> Bool {
        if let key = item.windowKey, !item.isTest {
            queue.removeAll { !$0.isTest && $0.windowKey == key }
        }
        if queue.count >= limit {
            guard item.isTest || item.foregroundCapture == true,
                  let index = queue.lastIndex(where: { !$0.isTest && $0.foregroundCapture != true }) else { return false }
            queue.remove(at: index)
        }
        if item.isTest || item.foregroundCapture == true {
            let index = queue.firstIndex { !$0.isTest && $0.foregroundCapture != true } ?? queue.endIndex
            queue.insert(item, at: index)
        } else { queue.append(item) }
        return true
    }
}
