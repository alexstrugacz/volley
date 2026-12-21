import SwiftUI

struct Home: View {
    @Bindable var box:Tracker
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing:0) {
            Sidebar(box:box).frame(width:222).background(Color.side.ignoresSafeArea())
            Rectangle().fill(Color.line).frame(width:1).ignoresSafeArea()
            VStack(spacing:0) {
                HStack(spacing:12) {
                    Text(box.category == .all ? "Tracking activity" : box.category.rawValue)
                        .font(.system(size:17,weight:.semibold))
                    Spacer()
                    HStack(spacing:8) {
                        Image(systemName:"magnifyingglass")
                        TextField("Search tracked mail",text:$box.query)
                            .focused($searching).textFieldStyle(.plain).foregroundStyle(Color.ink)
                            .onExitCommand { box.query = ""; searching = false }
                        if box.query.isEmpty {
                            Button("⌘ K") { searching = true }.keyboardShortcut("k").buttonStyle(.plain)
                                .font(.system(size:11,weight:.medium)).padding(.horizontal,5).padding(.vertical,2)
                                .background(Color.paper,in:RoundedRectangle(cornerRadius:4))
                        } else {
                            Button { box.query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal,10).frame(width:232,height:32)
                        .foregroundStyle(Color.muted).background(Color.side,in:RoundedRectangle(cornerRadius:9))
                        .overlay(RoundedRectangle(cornerRadius:9).stroke(Color.line))
                    Button { Task { await box.sync(manual:true) } } label: {
                        if box.syncing { ProgressView().controlSize(.small).frame(width:26) }
                        else { Image(systemName:"arrow.clockwise").frame(width:26,height:26).foregroundStyle(Color.muted) }
                    }.buttonStyle(.plain).disabled(box.syncing).help("Refresh activity  ⌘R")
                }.padding(.horizontal,30).frame(height:60)
                ActivityList(box:box)
            }.background(Color.paper.ignoresSafeArea())
        }.frame(minWidth:932,minHeight:608).foregroundStyle(Color.ink).tint(.violet)
            .overlay(alignment:.bottom) {
                if let text = box.notice {
                    Text(text).font(.system(size:13,weight:.medium)).padding(.vertical,12).padding(.horizontal,18)
                        .background(.regularMaterial,in:Capsule()).shadow(color:.black.opacity(0.13),radius:10,y:4)
                        .padding(.bottom,20).transition(.move(edge:.bottom).combined(with:.opacity))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration:0.18),value:box.notice)
            .sheet(item:$box.panel) { panel in
                Group {
                    switch panel {
                    case .settings: SettingsPanel(box:box)
                    case .insights: Insights(box:box)
                    case .track: DraftReview(box:box)
                    case .detail: if let m = box.selected { Timeline(box:box,fallback:m) }
                    }
                }.tint(.violet).foregroundStyle(Color.ink)
            }
            .alert("Volley",isPresented:Binding(get:{box.error != nil && box.panel == nil},set:{if !$0 {box.error = nil}})) {
                Button("OK") { box.error = nil }
            } message: { Text(box.error ?? "") }
    }
}

struct Sidebar: View {
    @Bindable var box: Tracker
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                Logo().frame(width:30,height:30)
                Text("Volley").font(.system(size:22,weight:.bold,design:.rounded)).tracking(-0.6)
            }.padding(.horizontal,9).frame(height:60)
            Button { box.track() } label: {
                HStack(spacing:8) {
                    Image(systemName:"paperplane")
                    Text("Track draft")
                    Spacer()
                    Text("⌘T").font(.system(size:12)).opacity(0.78)
                }
            }.buttonStyle(Filled()).help("Send a saved draft with tracking").padding(.top,9).padding(.bottom,15)
            ScrollView(showsIndicators:false) {
                VStack(spacing:4) {
                    ForEach(ActivityFilter.allCases.filter { item in item != .stopped && item != .expired || box.category == item || box.letters.contains(where: { $0.status(at:box.now) == item }) }) { item in
                        let selected = item == box.category
                        let n = box.base.filter { $0.matches(item,now:box.now) }.count
                        Button { box.category = item } label: {
                            HStack(spacing:10) {
                                Image(systemName:item.icon).font(.system(size:14.5)).frame(width:19)
                                Text(item.rawValue).fontWeight(selected ? .semibold : .medium)
                                Spacer()
                                Text("\(n)").font(.system(size:12,weight:.medium)).monospacedDigit().foregroundStyle(selected ? Color.violet : Color.muted)
                            }.padding(.horizontal,11).frame(height:32)
                                .foregroundStyle(selected ? Color.violet : Color.ink)
                                .background(selected ? Color.wash : .clear,in:RoundedRectangle(cornerRadius:9)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    Divider().padding(.vertical,6)
                    Button { box.insights(3) } label: {
                        HStack(spacing:10) {
                            Image(systemName:"bell").frame(width:19)
                            Text("Follow-ups")
                            Spacer()
                            Text("\(box.followUps.count)").font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted)
                        }.padding(.horizontal,11).frame(height:31).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { box.insights(0) } label: {
                        HStack(spacing:10) {
                            Image(systemName:"chart.bar").frame(width:19)
                            Text("Insights")
                            Spacer()
                            Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.muted)
                        }.padding(.horizontal,11).frame(height:31).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    HStack {
                        Text("ACCOUNTS").font(.system(size:10.5,weight:.semibold)).tracking(1.1)
                        Spacer()
                        Button { box.settings() } label: { Image(systemName:"plus") }.buttonStyle(.plain).help("Connect an account")
                    }.padding(.horizontal,11).padding(.top,15).padding(.bottom,6).foregroundStyle(Color.muted)
                    ForEach(box.prefs.accounts) { account in
                        Button { box.filter = box.filter == account.id ? nil : account.id } label: {
                            HStack(spacing:12) {
                                Circle().fill(account.tint).frame(width:9,height:9).frame(width:18)
                                Text(account.label).lineLimit(1)
                                Spacer()
                                if box.filter == account.id { Image(systemName:"checkmark").foregroundStyle(account.tint) }
                            }.padding(.horizontal,11).frame(height:28).contentShape(Rectangle())
                                .background(box.filter == account.id ? account.tint.opacity(0.11) : .clear,in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain).help(account.email)
                    }
                    if box.filter != nil { Button("Show all accounts") { box.filter = nil }.buttonStyle(.plain).foregroundStyle(Color.violet).padding(5) }
                }
            }
            Spacer(minLength:10)
            let paused = !CredentialIssues.shared.pending.isEmpty
            Button { box.settings(box.demo || paused ? 0 : 2) } label: {
                HStack(spacing:9) {
                    Image(systemName:box.demo ? "sparkles" : "antenna.radiowaves.left.and.right")
                    VStack(alignment:.leading,spacing:3) {
                        Text(paused ? "Keychain paused" : box.connection).font(.system(size:12,weight:.semibold))
                        Text(paused ? "Restore access" : box.demo ? "Connect your mail" : "Tracking settings").font(.system(size:11.5))
                    }
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption)
                }.padding(11).foregroundStyle(Color.violet).background(Color.wash,in:RoundedRectangle(cornerRadius:10))
            }.buttonStyle(.plain).padding(.bottom,6)
            Button { box.settings(1) } label: {
                HStack(spacing:12) {
                    Image(systemName:"puzzlepiece.extension")
                    Text("Mail add-ons")
                    Spacer()
                }.padding(.horizontal,11).frame(height:35).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { box.settings() } label: {
                HStack(spacing:12) {
                    Image(systemName:"gearshape")
                    Text("Settings")
                    Spacer()
                    Text("⌘,").foregroundStyle(Color.muted)
                }.padding(.horizontal,11).frame(height:35).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(.horizontal,15).padding(.bottom,13).font(.system(size:13.5,weight:.medium))
    }
}

struct ActivityList: View {
    @Bindable var box:Tracker
    var body: some View {
        let rows = box.visible
        let today = Calendar.current.startOfDay(for:box.now)
        let yesterday = Calendar.current.date(byAdding:.day,value:-1,to:today)!
        ScrollView {
            LazyVStack(alignment:.leading,spacing:0) {
                ZStack(alignment:.leading) {
                    Horizon()
                    VStack(alignment:.leading,spacing:9) {
                        Text(box.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                            .font(.system(size:10.5,weight:.semibold)).tracking(1.2).foregroundStyle(Color.violet)
                        let hour = Calendar.current.component(.hour,from:box.now)
                        let greeting = hour < 12 ? "Good morning" : (hour < 18 ? "Good afternoon" : "Good evening")
                        Text("\(greeting), \(box.name).").font(.system(size:28,weight:.bold,design:.rounded)).tracking(-0.7).lineLimit(1).minimumScaleFactor(0.7)
                        Button { box.insights(3) } label: {
                            let due = box.followUps.filter(box.due).count
                            Label(due == 0 ? "You’re caught up on follow-ups" : "\(due) follow-up\(due == 1 ? "" : "s") due  ›",systemImage:due == 0 ? "checkmark.circle" : "bell")
                                .font(.system(size:13.5,weight:.medium)).foregroundStyle(Color.dynamic(0x626383,0xBBBCE1))
                        }.buttonStyle(.plain)
                    }.padding(.horizontal,26)
                }.frame(height:137).clipShape(RoundedRectangle(cornerRadius:18))
                DashboardStats(box:box)
                if rows.isEmpty {
                    ContentUnavailableView {
                        Label("No tracked messages here",systemImage:"paperplane")
                    } description: {
                        Text(box.letters.isEmpty ? "Finish a draft in Gmail or Apple Mail, then use Track draft." : "Change the search or account filter to see more activity.")
                    } actions: {
                        if box.letters.isEmpty { Button("Track saved draft") { box.track() }.buttonStyle(Soft()) }
                        else { Button("Clear filters") { box.reset() }.buttonStyle(Soft()) }
                    }.frame(maxWidth:.infinity,minHeight:225)
                }
                section("Today","sun.max.fill",.violet,rows.filter { $0.lastActivity >= today })
                section("Yesterday","clock.arrow.circlepath",.mint,rows.filter { $0.lastActivity >= yesterday && $0.lastActivity < today })
                section("Earlier","calendar",.muted,rows.filter { $0.lastActivity < yesterday })
                Label("A possible open means an image was requested. Privacy settings and automatic downloads can affect these signals.",systemImage:"info.circle")
                    .font(.system(size:12)).foregroundStyle(Color.muted).padding(.top,22)
            }.padding(.top,7).padding(.horizontal,30).padding(.bottom,30)
        }
    }
    @ViewBuilder func section(_ title:String,_ icon:String,_ color:Color,_ rows:[Letter]) -> some View {
        if !rows.isEmpty {
            HStack(spacing:8) {
                Image(systemName:icon).foregroundStyle(color)
                Text(title).font(.system(size:16,weight:.semibold))
                Text("\(rows.count)").font(.system(size:11.5,weight:.semibold)).foregroundStyle(color)
                    .padding(.horizontal,7).frame(height:20).background(color.opacity(0.10),in:Capsule())
            }.padding(.top,24).padding(.bottom,7)
            ForEach(rows) { mail in ActivityRow(box:box,m:mail) }
        }
    }
}

struct ActivityRow: View {
    let box:Tracker
    let m:Letter
    @State private var hover = false
    var body: some View {
        let a = box.account(m.account)
        let status = m.status(at:box.now)
        Button { box.details(m) } label: {
            HStack(spacing:12) {
                Avatar(name:m.person.displayName)
                VStack(alignment:.leading,spacing:5) {
                    Text(m.person.displayName).font(.system(size:13.5,weight:.semibold)).lineLimit(1)
                    HStack(spacing:5) {
                        Circle().fill(a?.tint ?? Color.muted).frame(width:6,height:6)
                        Text(a?.label ?? "").font(.system(size:11.5)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                }.frame(width:127,alignment:.leading)
                VStack(alignment:.leading,spacing:5) {
                    Text(m.displaySubject).font(.system(size:13.5,weight:.medium)).lineLimit(1)
                    Text("Sent \(m.date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
                        .font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(1)
                }.frame(maxWidth:.infinity,alignment:.leading)
                if box.prefs.reminders[m.id] != nil { Image(systemName:"bell.fill").font(.caption).foregroundStyle(box.due(m) ? Color.amber : Color.muted) }
                Tag(text:status.label(m),icon:status.icon,color:status.tint)
                Text(relative(m.lastActivity,now:box.now)).font(.system(size:12)).foregroundStyle(Color.muted).frame(width:67,alignment:.trailing)
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.muted.opacity(hover ? 1 : 0.42))
            }.frame(height:68).padding(.horizontal,8).background(hover ? Color.side : Color.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.overlay(alignment:.bottom) { Rectangle().fill(Color.line).frame(height:1).padding(.horizontal,8) }
    }
}
