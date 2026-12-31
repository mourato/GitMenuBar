@testable import GitMenuBar
import XCTest

@MainActor
final class UsageQuotaPresentationPreferencesTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "UsageQuotaPresentationPreferencesTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testPersistsDisplayAndProviderOrder() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.meterStyle = .bars
        preferences.valueStyle = .used
        preferences.moveProvider(.cursor, by: -2)

        let restored = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())

        XCTAssertEqual(restored.meterStyle, .bars)
        XCTAssertEqual(restored.valueStyle, .used)
        XCTAssertEqual(restored.orderedProviderIDs.first, .cursor)
    }

    func testMoveProviderOntoTargetTakesTargetSlot() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        let initial = preferences.orderedProviderIDs

        preferences.moveProvider(initial[0], to: initial[2])
        XCTAssertEqual(Array(preferences.orderedProviderIDs.prefix(3)), [initial[1], initial[2], initial[0]])

        preferences.moveProvider(initial[0], to: initial[1])
        XCTAssertEqual(Array(preferences.orderedProviderIDs.prefix(3)), [initial[0], initial[1], initial[2]])
    }

    func testMoveProviderFromOffsetsToDestinationMatchesOnMove() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        let initial = preferences.orderedProviderIDs
        XCTAssertEqual(initial.count, UsageProviderID.allCases.count)

        preferences.moveProvider(from: IndexSet(integer: 0), to: initial.count)

        let expected = Array(initial.dropFirst()) + [initial[0]]
        XCTAssertEqual(preferences.orderedProviderIDs, expected)

        let restored = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        XCTAssertEqual(restored.orderedProviderIDs, expected)
    }

    func testPersistsCircularMeterStyle() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.meterStyle = .circular

        let restored = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())

        XCTAssertEqual(restored.meterStyle, .circular)
    }

    func testAbsentMeterStyleDefaultsToLine() {
        XCTAssertEqual(
            UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore()).meterStyle,
            .line
        )
    }

    func testUnknownMeterStyleFallsBackToLineWithoutOverwritingStoredValue() {
        defaults.set("future-style", forKey: AppPreferences.Keys.usageQuotaMenuBarStyle)

        XCTAssertEqual(
            UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore()).meterStyle,
            .line
        )
        XCTAssertEqual(
            defaults.string(forKey: AppPreferences.Keys.usageQuotaMenuBarStyle),
            "future-style"
        )
    }

    func testEverySavedMeterStyleRawValueKeepsItsChoice() {
        for style in UsageQuotaPresentationPreferences.MeterStyle.allCases {
            defaults.set(style.rawValue, forKey: AppPreferences.Keys.usageQuotaMenuBarStyle)

            let restored = UsageQuotaPresentationPreferences(
                defaults: defaults,
                keyStore: InMemoryAIAPIKeyStore()
            )

            XCTAssertEqual(restored.meterStyle, style, "raw value \(style.rawValue) must survive a reload")
        }
    }

    func testFreshPreferencesDoNotWriteTheDefaultMeterStyle() {
        let preferences = UsageQuotaPresentationPreferences(
            defaults: defaults,
            keyStore: InMemoryAIAPIKeyStore()
        )

        XCTAssertEqual(preferences.meterStyle, .line)
        XCTAssertNil(defaults.string(forKey: AppPreferences.Keys.usageQuotaMenuBarStyle))
    }

    func testMeterStyleRawValuesAndLineTitleStayStable() {
        XCTAssertEqual(UsageQuotaPresentationPreferences.MeterStyle.text.rawValue, "text")
        XCTAssertEqual(UsageQuotaPresentationPreferences.MeterStyle.bars.rawValue, "bars")
        XCTAssertEqual(UsageQuotaPresentationPreferences.MeterStyle.circular.rawValue, "circular")
        XCTAssertEqual(UsageQuotaPresentationPreferences.MeterStyle.line.rawValue, "line")
        XCTAssertEqual(UsageQuotaPresentationPreferences.MeterStyle.line.title, "Line")
    }

    func testPersistsMenuBarVisibility() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.menuBarVisibility = .menuOnly

        let restored = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())

        XCTAssertEqual(restored.menuBarVisibility, .menuOnly)
    }

    func testPersistsAtMostTwoSelectedMetrics() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setSelectedMetrics([.credits, .weekly, .session], for: .codex)

        let restored = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())

        XCTAssertEqual(restored.selectedMetrics(for: .codex), [.credits, .weekly])
    }

    func testSettingPrimaryMetricKeepsDifferentSecondaryMetric() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setSelectedMetrics([.session, .weekly], for: .codex)

        preferences.setPrimaryMetric(.credits, for: .codex)

        XCTAssertEqual(preferences.selectedMetrics(for: .codex), [.credits, .weekly])
    }

    func testSettingPrimaryMetricEqualToSecondaryDropsSecondary() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setSelectedMetrics([.session, .weekly], for: .codex)

        preferences.setPrimaryMetric(.weekly, for: .codex)

        XCTAssertEqual(preferences.selectedMetrics(for: .codex), [.weekly])
    }

    func testSettingSecondaryMetricToNilLeavesOneMetric() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setSelectedMetrics([.session, .weekly], for: .codex)

        preferences.setSecondaryMetric(nil, for: .codex)

        XCTAssertEqual(preferences.selectedMetrics(for: .codex), [.session])
    }

    func testSettingSecondaryMetricEqualToPrimaryIsIgnored() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setSelectedMetrics([.session, .weekly], for: .codex)

        preferences.setSecondaryMetric(.session, for: .codex)

        XCTAssertEqual(preferences.selectedMetrics(for: .codex), [.session, .weekly])
    }

    func testPrimaryAndSecondaryMetricsPersist() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setPrimaryMetric(.credits, for: .codex)
        preferences.setSecondaryMetric(.monthly, for: .codex)

        let restored = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())

        XCTAssertEqual(restored.selectedMetrics(for: .codex), [.credits, .monthly])
    }

    func testBarMarkerDefaults() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())

        XCTAssertEqual(preferences.sessionWarningThresholds, [50, 80])
        XCTAssertEqual(preferences.weeklyWarningThresholds, [50, 80])
        XCTAssertEqual(preferences.workdaysPerWeek, 5)
        XCTAssertEqual(preferences.workdayTickAppearance, .subtle)
        XCTAssertTrue(preferences.showsPace)
    }

    func testPersistsBarMarkerPreferences() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.sessionWarningThresholds = [30, 90]
        preferences.weeklyWarningThresholds = [60]
        preferences.workdaysPerWeek = 3
        preferences.workdayTickAppearance = .hidden
        preferences.showsPace = false

        let restored = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())

        XCTAssertEqual(restored.sessionWarningThresholds, [30, 90])
        XCTAssertEqual(restored.weeklyWarningThresholds, [60])
        XCTAssertEqual(restored.workdaysPerWeek, 3)
        XCTAssertEqual(restored.workdayTickAppearance, .hidden)
        XCTAssertFalse(restored.showsPace)
    }

    func testWarningThresholdsAreValidated() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setSessionWarningThresholds([90, 0, 200, 90])

        XCTAssertEqual(preferences.sessionWarningThresholds, [1, 90, 99])

        preferences.setWeeklyWarningThresholds([])

        XCTAssertEqual(preferences.weeklyWarningThresholds, [])
        XCTAssertEqual(UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore()).weeklyWarningThresholds, [])
    }

    func testWarningThresholdsDefaultWhenUnset() {
        XCTAssertEqual(UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore()).sessionWarningThresholds, [50, 80])
    }

    func testWorkdaysPerWeekAreClamped() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setWorkdaysPerWeek(0)

        XCTAssertEqual(preferences.workdaysPerWeek, 1)

        preferences.setWorkdaysPerWeek(9)

        XCTAssertEqual(preferences.workdaysPerWeek, 7)
    }

    func testThresholdTextCommit() {
        let preferences = UsageQuotaPresentationPreferences(defaults: defaults, keyStore: InMemoryAIAPIKeyStore())
        preferences.setSessionWarningThresholds(from: "90, 30")

        XCTAssertEqual(preferences.sessionWarningThresholds, [30, 90])

        preferences.setWeeklyWarningThresholds(from: "nothing usable")

        XCTAssertEqual(preferences.weeklyWarningThresholds, [50, 80])

        preferences.setWeeklyWarningThresholds(from: " ")

        XCTAssertEqual(preferences.weeklyWarningThresholds, [])
    }
}
