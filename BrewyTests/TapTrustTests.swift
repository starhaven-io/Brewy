@testable import Brewy
import Foundation
import Testing

@Suite("Tap trust")
@MainActor
struct TapTrustTests {
    private static let tapInfoArguments = ["tap-info", "--json=v1", "--installed"]
    private static let trustArguments = ["trust", "--json=v1"]
    private static let emptyTrust = #"{"taps":[],"formulae":[],"casks":[],"commands":[]}"#

    private static func tapInfo(trusted: String, remote: String = "https://github.com/acme/homebrew-tools") -> String {
        """
        [{"name":"acme/tools","remote":"\(remote)","official":false,\(trusted)\
        "formula_names":["acme/tools/acmetool"],"cask_tokens":["acme/tools/acmeapp"]}]
        """
    }

    private func loadedTap(
        trusted: String,
        trust: CommandResult,
        remote: String = "https://github.com/acme/homebrew-tools"
    ) async -> (tap: BrewTap?, service: BrewService, mock: MockCommandRunner) {
        let mock = MockCommandRunner()
        let (service, _) = makeService(mock: mock)
        mock.setResult(for: Self.tapInfoArguments, output: Self.tapInfo(trusted: trusted, remote: remote))
        mock.setResult(for: Self.trustArguments, result: trust)
        await service.ensureTapsLoaded()
        return (service.installedTaps.first, service, mock)
    }

    @Test("A tap with nothing trusted is reported by name")
    func whollyUntrustedTap() async {
        let (tap, service, _) = await loadedTap(
            trusted: #""trusted":false,"#,
            trust: CommandResult(output: Self.emptyTrust, success: true)
        )

        #expect(tap?.isTrusted == false)
        #expect(service.untrustedTaps.map(\.name) == ["acme/tools"])
        #expect(service.untrustedTapsMessage
            == "Packages from acme/tools, an untrusted tap, may be hidden or show no updates.")
        #expect(tap?.trustCommand == "brew trust acme/tools")
    }

    @Test("A trusted item keeps its tap out of the notice", arguments: [
        (#"{"formulae":["acme/tools/acmetool"],"casks":[],"commands":[]}"#, "https://github.com/acme/homebrew-tools"),
        (#"{"formulae":[],"casks":["acme/tools/acmeapp"],"commands":[]}"#, "https://github.com/acme/homebrew-tools"),
        (#"{"formulae":[],"casks":[],"commands":["acme/tools/hello"]}"#, "https://github.com/acme/homebrew-tools"),
        (#"{"formulae":["https://git.example.com/acme/tools.git/acmetool"]}"#, "https://git.example.com/Acme/tools.git")
    ])
    func partiallyTrustedTap(trustJSON: String, remote: String) async {
        let (tap, service, _) = await loadedTap(
            trusted: #""trusted":false,"#,
            trust: CommandResult(output: trustJSON, success: true),
            remote: remote
        )

        #expect(tap?.isTrusted == false)
        #expect(tap?.hasTrustedItems == true)
        #expect(service.untrustedTapsMessage == nil)
    }

    @Test("Items trusted from a similarly named tap don't count")
    func similarlyNamedTap() async {
        let (_, service, _) = await loadedTap(
            trusted: #""trusted":false,"#,
            trust: CommandResult(output: #"{"formulae":["acme/tools-beta/acmetool"]}"#, success: true)
        )

        #expect(service.untrustedTaps.map(\.name) == ["acme/tools"])
    }

    @Test("A failed trust lookup leaves the taps loaded without a notice", arguments: [
        CommandResult(output: "Error: Unknown command: brew trust", success: false),
        CommandResult(output: "not json", success: true)
    ])
    func failedTrustLookup(result: CommandResult) async {
        let (tap, service, _) = await loadedTap(trusted: #""trusted":false,"#, trust: result)

        #expect(tap?.isTrusted == false)
        #expect(service.tapsLoaded)
        #expect(service.untrustedTapsMessage == nil)
        #expect(service.lastError == nil)
    }

    @Test("Trusted taps and Homebrew versions without tap trust need no lookup", arguments: [#""trusted":true,"#, ""])
    func noLookupNeeded(trusted: String) async {
        let (tap, service, mock) = await loadedTap(
            trusted: trusted,
            trust: CommandResult(output: Self.emptyTrust, success: true)
        )

        #expect(tap != nil)
        #expect(service.untrustedTapsMessage == nil)
        #expect(mock.executedCommands == [Self.tapInfoArguments])
    }

    @Test("Several untrusted taps are counted")
    func severalUntrustedTaps() {
        let (service, _) = makeService(mock: MockCommandRunner())
        service.installedTaps = ["acme/tools", "example/apps"].map {
            BrewTap(
                name: $0, remote: "", isOfficial: false, formulaNames: [], caskTokens: [],
                isTrusted: false, hasTrustedItems: false
            )
        }

        #expect(service.untrustedTapsMessage == "Packages from 2 untrusted taps may be hidden or show no updates.")
    }

    @Test("Taps cached before trust was recorded still decode")
    func cachedTapWithoutTrust() throws {
        let json = #"{"name":"acme/tools","remote":"","isOfficial":false,"formulaNames":[],"caskTokens":[]}"#
        let tap = try JSONDecoder().decode(BrewTap.self, from: Data(json.utf8))

        #expect(tap.isTrusted == nil)
        #expect(!tap.isWhollyUntrusted)
    }

    @Test("Migrating is blocked only while packages from the tap are installed")
    func migrationBlockedByInstalledPackages() {
        let (service, _) = makeService(mock: MockCommandRunner())
        let tap = BrewTap(
            name: "acme/tools", remote: "", isOfficial: false, formulaNames: ["acmetool"], caskTokens: ["acmeapp"]
        )
        service.installedFormulae = [makePackage(name: "wget")]
        #expect(service.migrationBlockedReason(for: tap) == nil)

        service.installedCasks = [makePackage(name: "acmeapp", source: .cask)]
        #expect(service.migrationBlockedReason(for: tap)?
            .hasPrefix("Homebrew won't untap acme/tools while 1 package from it is installed.") == true)

        service.installedFormulae.append(makePackage(name: "acmetool"))
        #expect(service.migrationBlockedReason(for: tap)?.contains("2 packages from it are installed") == true)
    }
}
