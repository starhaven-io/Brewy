import Foundation
import OSLog

private let logger = Logger(subsystem: "io.linnane.brewy", category: "BrewService+Actions")

extension BrewService {

    // MARK: - Available Upgrades

    var unpinnedOutdatedPackages: [BrewPackage] {
        outdatedPackages.filter { !$0.pinned }
    }

    var homebrewUpgradeablePackages: [BrewPackage] {
        unpinnedOutdatedPackages.filter { !$0.isMas }
    }

    // MARK: - Package Actions

    func install(package: BrewPackage) async {
        await performAction("install", package: package)
    }

    func uninstall(package: BrewPackage) async {
        await performAction("uninstall", package: package)
    }

    func upgrade(package: BrewPackage) async {
        await performAction("upgrade", package: package)
    }

    func upgradeAll() async {
        let masOutdatedCount = outdatedPackages.filter(\.isMas).count
        guard let result = await performBrewAction(["upgrade"], refreshAfter: true) else { return }
        if masOutdatedCount > 0, lastError == nil, !result.cancelled {
            lastError = .commandFailed(command: "upgrade", output: Self.masUpgradeMessage(count: masOutdatedCount))
        }
    }

    func upgradeSelected(packageIDs: Set<String>) async {
        let packages = homebrewUpgradeablePackages.filter { packageIDs.contains($0.id) }
        guard !packages.isEmpty else { return }
        await upgradeSelected(packages: packages)
    }

    func pin(package: BrewPackage) async { await performAction("pin", package: package) }
    func unpin(package: BrewPackage) async { await performAction("unpin", package: package) }
    func reinstall(package: BrewPackage) async { await performAction("reinstall", package: package) }
    func fetch(package: BrewPackage) async { await performAction("fetch", package: package) }
    func link(package: BrewPackage) async { await performAction("link", package: package) }
    func unlink(package: BrewPackage) async { await performAction("unlink", package: package) }

    // MARK: - Action Helpers

    @discardableResult
    func performBrewAction(_ arguments: [String], refreshAfter: Bool = false, brewPath: String? = nil) async -> CommandResult? {
        guard !isPerformingAction else {
            logger.info("\(arguments.first ?? "action") skipped, action already in progress")
            return nil
        }
        isPerformingAction = true
        let mutationCount = ActionHistoryEntry.isMutatingCommand(arguments) ? 1 : 0
        activeMutationCount += mutationCount
        actionOutput = ""
        lastError = nil
        defer {
            isPerformingAction = false
            activeMutationCount -= mutationCount
        }

        let result = await runBrewCommandStreaming(arguments, brewPath: brewPath)
        if !result.success, !result.cancelled {
            lastError = .commandFailed(command: arguments.joined(separator: " "), output: result.output)
        }
        recordAction(arguments: arguments, packageName: nil, packageSource: nil, success: result.success, output: result.output)
        if refreshAfter {
            await refresh()
        }
        return result
    }

    func performAction(_ action: String, package: BrewPackage) async {
        guard !package.isMas else {
            logger.warning("Cannot perform brew action \(action) on mas package \(package.name)")
            lastError = .commandFailed(
                command: action,
                output: "Mac App Store apps are managed outside Homebrew. Open the App Store to update \(package.name)."
            )
            return
        }
        guard !isPerformingAction else {
            logger.info("\(action) on \(package.name) skipped, action already in progress")
            return
        }
        logger.info("Performing \(action) on \(package.name)")
        isPerformingAction = true
        let mutationCount = ActionHistoryEntry.isMutatingCommand([action]) ? 1 : 0
        activeMutationCount += mutationCount
        actionOutput = ""
        lastError = nil
        defer {
            isPerformingAction = false
            activeMutationCount -= mutationCount
        }

        var args = [action]
        if package.isCask { args.append("--cask") }
        args.append("--")
        let usesInstalledName = ["uninstall", "link", "unlink"].contains(action)
        args.append(usesInstalledName ? package.name : package.brewName)

        let result = await runBrewCommandStreaming(args)
        if !result.success, !result.cancelled {
            logger.warning("\(action) failed for \(package.name): \(result.output.prefix(200))")
            lastError = .commandFailed(command: action, output: result.output)
        }
        recordAction(
            arguments: args,
            packageName: package.name,
            packageSource: package.source,
            success: result.success,
            output: result.output
        )
        await refresh()
    }

    // MARK: - Maintenance

    func doctor() async -> String {
        let result = await runBrewCommand(["doctor"])
        recordAction(arguments: ["doctor"], packageName: nil, packageSource: nil, success: result.success, output: result.output)
        return result.output
    }

    func removeOrphans(_ preview: BrewCommandPreview) async {
        let arguments = ["autoremove"]
        guard let path = confirmedBrewPath(for: preview, arguments: arguments) else { return }
        await performBrewAction(arguments, refreshAfter: true, brewPath: path)
    }

    func cacheSize() async -> Int64 {
        let pathResult = await runBrewCommand(["--cache"])
        guard pathResult.success, !Task.isCancelled else { return 0 }
        let cachePath = pathResult.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cachePath.isEmpty else { return 0 }

        let result = await commandRunner.runExecutable("/usr/bin/du", arguments: ["-sk", "--", cachePath])
        guard result.success,
              let sizeStr = result.output.split(separator: "\t").first,
              let sizeKB = Int64(sizeStr), sizeKB >= 0, sizeKB <= Int64.max / 1_024 else {
            return 0
        }
        return sizeKB * 1_024
    }

    func purgeCache(_ preview: BrewCommandPreview) async {
        let arguments = ["cleanup", "--prune=all", "-s"]
        guard let path = confirmedBrewPath(for: preview, arguments: arguments) else { return }
        await performBrewAction(arguments, brewPath: path)
    }

    func config() async -> BrewConfig {
        let result = await runBrewCommand(["config"])
        return BrewConfig.parse(from: result.output)
    }

    func info(for package: BrewPackage) async -> String {
        guard !package.isMas else { return "" }
        if let cached = infoCache[package.infoCacheKey] { return cached }
        let command = package.isCask ? ["info", "--cask", "--", package.brewName] : ["info", "--", package.brewName]
        let result = await runBrewCommand(command)
        // Don't cache failures: a transient error would otherwise stick until the version changes.
        if result.success {
            infoCache[package.infoCacheKey] = result.output
        }
        return result.output
    }

    static func masUpgradeMessage(count: Int) -> String {
        if count == 1 {
            return "1 Mac App Store app must be updated in the App Store."
        }
        return "\(count) Mac App Store apps must be updated in the App Store."
    }
}
