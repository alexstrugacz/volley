import SwiftUI
import UserNotifications

@main enum StartVolley {
    @MainActor static func main() async {
        if let caller = CommandLine.arguments.dropFirst().first,caller.hasPrefix("chrome-extension://") {
            await ChromeBridge.run(caller)
        } else { VolleyApp.main() }
    }
}

final class VolleyDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done:@escaping (UNNotificationPresentationOptions)->Void) { done([.banner]) }
    func applicationDidFinishLaunching(_ notification:Notification) {
        if Notify.available { UNUserNotificationCenter.current().delegate = self }
        NSApp.servicesProvider = self
        NSApplication.shared.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
    }
    @MainActor var serviceRequest = false
    @MainActor @objc func trackDraft(_ pasteboard:NSPasteboard, userData:String?, error:AutoreleasingUnsafeMutablePointer<NSString?>) {
        serviceRequest = true
        NSWorkspace.shared.open(URL(string:"volley://track/mail")!)
    }
}

@MainActor struct VolleyApp: App {
    @NSApplicationDelegateAdaptor(VolleyDelegate.self) var delegate
    @State private var box = Tracker()
    var body: some Scene {
        Window("Volley",id:"tracking") {
            Home(box:box)
                .onAppear { box.start() }
                .onOpenURL { url in
                    if delegate.serviceRequest && url.absoluteString == "volley://track/mail" {
                        delegate.serviceRequest = false
                        NSApp.activate(ignoringOtherApps:true)
                        box.track()
                    } else { box.route(url) }
                }
        }
        .handlesExternalEvents(matching:["track","*"])
        .defaultSize(width:1080,height:744).windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("Track saved draft…") { box.track() }.keyboardShortcut("t").disabled(box.panel != nil)
                Button("Refresh activity") { Task { await box.sync(manual:true) } }.keyboardShortcut("r").disabled(box.syncing || box.panel != nil)
            }
            CommandGroup(replacing:.appSettings) {
                Button("Settings…") { box.settings() }.keyboardShortcut(",").disabled(box.panel != nil)
            }
        }
        MenuBarExtra("Volley",systemImage:"paperplane.circle") {
            VolleyMenu(box:box)
        }.menuBarExtraStyle(.window)
    }
}

struct VolleyMenu: View {
    @Bindable var box:Tracker
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    func show() {
        dismiss()
        openWindow(id:"tracking")
        NSApp.activate(ignoringOtherApps:true)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Logo().frame(width:24,height:24)
                Text("Volley").font(.system(size:18,weight:.bold,design:.rounded))
                Spacer()
                Text(box.connection).font(.caption).foregroundStyle(Color.muted)
            }
            Button { show(); box.track() } label: { HStack { Image(systemName:"paperplane"); Text("Track saved draft"); Spacer(); Text("⌘T").opacity(0.7) } }.buttonStyle(Filled())
            Text("LATEST ACTIVITY").font(.caption.weight(.semibold)).tracking(1).foregroundStyle(Color.muted)
            if box.menuItems.isEmpty { Text("No matching messages yet.").foregroundStyle(Color.muted) }
            ForEach(box.menuItems) { m in
                Button { show(); if box.panel == nil { box.details(m) } } label: {
                    HStack {
                        Avatar(name:m.person.displayName,size:31)
                        VStack(alignment:.leading,spacing:3) {
                            Text(m.displaySubject).fontWeight(.medium).lineLimit(1)
                            Text(m.status(at:box.now).label(m)).font(.caption).foregroundStyle(m.status(at:box.now).tint)
                        }
                        Spacer()
                        Text(relative(m.lastActivity,now:box.now)).font(.caption).foregroundStyle(Color.muted)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Divider()
            HStack {
                Button("View all activity") { show(); box.reset() }.foregroundStyle(Color.violet)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.disabled(box.sending)
            }.buttonStyle(.plain)
        }.padding(17).frame(width:326).foregroundStyle(Color.ink)
    }
}
