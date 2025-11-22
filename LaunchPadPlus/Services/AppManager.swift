import Foundation
import AppKit
import CoreServices
import Combine

class AppManager: ObservableObject {
    @Published var apps: [AppInfo] = []
    @Published var groups: [AppGroup] = []
    @Published var launchpadItems: [LaunchpadItem] = []
    @Published var isLoading = false

    private let workspace = NSWorkspace.shared
    private let dbManager = DatabaseManager.shared
    private var groupIdMap: [UUID: Int64] = [:]

    init() {
        loadApplications()
    }

    func loadApplications() {
        isLoading = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            if self.dbManager.hasSavedData() {
                self.loadFromDatabase()
            } else {
                self.initializeDefaultLayout()
            }
        }
    }

    private func loadFromDatabase() {
        let savedGroups = dbManager.loadAllGroups()
        groupIdMap.removeAll()

        let topLevelAppsWithOrder = dbManager.loadApplicationsWithDisplayOrder(groupId: nil)

        var orderedItems: [(originalIndex: Int, displayOrder: Int, item: LaunchpadItem)] = []
        var orderedGroups: [(originalIndex: Int, displayOrder: Int, group: AppGroup)] = []

        for (offset, entry) in topLevelAppsWithOrder.enumerated() {
            orderedItems.append((originalIndex: offset,
                                 displayOrder: entry.displayOrder,
                                 item: .app(entry.app)))
        }

        for (offset, groupRecord) in savedGroups.enumerated() {
            let apps = dbManager.loadApplications(groupId: groupRecord.id)
            if apps.isEmpty {
                _ = dbManager.deleteGroup(id: groupRecord.id)
                continue
            }

            let group = AppGroup(title: groupRecord.name, apps: apps)
            groupIdMap[group.id] = groupRecord.id

            orderedGroups.append((originalIndex: offset,
                                   displayOrder: groupRecord.displayOrder,
                                   group: group))

            orderedItems.append((originalIndex: topLevelAppsWithOrder.count + offset,
                                 displayOrder: groupRecord.displayOrder,
                                 item: .folder(group)))
        }

        let sortedItems = orderedItems.sorted { lhs, rhs in
            if lhs.displayOrder == rhs.displayOrder {
                return lhs.originalIndex < rhs.originalIndex
            }
            return lhs.displayOrder < rhs.displayOrder
        }.map { $0.item }

        let sortedGroups = orderedGroups.sorted { lhs, rhs in
            if lhs.displayOrder == rhs.displayOrder {
                return lhs.originalIndex < rhs.originalIndex
            }
            return lhs.displayOrder < rhs.displayOrder
        }.map { $0.group }

        let sortedTopLevelApps = sortedItems.compactMap { item -> AppInfo? in
            if case .app(let app) = item {
                return app
            }
            return nil
        }

        DispatchQueue.main.async {
            self.groups = sortedGroups
            self.apps = sortedTopLevelApps
            self.launchpadItems = sortedItems
            self.isLoading = false

            IconCacheService.shared.preloadIcons(for: self.allAppsIncludingGroups())
        }
    }

    private func initializeDefaultLayout() {
        var discoveredApps: [AppInfo] = []

        let appDirectories = [
            Constants.Paths.applicationsDirectory,
            Constants.Paths.utilitiesDirectory,
            Constants.Paths.systemApplicationsDirectory,
            Constants.Paths.userApplicationsDirectory
        ]

        for directory in appDirectories {
            discoveredApps.append(contentsOf: self.scanDirectory(directory))
        }

        let uniqueApps = uniqueAppsByBundleIdentifier(discoveredApps)

        var systemApps: [AppInfo] = []
        var utilityApps: [AppInfo] = []
        var otherApps: [AppInfo] = []

        for app in uniqueApps {
            if app.url.path.hasPrefix("/System/") ||
               app.url.path.hasPrefix("/Applications/Utilities/") ||
               app.bundleIdentifier.hasPrefix("com.apple.") {
                if app.url.path.contains("/Applications/Utilities/") {
                    utilityApps.append(app)
                } else {
                    systemApps.append(app)
                }
            } else {
                otherApps.append(app)
            }
        }

        systemApps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        utilityApps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        otherApps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        DispatchQueue.main.async {
            self.apps = systemApps + otherApps

            if !utilityApps.isEmpty {
                let otherGroup = AppGroup(title: "Other", apps: utilityApps)
                self.groups = [otherGroup]

                let otherGroupDisplayOrder = systemApps.count
                if let groupId = self.dbManager.saveGroup(otherGroup, displayOrder: otherGroupDisplayOrder) {
                    self.groupIdMap[otherGroup.id] = groupId

                    for (index, app) in utilityApps.enumerated() {
                        _ = self.dbManager.saveApplication(app, groupId: groupId, displayOrder: index)
                    }
                }
            }

            var currentIndex = 0
            for app in systemApps {
                _ = self.dbManager.saveApplication(app, groupId: nil, displayOrder: currentIndex)
                currentIndex += 1
            }

            if !utilityApps.isEmpty {
                currentIndex += 1
            }

            for app in otherApps {
                _ = self.dbManager.saveApplication(app, groupId: nil, displayOrder: currentIndex)
                currentIndex += 1
            }

            self.launchpadItems = systemApps.map { LaunchpadItem.app($0) }
            if !utilityApps.isEmpty {
                self.launchpadItems.append(.folder(self.groups[0]))
            }
            self.launchpadItems.append(contentsOf: otherApps.map { LaunchpadItem.app($0) })

            self.isLoading = false

            IconCacheService.shared.preloadIcons(for: self.allAppsIncludingGroups())
        }
    }

    func validateAndSyncApps() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            var discoveredApps: [AppInfo] = []
            let appDirectories = [
                Constants.Paths.applicationsDirectory,
                Constants.Paths.utilitiesDirectory,
                Constants.Paths.systemApplicationsDirectory,
                Constants.Paths.userApplicationsDirectory
            ]

            for directory in appDirectories {
                discoveredApps.append(contentsOf: self.scanDirectory(directory))
            }

            let currentApps = self.uniqueAppsByBundleIdentifier(discoveredApps)

            let savedApps = self.dbManager.loadAllApplications()
            let savedBundleIds = Set(savedApps.map { $0.bundleIdentifier })
            let currentBundleIds = Set(currentApps.map { $0.bundleIdentifier })

            for app in savedApps {
                if !FileManager.default.fileExists(atPath: app.url.path) {
                    _ = self.dbManager.deleteApplication(bundleIdentifier: app.bundleIdentifier)

                    DispatchQueue.main.async {
                        self.apps.removeAll { $0.bundleIdentifier == app.bundleIdentifier }

                        for group in self.groups {
                            group.apps.removeAll { $0.bundleIdentifier == app.bundleIdentifier }
                        }

                        self.refreshLaunchpadItems()
                    }
                }
            }

            let newBundleIds = currentBundleIds.subtracting(savedBundleIds)
            if !newBundleIds.isEmpty {
                let newApps = currentApps.filter { newBundleIds.contains($0.bundleIdentifier) }

                var systemApps: [AppInfo] = []
                var utilityApps: [AppInfo] = []
                var otherApps: [AppInfo] = []

                for app in newApps {
                    if app.url.path.hasPrefix("/System/") ||
                       app.url.path.hasPrefix("/Applications/Utilities/") ||
                       app.bundleIdentifier.hasPrefix("com.apple.") {
                        if app.url.path.contains("/Applications/Utilities/") {
                            utilityApps.append(app)
                        } else {
                            systemApps.append(app)
                        }
                    } else {
                        otherApps.append(app)
                    }
                }

                DispatchQueue.main.async {
                    if !utilityApps.isEmpty {
                        if let otherGroup = self.groups.first(where: { $0.title == "Other" }) {
                            for app in utilityApps {
                                self.addAppToGroup(app, group: otherGroup)
                            }
                        } else {
                            let otherGroup = AppGroup(title: "Other", apps: utilityApps)
                            self.groups.append(otherGroup)

                            let displayOrder = self.apps.count
                            if let groupId = self.dbManager.saveGroup(otherGroup, displayOrder: displayOrder) {
                                self.groupIdMap[otherGroup.id] = groupId
                                for (index, app) in utilityApps.enumerated() {
                                    _ = self.dbManager.saveApplication(app, groupId: groupId, displayOrder: index)
                                }
                            }

                            self.launchpadItems.insert(.folder(otherGroup), at: displayOrder)
                        }
                    }

                    for app in systemApps.reversed() {
                        self.apps.insert(app, at: 0)
                        self.launchpadItems.insert(.app(app), at: 0)
                        _ = self.dbManager.saveApplication(app, groupId: nil, displayOrder: 0)
                    }

                    for app in otherApps {
                        self.apps.append(app)
                        self.launchpadItems.append(.app(app))
                        let displayOrder = self.launchpadItems.count - 1
                        _ = self.dbManager.saveApplication(app, groupId: nil, displayOrder: displayOrder)
                    }

                    self.saveDisplayOrder()
                    self.refreshLaunchpadItems()

                    IconCacheService.shared.preloadIcons(for: newApps)
                }
            }
        }
    }

    private func uniqueAppsByBundleIdentifier(_ apps: [AppInfo]) -> [AppInfo] {
        var seen = Set<String>()
        var unique: [AppInfo] = []
        unique.reserveCapacity(apps.count)

        for app in apps {
            if seen.insert(app.bundleIdentifier).inserted {
                unique.append(app)
            }
        }

        return unique
    }

    private func scanDirectory(_ path: String) -> [AppInfo] {
        var apps: [AppInfo] = []
        let fileManager = FileManager.default

        guard let enumerator = fileManager.enumerator(at: URL(fileURLWithPath: path),
                                                      includingPropertiesForKeys: [.isApplicationKey, .nameKey],
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return apps
        }

        while let url = enumerator.nextObject() as? URL {
            do {
                let resourceValues = try url.resourceValues(forKeys: [.isApplicationKey, .nameKey])

                if resourceValues.isApplication == true {
                    if let appInfo = createAppInfo(from: url) {
                        apps.append(appInfo)
                    }
                }
            } catch {
                continue
            }
        }

        return apps
    }

    private func createAppInfo(from url: URL) -> AppInfo? {
        guard let bundle = Bundle(url: url),
              let bundleIdentifier = bundle.bundleIdentifier,
              let appName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
                            bundle.object(forInfoDictionaryKey: "CFBundleName") as? String else {
            return nil
        }

        let icon = workspace.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)

        let isDeletable = isAppDeletable(url: url, bundleIdentifier: bundleIdentifier)

        let categoryName = resolveCategory(for: url, bundle: bundle)

        let appInfo = AppInfo(
            name: appName,
            bundleIdentifier: bundleIdentifier,
            url: url,
            icon: icon,
            category: categoryName,
            isDeletable: isDeletable
        )

        return appInfo
    }

    private func isAppDeletable(url: URL, bundleIdentifier: String) -> Bool {
        let urlString = url.path

        if urlString.hasPrefix("/System/") ||
           urlString.contains("/Applications/Utilities/") {
            return false
        }

        if bundleIdentifier.hasPrefix("com.apple.") {
            return false
        }

        if urlString.hasPrefix("/Applications/") {
            return true
        }

        if urlString.contains("/Users/") {
            return true
        }

        return false
    }

    func launchApp(_ app: AppInfo) {
        workspace.open(app.url)
    }

    func createGroup(title: String, apps: [AppInfo] = []) -> Result<AppGroup, GroupCreationError> {
        let group = AppGroup(title: title, apps: apps)
        groups.append(group)

        let displayOrder = groups.count - 1
        if let groupId = dbManager.saveGroup(group, displayOrder: displayOrder) {
            groupIdMap[group.id] = groupId
        }

        return .success(group)
    }

    func deleteGroup(_ group: AppGroup) {
        groups.removeAll { $0.id == group.id }

        launchpadItems.removeAll { item in
            if case .folder(let candidate) = item {
                return candidate.id == group.id
            }
            return false
        }

        if let groupId = groupIdMap[group.id] {
            _ = dbManager.deleteGroup(id: groupId)
            groupIdMap.removeValue(forKey: group.id)
        }

        refreshLaunchpadItems()
        saveDisplayOrder()
    }

    func updateGroupTitle(_ group: AppGroup, title: String) {
        group.title = title

        if let groupId = groupIdMap[group.id] {
            _ = dbManager.updateGroup(id: groupId, name: title)
        }
    }

    func addAppToGroup(_ app: AppInfo, group: AppGroup) {
        group.addApp(app)
        apps.removeAll { $0.id == app.id }
        updateLaunchpadItems()

        if let groupId = groupIdMap[group.id] {
            let displayOrder = group.apps.count - 1
            _ = dbManager.updateApplicationGroup(bundleIdentifier: app.bundleIdentifier, groupId: groupId, displayOrder: displayOrder)
        }

        saveDisplayOrder()
    }

    func removeAppFromGroup(_ app: AppInfo, group: AppGroup) {
        group.removeApp(app)

        _ = dbManager.updateApplicationGroup(bundleIdentifier: app.bundleIdentifier, groupId: nil, displayOrder: apps.count)

        if group.apps.isEmpty {
            deleteGroup(group)
        } else {
            refreshLaunchpadItems()
            saveDisplayOrder()
        }
    }

    func moveApp(from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex >= 0, sourceIndex < apps.count,
              destinationIndex >= 0, destinationIndex <= apps.count,
              sourceIndex != destinationIndex else {
            return
        }

        let app = apps.remove(at: sourceIndex)
        let adjustedDestination = destinationIndex > sourceIndex ? destinationIndex - 1 : destinationIndex
        apps.insert(app, at: adjustedDestination)
    }

    func reorderLaunchpadItem(_ item: LaunchpadItem, from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex >= 0, sourceIndex < launchpadItems.count else { return }

        let boundedDestination = max(0, min(destinationIndex, launchpadItems.count))
        guard sourceIndex != boundedDestination else { return }

        let removedItem = launchpadItems.remove(at: sourceIndex)
        launchpadItems.insert(removedItem, at: boundedDestination)

        apps = launchpadItems.compactMap { launchpadItem in
            if case .app(let app) = launchpadItem {
                return app
            }
            return nil
        }

        groups = launchpadItems.compactMap { launchpadItem in
            if case .folder(let group) = launchpadItem {
                return group
            }
            return nil
        }

        saveDisplayOrder()
    }

    func saveDisplayOrder() {
        for (index, item) in launchpadItems.enumerated() {
            switch item {
            case .app(let app):
                _ = dbManager.updateApplicationGroup(bundleIdentifier: app.bundleIdentifier,
                                                     groupId: nil,
                                                     displayOrder: index)
            case .folder(let group):
                if let groupId = groupIdMap[group.id] {
                    _ = dbManager.updateGroupDisplayOrder(id: groupId, displayOrder: index)
                }
            }
        }

        for group in groups {
            guard let groupId = groupIdMap[group.id] else { continue }
            for (index, app) in group.apps.enumerated() {
                _ = dbManager.updateApplicationGroup(bundleIdentifier: app.bundleIdentifier,
                                                     groupId: groupId,
                                                     displayOrder: index)
            }
        }
    }

    func getAppIndex(_ app: AppInfo) -> Int? {
        return apps.firstIndex(of: app)
    }

    func createGroupFromApps(_ primaryApp: AppInfo, _ secondaryApp: AppInfo, insertIndex: Int) -> Result<AppGroup, GroupCreationError> {
        let groupTitle = secondaryApp.category ?? "Untitled Group"
        let group = AppGroup(title: groupTitle, apps: [primaryApp, secondaryApp])

        var insertionIndex = insertIndex

        if let primaryIndex = indexOfLaunchpadItem(for: primaryApp) {
            launchpadItems.remove(at: primaryIndex)
            if primaryIndex < insertionIndex {
                insertionIndex -= 1
            }
        }

        if let targetIndex = indexOfLaunchpadItem(for: secondaryApp) {
            launchpadItems.remove(at: targetIndex)
            insertionIndex = targetIndex
        }

        launchpadItems.insert(.folder(group), at: min(max(0, insertionIndex), launchpadItems.count))

        groups.append(group)

        removeApp(primaryApp)
        removeApp(secondaryApp)

        refreshLaunchpadItems()

        let displayOrder = groups.count - 1
        if let groupId = dbManager.saveGroup(group, displayOrder: displayOrder) {
            groupIdMap[group.id] = groupId

            _ = dbManager.updateApplicationGroup(bundleIdentifier: primaryApp.bundleIdentifier, groupId: groupId, displayOrder: 0)
            _ = dbManager.updateApplicationGroup(bundleIdentifier: secondaryApp.bundleIdentifier, groupId: groupId, displayOrder: 1)
        }

        saveDisplayOrder()

        return .success(group)
    }

    func findGroup(containing app: AppInfo) -> AppGroup? {
        return groups.first { group in
            group.apps.contains(app)
        }
    }

    func allAppsIncludingGroups() -> [AppInfo] {
        let groupedApps = groups.flatMap { $0.apps }
        return apps + groupedApps
    }

    func deleteApp(_ app: AppInfo) -> Bool {
        guard app.isDeletable else {
            return false
        }

        do {
            try FileManager.default.trashItem(at: app.url, resultingItemURL: nil)

            DispatchQueue.main.async {
                self.apps.removeAll { $0 == app }
                self.removeTopLevelApp(app)
                self.refreshLaunchpadItems()
            }

            return true
        } catch {
            Logger.shared.logError("Failed to delete app \(app.name): \(error)")
            return false
        }
    }

    func updateLaunchpadItems() {
        refreshLaunchpadItems()
    }
}

extension AppManager {
    func indexOfLaunchpadItem(for app: AppInfo) -> Int? {
        launchpadItems.firstIndex { item in
            if case .app(let candidate) = item {
                return candidate == app
            }
            return false
        }
    }

    func indexOfLaunchpadItem(for group: AppGroup) -> Int? {
        launchpadItems.firstIndex { item in
            if case .folder(let candidate) = item {
                return candidate.id == group.id
            }
            return false
        }
    }

    func removeTopLevelApp(_ app: AppInfo) {
        launchpadItems.removeAll { item in
            if case .app(let candidate) = item {
                return candidate == app
            }
            return false
        }
    }

    func insertTopLevelApp(_ app: AppInfo, at index: Int) {
        if !apps.contains(app) {
            apps.append(app)
        }

        let boundedIndex = max(0, min(index, launchpadItems.count))
        launchpadItems.insert(.app(app), at: boundedIndex)
        refreshLaunchpadItems()

        saveDisplayOrder()
    }

    func refreshLaunchpadItems() {
        var refreshed: [LaunchpadItem] = []

        for item in launchpadItems {
            switch item {
            case .app(let app):
                if apps.contains(app) {
                    refreshed.append(.app(app))
                }
            case .folder(let group):
                if let actual = groups.first(where: { $0.id == group.id }) {
                    refreshed.append(.folder(actual))
                }
            }
        }

        launchpadItems = refreshed
    }
}

private extension AppManager {
    func resolveCategory(for url: URL, bundle: Bundle) -> String? {
        if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) {
            if let localizedName = MDItemCopyAttribute(mdItem, AppManager.appStoreCategoryKey) as? String,
               !localizedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return localizedName
            }

            if let identifier = MDItemCopyAttribute(mdItem, AppManager.appStoreCategoryTypeKey) as? String,
               !identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return identifier
            }
        }

        if let identifier = bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String,
           !identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return identifier
        }

        return nil
    }

    func removeApp(_ app: AppInfo) {
        apps.removeAll { $0 == app }
    }

    static let appStoreCategoryKey: CFString = "kMDItemAppStoreCategory" as CFString
    static let appStoreCategoryTypeKey: CFString = "kMDItemAppStoreCategoryType" as CFString
}

enum GroupCreationError: LocalizedError {
    case limitReached(maxGroups: Int)

    var errorDescription: String? {
        switch self {
        case .limitReached(let maxGroups):
            if maxGroups == 3 {
                return "You have reached the maximum number of groups (\(maxGroups)) for the Free tier. Please upgrade to Pro for unlimited groups."
            } else {
                return "You have reached the maximum number of groups (\(maxGroups))."
            }
        }
    }
}
