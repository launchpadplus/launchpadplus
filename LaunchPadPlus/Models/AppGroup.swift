import Foundation
import Combine

class AppGroup: ObservableObject, Identifiable, Codable {
    let id = UUID()
    @Published var title: String
    @Published var apps: [AppInfo]
    @Published var isEditing: Bool = false

    init(title: String, apps: [AppInfo] = []) {
        self.title = title
        self.apps = apps
    }

    func addApp(_ app: AppInfo) {
        if !apps.contains(app) {
            apps.append(app)
        }
    }

    func removeApp(_ app: AppInfo) {
        apps.removeAll { $0 == app }
    }

    func moveApp(from source: IndexSet, to destination: Int) {
        var tempApps = apps
        tempApps.move(fromOffsets: source, toOffset: destination)
        apps = tempApps
    }

    enum CodingKeys: String, CodingKey {
        case title, apps
    }

    required init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        apps = try container.decode([AppInfo].self, forKey: .apps)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(apps, forKey: .apps)
    }
}
