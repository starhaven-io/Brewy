@testable import Brewy
import Foundation
import Testing

// MARK: - Mock Command Runner

final class MockCommandRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var _results: [[String]: CommandResult] = [:]
    private var _gates: [[String]: CommandGate] = [:]
    private var _executedCommands: [[String]] = []
    private var _executedExecutables: [(path: String, arguments: [String])] = []
    private var _recordedTimeouts: [[String]: Duration] = [:]
    private var _standardInputs: [(arguments: [String], data: Data)] = []
    private var _commandHandler: (@Sendable ([String]) -> CommandResult?)?

    var executedCommands: [[String]] {
        lock.withLock { _executedCommands }
    }

    /// Records the executable/brew path alongside arguments so tests can assert *which* binary ran
    /// (`brew` vs `mas`) — `executedCommands` keys on arguments alone.
    var executedExecutables: [(path: String, arguments: [String])] {
        lock.withLock { _executedExecutables }
    }

    var standardInputs: [(arguments: [String], data: Data)] {
        lock.withLock { _standardInputs }
    }

    func setResult(for arguments: [String], output: String, success: Bool = true) {
        lock.withLock {
            _results[arguments] = CommandResult(output: output, success: success)
        }
    }

    func setResult(for arguments: [String], result: CommandResult) {
        lock.withLock {
            _results[arguments] = result
        }
    }

    func setGate(_ gate: CommandGate, for arguments: [String]) {
        lock.withLock {
            _gates[arguments] = gate
        }
    }

    func setCommandHandler(_ handler: @escaping @Sendable ([String]) -> CommandResult?) {
        lock.withLock {
            _commandHandler = handler
        }
    }

    /// The timeout the service passed for these arguments (last invocation wins).
    func recordedTimeout(for arguments: [String]) -> Duration? {
        lock.withLock { _recordedTimeouts[arguments] }
    }

    func run(_ arguments: [String], brewPath: String, timeout: Duration) async -> CommandResult {
        let (gate, result, handler) = lock.withLock {
            _executedCommands.append(arguments)
            _executedExecutables.append((path: brewPath, arguments: arguments))
            _recordedTimeouts[arguments] = timeout
            return (_gates[arguments], _results[arguments], _commandHandler)
        }
        await gate?.pass()
        return result ?? handler?(arguments) ?? CommandResult(output: "", success: false)
    }

    func run(
        _ arguments: [String],
        brewPath: String,
        standardInput: Data,
        timeout: Duration
    ) async -> CommandResult {
        let (gate, result, handler) = lock.withLock {
            _executedCommands.append(arguments)
            _executedExecutables.append((path: brewPath, arguments: arguments))
            _recordedTimeouts[arguments] = timeout
            _standardInputs.append((arguments: arguments, data: standardInput))
            return (_gates[arguments], _results[arguments], _commandHandler)
        }
        await gate?.pass()
        return result ?? handler?(arguments) ?? CommandResult(output: "", success: false)
    }

    func runExecutable(_ executablePath: String, arguments: [String], timeout: Duration) async -> CommandResult {
        let (gate, result, handler) = lock.withLock {
            _executedCommands.append(arguments)
            _executedExecutables.append((path: executablePath, arguments: arguments))
            _recordedTimeouts[arguments] = timeout
            return (_gates[arguments], _results[arguments], _commandHandler)
        }
        await gate?.pass()
        return result ?? handler?(arguments) ?? CommandResult(output: "", success: false)
    }
}

/// Holds a mock command in flight until the test opens the gate, so tests do not race a timed delay.
actor CommandGate {
    private var hasCommand = false
    private var isOpen = false
    private var commandWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var openWaiters: [CheckedContinuation<Void, Never>] = []

    func waitForCommand() async throws {
        if !hasCommand {
            let id = UUID()
            let timeout = Task {
                try? await Task.sleep(for: .seconds(60))
                resumeCommandWaiter(id)
            }
            await withCheckedContinuation { commandWaiters[id] = $0 }
            timeout.cancel()
        }
        // A test that fails here cannot open the gate, so a late command would never finish.
        if !hasCommand { open() }
        try #require(hasCommand)
    }

    func open() {
        isOpen = true
        for waiter in openWaiters { waiter.resume() }
        openWaiters.removeAll()
    }

    fileprivate func pass() async {
        hasCommand = true
        for waiter in commandWaiters.values { waiter.resume() }
        commandWaiters.removeAll()
        guard !isOpen else { return }
        await withCheckedContinuation { openWaiters.append($0) }
    }

    private func resumeCommandWaiter(_ id: UUID) {
        commandWaiters.removeValue(forKey: id)?.resume()
    }
}

// MARK: - Test Data

enum TestJSON {
    /// Combined `brew info --installed --json=v2` envelope: formulae and casks arrive in one call.
    static let installedPackages = """
    {"formulae":[{"name":"wget","desc":"Internet file retriever",\
    "homepage":"https://www.gnu.org/software/wget/",\
    "versions":{"stable":"1.24.5"},"pinned":false,\
    "installed":[{"version":"1.24.5","installed_on_request":true}],\
    "dependencies":["openssl@3","libidn2"]}],\
    "casks":[{"token":"firefox","version":"122.0",\
    "desc":"Web browser","homepage":"https://www.mozilla.org/firefox/",\
    "artifacts":[{"app":["Firefox.app"],"target":"/Applications/Firefox.app"}]}]}
    """

    static let outdated = """
    {"formulae":[{"name":"wget","installed_versions":["1.24.5"],\
    "current_version":"1.25.0","pinned":false}],"casks":[]}
    """

    static let taps = """
    [{"name":"homebrew/core","remote":"https://github.com/Homebrew/homebrew-core.git",\
    "official":true,"formula_names":["wget"],"cask_tokens":[]}]
    """

    static let emptyFormulae = """
    {"formulae":[],"casks":[]}
    """

    static let emptyOutdated = """
    {"formulae":[],"casks":[]}
    """

    static let emptyTaps = "[]"

    static let formulaDetail = """
    {"formulae":[{"name":"wget","desc":"Internet file retriever",\
    "homepage":"https://www.gnu.org/software/wget/",\
    "versions":{"stable":"1.25.0"},"pinned":false,\
    "installed":[{"version":"1.24.5","installed_on_request":true}],\
    "dependencies":["openssl@3","libidn2","gettext"]}],"casks":[]}
    """

    static let caskDetail = """
    {"formulae":[],"casks":[{"token":"firefox","version":"123.0",\
    "desc":"Fast web browser","homepage":"https://www.mozilla.org/firefox/",\
    "url":"https://github.com/mozilla/gecko-dev/releases/download/v123.0/firefox.dmg"}]}
    """
}

// MARK: - Test Helpers

@MainActor
func makeService(mock: MockCommandRunner) -> (BrewService, MockCommandRunner) {
    let service = BrewService(commandRunner: mock)
    return (service, mock)
}

/// Removing a suite's persistent domain leaves an empty property list in ~/Library/Preferences.
/// A suite named by path is stored at that path instead, so it goes away with the directory.
func withTemporaryDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("brewy-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let suiteName = directory.appendingPathComponent("defaults").path
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    try body(defaults)
}

func setupRefreshMock(_ mock: MockCommandRunner) {
    mock.setResult(for: ["info", "--installed", "--json=v2"], output: TestJSON.installedPackages)
    mock.setResult(for: ["outdated", "--json=v2"], output: TestJSON.outdated)
    mock.setResult(for: ["tap-info", "--json=v1", "--installed"], output: TestJSON.taps)
    mock.setResult(for: ["list", "--json"], output: "")
    mock.setResult(for: ["outdated"], output: "")
}

func makePackage(
    name: String,
    source: PackageSource = .formula,
    pinned: Bool = false,
    isOutdated: Bool = false,
    installedVersion: String? = nil,
    latestVersion: String? = nil,
    repositoryURL: String? = nil,
    dependencies: [String] = []
) -> BrewPackage {
    let prefix: String
    switch source {
    case .formula: prefix = "formula"
    case .cask: prefix = "cask"
    case .mas: prefix = "mas"
    }
    return BrewPackage(
        id: "\(prefix)-\(name)",
        name: name,
        version: installedVersion ?? "1.0",
        description: "",
        homepage: "",
        isInstalled: true,
        isOutdated: isOutdated,
        installedVersion: installedVersion ?? "1.0",
        latestVersion: latestVersion,
        source: source,
        pinned: pinned,
        installedOnRequest: true,
        dependencies: dependencies,
        repositoryURL: repositoryURL
    )
}

// MARK: - Streaming Test Support

/// Thread-safe chunk collector for streaming tests.
final class LockedChunks: @unchecked Sendable {
    private let lock = NSLock()
    private var chunks: [String] = []

    func append(_ chunk: String) {
        lock.withLock { chunks.append(chunk) }
    }

    func joined() -> String {
        lock.withLock { chunks.joined() }
    }
}
