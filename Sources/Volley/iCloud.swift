import Foundation
import Network
import MailTransport

// One sequential TLS IMAP session. Fetch bounded literals with BODY.PEEK so syncing
// doesn't mark a user's unread messages as read on their other devices.
final class IMAP {
    let socket:NWConnection
    let provider:Account.Provider
    init(provider:Account.Provider = .icloud) {
        self.provider = provider
        socket = NWConnection(host:provider == .gmail ? "imap.gmail.com" : "imap.mail.me.com",port:993,using:.tls)
        if provider == .gmail { draftFolder = "[Gmail]/Drafts"; sentFolder = "[Gmail]/Sent Mail" }
    }
    let queue = DispatchQueue(label: "app.volley.imap")
    var buffer = Data()
    var counter = 0
    var sentFolder = "Sent Messages"
    var draftFolder = "Drafts"
    struct Response {
        var lines: [String] = []
        var literals: [(String, Data)] = []
        var search: [Int] {
            lines.first { $0.hasPrefix("* SEARCH") }?.split(separator: " ").compactMap { Int($0) } ?? []
        }
    }
    func close() { socket.cancel() }
    func write(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            socket.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }
    func more() async throws {
        let chunk: Data = try await withCheckedThrowingContinuation { continuation in
            socket.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data,_,_,_ in
                if let data, !data.isEmpty { continuation.resume(returning: data) }
                else { continuation.resume(throwing: VolleyError.problem("Mail server disconnected. Check your network or app-specific password.")) }
            }
        }
        buffer.append(chunk)
    }
    func line() async throws -> String {
        while true {
            if let r = buffer.range(of: Data([13,10])) {
                let result = String(decoding: buffer[..<r.lowerBound], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex..<r.upperBound)
                return result
            }
            if buffer.count > 4_000_000 { throw VolleyError.problem("Unexpected mail response.") }
            try await more()
        }
    }
    static func quote(_ s: String) throws -> String {
        guard s.rangeOfCharacter(from: .controlCharacters) == nil else { throw VolleyError.problem("Invalid IMAP field.") }
        return "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    @discardableResult
    func command(_ command: String, upload: Data? = nil) async throws -> Response {
        counter += 1
        let tag = "V\(counter)"
        try await write(Data("\(tag) \(command)\r\n".utf8))
        var r = Response()
        while true {
            let s = try await line()
            if s.hasPrefix(tag + " ") {
                guard s.hasPrefix(tag + " OK") else {
                    let verb = command.split(separator: " ").first ?? ""
                    throw VolleyError.problem(verb == "LOGIN" ? "Mail sign-in failed. Use your primary address and an app-specific password." : "Mail server rejected \(verb). Check mailbox access.")
                }
                return r
            }
            if s.hasPrefix("* BYE") { throw VolleyError.problem("Mail server closed the session.") }
            if s.hasPrefix("+"), let data = upload { try await write(data + Data([13,10])); continue }
            r.lines.append(s)
            if s.hasSuffix("}"), let brace = s.lastIndex(of: "{"),
               let size = Int(s[s.index(after: brace)...].dropLast()), size >= 0 {
                guard size <= 2_000_000 else { throw VolleyError.problem("Mail server returned an oversized message.") }
                while buffer.count < size { try await more() }
                r.literals.append((s,Data(buffer.prefix(size))))
                buffer.removeFirst(size)
            }
        }
    }
    func login(_ account: Account, _ password: String) async throws {
        guard account.provider == provider, provider != .demo else { throw VolleyError.problem("Mail provider mismatch.") }
        socket.start(queue: queue)
        queue.asyncAfter(deadline: .now()+150) { [weak socket] in socket?.cancel() }
        guard try await line().hasPrefix("* OK") else { throw VolleyError.problem("Unexpected mail server greeting.") }
        try await command("LOGIN \(Self.quote(account.email)) \(Self.quote(password))")
        let folders = try await command("LIST \"\" \"*\"")
        for s in folders.lines where s.lowercased().contains("\\sent") || s.lowercased().contains("\\drafts") {
            if let r = s.range(of: #"(?:\"([^\"]+)\"|([^ ]+))$"#, options: .regularExpression) {
                let folder = String(s[r]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if s.lowercased().contains("\\drafts") { draftFolder = folder } else { sentFolder = folder }
            }
        }
    }
    func drafts(_ account: Account, only source: String? = nil) async throws -> [SavedDraft] {
        let info = try await command("EXAMINE \(Self.quote(draftFolder))")
        let validity = info.lines.compactMap { s in
            s.range(of:#"UIDVALIDITY \d+"#,options:.regularExpression).map { String(s[$0]) }
        }.first ?? "unknown"
        let found = try await command("UID SEARCH UNDELETED")
        var result: [SavedDraft] = []
        for uid in found.search.reversed().filter({ source == nil || source == "\(validity):\($0)" }).prefix(10) {
            try Task.checkCancellation()
            let reply = try await command("UID FETCH \(uid) (BODY.PEEK[]<0.1000001>)")
            guard let bytes = reply.literals.first?.1 else { continue }
            result.append(SavedDraft(raw:bytes,account:account,source:"\(validity):\(uid)",date:.distantPast))
        }
        return result
    }

    static func send(_ mail: Letter, account: Account, password: String, wire: Data) async throws -> (Letter, String?) {
        let code: Int32 = wire.withUnsafeBytes { raw in
            volley_submit(account.provider == .gmail ? 1 : 0, account.email, password, mail.to, raw.bindMemory(to: UInt8.self).baseAddress, wire.count)
        }
        guard code == 0 else { throw VolleyError.problem("SMTP could not confirm sending (\(code)). Check Sent before retrying.") }
        if account.provider == .gmail { return (mail,nil) }
        // An accepted SMTP message must never be resent because the Sent copy failed.
        let imap = IMAP()
        defer { imap.close() }
        do {
            try await imap.login(account, password)
            let sent = try quote(imap.sentFolder)
            try await imap.command("EXAMINE \(sent)")
            let search = try await imap.command("UID SEARCH HEADER Message-ID \(quote(mail.messageID))")
            if search.search.isEmpty {
                let clean = try MIME.wire(mail,pixel:nil)
                try await imap.command("APPEND \(sent) (\\Seen) {\(clean.count)}", upload: clean)
            }
            return (mail, nil)
        } catch { return (mail, "Sent successfully. Volley couldn’t verify the iCloud Sent copy.") }
    }
}
