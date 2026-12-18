import Foundation

enum VolleyError: LocalizedError {
    case problem(String)
    var errorDescription: String? { switch self { case .problem(let s): return s } }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var address: String {
        if let left = lastIndex(of: "<"), let right = lastIndex(of: ">"), left < right {
            return String(self[index(after: left)..<right]).trimmed.lowercased()
        }
        return trimmed.lowercased()
    }
    var validAddress: Bool {
        utf8.count <= 254 && !contains("..") && !contains(".@") &&
        range(of: #"^[A-Za-z0-9!#$%&'*+/?^_{}|~-][A-Za-z0-9.!#$%&'*+/?^_{}|~-]*@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\z"#, options: .regularExpression) != nil
    }
    var displayName: String {
        let before = prefix(while: { $0 != "<" }).trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
        if contains("<"), !before.isEmpty { return before }
        return address.components(separatedBy: "@")[0].replacingOccurrences(of: ".", with: " ").capitalized
    }
    var subjectKey: String {
        lowercased().replacingOccurrences(of: #"^(\s*(re|fw|fwd)\s*:\s*)+"#, with: "", options: .regularExpression).trimmed
    }
    var oneLine: String { components(separatedBy: .newlines).joined(separator: " ").trimmed }
}

struct Account: Identifiable, Codable, Hashable {
    enum Provider: String, Codable { case gmail = "Gmail", icloud = "iCloud", demo = "Example" }
    var id = UUID().uuidString
    var email: String
    var label: String
    var provider: Provider
    var color: Int
    var tracking = true
    var reminders = true
    var lastSync: Date?
    var appPassword: Bool?
    var usesGoogleAPI:Bool { provider == .gmail && appPassword != true }
    var watchReplies: Bool?
    var metadataAccess: Bool?
}

struct Letter: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var account: String
    var from: String
    var to: String
    var subject: String
    var body: String
    var date: Date
    var outgoing: Bool
    var messageID = "<\(UUID().uuidString)@volley.local>"
    var references: [String] = []
    var threadID: String?
    var remoteID: String?
    var replyTo: String?
    var html: String?
    var automatic = false
    var group = false
    var inbox = true
    var event: String?
    var opened: Date?
    var history: [Signal]?
    var replied: Date?
    var stopped: Date?
    var service: String?
    var scheduleOnImport: Bool?
    var person: String { outgoing ? to : from }
    var peer: String { person.address }
    var destination: String { outgoing ? to.address : (replyTo ?? from).address }
    var personal: Bool { !automatic && !group && peer.validAddress }
    var snippet: String { String(body.prefix(240)).oneLine }
}

struct Draft: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var account: String
    var recipient = ""
    var subject = ""
    var body = ""
    var parent: String?
    var remind = false
    var track = true
    var sensitive = false
    var empty: Bool { body.trimmed.isEmpty && subject.trimmed.isEmpty && recipient.trimmed.isEmpty }
}

struct Reminder: Codable, Equatable {
    var due: Date
    var notified = false
}

struct Preferences: Codable {
    var accounts: [Account] = []
    var drafts: [Draft] = []
    var stars: Set<String> = []
    var done: Set<String> = []
    var seen: Set<String> = []
    var reminders: [String: Reminder] = [:]
    var endpoint = ""
    var notifications = false
    var name = ""
    var exclusions: Set<String>?
    var showWeekly: Bool?
    var weeklySent: Date?
    var alertOptions: AlertMode?
    var menuCount: Int?
    var menuCategory: ActivityFilter?
    var menuAccount: String?
    var defaultReminder: Bool?
    var identifyMail: Bool?
}

enum ActivityFilter: String, CaseIterable, Identifiable, Codable {
    case all = "All tracked", opened = "Possible opens", pending = "No signal yet", replied = "Replied", automated = "Likely preload", expired = "Expired", stopped = "Stopped"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .all: "waveform.path.ecg"
        case .opened: "eye"
        case .pending: "clock"
        case .replied: "arrowshape.turn.up.left"
        case .automated: "bolt.horizontal.circle"
        case .stopped: "pause.circle"
        case .expired: "hourglass.bottomhalf.filled"
        }
    }
}
extension Letter {
    var expires: Date { date.addingTimeInterval(30 * 86400) }
    func status(at now: Date) -> ActivityFilter {
        if stopped != nil { return .stopped }
        if replied != nil { return .replied }
        if firstOpen != nil { return .opened }
        if !signals.isEmpty { return .automated }
        return expires <= now ? .expired : .pending
    }
    var lastActivity: Date { [date,stopped,replied,signals.last?.date].compactMap { $0 }.max() ?? date }
    var displaySubject: String { subject.trimmed.isEmpty ? "(No subject)" : subject }
    var trackedCopy: Letter {
        var m = self
        m.body = ""
        m.html = nil
        m.replyTo = nil
        m.references = []
        return m
    }
}
