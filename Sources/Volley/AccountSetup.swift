import SwiftUI

enum GoogleClient {
    static func parse(_ data:Data) throws -> Secret {
        struct Config:Decodable {
            struct Desktop:Decodable { var client_id:String; var client_secret:String? }
            var installed:Desktop
        }
        guard let c = try? JSONDecoder().decode(Config.self,from:data).installed,
              c.client_id.range(of:#"^[A-Za-z0-9-]+\.apps\.googleusercontent\.com\z"#,options:.regularExpression) != nil else {
            throw VolleyError.problem("Choose the JSON downloaded for a Google Desktop app client.")
        }
        return Secret(clientID:c.client_id,clientSecret:c.client_secret ?? "")
    }
    static func existing(_ accounts:[Account]) -> Secret? {
        if let url = Bundle.main.url(forResource:"GoogleDesktop",withExtension:"json"),
           let data = try? Data(contentsOf:url),let config = try? parse(data) { return config }
        for a in accounts where a.provider == .gmail {
            if let existing = try? Vault.read(a.id), !existing.clientID.isEmpty {
                return Secret(clientID:existing.clientID,clientSecret:existing.clientSecret)
            }
        }
        return nil
    }
}

struct AccountSetup: View {
    @Bindable var box:Tracker
    @Binding var busy:Bool
    @Binding var page:Int
    @State private var provider:Account.Provider?
    @State private var email = ""
    @State private var password = ""
    @State private var check = false
    @State private var config:Secret?
    @State private var failure = ""
    @State private var connected:Account?
    @State private var prompt:Task<Void,Never>?
    @State private var detailed = false
    var address:String {
        let e = email.trimmed.lowercased()
        return e.contains("@") || e.isEmpty ? e : e + "@icloud.com"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            if let a = connected {
                HStack {
                    Image(systemName:"checkmark.circle.fill").font(.largeTitle).foregroundStyle(Color.mint)
                    VStack(alignment:.leading,spacing:4) {
                        Text("Account connected").font(.title3.bold())
                        Text(a.email).foregroundStyle(Color.muted)
                    }
                }
                Text(box.prefs.endpoint.isEmpty ? "Next, connect the tracking service once for all your accounts. You can set up your mail shortcuts anytime." : "You can now review saved drafts from this account.")
                    .fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button(box.prefs.endpoint.isEmpty ? "Set up tracking" : "Set up mail shortcuts") { page = box.prefs.endpoint.isEmpty ? 2 : 1 }.buttonStyle(Filled())
                    Button("Add another account") { connected = nil; provider = nil; check = false }.buttonStyle(Soft())
                }
            } else if let provider {
                HStack {
                    Button { self.provider = nil; password = ""; failure = "" } label: { Image(systemName:"chevron.left") }.buttonStyle(Soft())
                    Text(provider == .gmail ? "Connect Gmail" : "Connect iCloud Mail").font(.title3.bold())
                }
                if provider == .gmail {
                    Text("Choose your account in Google and allow Volley to manage drafts and send mail. You review each tracked send on your Mac.").fixedSize(horizontal:false,vertical:true)
                    if config == nil {
                        VStack(alignment:.leading,spacing:8) {
                            Label("One-time setup for this personal build",systemImage:"wrench.and.screwdriver").font(.headline)
                            Text("Import a Google Desktop app JSON once. Additional Gmail accounts reuse the same configuration.").foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                            DisclosureGroup("I need a Google client file",isExpanded:$detailed) {
                                VStack(alignment:.leading,spacing:6) {
                                    Link("1. Choose a project and enable the Gmail API ↗",destination:URL(string:"https://console.cloud.google.com/apis/library/gmail.googleapis.com")!)
                                    Link("2. Configure Google Auth and add yourself as a test user ↗",destination:URL(string:"https://console.cloud.google.com/auth/audience")!)
                                    Link("3. Create a Desktop app client and download its JSON ↗",destination:URL(string:"https://console.cloud.google.com/auth/clients")!)
                                }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,6)
                            }
                        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(Color.side,in:RoundedRectangle(cornerRadius:12))
                    }
                } else {
                    TextField("iCloud email or username",text:$email).textContentType(.emailAddress)
                    SecureField("App-specific password",text:$password)
                    Link("Create an app-specific password at Apple ↗",destination:URL(string:"https://account.apple.com/")!)
                    Text("Choose Sign-In and Security → App-Specific Passwords. Name it Volley and paste the generated password above. Keep your main Apple password private.").font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                }
                Toggle("Check for replies and enable follow-up reminders",isOn:$check)
                if check { Text("Only message headers are checked for replies. Gmail will request metadata access.").font(.callout).foregroundStyle(Color.muted) }
                HStack {
                    Button(provider == .icloud ? "Connect iCloud" : (config == nil ? "Import JSON and continue" : "Continue with Google")) {
                        if provider == .icloud || config != nil || importClient() { connect(provider) }
                    }.buttonStyle(Filled()).disabled(provider == .icloud && (!address.validAddress || password.trimmed.isEmpty))
                    if provider == .gmail && config != nil { Button("Change client…") { _ = importClient() }.buttonStyle(.plain).foregroundStyle(Color.muted) }
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(Color.red).textSelection(.enabled).fixedSize(horizontal:false,vertical:true) }
            } else {
                Text(box.demo ? "Connect your mail" : "Add another account").font(.system(size:19,weight:.bold,design:.rounded))
                Text("Keep writing in your usual mail app. Choose where your drafts are saved.").foregroundStyle(Color.muted)
                option(.gmail,"Gmail","Google or Google Workspace","envelope.fill",Color(hex:0xDF5245))
                option(.icloud,"iCloud Mail","Apple Mail with an iCloud account","icloud.fill",Color(hex:0x3298EE))
                Label("Credentials are stored in your Mac’s Keychain.",systemImage:"lock.fill").font(.callout).foregroundStyle(Color.muted)
            }
        }.textFieldStyle(.roundedBorder).disabled(busy)
        if busy {
            HStack {
                ProgressView().controlSize(.small)
                Text(provider == .gmail ? "Finish signing in with Google in your browser…" : "Connecting to iCloud Mail…")
                Spacer()
                Button("Cancel") { prompt?.cancel() }
            }
        }
    }
    func option(_ p:Account.Provider,_ title:String,_ subtitle:String,_ icon:String,_ color:Color) -> some View {
        Button {
            if p == .gmail && config == nil { config = GoogleClient.existing(box.prefs.accounts) }
            provider = p
        } label: {
            HStack(spacing:13) {
                Image(systemName:icon).font(.title2).foregroundStyle(color).frame(width:41,height:41).background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:11))
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.headline)
                    Text(subtitle).foregroundStyle(Color.muted).font(.callout)
                }
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(Color.muted)
            }.padding(14).background(Color.side,in:RoundedRectangle(cornerRadius:13)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    func importClient() -> Bool {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.json]
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url else { return false }
        do { config = try GoogleClient.parse(Data(contentsOf:url)); failure = ""; return true }
        catch { failure = error.localizedDescription; return false }
    }
    func connect(_ p:Account.Provider) {
        busy = true; failure = ""
        let secret = p == .icloud ? Secret(password:password.trimmed) : config ?? Secret()
        prompt = Task {
            defer { busy = false; prompt = nil; NSApp.activate(ignoringOtherApps:true) }
            do {
                try await box.connect(p,email:address,label:"",secret:secret,metadata:check)
                connected = box.source.flatMap(box.account)
                email = ""; password = ""
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }
}
