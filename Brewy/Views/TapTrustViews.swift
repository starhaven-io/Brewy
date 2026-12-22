import AppKit
import SwiftUI

struct UntrustedTapsNotice: View {
    let message: String
    let showTaps: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.shield.fill")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption)
                .accessibilityIdentifier("untrusted-taps-notice")
            Spacer(minLength: 0)
            Button("Show Taps", action: showTaps)
                .buttonStyle(.link)
                .font(.caption)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.yellow.opacity(0.08))
    }
}

struct TapTrustSection: View {
    let tap: BrewTap

    var body: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Homebrew doesn't trust this tap as a whole. Packages you installed from it may be hidden or show no updates.")
                        .font(.callout)
                    Text(
                        """
                        Trusting it lets Homebrew load every current and future formula, cask and command in the tap. \
                        To trust it, run this in Terminal, then refresh:
                        """
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    HStack {
                        Text(tap.trustCommand)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                            .accessibilityIdentifier("tap-trust-command")
                        Button("Copy Command", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(tap.trustCommand, forType: .string)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Copy command")
                    }
                    if let url = URL(string: "https://docs.brew.sh/Tap-Trust") {
                        Link("How to trust a single package", destination: url)
                            .font(.callout)
                    }
                }
            } icon: {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundStyle(.yellow)
            }
        }
    }
}
