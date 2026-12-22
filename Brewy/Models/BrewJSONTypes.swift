import Foundation

// MARK: - Brew JSON v2 Response Types

struct BrewInfoResponse: Decodable {
    let formulae: [FormulaJSON]?
    let casks: [CaskJSON]?
}

struct FormulaJSON: Decodable {
    let name: String
    let fullName: String?
    let desc: String?
    let homepage: String?
    let versions: FormulaVersions?
    let pinned: Bool?
    let installed: [FormulaInstalled]?
    let dependencies: [String]?

    enum CodingKeys: String, CodingKey {
        case name, desc, homepage, versions, pinned, installed, dependencies
        case fullName = "full_name"
    }

    struct FormulaVersions: Decodable {
        let stable: String?
    }

    struct FormulaInstalled: Decodable {
        let version: String?
        let installedOnRequest: Bool?

        enum CodingKeys: String, CodingKey {
            case version
            case installedOnRequest = "installed_on_request"
        }
    }

    func toPackage() -> BrewPackage {
        let newestInstalled = installed?.last
        let installedVersion = newestInstalled?.version
        let stable = versions?.stable ?? "unknown"
        return BrewPackage(
            id: "formula-\(name)",
            name: name,
            version: installedVersion ?? stable,
            description: desc ?? "",
            homepage: homepage ?? "",
            isInstalled: true,
            isOutdated: false,
            installedVersion: installedVersion,
            latestVersion: stable,
            source: .formula,
            pinned: pinned ?? false,
            installedOnRequest: newestInstalled?.installedOnRequest ?? false,
            dependencies: dependencies ?? [],
            qualifiedName: fullName
        )
    }
}

struct CaskJSON: Decodable {
    let token: String
    let fullToken: String?
    let version: String?
    let installed: String?
    let pinned: Bool?
    let autoUpdates: Bool?
    let bundleShortVersion: String?
    let desc: String?
    let homepage: String?
    let url: String?
    let dependencies: [String]
    let dependencyReferences: [PackageReference]
    let artifacts: [CaskArtifactJSON]

    enum CodingKeys: String, CodingKey {
        case token, version, installed, pinned, desc, homepage, url, artifacts
        case fullToken = "full_token"
        case autoUpdates = "auto_updates"
        case bundleShortVersion = "bundle_short_version"
        case dependsOn = "depends_on"
    }

    private struct DependsOn: Decodable {
        let formula: [String]?
        let cask: [String]?

        private enum CodingKeys: String, CodingKey { case formula, cask }

        init(from decoder: Decoder) throws {
            if let array = try? decoder.unkeyedContainer(), array.isAtEnd {
                formula = nil
                cask = nil
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            formula = try container.decodeIfPresent([String].self, forKey: .formula)
            cask = try container.decodeIfPresent([String].self, forKey: .cask)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        token = try container.decode(String.self, forKey: .token)
        fullToken = try container.decodeIfPresent(String.self, forKey: .fullToken)
        version = try container.decodeIfPresent(String.self, forKey: .version)
        installed = try container.decodeIfPresent(String.self, forKey: .installed)
        pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned)
        autoUpdates = try? container.decodeIfPresent(Bool.self, forKey: .autoUpdates)
        bundleShortVersion = try? container.decodeIfPresent(String.self, forKey: .bundleShortVersion)
        desc = try container.decodeIfPresent(String.self, forKey: .desc)
        homepage = try container.decodeIfPresent(String.self, forKey: .homepage)
        url = try? container.decodeIfPresent(String.self, forKey: .url)
        artifacts = (try? container.decodeIfPresent([CaskArtifactJSON].self, forKey: .artifacts)) ?? []
        // Homebrew also emits an empty array for no dependencies. Other malformed shapes
        // must fail the refresh so the previous dependency inventory remains available.
        let deps = try container.decodeIfPresent(DependsOn.self, forKey: .dependsOn)
        let formulaDependencies = deps?.formula ?? []
        let caskDependencies = deps?.cask ?? []
        dependencies = formulaDependencies + caskDependencies
        dependencyReferences = formulaDependencies.map { PackageReference(name: $0, source: .formula) }
            + caskDependencies.map { PackageReference(name: $0, source: .cask) }
    }

    var applicationBundleURLs: [URL] {
        artifacts.compactMap(\.applicationBundleURL)
    }

    var repositoryURL: String? {
        GitHubRepositoryURL.resolve(from: homepage, url)
    }

    private var appVersion: String? {
        guard autoUpdates == true, artifacts.filter(\.isApplication).count == 1,
              let appVersion = bundleShortVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
              !appVersion.isEmpty, appVersion != "0", appVersion != "0.0" else { return nil }
        return appVersion
    }

    func toPackage() -> BrewPackage {
        let latest = version ?? "unknown"
        let installedVersion = installed ?? latest
        return BrewPackage(
            id: "cask-\(token)",
            name: token,
            version: installedVersion,
            description: desc ?? "",
            homepage: homepage ?? "",
            isInstalled: true,
            isOutdated: false,
            installedVersion: installedVersion,
            latestVersion: latest,
            source: .cask,
            pinned: pinned ?? false,
            installedOnRequest: true,
            dependencies: dependencies,
            dependencyReferences: dependencyReferences,
            repositoryURL: repositoryURL,
            appVersion: appVersion,
            qualifiedName: fullToken
        )
    }
}

struct CaskArtifactJSON: Decodable {
    let isApplication: Bool
    let target: String?

    private enum CodingKeys: String, CodingKey {
        case app, target
    }

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            isApplication = false
            target = nil
            return
        }
        let containsApplication = container.contains(.app)
        let applicationIsNil = containsApplication ? (try? container.decodeNil(forKey: .app)) ?? true : true
        isApplication = containsApplication && !applicationIsNil
        target = try? container.decodeIfPresent(String.self, forKey: .target)
    }

    var applicationBundleURL: URL? {
        guard isApplication, let target else { return nil }
        let path = (target as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: path)
        guard url.pathExtension.caseInsensitiveCompare("app") == .orderedSame else { return nil }
        return url
    }
}

struct BrewOutdatedResponse: Decodable {
    let formulae: [OutdatedFormulaJSON]?
    let casks: [OutdatedCaskJSON]?
}

struct OutdatedFormulaJSON: Decodable {
    let name: String
    let installedVersions: [String]?
    let currentVersion: String?
    let pinned: Bool?

    enum CodingKeys: String, CodingKey {
        case name
        case installedVersions = "installed_versions"
        case currentVersion = "current_version"
        case pinned
    }

    func toPackage() -> BrewPackage? {
        guard let currentVersion else { return nil }
        let shortName = name.lastIndex(of: "/").map { String(name[name.index(after: $0)...]) } ?? name
        guard !shortName.isEmpty else { return nil }
        let installedVersion = installedVersions?.last
        return BrewPackage(
            id: "formula-\(shortName)",
            name: shortName,
            version: installedVersion ?? "unknown",
            description: "",
            homepage: "",
            isInstalled: true,
            isOutdated: true,
            installedVersion: installedVersion,
            latestVersion: currentVersion,
            source: .formula,
            pinned: pinned ?? false,
            installedOnRequest: true,
            dependencies: [],
            qualifiedName: name.contains("/") ? name : nil
        )
    }
}

struct OutdatedCaskJSON: Decodable {
    let name: String
    let installedVersions: [String]?
    let currentVersion: String?
    let pinned: Bool?

    enum CodingKeys: String, CodingKey {
        case name
        case installedVersions = "installed_versions"
        case currentVersion = "current_version"
        case pinned
    }

    func toPackage() -> BrewPackage? {
        guard let currentVersion,
              let installedVersion = installedVersions?.last else { return nil }
        return BrewPackage(
            id: "cask-\(name)",
            name: name,
            version: installedVersion,
            description: "",
            homepage: "",
            isInstalled: true,
            isOutdated: true,
            installedVersion: installedVersion,
            latestVersion: currentVersion,
            source: .cask,
            pinned: pinned ?? false,
            installedOnRequest: true,
            dependencies: []
        )
    }
}

struct TapJSON: Decodable {
    let name: String
    let remote: String?
    let official: Bool?
    let trusted: Bool?
    let formulaNames: [String]?
    let caskTokens: [String]?

    enum CodingKeys: String, CodingKey {
        case name
        case remote
        case official
        case trusted
        case formulaNames = "formula_names"
        case caskTokens = "cask_tokens"
    }

    func toTap(trustedItems: TrustedItemsJSON? = nil) -> BrewTap {
        var resolvedRemote = remote ?? ""
        if resolvedRemote.hasSuffix(".git") { resolvedRemote = String(resolvedRemote.dropLast(4)) }
        return BrewTap(
            name: name,
            remote: resolvedRemote,
            isOfficial: official ?? false,
            formulaNames: formulaNames ?? [],
            caskTokens: caskTokens ?? [],
            isTrusted: trusted,
            hasTrustedItems: trustedItems?.containsItem(from: self)
        )
    }
}

/// `brew trust --json=v1`
struct TrustedItemsJSON: Decodable {
    let formulae: [String]?
    let casks: [String]?
    let commands: [String]?

    /// Homebrew lowercases entries and records items from a tap with a custom remote under its URL.
    func containsItem(from tap: TapJSON) -> Bool {
        let prefixes = [tap.name, tap.remote ?? ""].filter { !$0.isEmpty }.map { $0.lowercased() + "/" }
        return [formulae, casks, commands].compactMap(\.self).joined().contains { entry in
            prefixes.contains { entry.hasPrefix($0) }
        }
    }
}
