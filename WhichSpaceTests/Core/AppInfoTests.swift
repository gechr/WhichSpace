import Foundation
import Testing
@testable import WhichSpace

@Suite("Release tag derivation")
struct AppInfoTests {
    @Test("a release stamp is already the tag")
    func releaseStampIsTheTag() {
        #expect(AppInfo.releaseTag(for: "1.2.18") == "v1.2.18")
    }

    @Test("a dirty tree drops its suffix")
    func dirtyTreeDropsSuffix() {
        #expect(AppInfo.releaseTag(for: "1.2.18-dirty") == "v1.2.18")
    }

    @Test("commits past the tag drop their describe suffix")
    func commitsPastTheTagDropSuffix() {
        #expect(AppInfo.releaseTag(for: "1.2.18-1-gfe06204") == "v1.2.18")
        #expect(AppInfo.releaseTag(for: "1.2.18-12-gfe06204-dirty") == "v1.2.18")
    }

    @Test("a pre-release tag keeps its own hyphenated parts")
    func preReleaseTagSurvives() {
        #expect(AppInfo.releaseTag(for: "1.3.0-rc.1") == "v1.3.0-rc.1")
        #expect(AppInfo.releaseTag(for: "1.3.0-rc.1-2-gabc1234-dirty") == "v1.3.0-rc.1")
    }

    @Test("a nightly build links to the nightly release tag")
    func nightlyBuildNamesRollingTag() {
        #expect(AppInfo.releaseTag(for: "2.0.1-nightly.42") == "nightly")
        #expect(AppInfo.releaseTag(for: "1.3.5-tip.616") == "nightly")
        #expect(AppInfo.releaseTag(for: "1.3.5-tip.616-2-gabc1234-dirty") == "nightly")
    }

    @Test("an unknown stamp names no tag")
    func unknownStampNamesNoTag() {
        #expect(AppInfo.releaseTag(for: "?") == nil)
    }

    private func guide(_ page: String, _ version: String, nightlyUpdates: Bool) -> String? {
        AppInfo.guideURL(page, for: version, nightlyUpdates: nightlyUpdates)?.absoluteString
    }

    @Test("a stable build opens the stable guides", arguments: ["1.7.0", "?"])
    func stableBuildOpensStableGuides(version: String) {
        #expect(guide("docs", version, nightlyUpdates: false) == "https://whichspace.app/docs/")
        #expect(guide("permissions", version, nightlyUpdates: false) == "https://whichspace.app/permissions/")
    }

    @Test("a stable build set to update to nightlies opens the nightly guides")
    func nightlyUpdatesOpenNightlyGuides() {
        #expect(guide("docs", "1.7.0", nightlyUpdates: true) == "https://whichspace.app/nightly/docs/")
        #expect(guide("permissions", "1.7.0", nightlyUpdates: true) == "https://whichspace.app/nightly/permissions/")
    }

    @Test(
        "a nightly or development build opens the nightly guides, whatever the setting",
        arguments: ["1.7.0-nightly.42", "1.3.5-tip.616", "1.7.0-5-gc6e45f5", "1.7.0-dirty"], [true, false]
    )
    func nightlyBuildOpensNightlyGuides(version: String, nightlyUpdates: Bool) {
        #expect(guide("docs", version, nightlyUpdates: nightlyUpdates) == "https://whichspace.app/nightly/docs/")
    }
}

@Suite("Nightly-aware version comparison")
struct NightlyAwareVersionComparatorTests {
    /// Nightly channel on
    private let nightly = NightlyAwareVersionComparator(stableOutranksAnyNightly: false)
    /// Nightly channel off
    private let stable = NightlyAwareVersionComparator(stableOutranksAnyNightly: true)

    @Test("with nightlies off, the base stable release ranks above its nightlies")
    func stableRanksAboveOwnNightliesWhenLeaving() {
        #expect(stable.compareVersion("1.3.5-tip.620", toVersion: "1.3.5") == .orderedAscending)
        #expect(stable.compareVersion("1.3.5", toVersion: "1.3.5-tip.620") == .orderedDescending)
    }

    @Test("with nightlies on, a nightly ranks above the stable release it builds on")
    func nightlyRanksAboveItsBaseStable() {
        #expect(nightly.compareVersion("1.3.5", toVersion: "1.3.5-tip.620") == .orderedAscending)
        #expect(nightly.compareVersion("1.3.5-tip.620", toVersion: "1.3.5") == .orderedDescending)
    }

    @Test("a newer stable release ranks above nightlies of the previous one")
    func newerStableRanksAboveOlderNightlies() {
        #expect(nightly.compareVersion("1.3.5-tip.620", toVersion: "1.3.6") == .orderedAscending)
        #expect(stable.compareVersion("1.3.5-tip.620", toVersion: "1.3.6") == .orderedAscending)
    }

    @Test("two stable releases compare by version")
    func stableReleasesCompareByVersion() {
        #expect(stable.compareVersion("1.3.4", toVersion: "1.3.5") == .orderedAscending)
        #expect(stable.compareVersion("1.3.5", toVersion: "1.3.5") == .orderedSame)
    }

    @Test("two nightlies compare by tip counter")
    func nightliesCompareByTipCounter() {
        #expect(nightly.compareVersion("1.3.5-tip.618", toVersion: "1.3.5-tip.619") == .orderedAscending)
        #expect(nightly.compareVersion("1.3.5-tip.619", toVersion: "1.3.5-tip.619") == .orderedSame)
        #expect(stable.compareVersion("1.3.5-tip.618", toVersion: "1.3.5-tip.619") == .orderedAscending)
    }

    @Test("both nightly suffixes share a build counter")
    func nightlySuffixTransition() {
        #expect(nightly.compareVersion("2.0.1-tip.9", toVersion: "2.0.1-nightly.10") == .orderedAscending)
        #expect(nightly.compareVersion("2.0.1-nightly.10", toVersion: "2.0.1-tip.10") == .orderedSame)
        #expect(nightly.compareVersion("2.0.1-nightly.11", toVersion: "2.0.1-nightly.10") == .orderedDescending)
        #expect(nightly.compareVersion("2.0.1", toVersion: "2.0.1-nightly.10") == .orderedAscending)
        #expect(stable.compareVersion("2.0.1", toVersion: "2.0.1-nightly.10") == .orderedDescending)
    }

    @Test("nightlies of different base versions compare by base version")
    func nightliesCompareByBaseVersionFirst() {
        #expect(nightly.compareVersion("1.3.5-tip.619", toVersion: "1.3.6-tip.1") == .orderedAscending)
    }
}
