import Foundation
import SQLite3
import Security
import Observation

struct Secret: Codable {
    var password = ""
    var clientID = ""
    var clientSecret = ""
    var refresh = ""
}

enum LocalProfile {
    // A review install must never poll, replace or remove a preview user's data.
    static let review = Bundle.main.object(forInfoDictionaryKey:"VolleyReviewProfile") as? Bool == true
    static var service: String { review ? "app.volley.mail.review" : "app.volley.mail" }
    static var directory: String { review ? "Volley/GoogleReview" : "Volley" }
}

@MainActor @Observable final class CredentialIssues {
    static let shared = CredentialIssues()
    private(set) var pending = Set<String>()
    func change(_ id:String, blocked:Bool) {
        if blocked { pending.insert(id) } else { pending.remove(id) }
    }
}

enum Vault {
    // macOS's file-based login keychain can still display an ACL dialog when
    // only kSecUseAuthenticationUI is specified. Serialize the legacy switch
    // across the app and restore the prior value, even when the call fails.
    private static let gate = NSLock()
    private static var paused = Set<String>()
    static let advice = "Keychain access paused. Open Settings → Accounts to restore access."

    static func withoutPrompts<T>(_ operation:() throws -> T) throws -> T {
        var previous = DarwinBoolean(false)
        guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            throw VolleyError.problem("Keychain unavailable. Unlock your Mac and try again.")
        }
        defer { _ = SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return try operation()
    }

    private static func setPaused(_ id:String,_ value:Bool) {
        guard paused.contains(id) != value else { return }
        if value { paused.insert(id) } else { paused.remove(id) }
        DispatchQueue.main.async { CredentialIssues.shared.change(id,blocked:value) }
    }

    // Only the explicit Restore action in Accounts may request system UI.
    static func perform(_ id:String, restoring:Bool = false, operation:() -> OSStatus) throws -> OSStatus {
        gate.lock()
        defer { gate.unlock() }
        guard restoring || !paused.contains(id) else { throw VolleyError.problem(advice) }
        let code = restoring ? operation() : try withoutPrompts(operation)
        if [errSecInteractionNotAllowed,errSecAuthFailed,errSecUserCanceled,errSecInteractionRequired].contains(code) {
            setPaused(id,true)
            throw VolleyError.problem(advice)
        }
        if code == errSecSuccess || code == errSecItemNotFound { setPaused(id,false) }
        return code
    }

    private static func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: LocalProfile.service,
         kSecAttrAccount as String: id]
    }

    static func read(_ id: String) throws -> Secret {
        guard let value = try optional(id) else { throw VolleyError.problem("Keychain entry missing. Reconnect this account.") }
        return value
    }
    static func optional(_ id: String) throws -> Secret? {
        try lookup(id,restoring:false)
    }
    static func restore(_ id:String) throws {
        guard try lookup(id,restoring:true) != nil else {
            throw VolleyError.problem("Keychain entry missing. Reconnect this account.")
        }
    }
    private static func lookup(_ id:String,restoring:Bool) throws -> Secret? {
        var q = query(id)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = try perform(id,restoring:restoring) { SecItemCopyMatching(q as CFDictionary, &result) }
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw VolleyError.problem("Keychain access failed. Reconnect this account.")
        }
        return try JSONDecoder().decode(Secret.self, from: data)
    }
    static func store(_ value: Secret, for id: String) throws {
        let data = try JSONEncoder().encode(value)
        let code = try perform(id) {
            var q = query(id)
            let result = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            guard result == errSecItemNotFound else { return result }
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            return SecItemAdd(q as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw VolleyError.problem("Couldn’t save credentials in Keychain.") }
    }
    static func remove(_ id: String) throws {
        let code = try perform(id) { SecItemDelete(query(id) as CFDictionary) }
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
        let folder = URL.applicationSupportDirectory.appending(path: LocalProfile.directory, directoryHint: .isDirectory)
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
