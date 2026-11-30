import Foundation

enum CommandCodeUsageParsing {
    static func snapshot(fromCreditsData data: Data) -> UsageQuotaSnapshot? {
        guard let payload = CreditsPayload(data: data) else { return nil }
        guard payload.hasReading else { return nil }
        return UsageQuotaSnapshot(
            providerID: .commandCode,
            displayName: UsageProviderID.commandCode.displayName,
            sessionWindow: window(payload.fiveHour, label: "5h", durationSeconds: 5 * 3600),
            weeklyWindow: window(payload.weekly, label: "7d", durationSeconds: 7 * 86400),
            creditValueText: payload.monthlyCredits.map { String(format: "%.2f credits left", $0) },
            isAvailable: true,
            statusNote: "command code usage api"
        )
    }

    static func withPlanText(_ snapshot: UsageQuotaSnapshot, subscriptionsData data: Data) -> UsageQuotaSnapshot {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subscription = root["data"] as? [String: Any],
              let planId = subscription["planId"] as? String
        else {
            return snapshot
        }
        return snapshot.withPlanText(UsageQuotaPlanNaming.commandCode(planId))
    }

    private struct CreditsPayload {
        let fiveHour: [String: Any]?
        let weekly: [String: Any]?
        let monthlyCredits: Double?

        init?(data: Data) {
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            guard let credits = root["credits"] as? [String: Any] else { return nil }
            guard let limits = root["windowLimits"] as? [String: Any] else { return nil }
            fiveHour = limits["fiveHour"] as? [String: Any]
            weekly = limits["weekly"] as? [String: Any]
            monthlyCredits = doubleValue(credits["monthlyCredits"])
        }

        var hasReading: Bool {
            fiveHour != nil || weekly != nil || monthlyCredits != nil
        }
    }

    private static func window(
        _ raw: Any?,
        label: String,
        durationSeconds: Int
    ) -> UsageWindow? {
        guard let dict = raw as? [String: Any],
              let used = doubleValue(dict["used"]),
              let cap = doubleValue(dict["cap"]),
              cap > 0
        else {
            return nil
        }
        let usedPercent = min(100, used / cap * 100)
        return UsageWindow(
            remainingPercent: UsageQuotaFormatting.remainingPercent(fromUsed: usedPercent),
            resetAt: millisecondsDate(dict["resetAt"]),
            label: label,
            durationSeconds: durationSeconds
        )
    }

    private static func millisecondsDate(_ raw: Any?) -> Date? {
        guard let milliseconds = doubleValue(raw), milliseconds > 0 else { return nil }
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }

    private static func doubleValue(_ raw: Any?) -> Double? {
        guard let number = raw as? NSNumber else { return nil }
        return number.doubleValue.isFinite ? number.doubleValue : nil
    }
}
