import SwiftUI

/// Opens the custom service configuration as its own pop-up, outside the model list.
/// It carries the shared pop-up style (`FluidPopupFrame` sizes it from the window); the
/// configuration form itself is `CustomSpeechServiceSettingsForm`.
struct CustomServiceConfigurationPopup: View {
    @Environment(\.theme) private var theme
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("Custom service").fluidText(.sheetTitle).foregroundStyle(self.theme.look.text)
                Spacer(minLength: self.theme.metrics.spacing.md)
            }
            .padding(.horizontal, self.theme.metrics.spacing.xl)
            .padding(.vertical, self.theme.metrics.spacing.md)
            FluidHairline()
            ScrollView(.vertical) {
                CustomSpeechServiceSettingsForm(theme: self.theme)
                    .padding(.horizontal, self.theme.metrics.spacing.xl)
                    .padding(.top, self.theme.metrics.spacing.lg)
                    .padding(.bottom, self.theme.metrics.spacing.xxl)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            FluidHairline()
            HStack(spacing: self.theme.metrics.spacing.sm) {
                Spacer(minLength: 0)
                Button("Done", action: self.close)
                    .fluidAction(.primary, size: .large)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, self.theme.metrics.spacing.xl)
            .padding(.top, self.theme.metrics.spacing.md)
            .padding(.bottom, self.theme.metrics.spacing.lg)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(self.theme.look.sheet)
        .onExitCommand(perform: self.close)
        .tint(self.theme.look.text)
        .appTheme(self.theme)
    }
}