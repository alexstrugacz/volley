import Foundation
import CryptoKit

struct Review: Codable {
    let sender: String
    let recipient: String
    let senderState: String
    let recipientState: String
    let provider: String
    let validUntil: Date
    let evidence: String
    let permitsNoNotice: Bool
    static func load() -> [Review] {
        let url = URL.applicationSupportDirectory.appending(path: "Volley/reviewed.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? decoder.decode([Review].self, from: data)) ?? []
    }
}

enum Tracking {
    static let vaultID = "worker"
    static let hosted = URL(string:"https://volley-tracking.alexstrugacz293399.chatgpt.site")!
    static let hostedID = "volley-hosted-v3"
    static let consentRequired = "No verified permission for this recipient"
    static func isHosted(_ url:URL) -> Bool {
        url.scheme == "https" && url.host?.lowercased() == hosted.host && url.port == nil &&
        url.user == nil && url.password == nil && (url.path.isEmpty || url.path == "/") && url.query == nil && url.fragment == nil
    }
    static func newInstallationKey() -> String {
        SymmetricKey(size:.bits256).withUnsafeBytes { bytes in
            "vol3_" + bytes.map { String(format:"%02x",$0) }.joined()
        }
    }
    static func ensureHostedKey() throws {
        if try Vault.optional(hostedID) == nil {
            try Vault.store(Secret(password:newInstallationKey()),for:hostedID)
        }
    }
    static func key(for url:URL) throws -> String {
        let hosted = isHosted(url)
        let value = try Vault.read(hosted ? hostedID : vaultID).password
        guard value.count >= 32, value.hasPrefix("vol3_") == hosted else {
            throw VolleyError.problem("Reconnect the tracking service in Settings.")
        }
        return value
    }
    struct Link:Decodable { let id:String; let secret:String }
    static func hostedImage(_ link:Link,expected:String) throws -> URL {
        guard link.id == expected, link.id.count == 36, UUID(uuidString:link.id) != nil,
              link.secret.range(of:#"^[a-f0-9]{64}\z"#,options:.regularExpression) != nil else {
            throw VolleyError.problem("Invalid response from the tracking service.")
        }
        return hosted.appending(path:"p/\(link.id)/\(link.secret).gif")
    }
    static func register(id:String,base:URL,now:Date) async throws -> URL {
        let token = try key(for:base)
        let ids = try JSONEncoder().encode([id])
        if isHosted(base) {
            let link:Link = try await HTTP.fetch(hosted.appending(path:"v3/register"),token:token,post:ids)
            return try hostedImage(link,expected:id)
        }
        let _: [String:[Signal]] = try await HTTP.fetch(base.appending(path:"v2/events"),token:token,post:ids)
        return pixel(base:base,id:id,key:token,now:now)
    }
    static func eraseHosted(_ mail:[Letter]) async throws {
        let ids = mail.filter { $0.service == hosted.host }.compactMap(\.event)
        guard !ids.isEmpty else { return }
        let token = try key(for:hosted)
        for start in stride(from:0,to:ids.count,by:50) {
            let batch = Array(ids[start..<min(start+50,ids.count)])
            let ack:Ack = try await HTTP.fetch(hosted.appending(path:"v3/erase"),token:token,post:JSONEncoder().encode(batch))
            guard ack.ok else { throw VolleyError.problem("Couldn’t confirm deletion of hosted trackers.") }
        }
    }
    static let states = Set("AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY".split(separator: " ").map(String.init))
    static func endpoint(_ s: String) -> URL? {
        guard let u = URL(string: s), u.scheme == "https", u.host?.contains(".") == true,
              u.user == nil, u.password == nil, u.query == nil, u.fragment == nil, u.port == nil,
              u.path.isEmpty || u.path == "/" else { return nil }
        return u
    }
    static func reason(_ draft: Draft, account: Account, prefs: Preferences, parent: Letter?, reviews: [Review], now: Date) -> String? {
        guard draft.track && account.tracking else { return "Tracking off" }
        guard !draft.sensitive, parent?.group != true, parent?.automatic != true,
              draft.recipient.trimmed.validAddress else { return "Only ordinary one-to-one mail is eligible" }
        guard prefs.exclusions?.contains(draft.recipient.address) != true else { return "Excluded recipient · tracking off" }
        let content = draft.subject + "\n" + draft.body + "\n" + (parent?.subject ?? "") + "\n" + (parent?.body ?? "")
        let sensitive = #"(?i)\b(password|medical|health|patient|diagnosis|prescription|therapy|bank|routing number|credit card|tax|ssn|social security|confidential|privileged|lawyer|attorney|unsubscribe|discount|campaign|promotion|sale|invoice|payroll|insurance|financial|sensitive|accommodation)\b"#
        if content.range(of: sensitive, options: .regularExpression) != nil { return "Excluded content · tracking off" }
        if account.provider == .demo { return nil }
        guard endpoint(prefs.endpoint) != nil else { return "Tracking service not configured" }
        let address = draft.recipient.address
        if prefs.accounts.contains(where: { $0.provider != .demo && $0.email == address }) { return nil }
        guard reviews.contains(where: {
            $0.permitsNoNotice && $0.validUntil > now && !$0.evidence.trimmed.isEmpty &&
            states.contains($0.senderState) && states.contains($0.recipientState) &&
            $0.provider == account.provider.rawValue && $0.sender == account.email && $0.recipient == address
        }) else { return consentRequired }
        return nil
    }
    static func pixel(base: URL, id: String, key: String, now: Date) -> URL {
        let expires = Int(now.timeIntervalSince1970) + 30 * 86400
        let signed = "\(id)/\(expires)"
        let signature = HMAC<SHA256>.authenticationCode(for: Data(signed.utf8), using: SymmetricKey(data: Data(key.utf8)))
        return base.appending(path: "p/\(signed)/\(Data(signature).base64url).gif")
    }
    struct Ack: Decodable { let ok:Bool }
    static func suppress(_ id:String,base:URL,stop:Bool) async throws {
        let token = try key(for:base)
        let response: Ack = try await HTTP.fetch(base.appending(path:stop ? "v2/stop" : "v2/mute"),token:token,post:JSONEncoder().encode([id]))
        guard response.ok else { throw VolleyError.problem("Couldn’t confirm the tracking change.") }
    }
    static func poll(_ mail:[Letter],base:URL) async throws -> [String:[Signal]] {
        let ids = mail.compactMap { $0.stopped == nil && (($0.service == nil && !isHosted(base)) || $0.service == base.host) && $0.date > Date().addingTimeInterval(-31*86400) ? $0.event : nil }
        guard !ids.isEmpty else { return [:] }
        let token = try key(for:base)
        var result = [String:[Signal]]()
        for start in stride(from:0,to:ids.count,by:50) {
            let batch = Array(ids[start..<min(start+50,ids.count)])
            let rows:[String:[Signal]] = try await HTTP.fetch(base.appending(path:"v2/events"),token:token,post:JSONEncoder().encode(batch))
            result.merge(rows) { x,_ in x }
        }
        return result
    }
}
