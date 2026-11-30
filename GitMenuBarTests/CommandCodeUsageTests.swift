@testable import GitMenuBar
import XCTest

final class CommandCodeUsageTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private var creditsJSON: String {
        """
        {"credits":{"belowThreshold":false,"creditThreshold":0,"monthlyCredits":66.97,"purchasedCredits":0,"freeCredits":0},
         "windowLimits":{"limited":true,"exceeded":null,
           "fiveHour":{"used":3.5,"cap":14,"exceeded":false,"resetAt":1796058231413},
           "weekly":{"used":7,"cap":35,"exceeded":false,"resetAt":1796610933662}},
         "sandboxAccess":true}
        """
    }

    private let subscriptionsJSON = """
    {"success":true,"data":{"id":"sub_1","status":"active","planId":"individual-goat",
     "currentPeriodStart":"2026-11-30T01:19:16.000Z","currentPeriodEnd":"2026-12-30T01:19:16.000Z"}}
    """

    func testParsingMapsWindowsAndRemainingCredits() throws {
        let snapshot = try XCTUnwrap(CommandCodeUsageParsing.snapshot(
            fromCreditsData: Data(creditsJSON.utf8)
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
        XCTAssertEqual(snapshot.creditValueText, "$66.97 left")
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
        XCTAssertNil(CommandCodeUsageParsing.snapshot(fromCreditsData: Data("not json".utf8)))
        XCTAssertNil(CommandCodeUsageParsing.snapshot(fromCreditsData: Data("{}".utf8)))
        XCTAssertNil(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(#"{"credits":{},"windowLimits":{}}"#.utf8)))
    }

    func testPlanTextComesFromSubscriptions() throws {
        let base = try XCTUnwrap(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(creditsJSON.utf8)))
        let withPlan = CommandCodeUsageParsing.withPlanText(base, subscriptionsData: Data(subscriptionsJSON.utf8))

        XCTAssertEqual(withPlan.planText, "Individual-goat")
        XCTAssertEqual(withPlan.sessionWindow, base.sessionWindow)
    }

    func testPlanTextIgnoredWhenSubscriptionsMalformed() throws {
        let base = try XCTUnwrap(CommandCodeUsageParsing.snapshot(fromCreditsData: Data(creditsJSON.utf8)))

        XCTAssertNil(CommandCodeUsageParsing.withPlanText(base, subscriptionsData: Data("{}".utf8)).planText)
    }

    func testProviderReadsAuthFileAndBuildsSnapshot() async throws {
        let home = try makeTemporaryTestDirectory(testName: "CommandCodeAuth")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".commandcode"),
            withIntermediateDirectories: true
        )
        try Data(#"{"apiKey":"cc_secret"}"#.utf8).write(
            to: home.appendingPathComponent(".commandcode/auth.json")
        )

        let recorder = PromptListCapture()
        let credits = Data(creditsJSON.utf8)
        let subscriptions = Data(subscriptionsJSON.utf8)
        MockURLProtocol.requestHandler = { request in
            recorder.append(request.url?.path ?? "")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer cc_secret")
            let body = (request.url?.path == "/alpha/billing/subscriptions") ? subscriptions : credits
            return try (makeMockHTTPResponse(for: request), body)
        }

        let provider = CommandCodeUsageProvider(
            urlSession: makeMockedURLSession(),
            environment: [:],
            homeDirectory: home
        )
        let snapshot = await provider.fetchSnapshot()

        XCTAssertEqual(recorder.values, ["/alpha/billing/credits", "/alpha/billing/subscriptions"])
        XCTAssertTrue(snapshot.isAvailable)
        XCTAssertEqual(snapshot.sessionWindow?.remainingPercent, 75)
        XCTAssertEqual(snapshot.planText, "Individual-goat")
    }

    func testProviderPrefersEnvironmentKeyOverAuthFile() async {
        let recorder = PromptCapture()
        let credits = Data(creditsJSON.utf8)
        MockURLProtocol.requestHandler = { request in
            recorder.set(request.value(forHTTPHeaderField: "Authorization") ?? "")
            return try (makeMockHTTPResponse(for: request), credits)
        }

        let provider = CommandCodeUsageProvider(
            urlSession: makeMockedURLSession(),
            environment: ["COMMAND_CODE_API_KEY": "env_secret"],
            homeDirectory: FileManager.default.temporaryDirectory
        )
        _ = await provider.fetchSnapshot()

        XCTAssertEqual(recorder.value, "Bearer env_secret")
    }

    func testProviderReportsMissingLoginWithoutKey() async {
        let provider = CommandCodeUsageProvider(
            urlSession: makeMockedURLSession(),
            environment: [:],
            homeDirectory: FileManager.default.temporaryDirectory
        )
        let snapshot = await provider.fetchSnapshot()

        XCTAssertFalse(snapshot.isAvailable)
        XCTAssertEqual(snapshot.statusNote, "run cmd login")
    }

    func testProviderSurfacesRejectedKeyAsMissingLogin() async throws {
        let home = try makeTemporaryTestDirectory(testName: "CommandCodeRejected")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".commandcode"),
            withIntermediateDirectories: true
        )
        try Data(#"{"apiKey":"expired"}"#.utf8).write(
            to: home.appendingPathComponent(".commandcode/auth.json")
        )

        MockURLProtocol.requestHandler = { request in
            let response = try XCTUnwrap(HTTPURLResponse(
                url: XCTUnwrap(request.url),
                statusCode: 401,
                httpVersion: nil,
                headerFields: nil
            ))
            return (response, Data())
        }

        let provider = CommandCodeUsageProvider(
            urlSession: makeMockedURLSession(),
            environment: [:],
            homeDirectory: home
        )
        let snapshot = await provider.fetchSnapshot()

        XCTAssertFalse(snapshot.isAvailable)
        XCTAssertEqual(snapshot.statusNote, "run cmd login")
    }

    func testProviderDegradesOnServerError() async throws {
        let home = try makeTemporaryTestDirectory(testName: "CommandCodeServerError")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".commandcode"),
            withIntermediateDirectories: true
        )
        try Data(#"{"apiKey":"cc_secret"}"#.utf8).write(
            to: home.appendingPathComponent(".commandcode/auth.json")
        )

        MockURLProtocol.requestHandler = { request in
            let response = try XCTUnwrap(HTTPURLResponse(
                url: XCTUnwrap(request.url),
                statusCode: 503,
                httpVersion: nil,
                headerFields: nil
            ))
            return (response, Data())
        }

        let provider = CommandCodeUsageProvider(
            urlSession: makeMockedURLSession(),
            environment: [:],
            homeDirectory: home
        )
        let snapshot = await provider.fetchSnapshot()

        XCTAssertFalse(snapshot.isAvailable)
        XCTAssertEqual(snapshot.statusNote, "command code usage unavailable")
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
