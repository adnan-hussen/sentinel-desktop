import Foundation
import CoreGraphics

public enum WarningPlacement {
    /// Focused-window geometry takes priority over the pointer or Sentinel's own screen.
    public static func screenIndex(focusedWindow: CGRect?, pointer: CGPoint, screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        if let focusedWindow {
            let areas = screens.map { screen -> CGFloat in
                let overlap = screen.intersection(focusedWindow)
                return overlap.isNull ? 0 : overlap.width * overlap.height
            }
            if let best = areas.indices.max(by: { areas[$0] < areas[$1] }), areas[best] > 0 { return best }
        }
        return screens.firstIndex(where: { $0.contains(pointer) }) ?? 0
    }

    public static func frame(visibleScreen: CGRect, focusedWindow: CGRect?, preferredSize: CGSize = CGSize(width: 460, height: 620)) -> CGRect {
        let margin: CGFloat = 18
        let size = CGSize(width: min(preferredSize.width, max(1, visibleScreen.width - margin * 2)),
                          height: min(preferredSize.height, max(1, visibleScreen.height - margin * 2)))
        let overlap = focusedWindow?.intersection(visibleScreen)
        let anchor = overlap.flatMap { $0.isNull || $0.isEmpty ? nil : $0 } ?? visibleScreen
        let x = min(max(anchor.maxX - size.width - margin, visibleScreen.minX + margin), visibleScreen.maxX - size.width - margin)
        let y = min(max(anchor.maxY - size.height - margin, visibleScreen.minY + margin), visibleScreen.maxY - size.height - margin)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}
