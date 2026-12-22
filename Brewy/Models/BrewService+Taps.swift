import Foundation
import OSLog

private let logger = Logger(subsystem: "io.linnane.brewy", category: "BrewService+Taps")

extension BrewService {

    // MARK: - Ensure Taps Loaded

    func ensureTapsLoaded() async {
        guard !tapsLoaded else { return }
        guard let fetchedTaps = await fetchTaps() else {
            tapsLoaded = false
            return
        }
        installedTaps = fetchedTaps
        tapsLoaded = true
        await saveToCache()
    }

    // MARK: - Tap Trust

    var untrustedTaps: [BrewTap] {
        installedTaps.filter(\.isWhollyUntrusted)
    }

    var untrustedTapsMessage: String? {
        let taps = untrustedTaps
        guard let first = taps.first else { return nil }
        let source = taps.count == 1 ? "\(first.name), an untrusted tap," : "\(taps.count) untrusted taps"
        return "Packages from \(source) may be hidden or show no updates."
    }

    // MARK: - Tap Management

    /// Migrating untaps the old name first, which Homebrew refuses while packages from the tap are installed.
    /// `brew update` renames the tap in place and updates its packages' install receipts.
    func migrationBlockedReason(for tap: BrewTap) -> String? {
        let count = tap.installedFormulae(in: installedFormulae).count + tap.installedCasks(in: installedCasks).count
        guard count > 0 else { return nil }
        let packages = count == 1 ? "1 package from it is" : "\(count) packages from it are"
        return "Homebrew won't untap \(tap.name) while \(packages) installed. "
            + "Run brew update instead to move the tap and keep what you installed."
    }

    @discardableResult
    func addTap(name: String) async -> CommandResult {
        await performTapAction { await runTapCommand(["tap", "--", name]) }
    }

    @discardableResult
    func removeTap(name: String) async -> CommandResult {
        await performTapAction { await runTapCommand(["untap", "--", name]) }
    }

    @discardableResult
    func migrateTap(from oldName: String, to newName: String) async -> CommandResult {
        await performTapAction {
            logger.info("Migrating tap \(oldName) → \(newName)")
            let untapped = await runTapCommand(["untap", "--", oldName])
            guard untapped.success else { return untapped }
            let tapped = await runTapCommand(["tap", "--", newName])
            if tapped.success {
                // Drop the old tap's cached health only once the new tap is in place; on rollback
                // it stays installed and keeps its status.
                tapHealthStatuses.removeValue(forKey: oldName)
            } else {
                logger.warning("Rollback: re-adding \(oldName) after failure to add \(newName)")
                let restored = await runTapCommand(["tap", "--", oldName])
                if !restored.success {
                    let message = "Unable to add \(newName): \(tapped.output)\n"
                        + "Unable to restore \(oldName): \(restored.output)\n"
                        + "Re-add \(oldName) after resolving these errors."
                    lastError = .commandFailed(command: "tap migration", output: message)
                    return CommandResult(output: message, success: false)
                }
            }
            return tapped
        }
    }

    private func performTapAction(_ action: () async -> CommandResult) async -> CommandResult {
        guard !isPerformingAction else {
            logger.info("Tap action skipped, action already in progress")
            return CommandResult(output: "Another action is already in progress.", success: false)
        }
        isPerformingAction = true
        activeMutationCount += 1
        actionOutput = ""
        lastError = nil
        defer {
            isPerformingAction = false
            activeMutationCount -= 1
        }
        let result = await action()
        tapsLoaded = false
        await ensureTapsLoaded()
        await refresh()
        return result
    }

    @discardableResult
    private func runTapCommand(_ arguments: [String]) async -> CommandResult {
        if !actionOutput.isEmpty { actionOutput += "\n" }
        let result = await runBrewCommandStreaming(arguments)
        if !result.success, !result.cancelled {
            lastError = .commandFailed(command: arguments.joined(separator: " "), output: result.output)
        }
        recordAction(arguments: arguments, packageName: nil, packageSource: nil, success: result.success, output: result.output)
        return result
    }
}
