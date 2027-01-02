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
            SettingsForm { sections }
        } else {
            SettingsForm {
                AccessibilityBannerSection(model: model)
            } content: {
                sections
            }
        }
    }

    @ViewBuilder
    private var sections: some View {
        SettingsSection(Localization.labelMissionControl) {
            SettingsToggleRow(
                title: Localization.toggleShowLabelsInMissionControl,
                isOn: model.missionControlLabelsBinding,
                icon: "character.textbox",
                tint: permissionTint,
                subtitle: Localization.tipShowLabelsInMissionControl,
                anchor: .missionControlLabels
            )
        }
        SettingsSection(Localization.labelTrackpad) {
            SettingsToggleRow(
                title: Localization.toggleInstantSwipes,
                isOn: model.instantSwipesBinding,
                icon: "hand.draw",
                disabled: model.value(\.classicSpaceSwitching),
                tint: permissionTint,
                subtitle: Localization.tipInstantSwipes,
                anchor: .instantSwipes
            )
        }
    }

    /// Echoes the banner's red while permission is missing.
    private var permissionTint: Color? {
        model.accessibilityGranted ? nil : Color(nsColor: .systemRed)
    }
}
