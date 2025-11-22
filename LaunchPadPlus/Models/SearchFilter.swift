import Foundation

struct SearchFilter {
    var query: String = ""

    func matches(_ app: AppInfo) -> Bool {
        guard !query.isEmpty else { return true }
        return app.name.localizedCaseInsensitiveContains(query)
    }

    func sort(_ apps: [AppInfo]) -> [AppInfo] {
        guard !query.isEmpty else { return apps }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
