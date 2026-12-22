import Foundation

#if DEBUG
extension BrewService {
    func loadUITestTaps(fixtureTimestamp: Date) {
        installedTaps = [
            BrewTap(
                name: "starhaven-io/tap",
                remote: "https://github.com/starhaven-io/homebrew-tap",
                isOfficial: false,
                formulaNames: ["ripgrep"],
                caskTokens: ["firefox"],
                isTrusted: true
            )
        ]
        tapHealthStatuses = [
            "starhaven-io/tap": TapHealthStatus(status: .archived, movedTo: nil, lastChecked: fixtureTimestamp)
        ]
        guard ProcessInfo.processInfo.environment["BREWY_UI_UNTRUSTED_MOVED_TAP"] == "1" else { return }
        installedTaps.append(
            BrewTap(
                name: "acme/tools",
                remote: "https://github.com/acme/homebrew-tools",
                isOfficial: false,
                formulaNames: ["pcre2"],
                caskTokens: [],
                isTrusted: false,
                hasTrustedItems: false
            )
        )
        tapHealthStatuses["acme/tools"] = TapHealthStatus(
            status: .moved,
            movedTo: "https://github.com/acme/homebrew-toolbox",
            lastChecked: fixtureTimestamp
        )
    }
}
#endif
