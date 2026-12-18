import SwiftUI

extension ActivityFilter {
    var tint:Color {
        switch self {
        case .opened: .mint
        case .replied,.all: .violet
        case .pending: .amber
        default: .muted
        }
    }
    func label(_ m:Letter) -> String {
        switch self {
        case .opened: m.possible.count > 1 ? "Possible open ×\(m.possible.count)" : "Possible open"
        case .automated: "Likely preload"
        default: rawValue
        }
    }
}

struct DashboardStats:View {
    @Bindable var box:Tracker
    var body:some View {
        let stats = Stats(mail:box.base)
        VStack(spacing:10) {
            HStack {
                Menu {
                    Picker("Sent within",selection:$box.period) {
                        ForEach(IntervalChoice.allCases) { p in Text(p.rawValue).tag(p) }
                    }
                } label: { Label("Sent · "+box.period.rawValue,systemImage:"calendar") }.menuStyle(.borderlessButton).fixedSize()
                if let peer = box.contact {
                    Button { box.contact = nil } label: { Label(peer,systemImage:"xmark.circle.fill").lineLimit(1) }.buttonStyle(.plain)
                }
                Spacer()
                Button("People") { box.insights(1) }.buttonStyle(.plain)
                Text("·").foregroundStyle(Color.muted)
                Button("Weekly report") { box.insights(2) }.buttonStyle(.plain)
                Text("·").foregroundStyle(Color.muted)
                Button("Heatmap") { box.insights(0) }.buttonStyle(.plain)
            }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.violet)
            HStack(spacing:0) {
                stat(.all,"Tracked",stats.mail.count)
                stat(.opened,"Possible opens",stats.opens)
                stat(.pending,"No signal yet",stats.pending(box.now))
                stat(.replied,"Replied",stats.replies)
            }.padding(4).background(Color.side,in:RoundedRectangle(cornerRadius:13))
        }.padding(.top,16)
    }
    func stat(_ f:ActivityFilter,_ name:String,_ n:Int) -> some View {
        Button { box.category = f } label: {
            HStack(spacing:7) {
                Image(systemName:f.icon).foregroundStyle(f.tint)
                Text("\(n)").font(.system(size:19,weight:.bold,design:.rounded)).monospacedDigit()
                Text(name).font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.85)
            }.frame(maxWidth:.infinity).frame(height:48)
                .background(box.category == f ? Color.paper : .clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct Insights:View {
    @Bindable var box:Tracker
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Text("Insights").font(.title2.bold())
                Spacer()
                if box.demo { Tag(text:"Sample activity",icon:"sparkles",color:.violet) }
                Button("Done") { box.panel = nil }.keyboardShortcut(.escape,modifiers:[]).buttonStyle(Soft())
            }
            Picker("View",selection:$box.insightPage) {
                Text("Heatmap").tag(0)
                Text("People").tag(1)
                Text("Weekly report").tag(2)
                Text("Follow-ups").tag(3)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    switch box.insightPage {
                    case 0:
                        Text("Possible opens by local time").font(.title3.bold())
                        Text("For \(box.base.count) tracked messages in your dashboard selection. Includes repeat requests and excludes flagged preloads and your own marked views.").foregroundStyle(Color.muted)
                        Heatmap(mail:box.base)
                        Text("An image request can come from a privacy service, an automatic download or a forwarded copy. It can’t verify who read the message.").foregroundStyle(Color.muted)
                    case 1: people
                    case 2: report
                    default: reminders
                    }
                }.fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(3)
            }
        }.padding(24).frame(width:696,height:510).background(Color.paper)
    }
    var people:some View {
        let entries = Stats(mail:box.letters).contacts
        return VStack(alignment:.leading,spacing:10) {
            Text("Recipients across all accounts").font(.headline)
            if entries.isEmpty { Text("Track a draft to start a contact history.") }
            ForEach(entries,id:\.0) { address,messages in
                let s = Stats(mail:messages)
                Button { box.history(address) } label: {
                    HStack(spacing:12) {
                        Avatar(name:messages[0].person.displayName)
                        VStack(alignment:.leading,spacing:4) {
                            Text(address).fontWeight(.semibold).lineLimit(1)
                            Text("\(messages.count) tracked · \(s.opens) with possible opens · \(s.replies) replied").foregroundStyle(Color.muted)
                        }
                        Spacer()
                        Text(messages[0].date.formatted(date:.abbreviated,time:.omitted)).foregroundStyle(Color.muted)
                        Image(systemName:"chevron.right")
                    }.padding(11).background(Color.side,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    var report:some View {
        let (interval,s) = Stats.lastWeek(box.letters,now:box.now)
        return VStack(alignment:.leading,spacing:16) {
            Text(interval.start.formatted(date:.abbreviated,time:.omitted)+" – "+interval.end.addingTimeInterval(-1).formatted(date:.abbreviated,time:.omitted)).font(.title3.bold())
            Text("Mail sent last week across all accounts, with activity through Sunday.").foregroundStyle(Color.muted)
            HStack {
                metric("Tracked",s.mail.count)
                metric("Possible opens",s.opens)
                metric("Repeat requests",s.repeats)
                metric("Replies",s.replies)
            }
            Text("\(s.contacts.count) recipients").font(.headline)
            ForEach(box.prefs.accounts) { a in
                let subset = Stats(mail:s.mail.filter { $0.account == a.id })
                HStack {
                    Circle().fill(a.tint).frame(width:9,height:9)
                    Text(a.label)
                    Spacer()
                    Text("\(subset.mail.count) tracked · \(subset.opens) with possible opens · \(subset.replies) replied").foregroundStyle(Color.muted)
                }
            }
            Text("Counts may overlap. Reply checks are optional. Weekly summaries stay on your Mac.").font(.callout).foregroundStyle(Color.muted)
        }
    }
    func metric(_ text:String,_ count:Int) -> some View {
        VStack(spacing:4) {
            Text("\(count)").font(.system(size:24,weight:.bold,design:.rounded)).foregroundStyle(Color.violet)
            Text(text).font(.callout)
        }.frame(maxWidth:.infinity).padding(.vertical,16).background(Color.wash,in:RoundedRectangle(cornerRadius:12))
    }
    var reminders:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Follow-ups across all accounts").font(.headline)
            Text("Matching replies clear reminders. Automatic replies and image requests leave them in place.").foregroundStyle(Color.muted)
            if box.followUps.isEmpty { Text("You’re all caught up. Add a reminder from a message timeline.") }
            ForEach(box.followUps) { m in
                if let r = box.prefs.reminders[m.id] {
                    HStack {
                        Button { box.history(m.peer); box.query = m.subject } label: {
                            VStack(alignment:.leading,spacing:4) {
                                Text(m.displaySubject).fontWeight(.semibold).lineLimit(1)
                                Text(m.peer).foregroundStyle(Color.muted)
                                Text((box.due(m) ? "Due · " : "")+r.due.formatted(date:.abbreviated,time:.shortened)).foregroundStyle(box.due(m) ? Color.amber : Color.violet)
                            }
                        }.buttonStyle(.plain)
                        Spacer()
                        Button("In 3 days") { box.setReminder(m,from:Date()) }.buttonStyle(Soft())
                        Button("Done") { box.prefs.reminders[m.id] = nil; box.save() }.buttonStyle(Soft(tint:.mint))
                    }.padding(12).background(Color.side,in:RoundedRectangle(cornerRadius:10))
                }
            }
        }
    }
}

struct Heatmap:View {
    let mail:[Letter]
    var body:some View {
        let cells = Stats(mail:mail).heatmap()
        let top = max(1,cells.flatMap { $0 }.max() ?? 1)
        let names = ["Mon","Tue","Wed","Thu","Fri","Sat","Sun"]
        VStack(spacing:5) {
            HStack(spacing:4) {
                Spacer().frame(width:30)
                ForEach(0..<24,id:\.self) { h in
                    Text(h%3 == 0 ? "\(h)" : "").frame(maxWidth:.infinity)
                }
            }
            ForEach(0..<7,id:\.self) { d in
                HStack(spacing:4) {
                    Text(names[d]).frame(width:30,alignment:.leading)
                    ForEach(0..<24,id:\.self) { h in
                        let n = cells[d][h]
                        let description = "\(names[d]) \(h):00 · \(n) possible open\(n == 1 ? "" : "s")"
                        RoundedRectangle(cornerRadius:4).fill(n == 0 ? Color.line : Color.violet.opacity(0.3 + 0.7 * Double(n)/Double(top)))
                            .frame(height:21).help(description).accessibilityLabel(description)
                    }
                }
            }
            HStack {
                Text("Hour of day · \(TimeZone.current.identifier)")
                Spacer()
                Text("0")
                ForEach(0..<5,id:\.self) { i in RoundedRectangle(cornerRadius:3).fill(i == 0 ? Color.line : Color.violet.opacity(0.3+0.175*Double(i))).frame(width:14,height:14) }
                Text("\(top)")
            }.padding(.top,8)
        }.font(.caption).foregroundStyle(Color.muted)
    }
}
