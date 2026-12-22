import SwiftUI

enum SearchScope: String, CaseIterable {
    case all = "All Packages"
    case installed = "Installed Only"
}

struct PackageListView: View {
    @Environment(BrewService.self)
    private var brewService
    let selectedCategory: SidebarCategory?
    @Binding var selectedPackage: BrewPackage?
    @Binding var searchText: String
    let showTaps: () -> Void
    @State private var searchScope: SearchScope = .installed
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedForUpgrade: Set<String> = []
    @State private var isSelectingForUpgrade = false

    private var isOutdatedCategory: Bool {
        selectedCategory == .outdated
    }

    private var upgradeableIDs: Set<String> {
        Set(brewService.homebrewOutdatedPackages.map(\.id))
    }

    private var isSearchingAll: Bool {
        searchScope == .all && !searchText.isEmpty
    }

    private var displayedPackages: [BrewPackage] {
        if isSearchingAll {
            return brewService.searchResults
        }

        guard let category = selectedCategory else { return [] }
        let base = brewService.packages(for: category)

        if searchText.isEmpty {
            return base
        }

        return base.filter { $0.name.localizedStandardContains(searchText) }
    }

    // Selection follows source-qualified identity; package equality includes displayed metadata.
    private var selectedPackageID: Binding<String?> {
        Binding(
            get: { selectedPackage?.id },
            set: { id in selectedPackage = displayedPackages.first { $0.id == id } }
        )
    }

    var body: some View {
        let packages = displayedPackages
        return VStack(spacing: 0) {
            searchControls
            Divider()
            if selectedCategory != .masApps, let message = brewService.untrustedTapsMessage {
                UntrustedTapsNotice(message: message, showTaps: showTaps)
                Divider()
            }
            packageList(packages: packages)
                .accessibilityIdentifier("package-list")
                .listStyle(.inset(alternatesRowBackgrounds: true))
        }
            .onChange(of: searchText) {
                searchTask?.cancel()
                guard !searchText.isEmpty else {
                    brewService.searchResults = []
                    return
                }
                guard isSearchingAll else { return }
                searchTask = Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    await brewService.search(query: searchText)
                }
            }
            .onChange(of: searchScope) {
                searchTask?.cancel()
                guard isSearchingAll else {
                    brewService.searchResults = []
                    return
                }
                if !searchText.isEmpty {
                    searchTask = Task {
                        await brewService.search(query: searchText)
                    }
                }
            }
            .onChange(of: selectedCategory) {
                selectedForUpgrade.removeAll()
                isSelectingForUpgrade = false
                searchScope = .installed
                searchText = ""
                searchTask?.cancel()
                brewService.searchResults = []
                // selectedPackage is cleared centrally in ContentView.onChange(of: selectedCategory).
            }
            .onChange(of: upgradeableIDs) {
                selectedForUpgrade.formIntersection(upgradeableIDs)
            }
            .overlay {
                if brewService.isLoading, packages.isEmpty {
                    ProgressView("Loading packages...")
                }
            }
            .navigationTitle(navigationTitle)
            .navigationSubtitle("\(packages.count) packages")
            .toolbar {
                PackageListToolbar(
                    isOutdated: isOutdatedCategory,
                    isSelecting: $isSelectingForUpgrade,
                    selectedForUpgrade: $selectedForUpgrade
                )
            }
    }

    private var searchControls: some View {
        ColumnSearchBar(
            text: $searchText,
            prompt: searchPrompt,
            accessibilityIdentifier: "package-search-field"
        ) {
            Menu {
                Picker("Search Scope", selection: $searchScope) {
                    ForEach(SearchScope.allCases, id: \.self) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
            } label: {
                Label("Search Scope", systemImage: "line.3.horizontal.decrease.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Search scope: \(searchScope.rawValue)")
            .accessibilityValue(searchScope.rawValue)
            .accessibilityIdentifier("package-search-scope")
        }
    }

    private func packageList(packages: [BrewPackage]) -> some View {
        let upgradeableIDs = upgradeableIDs
        return List(selection: selectedPackageID) {
            if packages.isEmpty {
                emptyContent
            } else {
                ForEach(packages) { item in
                    let package = isSearchingAll ? brewService.packageForDisplay(item) : item
                    HStack(spacing: 10) {
                        if isOutdatedCategory, isSelectingForUpgrade {
                            if upgradeableIDs.contains(package.id) {
                                UpgradeSelectionToggle(
                                    packageID: package.id,
                                    selectedForUpgrade: $selectedForUpgrade
                                )
                            }
                        }
                        PackageRow(
                            package: package,
                            name: item.name,
                            showInstalledBadge: isSearchingAll,
                            showUpgradeButton: isOutdatedCategory && !isSelectingForUpgrade,
                            onUpgrade: { pkg in await brewService.upgrade(package: pkg) }
                        )
                    }
                    .tag(item.id)
                }
            }
        }
    }

    private var searchPrompt: String {
        "Search packages..."
    }

    private var navigationTitle: String {
        selectedCategory?.rawValue ?? "Packages"
    }

    @ViewBuilder private var emptyContent: some View {
        if brewService.isLoading {
            EmptyView()
        } else if isSearchingAll {
            ContentUnavailableView.search(text: searchText)
        } else {
            ContentUnavailableView(
                "No Packages",
                systemImage: "shippingbox",
                description: Text("No packages found in this category.")
            )
        }
    }
}

// MARK: - Toolbar

private struct PackageListToolbar: ToolbarContent {
    @Environment(BrewService.self)
    private var brewService
    let isOutdated: Bool
    @Binding var isSelecting: Bool
    @Binding var selectedForUpgrade: Set<String>
    private var outdatedPackages: [BrewPackage] { brewService.homebrewOutdatedPackages }

    var body: some ToolbarContent {
        if isOutdated, !outdatedPackages.isEmpty {
            if isSelecting {
                ToolbarItem(placement: .navigation) {
                    Button("Upgrade (\(selectedForUpgrade.count))") {
                        let packageIDs = selectedForUpgrade
                        Task {
                            await brewService.upgradeSelected(packageIDs: packageIDs)
                            selectedForUpgrade.removeAll()
                            isSelecting = false
                        }
                    }
                    .disabled(selectedForUpgrade.isEmpty || brewService.isPerformingAction)
                }
                ToolbarItem(placement: .navigation) {
                    Button("Cancel") {
                        selectedForUpgrade.removeAll()
                        isSelecting = false
                    }
                    .keyboardShortcut(.cancelAction)
                }
            } else {
                ToolbarItem(placement: .navigation) {
                    upgradeAllButton
                }
                ToolbarItem(placement: .navigation) {
                    Button("Select") {
                        isSelecting = true
                    }
                }
            }
        } else if !brewService.homebrewOutdatedPackages.isEmpty {
            ToolbarItem(placement: .navigation) {
                upgradeAllButton
            }
        }
    }

    private var upgradeAllButton: some View {
        Button {
            Task { await brewService.upgradeAll() }
        } label: {
            Label("Upgrade All", systemImage: "square.and.arrow.up.on.square")
        }
        .labelStyle(.iconOnly)
        .help("Upgrade all outdated packages")
    }
}

// MARK: - Upgrade Selection Toggle

private struct UpgradeSelectionToggle: View {
    let packageID: String
    @Binding var selectedForUpgrade: Set<String>

    var body: some View {
        Toggle(isOn: Binding(
            get: { selectedForUpgrade.contains(packageID) },
            set: { isSelected in
                if isSelected {
                    selectedForUpgrade.insert(packageID)
                } else {
                    selectedForUpgrade.remove(packageID)
                }
            }
        )) { EmptyView() }
        .toggleStyle(.checkbox)
        .labelsHidden()
        .accessibilityIdentifier("upgrade-selection-\(packageID)")
    }
}

// MARK: - Package Row

private struct PackageRow: View {
    let package: BrewPackage
    let name: String
    var showInstalledBadge = false
    var showUpgradeButton = false
    var onUpgrade: ((BrewPackage) async -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            InstalledPackageIcon(package: package, size: 28)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name)
                        .font(.body)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .layoutPriority(1)
                        .help(name)
                        .accessibilityIdentifier("package-row-\(name)")
                    Spacer(minLength: 0)
                    versionLabel
                }
                HStack(spacing: 6) {
                    if showInstalledBadge, package.isInstalled {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)
                            .accessibilityLabel("Installed")
                    }
                    PackageSourceBadge(source: package.source)
                        .fixedSize(horizontal: true, vertical: false)
                    if package.pinned {
                        BrewyStatusBadge("pinned", systemImage: "pin.fill", color: .brewyAccent)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityIdentifier("package-row-pinned-\(package.name)")
                    }
                }
                if !package.description.isEmpty {
                    Text(package.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            if showUpgradeButton, package.isOutdated, !package.isMas {
                Button {
                    Task { await onUpgrade?(package) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.brewyAccent)
                }
                .buttonStyle(.plain)
                .help("Upgrade \(package.name)")
                .accessibilityLabel("Upgrade \(package.name)")
            }
        }
        .padding(.vertical, 4)
    }

    private var versionLabel: some View {
        Group {
            if package.isOutdated {
                Label(package.displayVersion, systemImage: "arrow.up.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.brewyAccent)
            } else if !package.version.isEmpty {
                Text(package.version)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .help(package.displayVersion)
        .accessibilityIdentifier("package-row-version-\(package.name)")
        .layoutPriority(1)
    }
}
