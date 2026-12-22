@testable import Brewy
import Foundation
import Testing

@Suite("Pinned casks")
@MainActor
struct PinnedCaskTests {
    private static let installed = """
    {"formulae":[],"casks":[\
    {"token":"docker-desktop","full_token":"docker-desktop","version":"4.53.0","installed":"4.52.0",\
    "pinned":true,"pinned_version":"4.52.0"},\
    {"token":"firefox","full_token":"firefox","version":"157.0","installed":"157.0","pinned":false,"pinned_version":null}]}
    """

    private static let outdated = """
    {"formulae":[],"casks":[{"name":"docker-desktop","installed_versions":["4.52.0"],\
    "current_version":"4.53.0","pinned":true,"pinned_version":"4.52.0"}]}
    """

    @Test("A pinned cask is listed as pinned and outdated but not upgradeable")
    func refreshReadsCaskPins() async {
        let mock = MockCommandRunner()
        let (service, _) = makeService(mock: mock)
        setupRefreshMock(mock)
        mock.setResult(for: ["info", "--installed", "--json=v2"], output: Self.installed)
        mock.setResult(for: ["outdated", "--json=v2"], output: Self.outdated)

        await service.refresh()

        #expect(service.pinnedPackages.map(\.id) == ["cask-docker-desktop"])
        #expect(service.packages(for: .outdated).map(\.id) == ["cask-docker-desktop"])
        #expect(service.unpinnedOutdatedPackages.isEmpty)
        #expect(service.installedCasks.first?.isUpgradeable == false)
    }

    @Test("The outdated list alone is enough to mark a cask pinned")
    func outdatedCaskPin() throws {
        let response = try JSONDecoder().decode(BrewOutdatedResponse.self, from: Data(Self.outdated.utf8))

        #expect(response.casks?.first?.toPackage()?.pinned == true)
    }

    @Test("Casks pin and unpin as casks", arguments: ["pin", "unpin"])
    func pinsAsCask(action: String) async {
        let mock = MockCommandRunner()
        let (service, _) = makeService(mock: mock)
        setupRefreshMock(mock)
        let arguments = [action, "--cask", "--", "docker-desktop"]
        mock.setResult(for: arguments, output: "")
        let cask = makePackage(name: "docker-desktop", source: .cask, pinned: action == "unpin")

        if action == "pin" {
            await service.pin(package: cask)
        } else {
            await service.unpin(package: cask)
        }

        #expect(mock.executedCommands.first == arguments)
        #expect(service.lastError == nil)
    }
}
