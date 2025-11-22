import Foundation

enum LaunchpadItem: Identifiable, Hashable {
    case app(AppInfo)
    case folder(AppGroup)

    var id: UUID {
        switch self {
        case .app(let appInfo):
            return appInfo.id
        case .folder(let appGroup):
            return appGroup.id
        }
    }

    var name: String {
        switch self {
        case .app(let appInfo):
            return appInfo.name
        case .folder(let appGroup):
            return appGroup.title
        }
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: LaunchpadItem, rhs: LaunchpadItem) -> Bool {
        return lhs.id == rhs.id
    }
}
