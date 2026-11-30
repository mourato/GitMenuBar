@testable import GitMenuBar
import XCTest

final class CommandCodeUsageTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private static let creditsJSON = """
    {"credits":{"belowThreshold":false,"creditThreshold":0,"monthlyCredits":66.97,"purchasedCredits":0,"freeCredits":0},
     "windowLimits":{"limited":true,"exceeded":null,
       "fiveHour":{"used":3.5,"cap":14,"exceeded":false,"resetAt":1796058231413},
       "weekly":{"used":7,"cap":35,"exceeded":false,"resetAt":1796610933662}},
     "sandboxAccess":true}
    """

    private static let subscriptionsJSON = """
    {"success":true,"data":{"id":"sub_1","status":"active","planId":"individual-goat",
     "currentPeriodStart":"2026-11-30T01:19:16.000Z","currentPeriodEnd":"2026-12-30T01:19:16.000Z"}}
    """

    func testParsingMapsWindowsAndRemainingCredits() throws {
        let snapshot = try XCTUnwrap(CommandCodeUsageParsing.snapshot(
            fromCreditsData: Data(Self.creditsJSON.utf8)
        ))

        XCTAssertEqual(snapshot.providerID, .commandCode)
        XCTAssertEqual(snapshot.displayName, "Command Code")
        XCTAssertTrue(snapshot.isAvailable)
        XCTAssertEqual(snapshot.sessionWindow?.remainingPercent, 75)
        XCTAssertEqual(snapshot.sessionWindow?.label, "5h")
        XCTAssertEqual(snapshot.sessionWindow?.durationSeconds, 18000)
        XCTAssertEqual(snapshot.sessionWindow?.resetAt, Date(timeIntervalSince1970: 1_796_058_231.413))
        XCTAssertEqual(snapshot.weeklyWindow?.remainingPercent, 80)
        XCTAssertEqual(snapshot.weeklyWindow?.label, "7d")
        XCTAssertEqual(snapshot.creditValueText, "66.97 credits left")
        XCTAssertEqual(snapshot.statusNote, "command code usage api")
    }

    func testParsingClampsOverCapUsageToZeroRemaining() throws {
        let json = """
        {"credits":{"monthlyCredits":1},
         "windowLimits":{"fiveHour":{"used":20,"cap":14,"resetAt":0},
           "weekly":{"used":40,"cap":35,"resetAt":0}}}
        """
        let snapshot = try XCTUnwrap(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(json.utf8)))

        XCTAssertEqual(snapshot.sessionWindow?.remainingPercent, 0)
        XCTAssertEqual(snapshot.weeklyWindow?.remainingPercent, 0)
        XCTAssertNil(snapshot.sessionWindow?.resetAt)
    }

    func testParsingRejectsPayloadWithoutCreditsOrWindows() {
        for json in ["not json", "{}", #"{"credits":{},"windowLimits":{}}"#] {
            XCTAssertNil(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(json.utf8)))
        }
    }

    func testPlanTextComesFromSubscriptions() throws {
        let base = try XCTUnwrap(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(Self.creditsJSON.utf8)))
        let withPlan = CommandCodeUsageParsing.withPlanText(
            base,
            subscriptionsData: Data(Self.subscriptionsJSON.utf8)
        )

        XCTAssertEqual(withPlan.planText, "GOAT")
        XCTAssertEqual(withPlan.sessionWindow, base.sessionWindow)
    }

    func testPlanTextIgnoredWhenSubscriptionsMalformed() throws {
        let base = try XCTUnwrap(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(Self.creditsJSON.utf8)))

        XCTAssertNil(CommandCodeUsageParsing.withPlanText(base, subscriptionsData: Data("{}".utf8)).planText)
    }

    func testPlanTextMapsLegacyPlanIds() throws {
        let base = try XCTUnwrap(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(Self.creditsJSON.utf8)))
        let json = """
        {"success":true,"data":{"id":"sub_1","status":"active","planId":"individual-go-v1"}}
        """
        let withPlan = CommandCodeUsageParsing.withPlanText(base, subscriptionsData: Data(json.utf8))

        XCTAssertEqual(withPlan.planText, "Go")
    }

    func testProviderReadsAuthFileAndBuildsSnapshot() async throws {
        let home = try makeAuthHome(testName: "CommandCodeAuth", key: "cc_secret")
        let recorder = PromptListCapture()
        let credits = Data(Self.creditsJSON.utf8)
        let subscriptions = Data(Self.subscriptionsJSON.utf8)
        MockURLProtocol.requestHandler = { request in
            recorder.append(request.url?.path ?? "")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer cc_secret")
            let isSubscriptions = request.url?.path == "/alpha/billing/subscriptions"
            return try (makeMockHTTPResponse(for: request), isSubscriptions ? subscriptions : credits)
        }

        let snapshot = await makeProvider(home: home).fetchSnapshot()

        XCTAssertEqual(recorder.values, ["/alpha/billing/credits", "/alpha/billing/subscriptions"])
        XCTAssertTrue(snapshot.isAvailable)
        XCTAssertEqual(snapshot.sessionWindow?.remainingPercent, 75)
        XCTAssertEqual(snapshot.planText, "GOAT")
    }

    func testProviderPrefersEnvironmentKeyOverAuthFile() async throws {
        let recorder = PromptCapture()
        let credits = Data(Self.creditsJSON.utf8)
        MockURLProtocol.requestHandler = { request in
            recorder.set(request.value(forHTTPHeaderField: "Authorization") ?? "")
            return try (makeMockHTTPResponse(for: request), credits)
        }

        let provider = try CommandCodeUsageProvider(
            urlSession: makeMockedURLSession(),
            environment: ["COMMAND_CODE_API_KEY": "env_secret"],
            homeDirectory: makeTemporaryTestDirectory(testName: "CommandCodeEnvKey")
        )
        _ = await provider.fetchSnapshot()

        XCTAssertEqual(recorder.value, "Bearer env_secret")
    }

    func testProviderReportsMissingLoginWithoutKey() async throws {
        let snapshot = try await makeProvider(home: makeTemporaryTestDirectory(testName: "CommandCodeNoKey")).fetchSnapshot()

        XCTAssertFalse(snapshot.isAvailable)
        XCTAssertEqual(snapshot.statusNote, "run cmd login")
    }

    func testProviderSurfacesRejectedKeyAsMissingLogin() async throws {
        let home = try makeAuthHome(testName: "CommandCodeRejected", key: "expired")
        let snapshot = await runProvider(home: home, statusCode: 401)

        XCTAssertFalse(snapshot.isAvailable)
        XCTAssertEqual(snapshot.statusNote, "run cmd login")
    }

    func testProviderDegradesOnServerError() async throws {
        let home = try makeAuthHome(testName: "CommandCodeServerError", key: "cc_secret")
        let snapshot = await runProvider(home: home, statusCode: 503)

        XCTAssertFalse(snapshot.isAvailable)
        XCTAssertEqual(snapshot.statusNote, "command code usage unavailable")
    }

    private func runProvider(home: URL, statusCode: Int) async -> UsageQuotaSnapshot {
        MockURLProtocol.requestHandler = { request in
            let response = try XCTUnwrap(HTTPURLResponse(
                url: XCTUnwrap(request.url),
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: nil
            ))
            return (response, Data())
        }
        return await makeProvider(home: home).fetchSnapshot()
    }

    private func makeProvider(home: URL) -> CommandCodeUsageProvider {
        CommandCodeUsageProvider(
            urlSession: makeMockedURLSession(),
            environment: [:],
            homeDirectory: home
        )
    }

    private func makeAuthHome(testName: String, key: String) throws -> URL {
        let home = try makeTemporaryTestDirectory(testName: testName)
        let directory = home.appendingPathComponent(".commandcode")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"apiKey":"\#(key)"}"#.utf8).write(to: directory.appendingPathComponent("auth.json"))
        return home
    }
}

@MainActor
final class CommandCodeStoreTests: XCTestCase {
    func testStoreTogglesCommandCodeProvider() throws {
        let suiteName = "CommandCodeStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let store = UsageQuotaStore(defaults: defaults, providers: [])
        XCTAssertTrue(store.isProviderEnabled(.commandCode))
        store.setProviderEnabled(false, for: .commandCode)
        XCTAssertFalse(store.isProviderEnabled(.commandCode))
        XCTAssertTrue(store.isProviderEnabled(.opencodeGo))
    }
}
