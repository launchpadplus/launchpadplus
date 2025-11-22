import Foundation
import AppKit

struct AppInfo: Identifiable, Hashable, Codable {
    let id = UUID()
    let name: String
    let bundleIdentifier: String
    let url: URL
    let icon: NSImage?
    var category: String?
    let isHidden: Bool
    let isDeletable: Bool

    init(name: String, bundleIdentifier: String, url: URL, icon: NSImage? = nil, category: String? = nil, isHidden: Bool = false, isDeletable: Bool = false) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.url = url
        self.icon = icon
        self.category = category
        self.isHidden = isHidden
        self.isDeletable = isDeletable
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleIdentifier)
    }

    static func == (lhs: AppInfo, rhs: AppInfo) -> Bool {
        return lhs.bundleIdentifier == rhs.bundleIdentifier
    }

    enum CodingKeys: String, CodingKey {
        case name, bundleIdentifier, url, category, isHidden, isDeletable
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        bundleIdentifier = try container.decode(String.self, forKey: .bundleIdentifier)
        url = try container.decode(URL.self, forKey: .url)
        category = try container.decodeIfPresent(String.self, forKey: .category)
        isHidden = try container.decode(Bool.self, forKey: .isHidden)
        isDeletable = try container.decodeIfPresent(Bool.self, forKey: .isDeletable) ?? false
        icon = nil
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
        try container.encode(url, forKey: .url)
        try container.encodeIfPresent(category, forKey: .category)
        try container.encode(isHidden, forKey: .isHidden)
        try container.encode(isDeletable, forKey: .isDeletable)
    }
}
