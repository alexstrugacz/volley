import AppKit
import CryptoKit

// Chrome launches the very same signed executable. This avoids a localhost HTTP
// listener or passing account details through custom URLs. No key goes to Chrome.
enum ChromeBridge {
    static let name = "app.volley.mail"
    static var manifest: URL {
        URL.applicationSupportDirectory.appending(path:"Google/Chrome/NativeMessagingHosts/\(name).json")
    }
    static var origin: String? {
        guard let file = Bundle.main.resourceURL?.appending(path:"Volley for Gmail/manifest.json"),
              let data = try? Data(contentsOf:file),
              let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let key = json["key"] as? String, let bytes = Data(base64Encoded:key) else { return nil }
        let alphabet = Array("abcdefghijklmnop")
        let chars = SHA256.hash(data:bytes).prefix(16).flatMap { [alphabet[Int($0/16)],alphabet[Int($0%16)]] }
        return "chrome-extension://\(String(chars))/"
    }
    static func install() throws {
        guard let origin, let executable = Bundle.main.executableURL?.path else { throw VolleyError.problem("Open the packaged Volley.app first.") }
        try FileManager.default.createDirectory(at:manifest.deletingLastPathComponent(),withIntermediateDirectories:true)
        let spec: [String:Any] = ["name":name,"type":"stdio","path":executable,"description":"Volley for Gmail","allowed_origins":[origin]]
        try JSONSerialization.data(withJSONObject:spec,options:.prettyPrinted).write(to:manifest,options:.atomic)
    }
    static func uninstall() throws {
        guard let bytes = try? Data(contentsOf:manifest),
              let spec = try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              spec["name"] as? String == name, spec["allowed_origins"] as? [String] == [origin ?? ""] else { return }
        try FileManager.default.removeItem(at:manifest)
    }
    struct Request:Decodable {
        let action:String
        let hint:DraftHint
    }
    struct Response:Encodable {
        let ok: Bool
        let message: String
    }
    static func read(_ n:Int) throws -> Data {
        var data = Data()
        while data.count < n {
            guard let part = try FileHandle.standardInput.read(upToCount:n-data.count),!part.isEmpty else { throw VolleyError.problem("Incomplete Chrome request.") }
            data.append(part)
        }
        return data
    }
    static func respond(_ response:Response) {
        guard let data = try? JSONEncoder().encode(response) else { return }
        var length = UInt32(data.count).littleEndian
        let header = withUnsafeBytes(of:&length) { Data($0) }
        try? FileHandle.standardOutput.write(contentsOf:header+data)
    }
    @MainActor static func handle(_ request:Request) async throws -> Response {
        let cache = try Cache.local()
        let (prefs,existing) = try cache.load()
        let hint = request.hint
        guard ["check","review"].contains(request.action), hint.to.validAddress,hint.from.validAddress,
              let account = prefs.accounts.first(where:{ $0.email == hint.from && $0.provider == .gmail }) else {
            throw VolleyError.problem("Connect this Gmail address in Volley.")
        }
        let draft = Draft(account:account.id,recipient:hint.to,subject:hint.subject,body:hint.body ?? "")
        if let reason = Tracking.reason(draft,account:account,prefs:prefs,parent:nil,reviews:Review.load(),now:Date()), reason != Tracking.consentRequired {
            throw VolleyError.problem(reason)
        }
        if request.action == "check" { return Response(ok:true,message:"Review eligibility and permission on your Mac") }
        guard let body = hint.body,!body.trimmed.isEmpty, let item = hint.unique(try await AddOn.fetch(account)) else {
            throw VolleyError.problem("No unique saved version matches. Wait for Gmail to save or use Volley’s draft picker.")
        }
        let review = item.reason(account,prefs:prefs,reviews:Review.load(),now:Date())
        let consent = review == Tracking.consentRequired
        if let review, !consent { throw VolleyError.problem(review) }
        guard !existing.contains(where:{ $0.account == account.id && $0.remoteID == item.source }) else {
            throw VolleyError.problem("This draft was sent already. Check Sent.")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let alert = NSAlert()
        alert.messageText = "Send this Gmail draft with tracking?"
        alert.informativeText = "From \(account.email)\nTo \(item.letter.peer)\n\(item.letter.displaySubject)\n\nThis sends the saved draft now. Cancel for sensitive or commercial mail."
        if consent {
            alert.informativeText += "\n\nConfirm only if this recipient explicitly consented and applicable rules allow tracking. A visible tracking notice will be added."
        }
        if !account.usesGoogleAPI { alert.informativeText += "\n\nDiscard the saved draft after sending to avoid sending twice." }
        let preview = NSScrollView(frame:NSRect(x:0,y:0,width:420,height:150))
        let text = NSTextView(frame:preview.bounds)
        text.isEditable = false
        text.textContainerInset = NSSize(width:8,height:8)
        text.isVerticallyResizable = true
        text.string = item.letter.body
        preview.hasVerticalScroller = true
        preview.documentView = text
        alert.accessoryView = preview
        alert.addButton(withTitle:"Cancel")
        alert.addButton(withTitle:consent ? "Confirm prior consent and send" : "Send with tracking")
        app.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertSecondButtonReturn else { return Response(ok:false,message:"Cancelled · no send") }
        let (current,records) = try cache.load()
        guard let checked = current.accounts.first(where:{ $0.id == account.id && $0.email == account.email }),
              !records.contains(where:{ $0.account == account.id && $0.remoteID == item.source }) else {
            throw VolleyError.problem("Account or draft changed. Check Sent.")
        }
        var (sent,_) = try await AddOn.send(item,account:checked,prefs:current,consent:consent)
        sent.scheduleOnImport = checked.watchReplies == true && current.defaultReminder == true
        do { try cache.insertFromChrome(sent) }
        catch { return Response(ok:true,message:"Sent, but local recording failed. Do not resend.") }
        return Response(ok:true,message:"Sent with tracking · check Sent and discard any leftover draft")
    }
    @MainActor static func run(_ caller:String) async {
        guard caller == origin else { return }
        do {
            let count = try read(4).withUnsafeBytes { Int(UInt32(littleEndian:$0.loadUnaligned(as:UInt32.self))) }
            guard count > 0 && count <= 1_100_000 else { throw VolleyError.problem("Oversized draft.") }
            let request = try JSONDecoder().decode(Request.self,from:read(count))
            respond(try await handle(request))
        } catch { respond(Response(ok:false,message:error.localizedDescription)) }
    }
}

enum MailBridge {
    // Read only an unambiguous compose window when the user invokes the
    // Apple Mail shortcut. Never read received messages or send Apple events to send.
    @MainActor static func current() -> DraftHint? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.mail").isEmpty else { return nil }
        let source = """
        tell application "Mail"
            set theOutgoing to every outgoing message whose visible is true
            if (count of theOutgoing) is not 1 then return {}
            set m to first item of theOutgoing
            if (count of to recipients of m) is not 1 then return {}
            if (count of cc recipients of m) is not 0 then return {}
            if (count of bcc recipients of m) is not 0 then return {}
            return {sender of m, address of first to recipient of m, subject of m}
        end tell
        """
        var failure:NSDictionary?
        guard let result = NSAppleScript(source:source)?.executeAndReturnError(&failure),failure == nil,result.numberOfItems == 3,
              let from = result.atIndex(1)?.stringValue,let to = result.atIndex(2)?.stringValue,let subject = result.atIndex(3)?.stringValue else { return nil }
        return DraftHint(from:from.address,to:to.address,subject:subject)
    }
}
