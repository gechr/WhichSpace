import SwiftUI

/// The Extras settings pane: optional features that belong to no other pane.
/// Container-agnostic - it knows nothing about the window chrome hosting it.
struct ExtrasPane: View {
    let model: SettingsModel

    /// Whether this system supports anything the pane offers. The tab is left
    /// out otherwise, rather than opening on an empty page.
    nonisolated static var isAvailable: Bool {
        MissionControlLabels.isSupported
    }

    var body: some View {
        if model.accessibilityGranted {
            SettingsForm { labels }
        } else {
            SettingsForm {
                AccessibilityBannerSection(model: model)
            } content: {
                labels
            }
        }
    }

    private var labels: some View {
        SettingsSection(Localization.labelMissionControl) {
            SettingsToggleRow(
                title: Localization.toggleShowLabelsInMissionControl,
                isOn: model.missionControlLabelsBinding,
                icon: "character.textbox",
                tint: model.accessibilityGranted ? nil : Color(nsColor: .systemRed),
                subtitle: Localization.tipShowLabelsInMissionControl,
                anchor: .missionControlLabels
            )
        }
    }
}
