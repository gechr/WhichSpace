import SwiftUI
import Testing
@testable import WhichSpace

@MainActor
struct SettingsModelTests {
    private let store: DefaultsStore
    private let launchAtLogin: StubLaunchAtLoginProvider
    private let model: SettingsModel

    init() {
        let testSuite = TestSuiteFactory.createSuite()
        store = DefaultsStore(suite: testSuite.suite)
        launchAtLogin = StubLaunchAtLoginProvider()
        model = SettingsModel(store: store, launchAtLogin: launchAtLogin)
    }

    private func makeModel(trusted: Bool, capability: Bool = true) -> SettingsModel {
        SettingsModel(
            store: store,
            launchAtLogin: launchAtLogin,
            isProcessTrusted: { trusted },
            isCapabilityTrusted: { capability }
        )
    }

    @Test("binding round-trips through the memoizing subscript")
    func bindingRoundTrip() {
        let binding = model.binding(\.showAllSpaces)
        #expect(!binding.wrappedValue)

        let before = store.mutationCount
        binding.wrappedValue = true

        #expect(store.showAllSpaces)
        #expect(binding.wrappedValue)
        // The renderer's icon cache key derives from mutationCount, so writes
        // that bypass it would serve stale icons
        #expect(store.mutationCount > before)
    }

    @Test("binding set bumps tick")
    func bindingBumpsTick() {
        let before = model.tick
        model.binding(\.sizeScale).wrappedValue = 80.0
        #expect(model.tick == before + 1)
    }

    @Test("launch at login binding reads and writes the provider")
    func launchAtLoginBinding() {
        launchAtLogin.isEnabled = true
        #expect(model.launchAtLoginBinding.wrappedValue)

        model.launchAtLoginBinding.wrappedValue = false
        #expect(!launchAtLogin.isEnabled)
    }

    @Test("value registers a tick dependency and reads the store")
    func valueReadsStore() {
        store.showAllDisplays = true
        #expect(model.value(\.showAllDisplays))
    }

    @Test("accessibilityGranted reflects the injected trust check")
    func accessibilityGranted() {
        #expect(makeModel(trusted: true).accessibilityGranted)
        #expect(!makeModel(trusted: false).accessibilityGranted)
    }

    @Test("selected apps alone cannot authorize session-wide Space switching")
    func selectedAppsOnly() {
        let current = SpaceControlPermission.protectionOverride
        #expect(!current.isGranted(accessibility: { true }, allApplications: { false }))
        #expect(!current.isGranted(accessibility: { false }, allApplications: { false }))
        #expect(current.isGranted(accessibility: { true }, allApplications: { true }))
        #expect(SpaceControlPermission.accessibility.isGranted(accessibility: { true }, allApplications: { false }))
    }

    @Test("the protection override request opens Settings without resetting per-app access")
    func permissionRequest() async {
        var actions: [String] = []
        for permission in [SpaceControlPermission.protectionOverride, .accessibility] {
            await permission.request(
                resetAndPrompt: { actions.append("prompt") },
                openSettings: { actions.append("settings") }
            )
        }
        #expect(actions == ["settings", "prompt"])
    }

    @Test("the current permission instructions use the system pane title when available")
    func switchingInstructions() {
        if #available(macOS 27.3, *) {
            #expect(SpaceControlPermission.current == .protectionOverride)
            let banner = Localization.bannerAccessibilityDetail
            #expect(banner.contains(AppInfo.appName))
            #expect(!banner.contains("\n"))
            #expect(!banner.contains("ⓘ"))
            let detail = Localization.alertAccessibilityDetail
            #expect(detail.contains(AppInfo.appName))
            #expect(!detail.contains("%@"))
            #expect(Localization.errorScriptingAccessibilityRequired == detail)
            let settings = Bundle(path: "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex")
            for key in ["ACCESSIBILITY", "ACCESSIBILITY_ADD_BYPASS", "ACCESSIBILITY_DESTINATIONS_GLOBAL_SWITCH"] {
                if let title = settings?.localizedString(forKey: key, value: nil, table: "Localizable"),
                   title != key, !title.isEmpty
                {
                    #expect(detail.contains(title))
                }
            }
        } else {
            #expect(SpaceControlPermission.current == .accessibility)
            #expect(Localization.bannerAccessibilityDetail == String(localized: "banner_accessibility_detail"))
        }
    }

    @Test("a lost live capability reads as revoked, not granted")
    func accessibilityRevoked() {
        let revoked = makeModel(trusted: true, capability: false)
        #expect(!revoked.accessibilityGranted)
        #expect(revoked.accessibilityRevoked)
        // Trusted with the capability intact is plain granted
        #expect(!makeModel(trusted: true).accessibilityRevoked)
        // Never granted is the request state, not the revoked state
        #expect(!makeModel(trusted: false, capability: false).accessibilityRevoked)
    }

    @Test("click binding persists when trusted")
    func clickBindingTrusted() {
        let trusted = makeModel(trusted: true)
        trusted.clickToSwitchSpacesBinding.wrappedValue = true
        #expect(store.clickToSwitchSpaces)
    }

    @Test("leaving Classic Switching rechecks instant switching")
    func classicSwitchingBindingRechecksWhenDisabled() {
        var recheckCount = 0
        let onClassicSwitchingDisabled = { recheckCount += 1 }
        let localModel = SettingsModel(
            store: store,
            launchAtLogin: launchAtLogin,
            onClassicSwitchingDisabled: onClassicSwitchingDisabled
        )

        localModel.classicSpaceSwitchingBinding.wrappedValue = true
        #expect(recheckCount == 0)

        localModel.classicSpaceSwitchingBinding.wrappedValue = false
        #expect(!store.classicSpaceSwitching)
        #expect(recheckCount == 1)
    }

    @Test("left-click reads as switching unless click-to-switch is turned off")
    func leftClickReadsNoneOnlyWhenSwitchingIsOff() {
        // Never chosen: the first left click offers to turn switching on
        #expect(store.clickToSwitchSpacesChoice == nil)
        #expect(model.leftClickActionBinding.wrappedValue == .switchSpace)

        store.clickToSwitchSpaces = true
        #expect(model.leftClickActionBinding.wrappedValue == .switchSpace)

        store.clickToSwitchSpaces = false
        #expect(model.leftClickActionBinding.wrappedValue == .nothing)
    }

    @Test("choosing Switch to Space or None for left-click records the click-to-switch choice")
    func leftClickRecordsSwitchChoice() {
        model.leftClickActionBinding.wrappedValue = .switchSpace
        #expect(store.leftClickAction == .switchSpace)
        #expect(store.clickToSwitchSpacesChoice == true)

        model.leftClickActionBinding.wrappedValue = .nothing
        #expect(store.leftClickAction == .nothing)
        #expect(store.clickToSwitchSpacesChoice == false)
        #expect(model.leftClickActionBinding.wrappedValue == .nothing)
    }

    @Test("other left-click actions leave the click-to-switch choice alone")
    func leftClickOtherActionsKeepSwitchChoice() {
        let before = model.tick
        model.leftClickActionBinding.wrappedValue = .closeSpace

        #expect(store.leftClickAction == .closeSpace)
        #expect(store.clickToSwitchSpacesChoice == nil)
        #expect(model.leftClickActionBinding.wrappedValue == .closeSpace)
        #expect(model.tick > before)
    }

    @Test("click binding persists when untrusted")
    func clickBindingUntrusted() {
        let untrusted = makeModel(trusted: false)
        let before = untrusted.tick
        untrusted.clickToSwitchSpacesBinding.wrappedValue = true

        // The pref records intent even without permission
        #expect(store.clickToSwitchSpaces)
        #expect(untrusted.clickToSwitchSpacesBinding.wrappedValue)
        #expect(untrusted.tick > before)
    }

    @Test("scroll binding persists when trusted")
    func scrollBindingTrusted() {
        let trusted = makeModel(trusted: true)
        trusted.scrollSwitchingBinding(axis: \.verticalScrollEnabled).wrappedValue = true
        #expect(store.verticalScrollEnabled)
    }

    @Test("scroll binding persists when untrusted")
    func scrollBindingUntrusted() {
        let untrusted = makeModel(trusted: false)
        let before = untrusted.tick
        let binding = untrusted.scrollSwitchingBinding(axis: \.horizontalScrollEnabled)
        binding.wrappedValue = true

        #expect(store.horizontalScrollEnabled)
        #expect(binding.wrappedValue)
        #expect(untrusted.tick > before)
    }

    @Test("disabling a switching setting never requires permission")
    func gatedDisableUntrusted() {
        store.clickToSwitchSpaces = true
        store.verticalScrollEnabled = true

        let untrusted = makeModel(trusted: false)
        untrusted.clickToSwitchSpacesBinding.wrappedValue = false
        untrusted.scrollSwitchingBinding(axis: \.verticalScrollEnabled).wrappedValue = false

        #expect(!store.clickToSwitchSpaces)
        #expect(!store.verticalScrollEnabled)
    }

    @Test("haptic binding maps 0 to disabled and preserves intensity")
    func hapticBinding() {
        let binding = model.scrollHapticIntensityBinding
        #expect(binding.wrappedValue == 0)

        binding.wrappedValue = 3
        #expect(store.scrollHapticFeedback)
        #expect(store.scrollHapticIntensity == 3)

        binding.wrappedValue = 0
        #expect(!store.scrollHapticFeedback)
        // The last strength survives so re-enabling restores it
        #expect(store.scrollHapticIntensity == 3)
        #expect(binding.wrappedValue == 0)

        binding.wrappedValue = 3
        #expect(store.scrollHapticFeedback)
        #expect(binding.wrappedValue == 3)
    }

    @Test("showAll bindings write through the constraints setters")
    func showAllBindings() {
        model.showAllSpacesBinding.wrappedValue = true
        model.showAllDisplaysBinding.wrappedValue = true
        #expect(store.showAllSpaces)
        #expect(store.showAllDisplays)

        model.showAllSpacesBinding.wrappedValue = false
        #expect(!store.showAllSpaces)
        #expect(store.showAllDisplays)
    }

    @Test("physical display order binding maps the binary preference")
    func physicalDisplayOrderBinding() {
        let binding = model.physicalDisplayOrderBinding
        #expect(!binding.wrappedValue)

        binding.wrappedValue = true
        #expect(store.displayOrder == .physical)
        #expect(binding.wrappedValue)

        binding.wrappedValue = false
        #expect(store.displayOrder == .system)
        #expect(!binding.wrappedValue)
    }
}

struct SliderValueParsingTests {
    @Test("the formatted value round trips back to a number")
    func parsesFormattedValue() {
        #expect(SettingsSliderRow.parseNumber("125%") == 125)
        #expect(SettingsSliderRow.parseNumber("125") == 125)
        #expect(SettingsSliderRow.parseNumber("100 %") == 100)
    }

    @Test("either decimal separator reads as a number")
    func parsesBothDecimalSeparators() {
        #expect(SettingsSliderRow.parseNumber("12.5%") == 12.5)
        #expect(SettingsSliderRow.parseNumber("12,5%") == 12.5)
    }

    @Test("input with no number in it is rejected")
    func rejectsNonNumericInput() {
        #expect(SettingsSliderRow.parseNumber("") == nil)
        #expect(SettingsSliderRow.parseNumber("%") == nil)
        // The haptic detent names are why this row opts out of typing
        #expect(SettingsSliderRow.parseNumber("Light") == nil)
    }
}
