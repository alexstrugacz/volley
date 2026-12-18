import Foundation
import SQLite3
import Security

struct Secret: Codable {
    var password = ""
    var clientID = ""
    var clientSecret = ""
    var refresh = ""
}

enum Vault {
    private static func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.volley.mail",
         kSecAttrAccount as String: id]
    }
    static func read(_ id: String) throws -> Secret {
        guard let value = try optional(id) else { throw VolleyError.problem("Keychain entry missing. Reconnect this account.") }
        return value
    }
    static func optional(_ id: String) throws -> Secret? {
        var q = query(id)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data else { throw VolleyError.problem("Keychain access failed. Reconnect this account.") }
        return try JSONDecoder().decode(Secret.self, from: data)
    }
    static func store(_ value: Secret, for id: String) throws {
        let data = try JSONEncoder().encode(value)
        var q = query(id)
        var code = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if code == errSecItemNotFound {
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            code = SecItemAdd(q as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw VolleyError.problem("Couldn’t save credentials in Keychain.") }
    }
    static func remove(_ id: String) throws {
        let code = SecItemDelete(query(id) as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else { throw VolleyError.problem("Couldn’t delete credentials from Keychain.") }
    }
}

final class Cache {
    private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private var error: VolleyError { .problem("Local mailbox error: " + String(cString: sqlite3_errmsg(db))) }

    init(path: String) throws {
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw error }
        try exec("""
        PRAGMA secure_delete = ON;
        PRAGMA busy_timeout = 3000;
        CREATE TABLE IF NOT EXISTS objects (id TEXT PRIMARY KEY, value BLOB NOT NULL);
        """)
    }
    static func local() throws -> Cache {
        let folder = URL.applicationSupportDirectory.appending(path: "Volley", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return try Cache(path: folder.appending(path: "mail.sqlite").path)
    }
    deinit { sqlite3_close(db) }
    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error }
    }
    func load() throws -> (Preferences, [Letter]) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id,value FROM objects WHERE id='settings' OR json_extract(CAST(value AS TEXT),'$.event') IS NOT NULL", -1, &statement, nil) == SQLITE_OK else { throw error }
        defer { sqlite3_finalize(statement) }
        var prefs = Preferences(), mail: [Letter] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW, let buffer = sqlite3_column_blob(statement, 1) else { throw error }
            let data = Data(bytes: buffer, count: Int(sqlite3_column_bytes(statement, 1)))
            if String(cString: sqlite3_column_text(statement, 0)) == "settings" {
                prefs = try JSONDecoder().decode(Preferences.self, from: data)
            } else { mail.append(try JSONDecoder().decode(Letter.self, from: data).trackedCopy) }
        }
        return (prefs, mail.sorted { $0.date > $1.date })
    }
    func save(_ prefs: Preferences, changed: [Letter] = [], deleted: [String] = []) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO objects VALUES (?,?)", -1, &statement, nil) == SQLITE_OK else { throw error }
            defer { sqlite3_finalize(statement) }
            func set(_ id: String, _ data: Data) throws {
                sqlite3_reset(statement)
                sqlite3_bind_text(statement, 1, id, -1, transient)
                _ = data.withUnsafeBytes { sqlite3_bind_blob(statement, 2, $0.baseAddress, Int32(data.count), transient) }
                guard sqlite3_step(statement) == SQLITE_DONE else { throw error }
            }
            try set("settings", JSONEncoder().encode(prefs))
            for mail in changed where mail.outgoing && mail.event != nil { try set(mail.id, JSONEncoder().encode(mail.trackedCopy)) }
            for id in deleted {
                var remove: OpaquePointer?
                guard sqlite3_prepare_v2(db, "DELETE FROM objects WHERE id=?", -1, &remove, nil) == SQLITE_OK else { throw error }
                defer { sqlite3_finalize(remove) }
                sqlite3_bind_text(remove, 1, id, -1, transient)
                guard sqlite3_step(remove) == SQLITE_DONE else { throw error }
            }
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    func insertFromChrome(_ mail:Letter) throws {
        // A second process must never replace the running app's settings snapshot.
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,"INSERT INTO objects VALUES (?,?)",-1,&stmt,nil) == SQLITE_OK else { throw error }
        defer { sqlite3_finalize(stmt) }
        let bytes = try JSONEncoder().encode(mail.trackedCopy)
        sqlite3_bind_text(stmt,1,mail.id,-1,transient)
        _ = bytes.withUnsafeBytes { sqlite3_bind_blob(stmt,2,$0.baseAddress,Int32(bytes.count),transient) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw error }
    }
}
