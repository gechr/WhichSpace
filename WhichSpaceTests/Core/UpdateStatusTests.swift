import Testing
@testable import WhichSpace

@MainActor
struct UpdateStatusTests {
    private let store: DefaultsStore

    init() {
        store = DefaultsStore(suite: TestSuiteFactory.createSuite().suite)
    }

    @Test("a found update newer than the running build turns the button on")
    func foundUpdateIsAvailable() {
        let status = UpdateStatus(store: store, runningVersion: "1.0.1")
        #expect(!status.isUpdateAvailable)

        status.recordFound(version: "1.0.2")
        #expect(status.isUpdateAvailable)

        // A later, newer release keeps it on
        status.recordFound(version: "1.1.0")
        #expect(status.isUpdateAvailable)
    }

    @Test("a pending update survives a relaunch until the running build catches up")
    func pendingUpdateSurvivesRelaunch() {
        UpdateStatus(store: store, runningVersion: "1.0.1").recordFound(version: "1.0.2")

        #expect(UpdateStatus(store: store, runningVersion: "1.0.1").isUpdateAvailable)

        let updated = UpdateStatus(store: store, runningVersion: "1.0.2")
        #expect(!updated.isUpdateAvailable)
        #expect(store.availableUpdateVersion.isEmpty)
    }

    @Test("a check finding nothing, or a skip, clears the pending update")
    func recordNoneClears() {
        let status = UpdateStatus(store: store, runningVersion: "1.0.1")
        status.recordFound(version: "1.0.2")

        status.recordNone()

        #expect(!status.isUpdateAvailable)
        #expect(store.availableUpdateVersion.isEmpty)
    }

    @Test("versions compare the way Sparkle compares them")
    func outOfDateComparison() {
        #expect(UpdateStatus.isOutOfDate(running: "1.0.1", pending: "1.1.0", stableOutranksAnyNightly: true))
        #expect(!UpdateStatus.isOutOfDate(running: "1.1.0", pending: "1.0.2", stableOutranksAnyNightly: true))
        #expect(!UpdateStatus.isOutOfDate(running: "1.0.1", pending: "", stableOutranksAnyNightly: true))
    }
}
