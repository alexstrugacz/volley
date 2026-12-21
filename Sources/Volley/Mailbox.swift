import SwiftUI

enum Panel: String, Identifiable {
    case settings, track, detail, insights
    var id: String { rawValue }
}

@MainActor @Observable final class Tracker {
    var prefs = Preferences()
    var letters: [Letter] = []
    var reviews: [Review] = []
    var demo = true
    var category: ActivityFilter = .all
    var filter: String?
    var selection: String?
    var period: IntervalChoice = .all
    var contact: String?
    var insightPage = 0
    var hint: DraftHint?
    var autoLoad = true
    var nextReplyPoll = Date.distantPast
    private(set) var gmailHeaderChecks: [String:Date] = [:]
    var query = ""
    var panel: Panel?
    var setupPage = 0
    var syncing = false
    var sending = false
    var error: String?
    var notice: String?
    var now = Date()
    var refreshed: Date?
    var source: String?
    var lastFailure: String?
    private var cache: Cache?
    private var noticeTask: Task<Void,Never>?
    private var refreshTask: Task<Void,Never>?

    init(storage:Cache? = nil) {
        do {
            let cache = try storage ?? Cache.local()
            self.cache = cache
            let (preferences,mail) = try cache.load()
            if preferences.accounts.isEmpty { (prefs,letters) = Demo.mailbox(now:now) }
            else { prefs = preferences; letters = mail.filter { $0.outgoing && $0.event != nil }; demo = false }
            reviews = Review.load()
            importReminders()
        } catch { self.error = error.localizedDescription }
    }
    func start() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sync()
                try? await Task.sleep(for:.seconds(self?.prefs.notifications == true ? 15 : 60))
            }
        }
    }
    func account(_ id:String) -> Account? { prefs.accounts.first { $0.id == id } }
    var base: [Letter] {
        let start = period.start(now)
        return letters.filter { m in
            m.date >= start && (contact == nil || contact == m.peer) &&
            (filter == nil || filter == m.account) && (query.trimmed.isEmpty ||
                (m.subject+" "+m.to+" "+m.from).localizedCaseInsensitiveContains(query.trimmed))
        }.sorted { $0.lastActivity > $1.lastActivity }
    }
    var visible: [Letter] { base.filter { $0.matches(category,now:now) } }
    var selected: Letter? { letters.first { $0.id == selection } }
    var name: String { prefs.name.trimmed.isEmpty ? (NSFullUserName().components(separatedBy:" ").first ?? "there") : prefs.name.trimmed }
    var connection: String {
        if demo { return "Demo mode" }
        if prefs.endpoint.isEmpty { return "Service not connected" }
        if syncing { return "Refreshing…" }
        if lastFailure != nil { return "Refresh failed" }
        if let refreshed { return "Updated " + relative(refreshed,now:now).lowercased() }
        return "Waiting for activity"
    }
    func settings(_ page:Int = 0) { setupPage = page; panel = .settings }
    func track(gmail:Bool = false, external:Bool = false) {
        guard panel == nil else { return }
        let connected = prefs.accounts.filter { !gmail || $0.provider != .icloud }
        autoLoad = !external || demo
        hint = !external && !gmail && !demo && prefs.identifyMail == true ? MailBridge.current() : nil
        guard let a = connected.first(where:{ $0.email == hint?.from }) ?? connected.first(where:{ $0.id == filter }) ?? connected.first else { settings(); return }
        source = a.id
        panel = .track
    }
    func route(_ url:URL) {
        guard url.scheme == "volley",url.host == "track",url.query == nil,url.fragment == nil,
              ["/gmail","/mail"].contains(url.path) else { return }
        NSApp?.activate(ignoringOtherApps:true)
        track(gmail:url.path == "/gmail", external:true)
    }
    func details(_ m:Letter) { selection = m.id; panel = .detail }
    func save(_ changed:[Letter] = [],deleted:[String] = []) {
        guard !demo else { return }
        do { try cache?.save(prefs,changed:changed,deleted:deleted) }
        catch { self.error = error.localizedDescription }
    }
    func flash(_ text:String) {
        noticeTask?.cancel()
        notice = text
        noticeTask = Task {
            try? await Task.sleep(for:.seconds(5))
            if !Task.isCancelled { notice = nil }
        }
    }
    func reset() { period = .all; contact = nil; filter = nil; category = .all; query = ""; selection = nil }
    func simulateOpen(_ m:Letter) {
        guard demo, let i = letters.firstIndex(where: { $0.id == m.id }), m.status(at:now) == .pending else { return }
        now = Date()
        letters[i].opened = now
    }
    func sentBefore(_ draft:SavedDraft) -> Bool {
        !demo && letters.contains { $0.account == draft.letter.account && $0.remoteID == draft.source }
    }
    func dispatch(_ draft:SavedDraft, remind:Bool? = nil, consent:Bool = false) async throws {
        guard !sending, let a = account(draft.letter.account), a.id == source, (a.provider == .demo) == demo, !sentBefore(draft) else {
            throw VolleyError.problem("Check the selected account and whether the draft was already sent.")
        }
        sending = true
        defer { sending = false }
        let (sent,warning) = try await AddOn.send(draft,account:a,prefs:prefs,consent:consent)
        now = Date()
        letters.insert(sent,at:0)
        if a.watchReplies == true && (remind ?? prefs.defaultReminder ?? false) {
            prefs.reminders[sent.id] = Reminder(due:Calendar.current.date(byAdding:.day,value:3,to:sent.date)!)
        }
        save([sent])
        reset()
        panel = nil
        flash(warning ?? "Sent with tracking from \(a.email)")
    }
    func connect(_ provider: Account.Provider, email: String, label: String, secret: Secret, metadata:Bool = false,
                 present: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }) async throws {
        guard let cache else { throw VolleyError.problem("Local storage unavailable.") }
        let credentials: Secret
        let address: String
        let oauth = provider == .gmail && !secret.clientID.isEmpty
        if oauth {
            (address, credentials) = try await Gmail.login(secret,metadata:metadata,present:present)
        } else {
            credentials = secret
            address = email.trimmed.lowercased()
            guard provider != .demo, address.validAddress, !secret.password.isEmpty else {
                throw VolleyError.problem("Enter your email and an app-specific password.")
            }
            if provider == .gmail {
                guard address.hasSuffix("@gmail.com") || address.hasSuffix("@googlemail.com"),
                      secret.password.range(of:#"^[a-zA-Z0-9]{16}\z"#,options:.regularExpression) != nil else {
                    throw VolleyError.problem("Use a personal Gmail address and the 16-character app password Google generated for Volley.")
                }
            }
            let session = IMAP(provider:provider)
            defer { session.close() }
            try await withTaskCancellationHandler {
                try await session.login(Account(email: address, label: "", provider: provider, color: 0), secret.password)
            } onCancel: { session.close() }
        }
        try Task.checkCancellation()
        var next = demo ? Preferences() : prefs
        let i = next.accounts.firstIndex { $0.email == address }
        var a = i.map { next.accounts[$0] } ?? Account(email: address, label: address, provider: provider, color: next.accounts.count % 5)
        guard a.provider == provider else { throw VolleyError.problem("This address is connected to another provider.") }
        a.watchReplies = metadata
        a.appPassword = !oauth
        a.metadataAccess = !oauth || metadata
        if !label.trimmed.isEmpty { a.label = label.trimmed }
        if let i { next.accounts[i] = a } else { next.accounts.append(a) }
        if next.endpoint.isEmpty || next.endpoint == Tracking.hosted.absoluteString {
            try Tracking.ensureHostedKey()
            next.endpoint = Tracking.hosted.absoluteString
        }
        try Vault.store(credentials, for: a.id)
        try cache.save(next)
        if demo { letters = []; demo = false }
        prefs = next
        reset()
        source = a.id
        if refreshed == nil { lastFailure = nil }
        nextReplyPoll = .distantPast
        Task { await sync() }
    }
    func remove(_ a: Account) async throws -> Bool {
        guard !syncing && !demo && !sending, let cache, account(a.id)?.email == a.email else {
            throw VolleyError.problem("Wait until the current operation finishes, then try disconnecting again.")
        }
        syncing = true
        defer { syncing = false }
        let removing = letters.filter { $0.account == a.id }
        try await Tracking.eraseHosted(removing)
        var confirmed = !a.usesGoogleAPI
        if a.usesGoogleAPI, let secret = try? Vault.read(a.id) {
            confirmed = await Gmail.revoke(secret)
        }
        let ids = removing.map(\.id)
        var next = prefs
        if next.menuAccount == a.id { next.menuAccount = nil }
        next.accounts.removeAll { $0.id == a.id }
        next.drafts.removeAll { $0.account == a.id }
        next.stars.subtract(ids); next.seen.subtract(ids); next.done.subtract(ids)
        for id in ids { next.reminders[id] = nil }
        try Vault.remove(a.id)
        if next.accounts.isEmpty {
            try Vault.remove(Tracking.vaultID)
            try Vault.remove(Tracking.hostedID)
            next = Preferences()
        }
        try cache.save(next, deleted: ids)
        for id in ids { gmailHeaderChecks[id] = nil }
        prefs = next
        letters.removeAll { $0.account == a.id }
        if next.accounts.isEmpty { (prefs, letters) = Demo.mailbox(now: Date()); demo = true }
        reset()
        return confirmed
    }

    func sync(manual:Bool = false) async {
        now = Date()
        guard !syncing else { return }
        if demo { if manual { flash("Sample activity · no live requests") }; return }
        syncing = true
        defer { syncing = false }
        var failures = [String]()
        do {
            if let (_,stored) = try cache?.load() {
                let known = Set(letters.map(\.id))
                letters += stored.filter { !known.contains($0.id) && account($0.account) != nil }
                importReminders()
            }
            if let base = Tracking.endpoint(prefs.endpoint) {
                let events = try await Tracking.poll(letters,base:base)
                guard Tracking.endpoint(prefs.endpoint) == base else { return }
                let alerts = mergeEvents(events)
                for (id,title,text) in alerts where prefs.notifications {
                    _ = await Notify.post(title,text,id:id)
                }
                refreshed = Date()
            } else if manual { flash("Connect a tracking service in Settings") }
        } catch { failures.append(error.localizedDescription) }
        if manual || now >= nextReplyPoll {
            nextReplyPoll = now.addingTimeInterval(300)
            for a in prefs.accounts where a.watchReplies == true {
                let candidates = letters.filter { $0.account == a.id && $0.replied == nil && ($0.expires > now || prefs.reminders[$0.id] != nil) }
                do {
                    let report = try await Replies.fetch(candidates,account:a)
                    guard let current = account(a.id), current.watchReplies == true, current.usesGoogleAPI == a.usesGoogleAPI else { continue }
                    if a.usesGoogleAPI {
                        let completed = Date()
                        for id in report.checked { gmailHeaderChecks[id] = completed }
                    }
                    for (id,date) in report.matches { markReply(id,at:date) }
                    for m in followUps where report.checked.contains(m.id) && due(m) && prefs.notifications && prefs.reminders[m.id]?.notified == false {
                        if await Notify.post("Follow up with \(m.person.displayName)?","No matching reply detected · \(m.displaySubject)",id:"due-"+m.id) {
                            prefs.reminders[m.id]?.notified = true
                            save()
                        }
                    }
                } catch { failures.append("\(a.label) reply check · \(error.localizedDescription)") }
            }
        }
        if prefs.notifications && prefs.showWeekly == true {
            let (week,stats) = Stats.lastWeek(letters,now:now)
            if (prefs.weeklySent ?? .distantPast) < week.end && !stats.mail.isEmpty,
               await Notify.post("Last week in Volley","\(stats.mail.count) tracked · \(stats.opens) possible opens · \(stats.replies) replies",id:"week-\(Int(week.end.timeIntervalSince1970))") {
                prefs.weeklySent = week.end
                save()
            }
        }
        lastFailure = failures.isEmpty ? nil : failures.joined(separator:"\n")
        if manual { reportRefresh(failures) }
    }

    func reportRefresh(_ failures:[String]) {
        let other = failures.filter { !$0.hasSuffix(Vault.advice) }
        if !other.isEmpty { error = other.joined(separator:"\n") }
        else if !failures.isEmpty { flash(Vault.advice) }
        else if !prefs.endpoint.isEmpty { flash("Activity refreshed") }
    }
}
