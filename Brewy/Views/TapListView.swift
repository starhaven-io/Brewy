import SwiftUI

struct TapListView: View {
    @Environment(BrewService.self)
    private var brewService
    @Binding var selectedTapID: BrewTap.ID?
    @State private var showAddSheet = false
    @State private var tapPendingRemoval: BrewTap?

    var body: some View {
        List(selection: $selectedTapID) {
            if brewService.installedTaps.isEmpty {
                ContentUnavailableView(
                    "No Taps",
                    systemImage: "spigot.fill",
                    description: Text("No third-party taps are installed.")
                )
            } else {
                ForEach(brewService.installedTaps) { tap in
                    TapRow(tap: tap, healthStatus: brewService.tapHealthStatuses[tap.name])
                        .tag(tap.id)
                        .contextMenu {
                            Button("Remove Tap", role: .destructive) {
                                tapPendingRemoval = tap
                            }
                        }
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .navigationTitle("Taps")
        .navigationSubtitle("\(brewService.installedTaps.count) taps")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Tap", systemImage: "plus") {
                    showAddSheet = true
                }
                .help("Add a new tap")
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddTapSheet()
        }
        .confirmationDialog(
            "Remove Tap?",
            isPresented: Binding(
                get: { tapPendingRemoval != nil },
                set: { if !$0 { tapPendingRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: tapPendingRemoval
        ) { tap in
            Button("Remove Tap", role: .destructive) {
                let name = tap.name
                if selectedTapID == tap.id { selectedTapID = nil }
                tapPendingRemoval = nil
                Task { await brewService.removeTap(name: name) }
            }
            Button("Cancel", role: .cancel) {
                tapPendingRemoval = nil
            }
        } message: { _ in
            Text("This removes the tap repository from your Homebrew installation.")
        }
        .overlay {
            if brewService.isLoading, brewService.installedTaps.isEmpty {
                ProgressView("Loading taps...")
            }
        }
    }
}

// MARK: - Tap Row

private struct TapRow: View {
    let tap: BrewTap
    var healthStatus: TapHealthStatus?

    private var isOfficialTap: Bool {
        tap.isOfficial
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "spigot.fill")
                .font(.title3)
                .foregroundStyle(.teal)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tap.name)
                        .font(.body)
                        .bold()
                        .accessibilityIdentifier("tap-row-\(tap.name)")
                    if let healthStatus, healthStatus.status != .healthy, healthStatus.status != .unknown {
                        TapHealthBadge(status: healthStatus.status)
                    } else if isOfficialTap, healthStatus?.status == .healthy {
                        BrewyStatusBadge("official", systemImage: "checkmark.seal.fill", color: .teal)
                    }
                    if tap.isWhollyUntrusted {
                        BrewyStatusBadge("untrusted", systemImage: "exclamationmark.shield.fill", color: .yellow)
                            .accessibilityIdentifier("tap-untrusted-\(tap.name)")
                    }
                }
                if !tap.remote.isEmpty {
                    Text(tap.remote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            BrewyCountBadge(count: tap.formulaNames.count + tap.caskTokens.count)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Tap Badges

private struct TapHealthBadge: View {
    let status: TapHealthStatus.Status

    private var label: String {
        switch status {
        case .archived: "archived"
        case .moved: "moved"
        case .unavailable: "unavailable"
        case .healthy, .unknown: ""
        }
    }

    private var color: Color {
        switch status {
        case .archived: .yellow
        case .moved: .orange
        case .unavailable: .secondary
        case .healthy, .unknown: .secondary
        }
    }

    private var icon: String {
        switch status {
        case .archived: "archivebox.fill"
        case .moved: "arrow.right.arrow.left"
        case .unavailable: "questionmark.circle.fill"
        case .healthy, .unknown: "checkmark"
        }
    }

    var body: some View {
        BrewyStatusBadge(label, systemImage: icon, color: color)
            .accessibilityLabel("Tap status: \(label)")
    }
}

// MARK: - Add Tap Sheet

private struct AddTapSheet: View {
    @Environment(BrewService.self)
    private var brewService
    @Environment(\.dismiss)
    private var dismiss
    @State private var tapName = ""

    private var isValidTapName: Bool {
        let trimmed = tapName.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2
            && parts.allSatisfy { !$0.isEmpty }
            && trimmed.allSatisfy { $0.isLetter || $0.isNumber || $0 == "/" || $0 == "-" || $0 == "_" || $0 == "." }
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("Add Tap")
                .font(.headline)
            Text("Enter the tap name (e.g. gromgit/fuse).")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("user/repo", text: $tapName)
                .textFieldStyle(.roundedBorder)
            if !tapName.isEmpty, !isValidTapName {
                Text("Tap name must be in user/repo format.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Add") {
                    let name = tapName.trimmingCharacters(in: .whitespaces)
                    guard isValidTapName else { return }
                    dismiss()
                    Task { await brewService.addTap(name: name) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValidTapName)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}

// MARK: - Tap Detail

struct TapDetailView: View {
    @Environment(BrewService.self)
    private var brewService
    let tap: BrewTap
    @State private var showRemoveConfirmation = false

    private var installedFormulae: [BrewPackage] {
        tap.installedFormulae(in: brewService.installedFormulae)
    }

    private var installedCasks: [BrewPackage] {
        tap.installedCasks(in: brewService.installedCasks)
    }

    private var healthStatus: TapHealthStatus? {
        brewService.tapHealthStatuses[tap.name]
    }

    private var installedPackageCount: Int {
        installedFormulae.count + installedCasks.count
    }

    private var removeConfirmationMessage: String {
        if installedPackageCount > 0 {
            let packageLabel = installedPackageCount == 1 ? "package" : "packages"
            let verb = installedPackageCount == 1 ? "is" : "are"
            let pronoun = installedPackageCount == 1 ? "that package" : "those packages"
            return """
            Homebrew will refuse to remove this tap while \(installedPackageCount) \(packageLabel) \
            from it \(verb) installed. Uninstall \(pronoun) first.
            """
        }
        return "This removes the tap repository from your Homebrew installation."
    }

    var body: some View {
        Form {
            if let healthStatus, healthStatus.status != .healthy, healthStatus.status != .unknown {
                TapHealthWarningSection(tap: tap, healthStatus: healthStatus)
            }
            if tap.isTrusted == false {
                TapTrustSection(tap: tap)
            }

            Section("Tap Info") {
                LabeledContent("Name", value: tap.name)
                if !tap.remote.isEmpty {
                    LabeledContent("Remote") {
                        if let url = ExternalURLPolicy.url(from: tap.remote) {
                            Link(tap.remote, destination: url)
                                .foregroundStyle(.link)
                        } else {
                            Text(tap.remote)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                LabeledContent("Official", value: tap.isOfficial ? "Yes" : "No")
                LabeledContent("Formulae", value: "\(tap.formulaNames.count)")
                LabeledContent("Casks", value: "\(tap.caskTokens.count)")
            }

            if !installedFormulae.isEmpty {
                Section("Installed Formulae") {
                    ForEach(installedFormulae) { package in
                        LabeledContent(package.name, value: package.version)
                    }
                }
            }

            if !installedCasks.isEmpty {
                Section("Installed Casks") {
                    ForEach(installedCasks) { package in
                        LabeledContent(package.name, value: package.version)
                    }
                }
            }

            Section {
                Button("Remove Tap", role: .destructive) {
                    showRemoveConfirmation = true
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tap.name)
        .confirmationDialog("Remove \(tap.name)?", isPresented: $showRemoveConfirmation, titleVisibility: .visible) {
            Button("Remove Tap", role: .destructive) {
                Task { await brewService.removeTap(name: tap.name) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removeConfirmationMessage)
        }
    }
}

// MARK: - Tap Health Warning

private struct TapHealthWarningSection: View {
    @Environment(BrewService.self)
    private var brewService
    let tap: BrewTap
    let healthStatus: TapHealthStatus
    @State private var showMigrateConfirmation = false
    @State private var showRemoveConfirmation = false

    private var movedToTapName: String? {
        guard let movedTo = healthStatus.movedTo else { return nil }
        return TapHealthStatus.tapName(from: movedTo)
    }

    private var migrationBlockedReason: String? {
        brewService.migrationBlockedReason(for: tap)
    }

    private var warningMessage: String {
        switch healthStatus.status {
        case .archived:
            return "This tap's repository has been archived and will no longer receive updates. Consider removing it."
        case .moved:
            if let tapName = movedToTapName {
                return "This tap's repository has moved to \(tapName)."
            }
            if let movedTo = healthStatus.movedTo {
                return "This tap's repository has moved to \(movedTo)."
            }
            return "This tap's repository has moved."
        case .unavailable:
            return "GitHub does not show a repository for this tap. It may be private, or it may have been deleted."
        case .healthy, .unknown:
            return ""
        }
    }

    private var warningColor: Color {
        switch healthStatus.status {
        case .archived: .yellow
        case .moved: .orange
        case .unavailable: .secondary
        case .healthy, .unknown: .secondary
        }
    }

    private var warningIcon: String {
        switch healthStatus.status {
        case .archived: "archivebox.fill"
        case .moved: "arrow.right.arrow.left"
        case .unavailable: "questionmark.circle.fill"
        case .healthy, .unknown: "checkmark"
        }
    }

    var body: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 6) {
                    Text(warningMessage)
                        .font(.callout)
                    if let movedTo = healthStatus.movedTo,
                       let url = ExternalURLPolicy.url(from: movedTo) {
                        Link("View new repository", destination: url)
                            .font(.callout)
                    }
                }
            } icon: {
                Image(systemName: warningIcon)
                    .foregroundStyle(warningColor)
            }

            if healthStatus.status == .moved, let newTapName = movedToTapName {
                Button {
                    showMigrateConfirmation = true
                } label: {
                    Label("Migrate to \(newTapName)", systemImage: "arrow.right")
                }
                .buttonStyle(.borderedProminent)
                .disabled(migrationBlockedReason != nil)
                .alert("Migrate Tap", isPresented: $showMigrateConfirmation) {
                    Button("Migrate", role: .destructive) {
                        Task { await brewService.migrateTap(from: tap.name, to: newTapName) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This will remove \(tap.name) and re-add it as \(newTapName). Any local changes to this tap will be lost.")
                }
                if let migrationBlockedReason {
                    Text(migrationBlockedReason)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("tap-migration-blocked")
                }
            }

            if healthStatus.status != .unavailable {
                Button("Remove Tap", role: .destructive) {
                    showRemoveConfirmation = true
                }
                .confirmationDialog("Remove \(tap.name)?", isPresented: $showRemoveConfirmation, titleVisibility: .visible) {
                    Button("Remove Tap", role: .destructive) {
                        Task { await brewService.removeTap(name: tap.name) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This removes the tap repository from your Homebrew installation.")
                }
            }
        }
    }
}
