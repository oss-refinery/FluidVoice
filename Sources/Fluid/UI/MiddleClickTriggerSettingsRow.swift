import SwiftUI

/// The settings row that lets the user turn off the middle mouse button trigger.
struct MiddleClickTriggerSettingsRow: View {
    @ObservedObject private var settings = SettingsStore.shared
    let hotkeyManager: GlobalHotkeyManager?

    var body: some View {
        FluidSettingsRow(
            title: "Middle-click to dictate",
            description: "Press the middle mouse button to start or stop dictation."
        ) {
            Toggle("Middle-click to dictate", isOn: Binding(
                get: { self.settings.middleClickTriggerEnabled },
                set: { newValue in
                    self.settings.middleClickTriggerEnabled = newValue
                    self.hotkeyManager?.refreshMouseShortcutTapIfNeeded()
                }
            ))
            .fluidSettingsSwitch()
            .accessibilityLabel("Middle-click to dictate")
        }
    }
}
