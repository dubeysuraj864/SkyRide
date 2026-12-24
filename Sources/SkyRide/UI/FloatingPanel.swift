import AppKit
import SwiftUI

/// Borderless, fully transparent floating NSPanel.
/// Remembers its dragged screen position across launches; defaults to top-left corner.
final class FloatingPanel: NSPanel {
    var onEscape: (() -> Void)?

    private let originXKey = "skyride.panel.originX"
    private let originYKey = "skyride.panel.originY"

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovableByWindowBackground = true
        animationBehavior = .none
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    func restorePositionOrTopLeft() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: originXKey) != nil,
           defaults.object(forKey: originYKey) != nil {
            let x = defaults.double(forKey: originXKey)
            let y = defaults.double(forKey: originYKey)
            let point = NSPoint(x: x, y: y)
            // Make sure saved point is still visible on a connected display
            let isOnScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(NSRect(origin: point, size: NSSize(width: 72, height: 72))) }
            if isOnScreen {
                setFrameOrigin(point)
                return
            }
        }
        positionAtTopLeft()
    }

    func savePosition() {
        let clamped = clampToVisibleScreens(frame.origin)
        if clamped != frame.origin {
            setFrameOrigin(clamped)
        }
        UserDefaults.standard.set(Double(clamped.x), forKey: originXKey)
        UserDefaults.standard.set(Double(clamped.y), forKey: originYKey)
    }

    func clampToVisibleScreens(_ origin: NSPoint) -> NSPoint {
        let orbSize: CGFloat = 78
        let targetRect = NSRect(origin: origin, size: NSSize(width: orbSize, height: orbSize))
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(targetRect) }) ?? NSScreen.main ?? NSScreen.screens.first else {
            return origin
        }
        let vf = screen.visibleFrame
        let minX = vf.minX + 6
        let maxX = max(minX, vf.maxX - orbSize - 6)
        let minY = vf.minY + 6
        let maxY = max(minY, vf.maxY - frame.height - 6)
        return NSPoint(x: min(max(origin.x, minX), maxX), y: min(max(origin.y, minY), maxY))
    }

    func positionAtTopLeft(on screen: NSScreen? = NSScreen.main) {
        guard let screen else { return }
        let visible = screen.visibleFrame
        let x = visible.minX + 18
        let y = visible.maxY - frame.height - 14
        setFrameOrigin(NSPoint(x: x, y: y))
        savePosition()
    }
}
