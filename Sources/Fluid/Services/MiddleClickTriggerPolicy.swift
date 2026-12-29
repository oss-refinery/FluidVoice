import Foundation

/// Pure decisions for the middle mouse button as a dictation trigger, kept free of
/// app state so tests can exercise them without a live event tap.
enum MiddleClickTriggerPolicy {
    /// The CGEvent button number macOS reports for the middle mouse button.
    static let middleMouseButton = 2

    /// Whether a mouse-down on the given button should start dictation through the
    /// middle-click trigger. Modifiers do not matter: an unbound middle click invokes.
    static func shouldTrigger(mouseButton: Int) -> Bool {
        mouseButton == self.middleMouseButton
    }

    /// The mouse buttons the shortcut tap must monitor, given the buttons already
    /// bound by primary and paste-last shortcuts.
    static func monitoredButtons(_ bound: Set<Int>, middleClickEnabled: Bool) -> Set<Int> {
        var buttons = bound
        if middleClickEnabled {
            buttons.insert(Self.middleMouseButton)
        }
        return buttons
    }

    /// Whether a press carries the trigger's own unmodified middle-button shortcut.
    /// The trigger invents that shortcut, so it is never a user binding; while the
    /// feature is on it must still count as a configured recording shortcut.
    static func isTriggerPress(_ shortcut: HotkeyShortcut, middleClickEnabled: Bool) -> Bool {
        guard middleClickEnabled, shortcut.isMouseShortcut, let button = shortcut.mouseButton else { return false }
        return button == self.middleMouseButton && shortcut.relevantModifierFlags.isEmpty
    }
}
