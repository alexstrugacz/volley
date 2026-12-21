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
        for a in accounts where a.usesGoogleAPI {
            if let existing = try? Vault.read(a.id), !existing.clientID.isEmpty {
                return Secret(clientID:existing.clientID,clientSecret:existing.clientSecret)
            }
        }
        return nil
    }
}

struct AccountSetup: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var box:Tracker
    @Binding var busy:Bool
    @Binding var page:Int
    @State private var provider:Account.Provider?
    @State private var email = ""
    @State private var password = ""
    @State private var check = false
    @State private var config:Secret?
    @State private var useAppPassword = false
    @State private var failure = ""
    @State private var connected:Account?
    @State private var prompt:Task<Void,Never>?
    @State private var signInURL:URL?
    @State private var showLink = false
    var oauth:Bool { provider == .gmail && config != nil && !useAppPassword }
    private var googleButton:NSImage? {
        let style = colorScheme == .dark ? "Dark" : "Light"
        return Bundle.main.url(forResource:style, withExtension:"png", subdirectory:"google-sign-in")
            .flatMap { NSImage(contentsOf:$0) }
    }
    var address:String {
        let e = email.trimmed.lowercased()
        return e.contains("@") || e.isEmpty ? e : e + (provider == .gmail ? "@gmail.com" : "@icloud.com")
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
                Text("Tracking is ready. Save a draft in your mail app, then use Track draft in Volley to review it. Only track eligible messages with permission.")
                    .fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button("Review a draft") { box.panel = nil; box.filter = a.id; Task { try? await Task.sleep(for:.milliseconds(320)); box.track() } }.buttonStyle(Filled())
                    Button("Add another account") { connected = nil; provider = nil; check = false }.buttonStyle(Soft())
                }
            } else if let provider {
                HStack {
                    Button { self.provider = nil; password = ""; email = ""; failure = ""; check = false } label: { Image(systemName:"chevron.left") }.buttonStyle(Soft())
                    Text(provider == .gmail ? "Connect Gmail" : "Connect iCloud Mail").font(.title3.bold())
                }
                if oauth {
                    Text("Choose your account in Google and allow Volley to manage drafts and send mail. You review each tracked send on your Mac.").fixedSize(horizontal:false,vertical:true)
                } else {
                    let gmail = provider == .gmail
                    TextField(gmail ? "Gmail address or username" : "iCloud address or username",text:$email).textContentType(.emailAddress)
                    SecureField(gmail ? "16-character Google app password" : "Apple app-specific password",text:$password)
                    Link(gmail ? "Create a Google app password ↗" : "Create an Apple app-specific password ↗",destination:URL(string:gmail ? "https://myaccount.google.com/apppasswords" : "https://account.apple.com/")!)
                    Text(gmail ? "Use a personal account with 2-Step Verification and App Passwords available. Name the password Volley and paste it here. Never enter your normal password." : "Choose Sign-In and Security → App-Specific Passwords. Name it Volley and paste the generated password here. Keep your main Apple password private.")
                        .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                    Text("App passwords grant mailbox access. Volley retrieves saved drafts on request and checks replies only if enabled.").font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                }
                Toggle("Check for replies and enable follow-up reminders",isOn:$check)
                if check { Text(oauth ? "Google will request metadata access for reply checks." : "Only message headers are checked for replies.").font(.callout).foregroundStyle(Color.muted) }
                HStack {
                    if oauth {
                        Button { connect(.gmail) } label: {
                            if let asset = googleButton {
                                Image(nsImage:asset).resizable().frame(width:188,height:44)
                            } else {
                                Text("Sign in with Google").padding(10)
                            }
                        }.buttonStyle(.plain).accessibilityLabel("Sign in with Google")
                    } else {
                        Button(provider == .gmail ? "Connect Gmail" : "Connect iCloud") { connect(provider) }
                            .buttonStyle(Filled()).disabled(!address.validAddress || password.trimmed.isEmpty)
                    }
                    if provider == .gmail {
                        Menu(config == nil ? "Advanced" : "More options") {
                            if config != nil {
                                Button(oauth ? "Use a Google app password" : "Sign in with Google") {
                                    useAppPassword.toggle()
                                    password = ""; email = ""; failure = ""
                                }
                            }
                            Button("Use a Google Desktop client…") {
                                if importClient() { password = ""; email = ""; useAppPassword = false }
                            }
                        }.fixedSize()
                    }
                }
                Text("Volley connects tracking automatically. Mail stays with your provider and on this Mac. The service receives random IDs and image request data.").font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:16) {
                    Link("Privacy policy",destination:URL(string:"https://alexstrugacz.github.io/volley/privacy.html")!)
                    Link("Terms of service",destination:URL(string:"https://alexstrugacz.github.io/volley/terms.html")!)
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(Color.red).textSelection(.enabled).fixedSize(horizontal:false,vertical:true) }
            } else {
                Text(box.demo ? "Connect your mail" : "Add another account").font(.system(size:19,weight:.bold,design:.rounded))
                Text("Keep writing in your usual mail app. Choose where your drafts are saved.").foregroundStyle(Color.muted)
                option(.gmail,"Gmail","Google mail account","envelope.fill",Color(hex:0xDF5245))
                option(.icloud,"iCloud Mail","Apple Mail with an iCloud account","icloud.fill",Color(hex:0x3298EE))
                Label("Credentials are stored in your Mac’s Keychain.",systemImage:"lock.fill").font(.callout).foregroundStyle(Color.muted)
            }
        }.textFieldStyle(.roundedBorder).disabled(busy)
        if busy {
            HStack {
                ProgressView().controlSize(.small)
                Text(oauth ? "Finish signing in with Google in your browser…" : "Connecting to your mail account…")
                Spacer()
                Button("Cancel") { prompt?.cancel() }
            }
            if oauth, let url = signInURL {
                DisclosureGroup("Use another browser on this Mac",isExpanded:$showLink) {
                    VStack(alignment:.leading,spacing:5) {
                        Text("Open this temporary link in the browser where you use Gmail. Keep it private and stay on this Mac.").font(.callout)
                        ScrollView(.horizontal) {
                            Text(verbatim:url.absoluteString).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }
    func option(_ p:Account.Provider,_ title:String,_ subtitle:String,_ icon:String,_ color:Color) -> some View {
        Button {
            if p == .gmail && config == nil { config = GoogleClient.existing(box.prefs.accounts) }
            useAppPassword = false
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
        busy = true; failure = ""; showLink = false; signInURL = nil
        let input = p == .gmail ? password.filter { !$0.isWhitespace } : password.trimmed
        let secret = oauth ? (config ?? Secret()) : Secret(password:input)
        prompt = Task {
            defer { busy = false; signInURL = nil; showLink = false; prompt = nil; NSApp.activate(ignoringOtherApps:true) }
            do {
                try await box.connect(p,email:address,label:"",secret:secret,metadata:check) { url in
                    guard busy else { return }
                    signInURL = url
                    NSWorkspace.shared.open(url)
                }
                connected = box.source.flatMap(box.account)
                email = ""; password = ""
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }
}
