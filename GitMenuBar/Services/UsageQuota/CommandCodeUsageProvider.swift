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
            return unavailable(CommandCodeStatusNote.needsLogin)
        }
        do {
            return try await readSnapshot(apiKey: apiKey)
        } catch CommandCodeAPIError.invalidCredentials {
            return unavailable(CommandCodeStatusNote.needsLogin)
        } catch {
            return unavailable(CommandCodeStatusNote.unavailable)
        }
    }

    private func readSnapshot(apiKey: String) async throws -> UsageQuotaSnapshot {
        let credits = try await fetch(path: CommandCodeRoute.credits, apiKey: apiKey)
        guard var snapshot = CommandCodeUsageParsing.snapshot(fromCreditsData: credits) else {
            return unavailable(CommandCodeStatusNote.unavailable)
        }
        if let subscriptions = try? await fetch(path: CommandCodeRoute.subscriptions, apiKey: apiKey) {
            snapshot = CommandCodeUsageParsing.withPlanText(snapshot, subscriptionsData: subscriptions)
        }
        return snapshot
    }

    private func unavailable(_ note: CommandCodeStatusNote) -> UsageQuotaSnapshot {
        .unavailable(providerID: .commandCode, statusNote: note.text)
    }

    private func resolveAPIKey() -> String? {
        cleanedKey(environment[CommandCodeEnvironment.apiKey])
            ?? authFileKey()
    }

    private func authFileKey() -> String? {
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
        if let commandCodeHome = cleanedKey(environment[CommandCodeEnvironment.home]) {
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

    private func fetch(path: CommandCodeRoute, apiKey: String) async throws -> Data {
        var request = URLRequest(
            url: Self.apiBaseURL.appendingPathComponent(path.path),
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

private enum CommandCodeRoute {
    case credits
    case subscriptions

    var path: String {
        switch self {
        case .credits:
            "/alpha/billing/credits"
        case .subscriptions:
            "/alpha/billing/subscriptions"
        }
    }
}

private enum CommandCodeEnvironment {
    static let apiKey = "COMMAND_CODE_API_KEY"
    static let home = "COMMAND_CODE_HOME"
}

private enum CommandCodeStatusNote {
    case needsLogin
    case unavailable

    var text: String {
        switch self {
        case .needsLogin:
            "run cmd login"
        case .unavailable:
            "command code usage unavailable"
        }
    }
}

private enum CommandCodeAPIError: Error {
    case invalidCredentials
    case unavailable
}
