import SwiftUI

/// A close button for the recording overlay. Clicking it has the same effect as
/// pressing the cancel (Esc) shortcut: the recording is cancelled and the overlay
/// dismisses through the same path the shortcut takes.
struct OverlayCloseButton: View {
    var diameter: CGFloat = 16
    var iconSize: CGFloat = 8

    var body: some View {
        Button {
            NotchContentState.shared.onCancelRequested?()
        } label: {
            Image(systemName: "xmark")
                .font(.fluidSystem(size: self.iconSize, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: self.diameter, height: self.diameter)
                .background(Circle().fill(Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help("Close (same as Esc)")
        .accessibilityLabel("Close")
    }
}
