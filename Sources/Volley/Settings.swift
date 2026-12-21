import SwiftUI

struct SettingsPanel: View {
    @Bindable var box: Tracker
    @State private var page = 0
    @State private var excluded = ""
    @State private var busy = false
    @State private var status = ""
    @State private var remove: Account?
    @State private var host = ""
    @State private var key = ""
    @State private var success = false
    @State private var probing = false
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("Settings").font(.title2.bold())
                Spacer()
                Button("Done") { box.save(); box.panel = nil }.disabled(busy || probing).buttonStyle(Soft()).keyboardShortcut(.escape,modifiers:[])
            }
            Picker("",selection:$page) {
                Text("Accounts").tag(0)
                Text("Mail add-ons").tag(1)
                Text("Privacy & tracking").tag(2)
                Text("Alerts & menu").tag(3)
            }.disabled(busy || probing).pickerStyle(.segmented).labelsHidden().onChange(of:page) { status = "" }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    switch page {
                    case 0: accounts
                    case 1: integrations
                    case 2: privacy
                    default: alerts
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,3)
            }
            if !status.isEmpty { Text(status).font(.callout).foregroundStyle(success ? Color.mint : Color.red).textSelection(.enabled) }
        }.padding(24).frame(width:590,height:580).background(Color.paper)
            .interactiveDismissDisabled(busy || probing).onDisappear { box.save() }
            .onAppear { page = box.setupPage; host = box.prefs.endpoint; box.reviews = Review.load() }
            .confirmationDialog("Disconnect \(remove?.email ?? "")?",isPresented:Binding(get:{remove != nil},set:{if !$0 { remove = nil }}),presenting:remove) { account in
                Button("Disconnect and delete tracking data",role:.destructive) {
                    busy = true
                    status = ""
                    Task {
                        defer { busy = false }
                        do {
                            let confirmed = try await box.remove(account)
                            if !confirmed {
                                success = false
                                status = "Disconnected locally. Google revocation wasn’t confirmed. Remove Volley from Google Account → Third-party connections."
                            }
                        } catch { report(error) }
                    }
                }
            } message: { account in
                Text("This removes the account’s local tracking history, credentials and Volley-hosted trackers. Your provider’s mailbox stays intact." + (account.usesGoogleAPI ? " Volley will also revoke this account’s Google grant. Other Macs using the same grant may need to sign in again." : " Revoke the app password with your provider separately."))
            }
    }
    func report(_ error: Error) { status = error.localizedDescription; success = false }
    func hint(_ text:String) -> some View { Text(text).foregroundStyle(Color.muted).font(.callout).fixedSize(horizontal:false,vertical:true) }
    var accounts:some View {
        Group {
            if !CredentialIssues.shared.pending.isEmpty {
                Label("Keychain access paused",systemImage:"lock.fill").font(.headline)
                hint("An update or a locked keychain can interrupt access. Unlock your Mac, then restore access to the item below. Only macOS can ask for your Mac password.")
                ForEach(CredentialIssues.shared.pending.sorted(),id:\.self) { id in
                    HStack {
                        Text(box.account(id)?.email ?? (id == Tracking.hostedID ? "Hosted tracking" : "Tracking service"))
                        Spacer()
                        Button("Restore access") {
                            busy = true
                            status = ""
                            Task {
                                defer { busy = false }
                                do {
                                    try await Task.detached {
                                        try Vault.restore(id)
                                        // A one-time Allow can leave the next background read blocked.
                                        _ = try Vault.read(id)
                                    }.value
                                    box.nextReplyPoll = .distantPast
                                    await box.sync(manual:false)
                                    if !CredentialIssues.shared.pending.contains(id) {
                                        success = true
                                        status = "Access restored. Retry your last action."
                                    }
                                } catch { report(error) }
                            }
                        }.disabled(busy || box.syncing || box.sending)
                    }
                }
                Divider()
            }
            AccountSetup(box:box,busy:$busy,page:$page)
            if !box.demo {
                Divider()
                Text("Connected accounts").font(.headline)
                ForEach($box.prefs.accounts) { $a in
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Circle().fill(a.tint).frame(width:10,height:10)
                            Text(a.email).fontWeight(.medium)
                            Spacer()
                            Button("Disconnect") { remove = a }.disabled(box.syncing)
                        }
                        TextField("Account name",text:$a.label).textFieldStyle(.roundedBorder)
                        if a.metadataAccess == true || a.provider == .icloud {
                            Toggle("Check reply headers",isOn:Binding(get:{ a.watchReplies == true },set:{ a.watchReplies = $0; box.nextReplyPoll = .distantPast; box.save() }))
                        } else {
                            hint("To check reply headers, reconnect Gmail with reply checks enabled.")
                        }
                    }.disabled(busy)
                }
            }
        }
    }
    var integrations: some View {
        Group {
            Label("Gmail in Chrome",systemImage:"globe").font(.headline)
            hint("Open chrome://extensions and turn on Developer mode. Choose Load unpacked and select the Volley for Gmail folder. Reload Gmail. Enable the Chrome connection below. Send tracked opens a confirmation on your Mac.")
            Button("Show Gmail extension in Finder") {
                if let path = Bundle.main.resourceURL?.appending(path:"Volley for Gmail"),FileManager.default.fileExists(atPath:path.path) {
                    NSWorkspace.shared.activateFileViewerSelecting([path])
                } else { report(VolleyError.problem("Use the extension folder in the project or open the packaged app.")) }
            }.buttonStyle(Soft())
            HStack {
                Button("Enable Chrome connection") {
                    do { try ChromeBridge.install(); success = true; status = "Enabled. Reload Gmail in Chrome." } catch { report(error) }
                }.buttonStyle(Soft())
                Button("Remove connection") {
                    do { try ChromeBridge.uninstall(); success = true; status = "Chrome connection removed." } catch { report(error) }
                }
            }
            Label("Apple Mail on Mac",systemImage:"envelope").font(.headline)
            hint("Save your draft in Mail. Use Mail → Services → Track Saved Draft with Volley, or choose Track saved draft from Volley’s paper plane in the Mac menu bar. Works with synced Gmail and iCloud drafts.")
            Toggle("Match my visible Apple Mail draft when I use Volley",isOn:Binding(get:{ box.prefs.identifyMail == true },set:{ box.prefs.identifyMail = $0 }))
            hint("With Automation permission, Volley checks the sender, recipient and subject of one visible draft. If there’s no unique match, use the picker.")
            hint("Choose the draft, check the recipient and click Send with tracking. Your regular Send remains untracked. Volley never edits an open compose window.")
            Divider()
            TextField("First name on your dashboard",text:$box.prefs.name).textFieldStyle(.roundedBorder)
            ForEach($box.prefs.accounts) { $a in
                HStack {
                    Circle().fill(a.tint).frame(width:9,height:9)
                    Text(a.email).lineLimit(1)
                    Spacer()
                    Toggle("Allow tracking",isOn:$a.tracking).onChange(of:a.tracking) { box.save() }
                }
            }
        }.onDisappear { box.save() }
    }
    var privacy: some View {
        Group {
            Label("Tracking service",systemImage:"checkmark.shield").font(.headline)
            hint("Image requests are recorded for up to 30 days by random ID, time and a prefetch flag. Requests within 30 seconds are grouped. Network providers still process requests. A request never proves that a person read your email.")
            hint("Use your own linked addresses, permitted reviewed contacts, or confirm explicit prior recipient consent for an individual send with a visible notice. Group, sensitive and commercial mail stay excluded.")

            if box.demo {
                hint("Connect an account before configuring a live service. Demo mail never contacts a tracking server.")
            } else {
                if box.prefs.endpoint == Tracking.hosted.absoluteString {
                    Label("Volley hosted tracking connected",systemImage:"checkmark.circle.fill").foregroundStyle(Color.mint)
                    hint("This Mac has its own access key. No server setup is needed. You can stop individual messages from their timelines.")
                } else {
                    Button("Use Volley hosted tracking") {
                        do {
                            try Tracking.ensureHostedKey()
                            box.prefs.endpoint = Tracking.hosted.absoluteString; box.save()
                            success = true; status = "Connected to Volley."
                        } catch { report(error) }
                    }.buttonStyle(Soft())
                }
                DisclosureGroup("Advanced · self-hosted service") {
                TextField("https://your-worker.workers.dev",text:$host).disabled(probing)
                SecureField("Worker secret (32+ characters)",text:$key).disabled(probing)
                HStack {
                    Button(probing ? "Checking…" : "Verify and connect") {
                        guard let base = Tracking.endpoint(host.trimmed), !Tracking.isHosted(base), !key.trimmed.hasPrefix("vol3_"), key.trimmed.count >= 32 else {
                            report(VolleyError.problem("Use an HTTPS origin and a key of at least 32 characters.")); return
                        }
                        probing = true
                        let secret = key.trimmed
                        Task {
                            defer { probing = false }
                            do {
                                let test = UUID().uuidString.lowercased()
                                let result:[String:[Signal]] = try await HTTP.fetch(base.appending(path:"v2/events"),token:secret,post:JSONEncoder().encode([test]))
                                guard result[test] != nil else { throw VolleyError.problem("Check the service URL and version.") }
                                try Vault.store(Secret(password:secret),for:Tracking.vaultID)
                                box.prefs.endpoint = base.absoluteString; box.save(); key = ""
                                success = true; status = "Tracking connected. Try a draft between two of your linked accounts."
                            } catch { report(error) }
                        }
                    }.buttonStyle(Soft())
                    Button("Disconnect") {
                        do {
                            try Vault.remove(Tracking.vaultID)
                            box.prefs.endpoint = ""; host = ""; key = ""; box.save()
                            success = true; status = "Tracking disconnected. Previously sent links can still work until expiration."
                        } catch { report(error) }
                    }.disabled(box.prefs.endpoint.isEmpty || box.prefs.endpoint == Tracking.hosted.absoluteString)
                }.disabled(probing)
                }
            }
            Divider()
            Text("Never track these recipients").font(.headline)
            HStack {
                TextField("Email address",text:$excluded)
                Button("Exclude") { box.exclude(excluded,true); excluded = "" }.disabled(!excluded.trimmed.validAddress)
            }
            ForEach((box.prefs.exclusions ?? []).sorted(),id:\.self) { peer in
                HStack {
                    Text(peer)
                    Spacer()
                    Button("Remove") { box.exclude(peer,false) }
                }
            }
            hint("Exclusions apply to future drafts. Stop an existing tracker in its timeline.")
        }.textFieldStyle(.roundedBorder)
    }
    var alerts:some View {
        Group {
            Label("Activity alerts",systemImage:"bell").font(.headline)
            Toggle("Allow Mac notifications",isOn:Binding(get:{ box.prefs.notifications },set:{ enabled in
                if !enabled { box.prefs.notifications = false; box.save(); return }
                Task {
                    do {
                        if !box.demo { try await Notify.enable() }
                        box.prefs.notifications = true
                        if box.prefs.alertOptions == nil { box.prefs.alertOptions = .first }
                        box.save()
                    } catch { report(error) }
                }
            }))
            Picker("Image alerts",selection:Binding(get:{box.prefs.alertOptions ?? .first},set:{box.prefs.alertOptions = $0})) {
                ForEach(AlertMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
            }.disabled(!box.prefs.notifications)
            Toggle("Show last week’s report each Monday",isOn:Binding(get:{box.prefs.showWeekly == true},set:{box.prefs.showWeekly = $0})).disabled(!box.prefs.notifications)
            Toggle("Remind me after 3 days without a reply",isOn:Binding(get:{box.prefs.defaultReminder == true},set:{box.prefs.defaultReminder = $0}))
            hint(box.demo ? "Demo preferences are temporary. Sample activity never sends notifications." : "Keep Volley running for alerts. Reminders require reply checks for that account. Possible opens refresh about every 15 seconds with alerts on.")
            Divider()
            Label("Menu bar feed",systemImage:"menubar.rectangle").font(.headline)
            Picker("Account",selection:$box.prefs.menuAccount) {
                Text("All accounts").tag(nil as String?)
                ForEach(box.prefs.accounts) { a in Text(a.label).tag(Optional(a.id)) }
            }
            Picker("Activity",selection:Binding(get:{box.prefs.menuCategory ?? .all},set:{box.prefs.menuCategory = $0})) {
                ForEach(ActivityFilter.allCases) { f in Text(f.rawValue).tag(f) }
            }
            Stepper("Show \(box.prefs.menuCount ?? 4) messages",value:Binding(get:{box.prefs.menuCount ?? 4},set:{box.prefs.menuCount = $0}),in:1...8)
        }
    }
}
