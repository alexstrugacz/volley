import Foundation

extension Data {
    var base64url: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    init?(url64: String) {
        let text = url64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: text + String(repeating: "=", count: (4 - text.count % 4) % 4))
    }
}

struct MailText {
    var plain = ""
    var html: String?
    var attachments: [String] = []
    var body: String {
        var value = plain.trimmed
        if value.isEmpty, let html { value = MIME.text(html) }
        if !attachments.isEmpty { value += "\n\nAttachments · " + attachments.joined(separator: ", ") }
        return value.trimmed.isEmpty ? "No text preview available." : String(value.trimmed.prefix(500_000))
    }
}

enum MIME {
    static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    static func text(_ html: String) -> String {
        var s = html.replacingOccurrences(of: #"(?is)<(script|style|head)\b[^>]*>.*?</\1\s*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<(?:br|/p|/div|/li|/tr)\b[^>]*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        for (a,b) in [("&nbsp;"," "),("&lt;","<"),("&gt;",">"),("&quot;","\""),("&#39;","'"),("&apos;","'"),("&amp;","&")] { s = s.replacingOccurrences(of: a, with: b) }
        return s.replacingOccurrences(of: #"\n\s*\n+"#, with: "\n\n", options: .regularExpression).trimmed
    }
    static func quoted(_ bytes: Data) -> Data {
        let b = Array(bytes)
        var result = Data(), i = 0
        while i < b.count {
            if b[i] == 61, i+1 < b.count {
                if b[i+1] == 10 { i += 2; continue }
                if i+2 < b.count {
                    if b[i+1] == 13 && b[i+2] == 10 { i += 3; continue }
                    if let n = UInt8(String(decoding: b[i+1...i+2], as: UTF8.self), radix: 16) {
                        result.append(n); i += 3; continue
                    }
                }
            }
            result.append(b[i]); i += 1
        }
        return result
    }
    static func decode(_ data: Data, charset: String) -> String {
        let c = charset.lowercased()
        if c.contains("8859-1") || c.contains("1252") {
            return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
        }
        return String(decoding: data, as: UTF8.self)
    }
    static func header(_ value: String) -> String {
        var value = value
        let regex = try! NSRegularExpression(pattern: #"=\?([^?]+)\?([bBqQ])\?([^?]+)\?="#)
        for match in regex.matches(in: value, range: NSRange(value.startIndex..., in: value)).reversed() {
            let ns = value as NSString
            let s = ns.substring(with: match.range(at: 3))
            let b = ns.substring(with: match.range(at: 2)).lowercased() == "b"
            let data = b ? Data(base64Encoded: s) : quoted(Data(s.replacingOccurrences(of: "_", with: " ").utf8))
            if let data { value = ns.replacingCharacters(in: match.range, with: decode(data, charset: ns.substring(with: match.range(at: 1)))) }
        }
        return value.oneLine
    }
    static func date(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let s = (value.components(separatedBy: ",").last ?? value).components(separatedBy: "(")[0].trimmed
        for format in ["d MMM yyyy HH:mm:ss Z","d MMM yyyy HH:mm Z","d MMM yy HH:mm:ss Z"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: s) { return date }
        }
        return nil
    }
    static func parameter(_ name: String, _ s: String) -> String? {
        for bit in s.components(separatedBy: ";").dropFirst() {
            let pieces = bit.split(separator: "=", maxSplits: 1).map { String($0).trimmed }
            if pieces.count == 2 && pieces[0].lowercased() == name {
                return pieces[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        return nil
    }
    static func parse(_ data: Data, text: inout MailText, depth: Int = 0) -> [String: String] {
        guard depth < 12, let cut = data.range(of: Data("\r\n\r\n".utf8)) ?? data.range(of: Data("\n\n".utf8)) else { return [:] }
        let source = String(decoding: data[..<cut.lowerBound], as: UTF8.self).replacingOccurrences(of: #"\r?\n[ \t]+"#, with: " ", options: .regularExpression)
        var h: [String: String] = [:]
        for line in source.components(separatedBy: .newlines) {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].lowercased()
                if h[name] == nil { h[name] = String(line[line.index(after: colon)...]).trimmed }
            }
        }
        let type = h["content-type"] ?? "text/plain", disposition = h["content-disposition"] ?? ""
        if disposition.lowercased().hasPrefix("attachment") {
            text.attachments.append(header(parameter("filename", disposition) ?? "File"))
            return h
        }
        var body = Data(data[cut.upperBound...])
        if type.lowercased().hasPrefix("multipart"), let boundary = parameter("boundary", type), !boundary.isEmpty {
            let mark = Data(("--" + boundary).utf8)
            var previous: Int?, offset = 0
            while let match = body.range(of: mark, in: offset..<body.endIndex) {
                if let start = previous {
                    _ = parse(Data(body[start..<match.lowerBound]), text: &text, depth: depth + 1)
                }
                offset = match.upperBound
                if body[offset...].starts(with: [45,45]) { return h }
                previous = offset
            }
            if let previous { _ = parse(Data(body[previous...]), text: &text, depth: depth+1) }
        } else if type.lowercased().hasPrefix("text/") {
            switch h["content-transfer-encoding"]?.lowercased() {
            case "base64":
                let compact = body.filter { $0 > 32 }
                body = Data(base64Encoded: compact.prefix(compact.count - compact.count % 4)) ?? Data()
            case "quoted-printable": body = quoted(body)
            default: break
            }
            let decoded = decode(body, charset: type).trimmed
            if type.lowercased().hasPrefix("text/html") { text.html = String(decoded.prefix(500_000)) }
            if type.lowercased().hasPrefix("text/plain") && text.plain.isEmpty { text.plain = decoded }
        }
        return h
    }

    static func letter(_ h: [String: String], text: MailText, account: Account, remote: String, sent: Bool, fallback: Date) -> Letter {
        let from = header(h["from"] ?? ""), to = header(h["to"] ?? "")
        let subject = header(h["subject"] ?? "")
        let ref = [h["references"], h["in-reply-to"]].compactMap { $0 }.joined(separator: " ")
        let ids = ref.components(separatedBy: .whitespacesAndNewlines).filter { $0.hasPrefix("<") && $0.hasSuffix(">") }
        let auto = (h["auto-submitted"] ?? "no").lowercased() != "no" ||
            ["bulk","list","junk","auto_reply"].contains(h["precedence"]?.lowercased() ?? "") ||
            ["list-id","list-unsubscribe","x-autoreply","x-autorespond"].contains(where: { h[$0] != nil }) ||
            from.address.range(of: #"(?i)^(no[._-]?reply|mailer-daemon|postmaster|do[._-]?not[._-]?reply)"#, options: .regularExpression) != nil ||
            subject.range(of: #"(?i)^(automatic reply|auto(mated)?[- ]?reply|out of (the )?office|vacation reply|delivery status notification|undeliverable|away from (the )?office|ooo\b)"#, options: .regularExpression) != nil
        let group = to.replacingOccurrences(of: #""[^"]*""#, with: "", options: .regularExpression).contains(",") ||
            !(h["cc"] ?? "").isEmpty || !(h["bcc"] ?? "").isEmpty
        return Letter(account: account.id, from: from, to: to, subject: subject, body: text.body,
                      date: h["date"].flatMap(date) ?? fallback, outgoing: sent,
                      messageID: h["message-id"] ?? "missing-\(account.id)-\(remote)", references: ids,
                      remoteID: remote, replyTo: h["reply-to"].map(header), html: text.html, automatic: auto, group: group, inbox: !sent)
    }

    static func wire(_ m: Letter, pixel: URL?, notice:Bool = false) throws -> Data {
        guard m.from.validAddress, m.to.validAddress, m.subject.utf8.count < 800, m.subject == m.subject.oneLine else {
            throw VolleyError.problem("Check the email addresses and subject.")
        }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        let boundary = "Volley-" + UUID().uuidString
        let subject = m.subject.utf8.allSatisfy { $0 >= 32 && $0 < 127 } ? m.subject : encodedSubject(m.subject)
        var rows = ["From: \(m.from)", "To: \(m.to)", "Date: \(fmt.string(from: m.date))", "Message-ID: \(m.messageID)", "Subject: \(subject)"]
        let refs = m.references.filter { $0.range(of: #"^<[^\s<>]{1,500}>\z"#, options: .regularExpression) != nil }.suffix(15)
        if let parent = refs.last { rows += ["In-Reply-To: \(parent)", "References: " + refs.joined(separator: "\r\n ")] }
        rows += ["MIME-Version: 1.0", "Content-Type: multipart/alternative; boundary=\"\(boundary)\"", ""]
        var html = m.html ?? ("<html><body>" + escape(m.body).replacingOccurrences(of: "\n", with: "<br>") + "</body></html>")
        let disclosure = "With your permission, this message uses Volley to record possible opens. Reply to request that tracking stop."
        let plain = notice ? m.body + "\n\n" + disclosure : m.body
        if let pixel {
            let image = "<img width=\"1\" height=\"1\" alt=\"\" src=\"\(escape(pixel.absoluteString))\">"
            let end = html.range(of: "</body>", options: [.caseInsensitive,.backwards])?.lowerBound ?? html.endIndex
            let note = notice ? "<p>" + escape(disclosure) + "</p>" : ""
            html.insert(contentsOf: note + image, at: end)
        }
        for (kind, content) in [("plain", plain), ("html", html)] {
            rows += ["--\(boundary)","Content-Type: text/\(kind); charset=UTF-8","Content-Transfer-Encoding: base64","",
                     Data(content.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])]
        }
        rows += ["--\(boundary)--",""]
        return Data(rows.joined(separator: "\r\n").utf8)
    }
    static func encodedSubject(_ input: String) -> String {
        var parts: [String] = [], part = ""
        for scalar in input.unicodeScalars {
            if part.utf8.count + scalar.utf8.count > 42 { parts.append(part); part = "" }
            part.unicodeScalars.append(scalar)
        }
        parts.append(part)
        return parts.map { "=?UTF-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: "\r\n ")
    }
}
