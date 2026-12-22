@testable import Brewy
import Testing

@Suite("Brew bundle check")
struct BrewBundleCheckTests {
    @Test("parseCheckResult keeps every kind of unmet dependency", arguments: [
        "Tap other/things needs to be tapped",
        "Formula jq needs to be installed",
        "Formula jq needs to be linked",
        "Formula jq needs to be unlinked",
        "Service redis needs to be started",
        "App Xcode needs to be installed or updated",
        "VSCode Extension ms-python.python needs to be installed",
        "Go Package golang.org/x/tools/gopls needs to be installed",
        "Cargo Package ripgrep needs to be upgraded",
        "uv Tool ruff needs to be upgraded",
        "Krew Plugin ctx needs to be installed",
        "npm Package typescript needs to be upgraded"
    ])
    func parseCheckUnmetKinds(dependency: String) {
        let output = """
        brew bundle can't satisfy your Brewfile's dependencies.
        → Cask firefox needs to be installed or updated.
        → \(dependency).
        Satisfy missing dependencies with `brew bundle install`.
        """

        let status = BrewBundleParser.parseCheckResult(success: false, output: output)

        #expect(status == .unsatisfied(["Cask firefox needs to be installed or updated", dependency]))
        #expect(BrewBundleParser.parseCheckResult(success: false, output: "→ \(dependency).\n") == .unsatisfied([dependency]))
    }

    @Test("Errors that mention a need are still failures")
    func errorIsNotUnmetDependency() {
        let output = "Error: Your Command Line Tools installation needs to be updated.\n"

        #expect(BrewBundleParser.parseCheckResult(success: false, output: output)
            == .failed("Error: Your Command Line Tools installation needs to be updated."))
    }
}
