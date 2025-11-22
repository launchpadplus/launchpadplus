import Foundation
import SQLite3
class DatabaseManager {
    static let shared = DatabaseManager()
    private var db: OpaquePointer?
    private let dbQueue = DispatchQueue(label: "net.launchpadplus.database", qos: .userInitiated)
    private init() {
        sqlite3_open(":memory:", &db)
        initializeSchema()
    }
    deinit {
        sqlite3_close(db)
    }
    private func initializeSchema() {
        let schema = """
        CREATE TABLE groups (id INTEGER PRIMARY KEY, name TEXT, display_order INTEGER);
        CREATE TABLE applications (id INTEGER PRIMARY KEY, bundle_identifier TEXT UNIQUE, name TEXT, path TEXT, group_id INTEGER, display_order INTEGER, is_hidden INTEGER, is_deletable INTEGER, category TEXT);
        """
        var error: UnsafeMutablePointer<CChar>?
        sqlite3_exec(db, schema, nil, nil, &error)
        sqlite3_free(error)
    }
    func saveGroup(_ group: AppGroup, displayOrder: Int) -> Int64? {
        return dbQueue.sync {
            let sql = "INSERT INTO groups (name, display_order) VALUES (?, ?)"
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                sqlite3_bind_text(statement, 1, (group.title as NSString).utf8String, -1, nil)
                sqlite3_bind_int(statement, 2, Int32(displayOrder))
                if sqlite3_step(statement) == SQLITE_DONE {
                    let groupId = sqlite3_last_insert_rowid(db)
                    sqlite3_finalize(statement)
                    return groupId
                }
            }
            sqlite3_finalize(statement)
            return nil
        }
    }
    func updateGroup(id: Int64, name: String) -> Bool {
        return dbQueue.sync {
            let sql = "UPDATE groups SET name = ? WHERE id = ?"
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                sqlite3_bind_text(statement, 1, (name as NSString).utf8String, -1, nil)
                sqlite3_bind_int64(statement, 2, id)
                let success = sqlite3_step(statement) == SQLITE_DONE
                sqlite3_finalize(statement)
                return success
            }
            sqlite3_finalize(statement)
            return false
        }
    }
    func updateGroupDisplayOrder(id: Int64, displayOrder: Int) -> Bool {
        return dbQueue.sync {
            let sql = "UPDATE groups SET display_order = ? WHERE id = ?"
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                sqlite3_bind_int(statement, 1, Int32(displayOrder))
                sqlite3_bind_int64(statement, 2, id)
                let success = sqlite3_step(statement) == SQLITE_DONE
                sqlite3_finalize(statement)
                return success
            }
            sqlite3_finalize(statement)
            return false
        }
    }
    func deleteGroup(id: Int64) -> Bool {
        return dbQueue.sync {
            let sql = "DELETE FROM groups WHERE id = ?"
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                sqlite3_bind_int64(statement, 1, id)
                let success = sqlite3_step(statement) == SQLITE_DONE
                sqlite3_finalize(statement)
                return success
            }
            sqlite3_finalize(statement)
            return false
        }
    }
    func loadAllGroups() -> [(id: Int64, name: String, displayOrder: Int)] {
        return dbQueue.sync {
            let sql = "SELECT id, name, display_order FROM groups ORDER BY display_order"
            var groups: [(Int64, String, Int)] = []
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                while sqlite3_step(statement) == SQLITE_ROW {
                    let id = sqlite3_column_int64(statement, 0)
                    let name = String(cString: sqlite3_column_text(statement, 1))
                    let displayOrder = Int(sqlite3_column_int(statement, 2))
                    groups.append((id, name, displayOrder))
                }
            }
            sqlite3_finalize(statement)
            return groups
        }
    }
    func saveApplication(_ app: AppInfo, groupId: Int64?, displayOrder: Int) -> Int64? {
        return dbQueue.sync {
            let sql = """
                INSERT OR REPLACE INTO applications
                (bundle_identifier, name, path, group_id, display_order, is_hidden, is_deletable, category)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                sqlite3_bind_text(statement, 1, (app.bundleIdentifier as NSString).utf8String, -1, nil)
                sqlite3_bind_text(statement, 2, (app.name as NSString).utf8String, -1, nil)
                sqlite3_bind_text(statement, 3, (app.url.path as NSString).utf8String, -1, nil)
                if let groupId = groupId {
                    sqlite3_bind_int64(statement, 4, groupId)
                } else {
                    sqlite3_bind_null(statement, 4)
                }
                sqlite3_bind_int(statement, 5, Int32(displayOrder))
                sqlite3_bind_int(statement, 6, app.isHidden ? 1 : 0)
                sqlite3_bind_int(statement, 7, app.isDeletable ? 1 : 0)
                if let category = app.category {
                    sqlite3_bind_text(statement, 8, (category as NSString).utf8String, -1, nil)
                } else {
                    sqlite3_bind_null(statement, 8)
                }
                if sqlite3_step(statement) == SQLITE_DONE {
                    let appId = sqlite3_last_insert_rowid(db)
                    sqlite3_finalize(statement)
                    return appId
                }
            }
            sqlite3_finalize(statement)
            return nil
        }
    }
    func updateApplicationGroup(bundleIdentifier: String, groupId: Int64?, displayOrder: Int) -> Bool {
        return dbQueue.sync {
            let sql = "UPDATE applications SET group_id = ?, display_order = ? WHERE bundle_identifier = ?"
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                if let groupId = groupId {
                    sqlite3_bind_int64(statement, 1, groupId)
                } else {
                    sqlite3_bind_null(statement, 1)
                }
                sqlite3_bind_int(statement, 2, Int32(displayOrder))
                sqlite3_bind_text(statement, 3, (bundleIdentifier as NSString).utf8String, -1, nil)
                let success = sqlite3_step(statement) == SQLITE_DONE
                sqlite3_finalize(statement)
                return success
            }
            sqlite3_finalize(statement)
            return false
        }
    }
    func deleteApplication(bundleIdentifier: String) -> Bool {
        return dbQueue.sync {
            let sql = "DELETE FROM applications WHERE bundle_identifier = ?"
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                sqlite3_bind_text(statement, 1, (bundleIdentifier as NSString).utf8String, -1, nil)
                let success = sqlite3_step(statement) == SQLITE_DONE
                sqlite3_finalize(statement)
                return success
            }
            sqlite3_finalize(statement)
            return false
        }
    }
    func loadApplications(groupId: Int64?) -> [AppInfo] {
        return dbQueue.sync {
            var sql: String
            if groupId != nil {
                sql = "SELECT bundle_identifier, name, path, is_hidden, is_deletable, category FROM applications WHERE group_id = ? ORDER BY display_order"
            } else {
                sql = "SELECT bundle_identifier, name, path, is_hidden, is_deletable, category FROM applications WHERE group_id IS NULL ORDER BY display_order"
            }
            var apps: [AppInfo] = []
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                if let groupId = groupId {
                    sqlite3_bind_int64(statement, 1, groupId)
                }
                while sqlite3_step(statement) == SQLITE_ROW {
                    let bundleId = String(cString: sqlite3_column_text(statement, 0))
                    let name = String(cString: sqlite3_column_text(statement, 1))
                    let path = String(cString: sqlite3_column_text(statement, 2))
                    let isHidden = sqlite3_column_int(statement, 3) == 1
                    let isDeletable = sqlite3_column_int(statement, 4) == 1
                    let category = sqlite3_column_text(statement, 5) != nil ? String(cString: sqlite3_column_text(statement, 5)) : nil
                    let app = AppInfo(
                        name: name,
                        bundleIdentifier: bundleId,
                        url: URL(fileURLWithPath: path),
                        category: category,
                        isHidden: isHidden,
                        isDeletable: isDeletable
                    )
                    apps.append(app)
                }
            }
            sqlite3_finalize(statement)
            return apps
        }
    }
    func loadApplicationsWithDisplayOrder(groupId: Int64?) -> [(app: AppInfo, displayOrder: Int)] {
        return dbQueue.sync {
            var sql: String
            if groupId != nil {
                sql = "SELECT bundle_identifier, name, path, is_hidden, is_deletable, category, display_order FROM applications WHERE group_id = ? ORDER BY display_order"
            } else {
                sql = "SELECT bundle_identifier, name, path, is_hidden, is_deletable, category, display_order FROM applications WHERE group_id IS NULL ORDER BY display_order"
            }
            var appsWithOrder: [(AppInfo, Int)] = []
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                if let groupId = groupId {
                    sqlite3_bind_int64(statement, 1, groupId)
                }
                while sqlite3_step(statement) == SQLITE_ROW {
                    let bundleId = String(cString: sqlite3_column_text(statement, 0))
                    let name = String(cString: sqlite3_column_text(statement, 1))
                    let path = String(cString: sqlite3_column_text(statement, 2))
                    let isHidden = sqlite3_column_int(statement, 3) == 1
                    let isDeletable = sqlite3_column_int(statement, 4) == 1
                    let category = sqlite3_column_text(statement, 5) != nil ? String(cString: sqlite3_column_text(statement, 5)) : nil
                    let displayOrder = Int(sqlite3_column_int(statement, 6))
                    let app = AppInfo(
                        name: name,
                        bundleIdentifier: bundleId,
                        url: URL(fileURLWithPath: path),
                        category: category,
                        isHidden: isHidden,
                        isDeletable: isDeletable
                    )
                    appsWithOrder.append((app, displayOrder))
                }
            }
            sqlite3_finalize(statement)
            return appsWithOrder
        }
    }
    func loadAllApplications() -> [AppInfo] {
        return dbQueue.sync {
            let sql = "SELECT bundle_identifier, name, path, is_hidden, is_deletable, category FROM applications ORDER BY display_order"
            var apps: [AppInfo] = []
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                while sqlite3_step(statement) == SQLITE_ROW {
                    let bundleId = String(cString: sqlite3_column_text(statement, 0))
                    let name = String(cString: sqlite3_column_text(statement, 1))
                    let path = String(cString: sqlite3_column_text(statement, 2))
                    let isHidden = sqlite3_column_int(statement, 3) == 1
                    let isDeletable = sqlite3_column_int(statement, 4) == 1
                    let category = sqlite3_column_text(statement, 5) != nil ? String(cString: sqlite3_column_text(statement, 5)) : nil
                    let app = AppInfo(
                        name: name,
                        bundleIdentifier: bundleId,
                        url: URL(fileURLWithPath: path),
                        category: category,
                        isHidden: isHidden,
                        isDeletable: isDeletable
                    )
                    apps.append(app)
                }
            }
            sqlite3_finalize(statement)
            return apps
        }
    }
    func saveIconCache(bundleIdentifier: String, size: CGSize, fileName: String) -> Bool {
        return true
    }
    func getIconCacheFileName(bundleIdentifier: String, size: CGSize) -> String? {
        return nil
    }
    func hasSavedData() -> Bool {
        return dbQueue.sync {
            let sql = "SELECT COUNT(*) FROM groups"
            var statement: OpaquePointer?
            var count = 0
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                if sqlite3_step(statement) == SQLITE_ROW {
                    count = Int(sqlite3_column_int(statement, 0))
                }
            }
            sqlite3_finalize(statement)
            return count > 0
        }
    }
    func updateDisplayOrders(groupId: Int64?, apps: [AppInfo]) {
        dbQueue.sync {
            let sql = "UPDATE applications SET group_id = ?, display_order = ? WHERE bundle_identifier = ?"
            for (index, app) in apps.enumerated() {
                var statement: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
                    if let groupId = groupId {
                        sqlite3_bind_int64(statement, 1, groupId)
                    } else {
                        sqlite3_bind_null(statement, 1)
                    }
                    sqlite3_bind_int(statement, 2, Int32(index))
                    sqlite3_bind_text(statement, 3, (app.bundleIdentifier as NSString).utf8String, -1, nil)
                    sqlite3_step(statement)
                    sqlite3_finalize(statement)
                }
            }
        }
    }
}
