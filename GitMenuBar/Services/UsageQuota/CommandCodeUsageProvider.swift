import Foundation

struct CommandCodeUsageProvider: UsageQuotaProviding {
    let id: UsageProviderID = .commandCode

    private static let apiBaseURL = URL(string: "https://api.commandcode.ai") ?? URL(filePath: "/")

    private let urlSession: URLSession
    private let environment: [String: String]
    private let homeDirectory: URL

    init(
        urlSession: URLSession = .shared,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.urlSession = urlSession
        self.environment = environment
        self.homeDirectory = homeDirectory
    }

    func fetchSnapshot() async -> UsageQuotaSnapshot {
        guard let apiKey = resolveAPIKey() else {
            return .unavailable(providerID: .commandCode, statusNote: "run cmd login")
        }

        do {
            let credits = try await fetch(path: "/alpha/billing/credits", apiKey: apiKey)
            guard var snapshot = CommandCodeUsageParsing.snapshot(fromCreditsData: credits) else {
                return .unavailable(providerID: .commandCode, statusNote: "command code usage unavailable")
            }
            if let subscriptions = try? await fetch(path: "/alpha/billing/subscriptions", apiKey: apiKey) {
                snapshot = CommandCodeUsageParsing.withPlanText(snapshot, subscriptionsData: subscriptions)
            }
            return snapshot
        } catch CommandCodeAPIError.invalidCredentials {
            return .unavailable(providerID: .commandCode, statusNote: "run cmd login")
        } catch {
            return .unavailable(providerID: .commandCode, statusNote: "command code usage unavailable")
        }
    }

    private func resolveAPIKey() -> String? {
        let fromEnvironment = cleanedKey(environment["COMMAND_CODE_API_KEY"])
        if let fromEnvironment {
            return fromEnvironment
        }
        for path in authPaths() {
            guard let data = try? Data(contentsOf: path),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let key = cleanedKey(root["apiKey"] as? String)
            else {
                continue
            }
            return key
        }
        return nil
    }

    private func authPaths() -> [URL] {
        var paths: [URL] = []
        if let commandCodeHome = environment["COMMAND_CODE_HOME"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !commandCodeHome.isEmpty
        {
            paths.append(URL(fileURLWithPath: commandCodeHome).appendingPathComponent("auth.json"))
        }
        paths.append(homeDirectory.appendingPathComponent(".commandcode/auth.json"))
        return paths
    }

    private func cleanedKey(_ raw: String?) -> String? {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return nil
        }
        return key
    }

    private func fetch(path: String, apiKey: String) async throws -> Data {
        var request = URLRequest(
            url: Self.apiBaseURL.appendingPathComponent(path),
            timeoutInterval: 10
        )
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("GitMenuBar", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CommandCodeAPIError.unavailable
        }
        switch http.statusCode {
        case 200 ... 299:
            return data
        case 401, 403:
            throw CommandCodeAPIError.invalidCredentials
        default:
            throw CommandCodeAPIError.unavailable
        }
    }
}

private enum CommandCodeAPIError: Error {
    case invalidCredentials
    case unavailable
}
