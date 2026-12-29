import CoreGraphics

extension GlobalHotkeyManager {
    nonisolated static func mouseObserverEventMask() -> CGEventMask {
        (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.rightMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.otherMouseDown.rawValue)
    }

    nonisolated static func mouseShortcutEventMask(mouseButtons: Set<Int>) -> CGEventMask {
        var mask: CGEventMask = 0
        if mouseButtons.contains(0) {
            mask |= (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
                | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
        }
        if mouseButtons.contains(1) {
            mask |= (CGEventMask(1) << CGEventType.rightMouseDown.rawValue)
                | (CGEventMask(1) << CGEventType.rightMouseUp.rawValue)
        }
        if mouseButtons.contains(where: { $0 >= 2 }) {
            mask |= (CGEventMask(1) << CGEventType.otherMouseDown.rawValue)
                | (CGEventMask(1) << CGEventType.otherMouseUp.rawValue)
        }
        return mask
    }
}
