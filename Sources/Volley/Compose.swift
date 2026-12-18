import SwiftUI

struct DraftReview: View {
    @Bindable var box: Tracker
    @State private var items: [SavedDraft] = []
    @State private var selected: String?
    @State private var loading = false
    @State private var loaded = false
    @State private var consent = false
    @State private var remind = false
    @State private var sensitive = false
    @State private var failure: String?
    var account: Account? { box.source.flatMap(box.account) }
    var draft: SavedDraft? { items.first { $0.id == selected } }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Image(systemName:"paperplane.fill").foregroundStyle(Color.violet)
                Text("Track a saved draft").font(.title2.weight(.bold))
                Spacer()
                if box.demo { Tag(text:"Simulation only",icon:"sparkles",color:.violet) }
                Button { box.panel = nil } label: { Image(systemName:"xmark.circle.fill").font(.title2).foregroundStyle(Color.muted) }
                    .buttonStyle(.plain).keyboardShortcut(.escape,modifiers:[])
            }
            Text("Finish writing in Gmail or Apple Mail. Save the draft, then review the synced version here. Use your regular Send button for untracked mail.")
                .foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            HStack {
                Picker("From",selection:$box.source) {
                    ForEach(box.prefs.accounts) { a in Text(a.label+" · "+a.email).tag(Optional(a.id)) }
                }.disabled(loading).onChange(of:box.source) {
                    items = []; selected = nil; loaded = false; failure = nil; sensitive = false
                    load()
                }
                Button(loaded ? "Refresh" : "Find drafts") { load() }.disabled(loading).buttonStyle(Soft())
            }
            Divider()
            if let chosen = draft, let a = account {
                review(chosen,a)
            } else if loading {
                ProgressView("Checking saved drafts…").frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                if items.isEmpty {
                    ContentUnavailableView(loaded ? "No saved drafts found" : "Ready when you are",systemImage:"doc.text.magnifyingglass",description:Text(loaded ? "Wait for your mail app to sync, then refresh." : "Find drafts fetches up to 10 from the selected account. Messages stay in memory during review."))
                        .frame(maxHeight:.infinity)
                } else {
                    ScrollView {
                        VStack(spacing:4) {
                            ForEach(items) { item in
                                let sent = box.sentBefore(item)
                                Button {
                                    selected = item.id; failure = nil; sensitive = false
                                } label: {
                                    HStack(spacing:12) {
                                        Avatar(name:item.letter.person.displayName)
                                        VStack(alignment:.leading,spacing:5) {
                                            Text(item.letter.displaySubject).fontWeight(.semibold).lineLimit(1)
                                            Text(item.letter.to.isEmpty ? "No recipient" : item.letter.to).foregroundStyle(Color.muted).lineLimit(1)
                                        }
                                        Spacer()
                                        if sent { Tag(text:"Already sent",icon:"checkmark",color:.mint) }
                                        else { Label("Review",systemImage:"chevron.right").foregroundStyle(Color.violet) }
                                    }.padding(12).background(Color.side,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(sent)
                            }
                        }
                    }
                }
            }
            if let failure { Text(failure).font(.callout).foregroundStyle(Color.red).textSelection(.enabled) }
        }.padding(24).frame(width:610,height:590).background(Color.paper)
            .interactiveDismissDisabled(box.sending).disabled(box.sending)
            .onAppear { box.reviews = Review.load(); if box.autoLoad { load() } }
    }
    func load() {
        guard let a = account else { return }
        consent = false; loading = true; selected = nil; failure = nil; items = []
        Task {
            defer { loading = false; loaded = true }
            do {
                items = try await AddOn.fetch(a)
                remind = box.prefs.defaultReminder == true
                let candidate = box.hint?.unique(items) ?? (box.hint == nil && items.count == 1 ? items.first : nil)
                if let candidate, !box.sentBefore(candidate) { selected = candidate.id }
                else if box.hint != nil { failure = "No unique match for the Mail window. Check the account and saved draft." }
            } catch { failure = error.localizedDescription }
        }
    }
    func review(_ item:SavedDraft,_ a:Account) -> some View {
        let reason = item.reason(a,prefs:box.prefs,reviews:box.reviews,now:Date())
        let requiresConsent = reason == Tracking.consentRequired
        let blocked = requiresConsent && consent ? nil : reason
        let mail = item.letter
        return VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(mail.displaySubject).font(.headline).lineLimit(2)
                Spacer()
                Button("Change draft") { consent = false; selected = nil; failure = nil }.buttonStyle(Soft(tint:.muted))
            }
            Text("To  ·  \(mail.peer)").fontWeight(.medium).textSelection(.enabled)
            ScrollView {
                Text(verbatim:mail.body).textSelection(.enabled).lineSpacing(3).frame(maxWidth:.infinity,alignment:.leading)
            }.padding(12).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.side,in:RoundedRectangle(cornerRadius:10))
            if a.watchReplies == true { Toggle("Remind me in 3 days if no reply is detected",isOn:$remind) }
            Toggle("Sensitive or commercial message",isOn:$sensitive)
            if requiresConsent && !sensitive {
                Toggle("I have this recipient’s explicit consent and permission under applicable rules.",isOn:$consent)
                Text("Volley will add a visible tracking notice and an image. Only confirm prior consent for this message.").font(.callout).foregroundStyle(Color.muted)
            }
            if sensitive || (blocked != nil && !requiresConsent) {
                Text(sensitive ? "Tracking excluded. Send normally in your mail app." : blocked ?? "").font(.callout).foregroundStyle(Color.amber)
            } else if !a.usesGoogleAPI && a.provider != .demo {
                Text("The saved draft stays in your mail app after sending. Discard it there to avoid sending twice.").font(.callout).foregroundStyle(Color.amber)
            } else {
                Text(box.demo ? "Try this example, then simulate an image request from its timeline." : "This sends the saved Gmail draft and adds a tracking image.").font(.callout).foregroundStyle(Color.muted)
            }
            HStack {
                Button("Cancel") { box.panel = nil }.buttonStyle(.plain)
                Spacer()
                if box.sending { ProgressView().controlSize(.small) }
                Button {
                    failure = nil
                    Task {
                        do { try await box.dispatch(item,remind:remind,consent:requiresConsent && consent) }
                        catch { failure = error.localizedDescription + " Check Sent before retrying." }
                    }
                } label: { Label(box.demo ? "Simulate tracked send" : "Send with tracking",systemImage:"paperplane.fill") }
                    .buttonStyle(Filled()).disabled(sensitive || blocked != nil).opacity(sensitive || blocked != nil ? 0.4 : 1)
            }
        }
    }
}
