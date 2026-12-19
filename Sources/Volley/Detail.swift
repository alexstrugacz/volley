import SwiftUI

struct Timeline: View {
    @Bindable var box: Tracker
    let fallback:Letter
    var mail:Letter { box.letters.first(where:{ $0.id == fallback.id }) ?? fallback }
    @State private var failure = ""
    @State private var confirming = false
    @State private var busy = false
    func step(_ icon:String,_ text:String,_ color:Color,_ detail:String) -> some View {
        HStack(spacing:13) {
            Image(systemName:icon).foregroundStyle(color).frame(width:33,height:33).background(color.opacity(0.10),in:Circle())
            VStack(alignment:.leading,spacing:4) {
                Text(text).fontWeight(.semibold)
                Text(detail).font(.system(size:12)).foregroundStyle(Color.muted)
            }
        }
    }
    func timestamp(_ d:Date) -> String { d.formatted(date:.abbreviated,time:.standard) }
    func perform(_ action:@escaping () async throws -> Void) {
        failure = ""; busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch { failure = error.localizedDescription }
        }
    }
    var body: some View {
        let m = mail
        let a = box.account(m.account)
        let active = m.stopped == nil && m.expires > box.now
        return VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("Tracking timeline").font(.title2.bold())
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Done") { box.panel = nil }.keyboardShortcut(.escape,modifiers:[]).buttonStyle(Soft())
            }
            HStack(spacing:12) {
                Avatar(name:m.person.displayName,size:40)
                VStack(alignment:.leading,spacing:4) {
                    Text(m.displaySubject).font(.headline).lineLimit(2)
                    Text(m.peer).foregroundStyle(Color.muted).textSelection(.enabled)
                }
                Spacer()
                Button("History") { box.history(m.peer) }.buttonStyle(Soft())
                if !box.demo {
                    Button("Open original ↗") { perform { try await box.original(m) } }
                        .buttonStyle(Soft()).help("Mutes all image requests for this link for 45 seconds, including possible recipient activity.")
                }
            }.padding(13).background(Color.side,in:RoundedRectangle(cornerRadius:11))
            ScrollView {
                VStack(alignment:.leading,spacing:13) {
                    step("paperplane.fill",box.demo ? "Simulated send" : "Sent from \(m.from)",.violet,timestamp(m.date))
                    ForEach(Array(m.recorded.enumerated()),id:\.element.id) { index,signal in
                        if let reply = m.replied, reply < signal.date, index == 0 || m.recorded[index-1].date <= reply {
                            step("arrowshape.turn.up.left.fill","Replied",.violet,timestamp(reply))
                        }
                        HStack {
                            if signal.ignored == true {
                                step("eye.slash","Excluded as my view",.muted,timestamp(signal.date))
                            } else {
                                step(signal.prefetch ? "bolt.horizontal.circle" : "eye.fill",signal.prefetch ? "Possible automated load · prefetch" : "Possible open",signal.prefetch ? .muted : .mint,timestamp(signal.date))
                                Spacer()
                                Button("Mark as mine") { box.ignore(signal.id,in:m) }.buttonStyle(Soft(tint:.muted))
                            }
                        }
                    }
                    if let reply = m.replied, reply >= (m.recorded.last?.date ?? .distantPast) { step("arrowshape.turn.up.left.fill","Replied",.violet,timestamp(reply)) }
                    if let stopped = m.stopped { step("pause.circle","Tracking stopped",.muted,timestamp(stopped)) }
                    else if !active { step("hourglass","Tracking expired",.muted,timestamp(m.expires)) }
                    else if m.signals.isEmpty && m.replied == nil { step("clock","No signal yet",.amber,"Tracking until "+timestamp(m.expires)) }
                    if let reminder = box.prefs.reminders[m.id] {
                        step("bell","Follow-up"+(box.due(m) ? " due" : ""),.amber,timestamp(reminder.due))
                    }
                    if a?.usesGoogleAPI == true, a?.watchReplies == true, let checked = box.gmailHeaderChecks[m.id] {
                        Label("Gmail headers last checked for replies · " + timestamp(checked),systemImage:"envelope.badge")
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                }.padding(6).frame(maxWidth:.infinity,alignment:.leading)
            }
            Text("An image request can come from a person, a forwarded copy or an automatic download. Flagged prefetches are counted separately. Blocked images leave no signal.")
                .foregroundStyle(Color.muted).font(.callout).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                if box.demo && active {
                    Button("Simulate open") {
                        box.now = Date()
                        if let id = m.event { _ = box.mergeEvents([id:[Signal(at:box.now.timeIntervalSince1970,prefetch:false)]]) }
                    }.buttonStyle(Soft())
                }
                Button(m.replied == nil ? "Mark replied" : "Undo reply") { box.markReply(m.id,at:m.replied == nil ? Date() : nil) }.buttonStyle(Soft())
                if m.replied == nil {
                    if box.prefs.reminders[m.id] != nil {
                        Button("Cancel reminder") { box.prefs.reminders[m.id] = nil; box.save() }.buttonStyle(Soft())
                    } else if a?.watchReplies == true {
                        Button("Remind in 3 days") { box.setReminder(m,from:Date()) }.buttonStyle(Soft())
                    } else { Text("Enable reply checks for reminders.").font(.callout).foregroundStyle(Color.muted) }
                }
                Spacer()
            }
            HStack {
                Toggle("Never track future mail to this address",isOn:Binding(get:{box.prefs.exclusions?.contains(m.peer) == true},set:{box.exclude(m.peer,$0)}))
                Spacer()
                if active {
                    Button("Stop tracking") { confirming = true }.buttonStyle(Soft(tint:.red))
                        .confirmationDialog("Stop recording future requests for this message?",isPresented:$confirming) {
                            Button("Stop tracking",role:.destructive) { perform { try await box.stop(m) } }
                        } message: { Text("Your existing history stays on this Mac. This cannot be undone.") }
                }
            }
            if !failure.isEmpty { Text(failure).font(.callout).foregroundStyle(Color.red).textSelection(.enabled) }
        }.padding(24).frame(width:590,height:555).background(Color.paper).disabled(busy).interactiveDismissDisabled(busy)
    }
}
