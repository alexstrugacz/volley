import Foundation

enum Replies {
    static let headerNames = ["From","To","Date","Cc","Message-ID","In-Reply-To","References","Subject","Auto-Submitted","Precedence","List-ID","List-Unsubscribe","X-Autoreply","X-Autorespond","Content-Type"]
    static func match(_ headers:[String:String], date:Date?, original:Letter, account:Account, sameThread:Bool = false) -> Date? {
        let m = MIME.letter(headers,text:MailText(),account:account,remote:"reply",sent:false,fallback:.distantPast)
        let arrived = date ?? m.date
        let type = headers["content-type"]?.lowercased() ?? ""
        guard arrived > original.date, m.peer == original.peer, !m.automatic, !type.contains("multipart/report"),
              !type.contains("text/calendar"), (m.references.contains(original.messageID) || sameThread) else { return nil }
        return arrived
    }
    struct Thread: Decodable {
        struct Message: Decodable {
            struct Payload: Decodable {
                struct Header:Decodable { let name:String; let value:String }
                let headers:[Header]?
            }
            let internalDate:String?
            let labelIds:[String]?
            let payload:Payload?
        }
        let messages:[Message]?
    }
    struct Report {
        var matches = [String:Date]()
        var checked = Set<String>()

        mutating func inspect(_ thread:Thread, tracked:[Letter], account:Account) {
            for row in thread.messages ?? [] {
                guard let entries = row.payload?.headers, !entries.isEmpty else { continue }
                // Sent mail confirms a header check, but can never count as a reply.
                checked.formUnion(tracked.map(\.id))
                guard Set(row.labelIds ?? []).isDisjoint(with:["SENT","DRAFT","SPAM","TRASH"]) else { continue }
                let headers = Dictionary(entries.map { ($0.name.lowercased(),$0.value) },uniquingKeysWith:{ x,_ in x })
                let date = row.internalDate.flatMap { Double($0) }.map { Date(timeIntervalSince1970:$0/1000) }
                for m in tracked {
                    if let time = match(headers,date:date,original:m,account:account,sameThread:true) {
                        matches[m.id] = min(time,matches[m.id] ?? .distantFuture)
                    }
                }
            }
        }
    }
    static func google(_ mail:[Letter],account:Account,token:String) async throws -> Report {
        var result = Report()
        for (id,tracked) in Dictionary(grouping:mail,by:{ $0.threadID ?? "" }) where !id.isEmpty {
            let fields = [URLQueryItem(name:"format",value:"metadata")] + headerNames.map { URLQueryItem(name:"metadataHeaders",value:$0) }
            let url = Gmail.base.appending(path:"threads/\(id)").appending(queryItems:fields)
            let thread:Thread = try await HTTP.fetch(url,token:token)
            result.inspect(thread,tracked:tracked,account:account)
        }
        return result
    }
    static func fetch(_ mail:[Letter], account:Account) async throws -> Report {
        guard account.provider != .demo && !mail.isEmpty else { return Report() }
        let auth = try Vault.read(account.id)
        if account.usesGoogleAPI {
            guard account.metadataAccess == true else { throw VolleyError.problem("Reconnect \(account.label) with reply checks enabled.") }
            let token = try await Gmail.access(account,auth)
            return try await google(mail,account:account,token:token)
        }
        let session = IMAP(provider:account.provider)
        defer { session.close() }
        try await session.login(account,auth.password)
        try await session.command("EXAMINE INBOX")
        var result = [String:Date]()
        for m in mail {
            let ref = try IMAP.quote(m.messageID)
            let search = try await session.command("UID SEARCH UNDELETED OR HEADER In-Reply-To \(ref) HEADER References \(ref)")
            guard !search.search.isEmpty else { continue }
            let uids = search.search.prefix(12).map(String.init).joined(separator:",")
            let fields = headerNames.joined(separator:" ")
            let fetched = try await session.command("UID FETCH \(uids) (BODY.PEEK[HEADER.FIELDS (\(fields))])")
            for (_,data) in fetched.literals {
                var content = MailText()
                let headers = MIME.parse(data,text:&content)
                if let time = match(headers,date:nil,original:m,account:account) {
                    result[m.id] = min(time,result[m.id] ?? .distantFuture)
                }
            }
        }
        return Report(matches:result,checked:Set(mail.map(\.id)))
    }
}
