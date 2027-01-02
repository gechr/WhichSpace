import SwiftUI

/// The Mouse settings pane: click and scroll Space switching, scroll
/// behavior, and the accessibility permission both require.
/// Container-agnostic - it knows nothing about the window chrome hosting it.
struct MousePane: View {
    let model: SettingsModel
    /// Plays a haptic sample at the given intensity so slider changes can be
    /// felt while dragging, matching the status menu's slider
    let onHapticPreview: (Int) -> Void

    var body: some View {
        // The banner pins above the scroll view, so the warning stays visible
        // while the sections scroll beneath it
        if model.accessibilityGranted {
            SettingsForm {
                sections
            }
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
        SettingsSection(Localization.labelClick, anchor: .click) {
            clickActionRow(
                Localization.labelLeftClick,
                selection: model.leftClickActionBinding,
                icon: "cursorarrow.click",
                anchor: .leftClick
            )
            SettingsRowDivider()
            clickActionRow(
                Localization.labelRightClick,
                selection: model.binding(\.rightClickAction),
                icon: "contextualmenu.and.cursorarrow",
                anchor: .rightClick
            )
            SettingsRowDivider()
            clickActionRow(
                Localization.labelMiddleClick,
                selection: model.binding(\.middleClickAction),
                icon: "computermouse",
                anchor: .middleClick
            )
        }
        scrollSection
        behaviorSection
    }

    /// A mouse button's action picker. The subtitle describes the chosen
    /// action, and actions needing accessibility permission echo the banner's
    /// red while it is missing.
    private func clickActionRow(
        _ title: String,
        selection: Binding<ClickAction>,
        icon: String,
        anchor: SettingsAnchor
    ) -> some View {
        let action = selection.wrappedValue
        let needsPermission = action == .switchSpace || action == .closeSpace
        return SettingsRow(
            icon: icon,
            subtitle: action.localizedDescription,
            anchor: anchor
        ) {
            Text(title)
        } control: {
            Picker(title, selection: selection) {
                ForEach(ClickAction.allCases.filter { $0 != .nothing }, id: \.self) { action in
                    Text(action.localizedName).tag(action)
                }
                Divider()
                Text(ClickAction.nothing.localizedName).tag(ClickAction.nothing)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        .foregroundStyle((needsPermission ? permissionTint : nil).map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground))
    }

    private var scrollSection: some View {
        SettingsSection(Localization.menuScroll, anchor: .scroll) {
            scrollAxisRows(
                Localization.labelVertical,
                axis: \.verticalScrollEnabled,
                invert: \.invertVerticalScroll,
                axisIcon: "arrow.up.and.down",
                invertIcon: "arrow.uturn.up",
                axisAnchor: .verticalScroll,
                invertAnchor: .invertVerticalScroll
            )
            SettingsRowDivider()
            scrollAxisRows(
                Localization.labelHorizontal,
                axis: \.horizontalScrollEnabled,
                invert: \.invertHorizontalScroll,
                axisIcon: "arrow.left.and.right",
                invertIcon: "arrow.uturn.backward",
                axisAnchor: .horizontalScroll,
                invertAnchor: .invertHorizontalScroll
            )
        }
    }

    @ViewBuilder
    private func scrollAxisRows(
        _ title: String,
        axis: ReferenceWritableKeyPath<DefaultsStore, Bool>,
        invert: ReferenceWritableKeyPath<DefaultsStore, Bool>,
        axisIcon: String,
        invertIcon: String,
        axisAnchor: SettingsAnchor,
        invertAnchor: SettingsAnchor
    ) -> some View {
        SettingsToggleRow(
            title: title,
            isOn: model.scrollSwitchingBinding(axis: axis),
            icon: axisIcon,
            tint: permissionTint,
            subtitle: Localization.tipScrollEnabled,
            anchor: axisAnchor
        )
        SettingsRowDivider()
        SettingsToggleRow(
            title: Localization.toggleScrollInverted,
            isOn: model.binding(invert),
            icon: invertIcon,
            indented: true,
            disabled: !model.value(axis),
            subtitle: Localization.tipScrollInverted,
            anchor: invertAnchor
        )
    }

    private var behaviorSection: some View {
        // The section-level anchor lets the Keyboard pane's note point at
        // the whole card rather than one of its rows
        SettingsSection(Localization.labelBehavior, anchor: .behavior) {
            SettingsToggleRow(
                title: Localization.toggleClassicSwitching,
                isOn: model.classicSpaceSwitchingBinding,
                icon: "keyboard",
                subtitle: Localization.tipClassicSwitching,
                anchor: .classicSwitching
            )
            SettingsRowDivider()
            if TrackpadSwipeTap.isSupported {
                SettingsToggleRow(
                    title: Localization.toggleInstantSwipes,
                    isOn: model.instantSwipesBinding,
                    icon: "hand.draw",
                    disabled: model.value(\.classicSpaceSwitching),
                    tint: permissionTint,
                    subtitle: Localization.tipInstantSwipes,
                    anchor: .instantSwipes
                )
                SettingsRowDivider()
            }
            SettingsToggleRow(
                title: Localization.toggleScrollWrapAround,
                isOn: model.binding(\.scrollWrapAround),
                icon: "repeat",
                subtitle: Localization.tipScrollWrapAround,
                anchor: .scrollWrapAround
            )
            SettingsRowDivider()
            SettingsToggleRow(
                title: Localization.toggleConfirmCloseSpace,
                isOn: model.binding(\.confirmCloseSpace),
                icon: "exclamationmark.triangle",
                subtitle: Localization.tipConfirmCloseSpace,
                anchor: .confirmCloseSpace
            )
            SettingsRowDivider()
            SettingsSliderRow(
                title: Localization.labelSensitivity,
                value: model.binding(\.scrollSensitivity),
                range: Layout.scrollSensitivityRange,
                defaultValue: Layout.defaultScrollSensitivity,
                icon: "speedometer",
                subtitle: Localization.tipSensitivity,
                anchor: .scrollSensitivity
            )
            SettingsRowDivider()
            SettingsSliderRow(
                title: Localization.toggleScrollHapticFeedback,
                value: hapticIntensityBinding,
                range: 0 ... Double(Layout.scrollHapticIntensityRange.upperBound),
                step: 1,
                defaultValue: 0,
                icon: "waveform",
                subtitle: Localization.tipScrollHapticFeedback,
                anchor: .scrollHaptics,
                // The detents read as names rather than numbers
                valueParser: nil
            ) {
                HapticIntensityLabel.label(for: Int($0))
            }
        }
    }

    /// Echoes the banner's red while permission is missing.
    private var permissionTint: Color? {
        model.accessibilityGranted ? nil : Color(nsColor: .systemRed)
    }

    private var hapticIntensityBinding: Binding<Double> {
        let stored = model.scrollHapticIntensityBinding
        return Binding(
            get: { stored.wrappedValue },
            set: {
                // A drag fires the setter continuously with the same stepped
                // value; preview only when the detent actually changes
                let previous = Int(stored.wrappedValue)
                stored.wrappedValue = $0
                let intensity = Int($0)
                if intensity > 0, intensity != previous {
                    onHapticPreview(intensity)
                }
            }
        )
    }
}
