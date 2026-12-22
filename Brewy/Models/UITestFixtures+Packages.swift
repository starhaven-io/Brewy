import Foundation

#if DEBUG
extension BrewService {
    func makePinnedCaskFixture() -> BrewPackage {
        BrewPackage(
            id: "cask-docker-desktop",
            name: "docker-desktop",
            version: "4.52.0",
            description: "App to build and share containerised applications",
            homepage: "https://www.docker.com/products/docker-desktop",
            isInstalled: true,
            isOutdated: true,
            installedVersion: "4.52.0",
            latestVersion: "4.53.0",
            source: .cask,
            pinned: true,
            installedOnRequest: true,
            dependencies: []
        )
    }
}
#endif
