import AppKit

extension Tracker {
    var menuItems:[Letter] {
        let a = prefs.menuAccount
        let f = prefs.menuCategory ?? .all
        return Array(letters.filter { (a == nil || a == $0.account) && $0.matches(f,now:now) }
            .sorted { $0.lastActivity > $1.lastActivity }.prefix(prefs.menuCount ?? 4))
    }
    func insights(_ page:Int) { insightPage = page; panel = .insights }
    func history(_ address:String) {
        reset()
        contact = address
        panel = nil
    }
    func exclude(_ address:String, _ enabled:Bool) {
        var set = prefs.exclusions ?? []
        if enabled { set.insert(address.address) } else { set.remove(address.address) }
        prefs.exclusions = set
        save()
    }
    func importReminders() {
        var changed:[Letter] = []
        for i in letters.indices where letters[i].scheduleOnImport == true {
            let m = letters[i]
            if m.replied == nil { setReminder(m) }
            letters[i].scheduleOnImport = nil
            changed.append(letters[i])
        }
        if !changed.isEmpty { save(changed) }
    }
    var followUps:[Letter] {
        letters.filter { prefs.reminders[$0.id] != nil && $0.replied == nil }
            .sorted { prefs.reminders[$0.id]!.due < prefs.reminders[$1.id]!.due }
    }
    func due(_ mail:Letter) -> Bool { (prefs.reminders[mail.id]?.due ?? .distantFuture) <= now }
    func setReminder(_ m:Letter, from date:Date? = nil) {
        guard m.replied == nil else { return }
        prefs.reminders[m.id] = Reminder(due:Calendar.current.date(byAdding:.day,value:3,to:date ?? m.date)!)
        save()
    }
    func markReply(_ id:String, at date:Date?) {
        guard let i = letters.firstIndex(where:{ $0.id == id }) else { return }
        letters[i].replied = date
        if date != nil { prefs.reminders[id] = nil }
        save([letters[i]])
    }
    func ignore(_ id:Int64, in m:Letter) {
        guard let i = letters.firstIndex(where:{ $0.id == m.id }) else { return }
        letters[i].excludeSignal(id)
        save([letters[i]])
    }
    func mergeEvents(_ events:[String:[Signal]]) -> [(String,String,String)] {
        var changed:[Letter] = []
        var alerts:[(String,String,String)] = []
        for i in letters.indices {
            let m = letters[i]
            guard m.stopped == nil, let id = m.event,let hits = events[id] else { continue }
            let added = letters[i].merge(hits)
            guard !added.isEmpty else { continue }
            changed.append(letters[i])
            let mode = prefs.alertOptions ?? .off
            if mode == .off || (mode == .first && m.firstOpen != nil) { continue }
            for s in added.sorted(by:{ $0.at < $1.at }) where !s.prefetch && s.ignored != true {
                alerts.append(("\(id)-\(s.id)","Possible open · \(m.person.displayName)",m.displaySubject))
                if mode == .first { break }
            }
        }
        if !changed.isEmpty { save(changed) }
        return alerts
    }
    private func suppress(_ m:Letter, stop:Bool) async throws {
        guard !demo, m.stopped == nil, m.expires > Date() else { return }
        guard let base = Tracking.endpoint(prefs.endpoint), (m.service == nil && !Tracking.isHosted(base)) || m.service == base.host, let id = m.event else {
            throw VolleyError.problem("Reconnect this message’s original tracking service to protect self-opens or stop tracking.")
        }
        try await Tracking.suppress(id,base:base,stop:stop)
    }
    func stop(_ m:Letter) async throws {
        try await suppress(m,stop:true)
        guard let i = letters.firstIndex(where:{ $0.id == m.id }) else { return }
        letters[i].stopped = Date()
        save([letters[i]])
    }
    func original(_ m:Letter) async throws {
        guard let a = account(m.account), let url = m.original(provider:a.provider) else {
            throw VolleyError.problem("Sample messages have no original in your mailbox.")
        }
        try await suppress(m,stop:false)
        guard NSWorkspace.shared.open(url) else { throw VolleyError.problem("Open Sent in your mail app and search for “\(m.displaySubject)”.") }
    }
}
