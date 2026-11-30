import Foundation

enum CommandCodeUsageParsing {
    static func snapshot(fromCreditsData data: Data) -> UsageQuotaSnapshot? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let credits = root["credits"] as? [String: Any],
              let limits = root["windowLimits"] as? [String: Any]
        else {
            return nil
        }
        let monthlyCredits = doubleValue(credits["monthlyCredits"])
        let session = window(limits["fiveHour"], label: "5h", durationSeconds: 5 * 3600)
        let weekly = window(limits["weekly"], label: "7d", durationSeconds: 7 * 86400)
        guard session != nil || weekly != nil || monthlyCredits != nil else {
            return nil
        }
        return UsageQuotaSnapshot(
            providerID: .commandCode,
            displayName: UsageProviderID.commandCode.displayName,
            sessionWindow: session,
            weeklyWindow: weekly,
            creditValueText: monthlyCredits.map { String(format: "$%.2f left", $0) },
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
        return snapshot.withPlanText(UsageQuotaPlanNaming.display(planId))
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
        return UsageWindow(
            remainingPercent: UsageQuotaFormatting.remainingPercent(fromUsed: min(100, used / cap * 100)),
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
        switch raw {
        case let value as Double where value.isFinite:
            value
        case let value as NSNumber:
            value.doubleValue.isFinite ? value.doubleValue : nil
        default:
            nil
        }
    }
}
