import Foundation

// MARK: - Package Source

enum PackageSource: String, Codable, Sendable {
    case formula
    case cask
    case mas
}

struct PackageReference: Identifiable, Hashable, Codable, Sendable {
    let name: String
    let source: PackageSource

    var id: String { "\(source.rawValue)-\(name)" }
}

struct BrewPackage: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let qualifiedName: String?
    let version: String
    let description: String
    let homepage: String
    let repositoryURL: String?
    let isInstalled: Bool
    let isOutdated: Bool
    let installedVersion: String?
    let latestVersion: String?
    let appVersion: String?
    let source: PackageSource
    let pinned: Bool
    let installedOnRequest: Bool
    let dependencyReferences: [PackageReference]

    var dependencies: [String] { dependencyReferences.map(\.name) }
    var brewName: String { qualifiedName ?? name }
    var infoCacheKey: String { "\(source.rawValue)-\(brewName)" }

    var isFormula: Bool { source == .formula }
    var isCask: Bool { source == .cask }
    var isMas: Bool { source == .mas }
    /// Homebrew refuses to upgrade a pinned package by name.
    var isUpgradeable: Bool { isOutdated && !pinned }

    var versionIdentity: [String] { [version, appVersion ?? ""] }

    var displayVersion: String {
        if isOutdated, let latest = latestVersion {
            return "\(version) → \(latest)"
        }
        return version
    }

    init(
        id: String,
        name: String,
        version: String,
        description: String,
        homepage: String,
        isInstalled: Bool,
        isOutdated: Bool,
        installedVersion: String?,
        latestVersion: String?,
        source: PackageSource,
        pinned: Bool,
        installedOnRequest: Bool,
        dependencies: [String],
        dependencyReferences: [PackageReference]? = nil,
        repositoryURL: String? = nil,
        appVersion: String? = nil,
        qualifiedName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.qualifiedName = qualifiedName
        self.version = version
        self.description = description
        self.homepage = homepage
        self.repositoryURL = repositoryURL
        self.isInstalled = isInstalled
        self.isOutdated = isOutdated
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.appVersion = appVersion
        self.source = source
        self.pinned = pinned
        self.installedOnRequest = installedOnRequest
        self.dependencyReferences = dependencyReferences
            ?? dependencies.map { PackageReference(name: $0, source: .formula) }
    }

}

// MARK: - Dependency Tree

/// A node in a recursive dependency tree.
/// `id` is a path-based string so the same package can appear in multiple branches
/// (diamond dependencies) without collisions.
struct DependencyTreeNode: Identifiable, Hashable {
    let id: String
    let name: String
    let packageID: String?
    let isInstalled: Bool
    let installedOnRequest: Bool
    /// True if walking further would re-enter an ancestor in the same chain.
    let isCycle: Bool
    /// `nil` marks a leaf with no further children to disclose.
    let children: [Self]?
}

struct BrewTap: Identifiable, Hashable, Codable {
    let name: String
    let remote: String
    let isOfficial: Bool
    let formulaNames: [String]
    let caskTokens: [String]
    /// `nil` when Homebrew didn't report it.
    var isTrusted: Bool?
    var hasTrustedItems: Bool?

    var id: String { name }

    /// Installing `user/repository/package` trusts only that package, so the tap itself stays untrusted.
    /// `brew doctor` makes the same distinction before warning about a tap.
    var isWhollyUntrusted: Bool { isTrusted == false && hasTrustedItems == false }
    var trustCommand: String { "brew trust \(name)" }

    func installedFormulae(in packages: [BrewPackage]) -> [BrewPackage] {
        let names = Set(formulaNames)
        return packages.filter { names.contains($0.brewName) }
    }

    func installedCasks(in packages: [BrewPackage]) -> [BrewPackage] {
        let tokens = Set(caskTokens)
        return packages.filter { tokens.contains($0.brewName) }
    }
}

// MARK: - Tap Health Status

struct TapHealthStatus: Codable, Equatable {
    enum Status: String, Codable {
        case healthy
        case archived
        case moved
        case unavailable
        case unknown
    }

    let status: Status
    let movedTo: String?
    let lastChecked: Date

    static let cacheTTL: TimeInterval = 24 * 60 * 60 // 1 day
    static let unknownCacheTTL: TimeInterval = 30 * 60

    var isStale: Bool {
        let ttl = status == .unknown ? Self.unknownCacheTTL : Self.cacheTTL
        return Date().timeIntervalSince(lastChecked) > ttl
    }

    static func parseGitHubRepo(from remote: String) -> (owner: String, repo: String)? {
        guard let url = ExternalURLPolicy.url(from: remote),
              url.host == "github.com" || url.host == "www.github.com" else {
            return nil
        }
        let pathComponents = url.pathComponents.filter { $0 != "/" }
        guard pathComponents.count >= 2 else { return nil }
        let repo = pathComponents[1].hasSuffix(".git")
            ? String(pathComponents[1].dropLast(4))
            : pathComponents[1]
        return (owner: pathComponents[0], repo: repo)
    }

    static func tapName(from githubUrl: String) -> String? {
        guard let (owner, repo) = parseGitHubRepo(from: githubUrl) else { return nil }
        let tapRepo = repo.hasPrefix("homebrew-") ? String(repo.dropFirst("homebrew-".count)) : repo
        guard !tapRepo.isEmpty else { return nil }
        return "\(owner)/\(tapRepo)"
    }
}

// MARK: - Package Group

struct PackageGroup: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var systemImage: String
    var packageIDs: [String]

    init(id: UUID = UUID(), name: String, systemImage: String = "folder.fill", packageIDs: [String] = []) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.packageIDs = packageIDs
    }

}

// MARK: - Action History Entry

struct ActionHistoryEntry: Identifiable, Codable, Hashable {
    let id: UUID
    let command: String
    let arguments: [String]
    let packageName: String?
    let packageSource: PackageSource?
    let status: Status
    let output: String
    let timestamp: Date

    enum Status: String, Codable {
        case success
        case failure
    }

    var displayCommand: String {
        "brew " + arguments.joined(separator: " ")
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Appcast Release

struct AppcastRelease: Identifiable, Sendable {
    let title: String
    let pubDate: String?
    let version: String?
    let descriptionHTML: String?

    var id: String { version ?? title }

    private static let pubDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    var publishedDate: Date? {
        guard let pubDate else { return nil }
        return Self.pubDateFormatter.date(from: pubDate)
    }
}

// MARK: - Brew Service Item

struct BrewServiceItem: Identifiable, Hashable, Codable {
    let name: String
    let serviceName: String?
    let running: Bool
    let loaded: Bool
    let pid: Int?
    let exitCode: Int?
    let user: String?
    let status: String?
    let file: String?
    let logPath: String?
    let errorLogPath: String?

    var id: String { name }

    var statusLabel: String {
        if running || status == "started" { return "Running" }
        if status == "scheduled" { return "Scheduled" }
        if status == "error" { return "Error" }
        if status == "stopped" || status == "none" { return "Stopped" }
        if let status, !status.isEmpty { return status.capitalized }
        if loaded { return "Loaded" }
        return "Stopped"
    }

    var isHealthy: Bool {
        running || status == "started" || (!loaded && status != "error")
    }

    enum CodingKeys: String, CodingKey {
        case name
        case serviceName = "service_name"
        case running, loaded, pid
        case exitCode = "exit_code"
        case user, status, file
        case logPath = "log_path"
        case errorLogPath = "error_log_path"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        serviceName = try container.decodeIfPresent(String.self, forKey: .serviceName)
        running = try container.decodeIfPresent(Bool.self, forKey: .running) ?? false
        loaded = try container.decodeIfPresent(Bool.self, forKey: .loaded) ?? false
        pid = try container.decodeIfPresent(Int.self, forKey: .pid)
        exitCode = try container.decodeIfPresent(Int.self, forKey: .exitCode)
        user = try container.decodeIfPresent(String.self, forKey: .user)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        file = try container.decodeIfPresent(String.self, forKey: .file)
        logPath = try container.decodeIfPresent(String.self, forKey: .logPath)
        errorLogPath = try container.decodeIfPresent(String.self, forKey: .errorLogPath)
    }

    init(
        name: String, serviceName: String?, running: Bool, loaded: Bool,
        pid: Int?, exitCode: Int?, user: String?, status: String?,
        file: String?, logPath: String?, errorLogPath: String?
    ) {
        self.name = name
        self.serviceName = serviceName
        self.running = running
        self.loaded = loaded
        self.pid = pid
        self.exitCode = exitCode
        self.user = user
        self.status = status
        self.file = file
        self.logPath = logPath
        self.errorLogPath = errorLogPath
    }
}

// MARK: - Brew Config

struct BrewConfig {
    let version: String?
    let homebrewLastCommit: String?
    let coreTapLastCommit: String?
    let coreCaskTapLastCommit: String?

    static func parse(from output: String) -> Self {
        var values: [String: String] = [:]
        for line in output.components(separatedBy: "\n") {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = line[line.startIndex..<colonIndex].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            values[key] = value
        }
        return Self(
            version: values["HOMEBREW_VERSION"],
            homebrewLastCommit: values["Last commit"],
            coreTapLastCommit: values["Core tap last commit"],
            coreCaskTapLastCommit: values["Core cask tap last commit"]
        )
    }
}

// MARK: - Brew Update Result
struct BrewUpdateItem: Identifiable, Hashable, Codable, Sendable {
    let name: String
    let description: String?
    let source: PackageSource

    var id: String { reference.id }
    var reference: PackageReference { PackageReference(name: name, source: source) }
    /// Builds a minimal BrewPackage for newly discovered update items.
    func asPlaceholderPackage() -> BrewPackage {
        BrewPackage(
            id: id,
            name: name,
            version: "",
            description: description ?? "",
            homepage: "",
            isInstalled: false,
            isOutdated: false,
            installedVersion: nil,
            latestVersion: nil,
            source: source,
            pinned: false,
            installedOnRequest: false,
            dependencies: []
        )
    }
}

struct BrewUpdateResult: Codable, Sendable {
    let newFormulae: [BrewUpdateItem]
    let newCasks: [BrewUpdateItem]
    let timestamp: Date

    var isEmpty: Bool { newFormulae.isEmpty && newCasks.isEmpty }
    var totalCount: Int { newFormulae.count + newCasks.count }
    var discoverPackages: [BrewPackage] {
        (newFormulae + newCasks).map { $0.asPlaceholderPackage() }
    }
}

enum BrewUpdateParser {
    private static let formulaeHeader = "new formulae"
    private static let casksHeader = "new casks"

    static func parse(_ output: String, at timestamp: Date = Date()) -> BrewUpdateResult {
        var newFormulae: [BrewUpdateItem] = []
        var newCasks: [BrewUpdateItem] = []
        var currentSection: PackageSource?

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.hasPrefix("==>") {
                let header = line.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
                switch header {
                case Self.formulaeHeader: currentSection = .formula
                case Self.casksHeader: currentSection = .cask
                default: currentSection = nil
                }
                continue
            }
            guard let section = currentSection else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let item = parseItem(trimmed, source: section)
            switch section {
            case .formula: newFormulae.append(item)
            case .cask: newCasks.append(item)
            case .mas: break
            }
        }
        return BrewUpdateResult(
            newFormulae: newFormulae,
            newCasks: newCasks,
            timestamp: timestamp
        )
    }

    private static func parseItem(_ line: String, source: PackageSource) -> BrewUpdateItem {
        guard let colonIndex = line.firstIndex(of: ":") else {
            return BrewUpdateItem(name: line, description: nil, source: source)
        }
        let name = line[..<colonIndex].trimmingCharacters(in: .whitespaces)
        let desc = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
        return BrewUpdateItem(name: name, description: desc.isEmpty ? nil : desc, source: source)
    }
}
