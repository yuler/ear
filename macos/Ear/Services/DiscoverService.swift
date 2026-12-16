import Foundation
import Observation

/// Fetches and caches the curated Discover catalog via `ear discover --json`.
@MainActor
@Observable
public final class DiscoverService {
    private let cliRunner: EarCLIRunner

    public private(set) var items: [DiscoverItem] = []
    public private(set) var updatedAt: String = ""
    public private(set) var fromCache: Bool = false
    public private(set) var isLoading: Bool = false
    public private(set) var errorMessage: String?

    public init(cliRunner: EarCLIRunner = EarCLIRunner()) {
        self.cliRunner = cliRunner
    }

    public func loadIfNeeded() async {
        guard items.isEmpty && !isLoading else { return }
        await load(refresh: false)
    }

    public func load(refresh: Bool = false) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        var args = ["discover", "--json"]
        if refresh {
            args.insert("--refresh", at: 1)
        }

        do {
            let output = try await cliRunner.run(arguments: args)
            if output.exitCode != 0 {
                throw EarCLIError.nonZeroExit(code: output.exitCode, stderr: output.stderr)
            }
            let response = try DiscoverCatalog.parse(output: output.stdout)
            self.items = response.items
            self.updatedAt = response.updatedAt
            self.fromCache = response.fromCache
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }
}
