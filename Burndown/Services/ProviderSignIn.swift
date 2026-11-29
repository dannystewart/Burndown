import Foundation

/// Runs the owning CLI's browser sign-in without a terminal or access to its output.
nonisolated enum ProviderSignIn: String {
    case claude
    case codex

    private static let arguments = ["auth", "login"]

    var recoverySuggestion: String {
        "Run `\(self.rawValue) \(Self.arguments.joined(separator: " "))`"
    }

    func makeProcess() -> Process? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var environment = ProcessInfo.processInfo.environment
        // Finder and launchd don't load shell startup files. Include the usual macOS CLI locations
        // both for finding the executable and for npm shims that use /usr/bin/env to find Node.
        let inheritedPaths = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let searchPaths = inheritedPaths.filter { $0.hasPrefix("/") } + [
            home.appending(path: ".local/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
        ]
        let executable = searchPaths.lazy
            .map { URL(filePath: $0, directoryHint: .isDirectory).appending(path: self.rawValue) }
            .first {
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: $0.path, isDirectory: &isDirectory)
                    && !isDirectory.boolValue && FileManager.default.isExecutableFile(atPath: $0.path)
            }
        guard let executable else { return nil }

        environment["PATH"] = searchPaths.joined(separator: ":")
        let process = Process()
        process.executableURL = executable
        process.arguments = Self.arguments
        process.currentDirectoryURL = home
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        // The CLI opens the browser itself. Its output can include the OAuth URL, so discard it.
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }
}
