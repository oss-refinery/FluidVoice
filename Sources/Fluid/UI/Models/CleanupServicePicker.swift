import SwiftUI

/// Cleanup through a provider the user already configured: one row per verified
/// provider with a model, and an entry below the list to open the provider pages.
/// Pure content so tests read the same ordering the pop-up shows.
struct CleanupServicePickerContent: Equatable {
    let services: [DictationProviderRoute.CleanupService]
    /// The provider cleanup already runs through, so its row shows "In use".
    let activeProviderID: String
}

/// The pop-up behind the models page's Cleanup model card when Fluid Intelligence
/// is not in the build: picking a provider routes dictation cleanup through it.
struct CleanupServicePicker: View {
    @Environment(\.theme) private var theme
    @ObservedObject var viewModel: AIEnhancementSettingsViewModel
    let openProviderPages: () -> Void
    let close: () -> Void

    @State private var content: CleanupServicePickerContent?
    /// The row the detail panel shows; nil follows the active service.
    @State private var selectedProviderID: String?

    var body: some View {
        ModelPickerSheet(
            title: "Cleanup model",
            close: self.close,
            header: {},
            notice: {},
            list: {
                ForEach(self.content?.services ?? [], id: \.providerID) { service in
                    self.row(service, isSelected: service.providerID == self.content?.activeProviderID) {
                        self.selectedProviderID = service.providerID
                        self.use(service)
                    }
                }
                self.servicesEntry
            },
            detail: {
                if let service = self.previewedService {
                    self.detail(service)
                } else {
                    Text("No verified provider yet. Configure one to clean up here.")
                        .fluidText(.body)
                        .foregroundStyle(self.theme.look.secondaryText)
                }
            },
            footer: {
                Spacer(minLength: 0)
                Button("Done", action: self.close)
                    .fluidAction(.primary, size: .large)
                    .keyboardShortcut(.cancelAction)
            }
        )
        .onAppear { self.refresh() }
        .onChange(of: self.viewModel.savedProviders) { _, _ in self.refresh() }
        .onChange(of: self.viewModel.connectionStatusByProvider) { _, _ in self.refresh() }
    }

    /// The service the detail panel shows: the selected row, else the active one.
    private var previewedService: DictationProviderRoute.CleanupService? {
        let services = self.content?.services ?? []
        if let selectedID = self.selectedProviderID {
            return services.first { $0.providerID == selectedID }
        }
        if let activeID = self.content?.activeProviderID {
            return services.first { $0.providerID == activeID }
        }
        return services.first
    }

    private func refresh() {
        let services = self.viewModel.cleanupServices()
        let activeID = services.first(where: { self.viewModel.cleanupRunsThrough($0.providerID) })?.providerID ?? ""
        self.content = CleanupServicePickerContent(services: services, activeProviderID: activeID)
    }

    /// The entry below the list, leading to the provider pages where a service is
    /// added, verified and its models refreshed.
    private var servicesEntry: some View {
        Button(action: {
            self.close()
            self.openProviderPages()
        }) {
            HStack(spacing: self.theme.metrics.spacing.sm + 2) {
                Image(systemName: "plus.circle")
                Text("Add or verify a provider…")
                    .fluidText(.rowTitle)
                    .foregroundStyle(self.theme.look.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, self.theme.metrics.spacing.lg)
            .padding(.vertical, self.theme.metrics.spacing.sm + 1)
        }
        .fluidSelectableRow(isSelected: false)
        .accessibilityLabel("Add or verify a provider")
    }

    private func row(_ service: DictationProviderRoute.CleanupService, isSelected: Bool, select: @escaping () -> Void) -> some View {
        Button(action: select) {
            HStack(alignment: .top, spacing: self.theme.metrics.spacing.sm + 2) {
                FluidGlyphTile(systemImage: "sparkles", size: ModelPickerLayout.rowLogoSize)
                VStack(alignment: .leading, spacing: self.theme.metrics.spacing.xs) {
                    Text(service.name)
                        .fluidText(.rowTitle)
                        .foregroundStyle(self.theme.look.text)
                        .lineLimit(1)
                    if isSelected {
                        FluidStatusLabel(text: "In use")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, self.theme.metrics.spacing.lg)
            .padding(.vertical, self.theme.metrics.spacing.sm + 1)
        }
        .fluidSelectableRow(isSelected: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func detail(_ service: DictationProviderRoute.CleanupService) -> some View {
        VStack(alignment: .leading, spacing: self.theme.metrics.spacing.md) {
            ModelPickerDetailHeader(
                title: service.name,
                logo: .cleanup,
                summary: "Cleans up dictation on this provider's server. Nothing is downloaded."
            )
            Text(service.models.joined(separator: ", "))
                .fluidText(.body)
                .foregroundStyle(self.theme.look.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Routes every dictation shortcut through the provider and keeps its current model.
    private func use(_ service: DictationProviderRoute.CleanupService) {
        guard !self.viewModel.cleanupRunsThrough(service.providerID) else { return }
        self.viewModel.routeDictationThroughProvider(providerID: service.providerID)
        self.refresh()
    }
}
