import Foundation

enum IntervalChoice: String, Identifiable, CaseIterable {
    case day = "24 hours", week = "7 days", month = "30 days", all = "All time"
    var id: String { rawValue }
    func start(_ now: Date) -> Date {
        switch self {
        case .day: return now.addingTimeInterval(-86400)
        case .week: return Calendar.current.date(byAdding:.day,value:-7,to:now)!
        case .month: return Calendar.current.date(byAdding:.day,value:-30,to:now)!
        case .all: return .distantPast
        }
    }
}
enum AlertMode: String, Codable, CaseIterable, Identifiable {
    case first = "First possible open", every = "Each possible open", off = "Off"
    var id:String { rawValue }
}

struct Signal: Codable, Hashable, Identifiable {
    var at: Double
    var prefetch: Bool
    var ignored: Bool?
    var id: Int64 { Int64(at) }
    var date: Date { Date(timeIntervalSince1970:at) }
}

extension Letter {
    var recorded: [Signal] { history ?? opened.map { [Signal(at:$0.timeIntervalSince1970,prefetch:false)] } ?? [] }
    var signals: [Signal] { recorded.filter { $0.ignored != true } }
    var possible: [Signal] { signals.filter { !$0.prefetch } }
    var firstOpen: Date? { possible.first?.date }
    func matches(_ filter:ActivityFilter, now:Date) -> Bool {
        switch filter {
        case .all: return true
        case .opened: return firstOpen != nil
        case .replied: return replied != nil
        case .automated: return signals.contains { $0.prefetch }
        default: return status(at:now) == filter
        }
    }
    @discardableResult mutating func merge(_ hits:[Signal]) -> [Signal] {
        var combined = recorded
        var ids = Set(combined.map(\.id))
        var added:[Signal] = []
        for s in hits where s.at.isFinite && s.at >= 0 && s.at < 253402300800 && s.at >= date.timeIntervalSince1970 - 120 && s.date <= expires && ids.insert(s.id).inserted {
            combined.append(s)
            added.append(s)
        }
        history = combined.sorted { $0.at < $1.at }
        opened = firstOpen
        return added
    }
    mutating func excludeSignal(_ id: Int64) {
        history = recorded.map { original in
            var s = original
            if s.id == id { s.ignored = true }
            return s
        }
        opened = firstOpen
    }
    func original(provider: Account.Provider) -> URL? {
        if provider == .gmail {
            var parts = URLComponents(string:"https://mail.google.com/mail/")!
            parts.queryItems = [URLQueryItem(name:"authuser",value:from.address)]
            parts.fragment = threadID.map { "all/"+$0 } ?? "search/rfc822msgid:" + messageID.trimmingCharacters(in:CharacterSet(charactersIn:"<>"))
            return parts.url
        }
        guard provider == .icloud, let id = messageID.addingPercentEncoding(withAllowedCharacters:.alphanumerics) else { return nil }
        return URL(string:"message://"+id)
    }
}

struct Stats {
    let mail:[Letter]
    var opens:Int { mail.filter { $0.firstOpen != nil }.count }
    var replies:Int { mail.filter { $0.replied != nil }.count }
    func pending(_ now:Date) -> Int { mail.filter { $0.status(at:now) == .pending }.count }
    var repeats:Int { mail.reduce(0) { $0 + max(0,$1.possible.count - 1) } }
    var contacts:[(String,[Letter])] {
        Dictionary(grouping: mail,by:\.peer).map { ($0.key,$0.value.sorted { $0.date > $1.date }) }.sorted {
            if $0.1.count != $1.1.count { return $0.1.count > $1.1.count }
            return $0.0 < $1.0
        }
    }
    func heatmap(calendar:Calendar = .current) -> [[Int]] {
        var cells = Array(repeating:Array(repeating:0,count:24),count:7)
        for m in mail {
            for s in m.possible {
                let weekday = (calendar.component(.weekday,from:s.date)+5) % 7
                cells[weekday][calendar.component(.hour,from:s.date)] += 1
            }
        }
        return cells
    }
    static func lastWeek(_ mail:[Letter],now:Date,calendar:Calendar = .current) -> (DateInterval,Stats) {
        var cal = calendar
        cal.firstWeekday = 2
        let end = cal.dateInterval(of:.weekOfYear,for:now)!.start
        let start = cal.date(byAdding:.day,value:-7,to:end)!
        var weekly = mail.filter { $0.date >= start && $0.date < end }
        for i in weekly.indices {
            weekly[i].history = weekly[i].recorded.filter { $0.date < end }
            if let r = weekly[i].replied, r >= end { weekly[i].replied = nil }
        }
        return (DateInterval(start:start,end:end),Stats(mail:weekly))
    }
}

struct DraftHint: Codable, Equatable {
    let from:String
    let to:String
    let subject:String
    var body:String? = nil
    func matches(_ draft:SavedDraft) -> Bool {
        let m = draft.letter
        func canonical(_ s:String) -> String { s.split(whereSeparator:\.isWhitespace).joined(separator:" ") }
        return m.from.address == from.address && m.peer == to.address && m.subject.trimmed == subject.trimmed &&
            (body.map { canonical($0) == canonical(m.body) } ?? true)
    }
    func unique(_ drafts:[SavedDraft]) -> SavedDraft? {
        let candidates = drafts.filter(matches)
        return candidates.count == 1 ? candidates.first : nil
    }
}
