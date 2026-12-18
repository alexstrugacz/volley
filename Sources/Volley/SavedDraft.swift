import Foundation
import CryptoKit

/// The provider's exact revision is checked a second time at dispatch. The message
/// content exists only during the review sheet's lifetime.
struct SavedDraft: Identifiable {
    let source: String
    let revision: Data
    let letter: Letter
    let restriction: String?
    var id: String { letter.account + "/" + source }

    init(raw: Data, account: Account, source: String, thread: String? = nil, date: Date) {
        self.source = source
        revision = Data(SHA256.hash(data:raw))
        var text = MailText()
        let headers = MIME.parse(raw,text:&text)
        var m = MIME.letter(headers,text:text,account:account,remote:source,sent:true,fallback:date)
        if m.from.isEmpty { m.from = account.email }
        m.threadID = thread
        letter = m
        let decoded = String(decoding:raw,as:UTF8.self)
        let headerBlock = decoded.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n\n").first ?? ""
        let toFields = headerBlock.split(separator:"\n").filter { $0.lowercased().hasPrefix("to:") }
        let unusual = #"(?im)^Content-Type:\s*(?!(?:text/(?:plain|html)|multipart/alternative)\b)\S|^Content-Disposition:\s*attachment|^Resent-(To|Cc|Bcc):"#
        if raw.count > 1_000_000 || text.plain.count >= 500_000 || (text.html?.count ?? 0) >= 500_000 {
            restriction = "Large draft. Send it directly from your mail app."
        } else if toFields.count != 1 || m.group || m.automatic || !m.peer.validAddress ||
                    m.to.filter({ $0 == "@" }).count != 1 || m.to.contains(";") {
            restriction = "Choose a draft with one recipient and no Cc or Bcc."
        } else if m.from.address != account.email || (m.replyTo?.address ?? account.email) != account.email {
            restriction = "The From or Reply-To address differs from this account."
        } else if !text.attachments.isEmpty || decoded.range(of:unusual,options:.regularExpression) != nil ||
                    text.html?.localizedCaseInsensitiveContains("cid:") == true {
            restriction = "For attachments, embedded files or protected mail, send directly from your mail app."
        } else if text.plain.trimmed.isEmpty && (text.html.map(MIME.text) ?? "").isEmpty {
            restriction = "Finish writing the message in your mail app."
        } else { restriction = nil }
    }

    func check(_ latest: SavedDraft) throws {
        guard id == latest.id, revision == latest.revision, restriction == nil, latest.restriction == nil else {
            throw VolleyError.problem("This draft changed. Refresh and review the new version before sending.")
        }
    }
    func reason(_ account: Account, prefs: Preferences, reviews: [Review], now: Date) -> String? {
        if let restriction { return restriction }
        let draft = Draft(account:account.id,recipient:letter.peer,subject:letter.subject,body:letter.body + "\n" + MIME.text(letter.html ?? ""))
        return Tracking.reason(draft,account:account,prefs:prefs,parent:letter,reviews:reviews,now:now)
    }
    func outgoing(_ a: Account, event: String, now: Date) throws -> Letter {
        guard a.id == letter.account, a.email == letter.from.address, restriction == nil else {
            throw VolleyError.problem("The draft is no longer eligible for this account.")
        }
        var sent = letter
        sent.id = UUID().uuidString
        sent.messageID = "<\(sent.id)@volley.local>"
        sent.from = a.email
        sent.to = letter.peer
        sent.event = event
        sent.date = now
        return sent
    }
}

enum AddOn {
    static func fetch(_ a: Account) async throws -> [SavedDraft] {
        if a.provider == .demo { return Demo.drafts(a) }
        let secret = try Vault.read(a.id)
        if a.provider == .gmail { return try await Gmail.drafts(a,secret:secret) }
        let session = IMAP()
        defer { session.close() }
        try await session.login(a,secret.password)
        return try await session.drafts(a)
    }

    static func send(_ draft: SavedDraft, account: Account, prefs: Preferences) async throws -> (Letter,String?) {
        let now = Date()
        if let failure = draft.reason(account,prefs:prefs,reviews:Review.load(),now:now) {
            throw VolleyError.problem(failure)
        }
        let id = UUID().uuidString.lowercased()
        var mail = try draft.outgoing(account,event:id,now:now)
        if account.provider == .demo { return (mail.trackedCopy, "Simulated · no email was sent") }
        guard let base = Tracking.endpoint(prefs.endpoint) else { throw VolleyError.problem("Connect your tracking service first.") }
        let key = try Vault.read(Tracking.vaultID).password
        guard key.count >= 32 else { throw VolleyError.problem("Check the tracking key in Settings.") }
        // A read-only authenticated probe keeps a broken service from silently producing dead links.
        mail.service = base.host
        let _: [String:[Signal]] = try await HTTP.fetch(base.appending(path:"v2/events"),token:key,post:JSONEncoder().encode([id]))
        let wire = try MIME.wire(mail,pixel:Tracking.pixel(base:base,id:id,key:key,now:now))
        let secret = try Vault.read(account.id)
        if account.provider == .gmail {
            let result = try await Gmail.send(draft,mail:mail,wire:wire,account:account,secret:secret)
            return (result.trackedCopy,nil)
        }
        let session = IMAP()
        defer { session.close() }
        try await session.login(account,secret.password)
        guard let saved = try await session.drafts(account,only:draft.source).first else {
            throw VolleyError.problem("That iCloud draft is no longer available. Refresh your drafts.")
        }
        try draft.check(saved)
        let (sent,warning) = try await IMAP.send(mail,account:account,password:secret.password,wire:wire)
        return (sent.trackedCopy,warning ?? "Sent · the original iCloud draft is still in Apple Mail. Don’t resend it.")
    }
}
