import AppKit
import Network
import CryptoKit

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

enum HTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 35
        config.urlCache = nil
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    static func fetch<T: Decodable>(_ url: URL, token: String? = nil, post: Data? = nil, form: Bool = false) async throws -> T {
        var request = URLRequest(url: url)
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let post {
            request.httpMethod = "POST"
            request.httpBody = post
            request.setValue(form ? "application/x-www-form-urlencoded" : "application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 429 && url.host == Tracking.hosted.host { throw VolleyError.problem("The hosted tracking limit was reached. Send normally without tracking or try again later.") }
            throw VolleyError.problem("\(url.host ?? "Service") returned \(code). Check permissions and credentials.")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
    static func encoded(_ values: [String: String]) -> String {
        func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        return values.map { escape($0.key) + "=" + escape($0.value) }.joined(separator: "&")
    }
}

// A short-lived desktop OAuth callback. All handler state is confined to one serial queue.
private final class GoogleCallback: @unchecked Sendable {
    let listener: NWListener
    let queue = DispatchQueue(label: "app.volley.callback")
    let state = UUID().uuidString
    private var finished = false
    var pending: CheckedContinuation<(String, String), Error>?
    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }
    func finish(_ result: Result<(String, String), Error>) {
        guard !finished else { return }
        finished = true
        listener.cancel()
        pending?.resume(with: result)
        pending = nil
        listener.newConnectionHandler = nil
        listener.stateUpdateHandler = nil
    }
    func result(client: String, challenge: String, metadata: Bool, present: @escaping @MainActor (URL) -> Void) async throws -> (String, String) {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    guard !finished else { continuation.resume(throwing:CancellationError()); return }
                    pending = continuation
                    listener.stateUpdateHandler = { [self] status in
                        if case .failed(let e) = status { finish(.failure(e)) }
                        guard case .ready = status, let port = listener.port else { return }
                        let redirect = "http://127.0.0.1:\(port.rawValue)"
                        let query = HTTP.encoded(["client_id":client,"redirect_uri":redirect,"response_type":"code",
                            "scope":Gmail.requestedScopes(metadata:metadata).joined(separator:" "),
                            "state":state,"access_type":"offline","prompt":"consent select_account",
                            "code_challenge":challenge,"code_challenge_method":"S256"])
                        DispatchQueue.main.async {
                            if let url = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?" + query) { present(url) }
                        }
                    }
                    listener.newConnectionHandler = { [self] conn in
                        guard let port = listener.port else { conn.cancel(); return }
                        conn.start(queue: queue)
                        receive(conn, "http://127.0.0.1:\(port.rawValue)", Data())
                    }
                    listener.start(queue: queue)
                    queue.asyncAfter(deadline: .now() + 180) { [weak self] in
                        self?.finish(.failure(VolleyError.problem("Google sign-in timed out. Please try again.")))
                    }
                }
            }
        } onCancel: {
            self.queue.async { self.finish(.failure(CancellationError())) }
        }
    }
    func receive(_ conn: NWConnection, _ redirect: String, _ previous: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [self] bytes,_,complete,error in
            guard let bytes, error == nil, previous.count < 16384 else { conn.cancel(); return }
            let data = previous + bytes
            guard data.range(of: Data("\r\n".utf8)) != nil else {
                if complete { conn.cancel() } else { receive(conn, redirect, data) }
                return
            }
            let fields = String(decoding: data, as: UTF8.self).split(separator: " ")
            guard fields.count > 1, fields[0] == "GET", fields[1].hasPrefix("/?"),
                  let items = URLComponents(string: redirect + fields[1])?.queryItems,
                  items.first(where: { $0.name == "state" })?.value == state else { conn.cancel(); return }
            let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nConnection: close\r\n\r\nReturn to Volley to finish signing in."
            conn.send(content: Data(reply.utf8), completion: .contentProcessed { _ in conn.cancel() })
            if let code = items.first(where: { $0.name == "code" })?.value {
                finish(.success((code, redirect)))
            } else { finish(.failure(VolleyError.problem("Google sign-in was cancelled."))) }
        }
    }
}

enum Gmail {
    static let composeScope = "https://www.googleapis.com/auth/gmail.compose"
    static let metadataScope = "https://www.googleapis.com/auth/gmail.metadata"
    static func requestedScopes(metadata:Bool) -> [String] {
        ["openid", "email", composeScope] + (metadata ? [metadataScope] : [])
    }

    static let base = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/")!
    struct Tokens: Decodable { let access_token: String; let refresh_token: String?; let scope: String? }
    static let userInfo = URL(string:"https://openidconnect.googleapis.com/v1/userinfo")!
    struct Profile: Decodable { let email: String; let email_verified: Bool }
    struct MessageID: Decodable { let id: String; let threadId: String? }
    struct Page: Decodable { let drafts: [Stub]? }
    struct Stub: Decodable { let id: String }
    struct Raw: Decodable { let id: String; let threadId: String?; let raw: String; let internalDate: String? }
    struct Saved: Decodable { let id: String; let message: Raw }

    static func revokeRequest(_ refresh:String) -> URLRequest? {
        guard !refresh.isEmpty else { return nil }
        var request = URLRequest(url:URL(string:"https://oauth2.googleapis.com/revoke")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        request.httpBody = Data(HTTP.encoded(["token":refresh]).utf8)
        return request
    }

    static func revoke(_ secret:Secret) async -> Bool {
        guard let request = revokeRequest(secret.refresh) else { return false }
        do {
            let (data,response) = try await HTTP.session.data(for:request)
            let code = (response as? HTTPURLResponse)?.statusCode
            if code == 200 { return true }
            struct ErrorBody: Decodable { let error:String }
            return code == 400 && (try? JSONDecoder().decode(ErrorBody.self,from:data))?.error == "invalid_token"
        } catch { return false }
    }

    static func exchange(_ secret: Secret, fields: [String: String]) async throws -> Tokens {
        var body = fields
        body["client_id"] = secret.clientID
        if !secret.clientSecret.isEmpty { body["client_secret"] = secret.clientSecret }
        return try await HTTP.fetch(URL(string:"https://oauth2.googleapis.com/token")!, post: Data(HTTP.encoded(body).utf8), form: true)
    }
    static func login(_ input: Secret, metadata:Bool = false, present: @escaping @MainActor (URL) -> Void) async throws -> (String, Secret) {
        var secret = input
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64url
        let (code, redirect) = try await GoogleCallback().result(client: secret.clientID, challenge: challenge, metadata: metadata, present:present)
        let tokens = try await exchange(secret, fields: ["code":code, "code_verifier":verifier, "redirect_uri":redirect, "grant_type":"authorization_code"])
        guard let refresh = tokens.refresh_token else { throw VolleyError.problem("Google did not grant offline access.") }
        if let scopes = tokens.scope?.split(separator:" ") {
            guard scopes.contains(Substring(composeScope)),
                  !metadata || scopes.contains(Substring(metadataScope)) else {
                throw VolleyError.problem("The selected permissions weren’t granted. Try again or turn off optional reply checks.")
            }
        }
        secret.refresh = refresh
        let profile: Profile = try await HTTP.fetch(userInfo, token: tokens.access_token)
        guard profile.email_verified else { throw VolleyError.problem("Verify your Google email address first.") }
        let probe = base.appending(path:"drafts").appending(queryItems:[URLQueryItem(name:"maxResults",value:"1"),URLQueryItem(name:"fields",value:"resultSizeEstimate")])
        do { let _: Page = try await HTTP.fetch(probe,token:tokens.access_token) }
        catch { throw VolleyError.problem("Gmail couldn’t confirm draft access. Check Gmail API access for your Google project and retry.\n"+error.localizedDescription) }
        return (profile.email.lowercased(),secret)
    }
    static func access(_ account: Account, _ secret: Secret) async throws -> String {
        let token = try await exchange(secret, fields: ["refresh_token":secret.refresh,"grant_type":"refresh_token"]).access_token
        let profile: Profile = try await HTTP.fetch(userInfo, token: token)
        guard profile.email_verified, profile.email.lowercased() == account.email else { throw VolleyError.problem("Gmail identity mismatch. Reconnect the account.") }
        return token
    }
    static func get(_ id: String, token: String, account: Account) async throws -> SavedDraft {
        let url = base.appending(path:"drafts/\(id)").appending(queryItems:[URLQueryItem(name:"format",value:"raw")])
        let data: Saved = try await HTTP.fetch(url,token:token)
        guard data.id == id, let raw = Data(url64:data.message.raw) else { throw VolleyError.problem("Couldn’t read the saved Gmail draft.") }
        let date = Date(timeIntervalSince1970:(Double(data.message.internalDate ?? "") ?? 0) / 1000)
        return SavedDraft(raw:raw,account:account,source:id,thread:data.message.threadId,date:date)
    }
    static func drafts(_ a: Account, secret: Secret) async throws -> [SavedDraft] {
        let token = try await access(a,secret)
        let page: Page = try await HTTP.fetch(base.appending(path:"drafts").appending(queryItems:[URLQueryItem(name:"maxResults",value:"10")]),token:token)
        var result: [SavedDraft] = []
        for item in page.drafts ?? [] {
            try Task.checkCancellation()
            result.append(try await get(item.id,token:token,account:a))
        }
        return result.sorted { $0.letter.date > $1.letter.date }
    }
    static func send(_ draft: SavedDraft, mail: Letter, wire: Data, account: Account, secret: Secret) async throws -> Letter {
        let token = try await access(account,secret)
        let latest = try await get(draft.source,token:token,account:account)
        try draft.check(latest)
        var message = ["raw":wire.base64url]
        message["threadId"] = mail.threadID
        let payload: [String:Any] = ["id":draft.source, "message":message]
        let response: MessageID = try await HTTP.fetch(base.appending(path:"drafts/send"),token:token,
            post:JSONSerialization.data(withJSONObject:payload))
        var sent = mail
        sent.threadID = response.threadId
        return sent
    }
}
