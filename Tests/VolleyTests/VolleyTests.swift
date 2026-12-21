import XCTest
import Security
@testable import Volley

final class VolleyTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let account = Account(id:"alpha",email:"me@example.com",label:"Work",provider:.gmail,color:0)
    let other = Account(id:"beta",email:"me@icloud.example",label:"Home",provider:.icloud,color:1)
    func outgoing() -> Letter {
        Letter(account:account.id,from:account.email,to:"test@example.net",subject:"Project",body:"Coffee on Friday?",date:now,outgoing:true,inbox:false)
    }

    func draft(_ text:String = "Coffee tomorrow?",to:String = "friend@example.org", extra:String = "",content:String = "text/plain; charset=utf-8") -> SavedDraft {
        let raw = "From: \(account.email)\r\nTo: \(to)\r\nSubject: Check in\r\n\(extra)Content-Type: \(content)\r\n\r\n\(text)"
        return SavedDraft(raw:Data(raw.utf8),account:account,source:"7",date:now)
    }
    func testDraftRevisionAndAccountMustMatch() throws {
        let saved = draft()
        XCTAssertNil(saved.restriction)
        XCTAssertNoThrow(try saved.check(draft()))
        XCTAssertThrowsError(try saved.check(draft("A later edit")))
        XCTAssertThrowsError(try saved.check(draft(to:"other@example.org")))
        XCTAssertThrowsError(try saved.outgoing(other,event:"x",now:now))
        let message = try saved.outgoing(account,event:"x",now:now)
        XCTAssertEqual(message.from,account.email)
        XCTAssertEqual(message.to,"friend@example.org")
        XCTAssertEqual(message.remoteID,"7")
    }
    func testGroupsAttachmentsAndAmbiguousDraftsAreBlocked() throws {
        for saved in [draft(to:"First <a@example.org>, Second <b@example.org>"),draft(extra:"Cc: cc@example.net\r\n"),
                      draft(extra:"Bcc: blind@example.net\r\n"),draft(extra:"To: other@example.net\r\n"),
                      draft(content:"multipart/mixed; boundary=mix"),draft(content:"multipart/signed"),
                      draft(""),draft(extra:"Reply-To: alt@example.net\r\n"),draft(String(repeating:"a",count:1_000_002))] {
            XCTAssertNotNil(saved.restriction)
            XCTAssertThrowsError(try saved.outgoing(account,event:"x",now:now))
        }
    }
    func testKeepsSimpleHTMLAndAddsOnlyOneImage() throws {
        let saved = draft("<html><body><b>Check in</b></body></html>",content:"text/html; charset=utf-8")
        let m = try saved.outgoing(account,event:"x",now:now)
        var text = MailText()
        let url = URL(string:"https://volley.example/p/x.gif")!
        _ = MIME.parse(try MIME.wire(m,pixel:url),text:&text)
        let html = try XCTUnwrap(text.html)
        XCTAssertTrue(html.contains("<b>Check in</b>"))
        XCTAssertEqual(html.components(separatedBy:url.absoluteString).count,2)
        XCTAssertTrue(html.hasSuffix("</body></html>"))
        XCTAssertFalse(text.plain.contains(url.absoluteString))
    }
    func testDashboardStatesAndExpiration() {
        var m = outgoing()
        XCTAssertEqual(m.status(at:now),.pending)
        XCTAssertEqual(m.status(at:now.addingTimeInterval(30*86400)),.expired)
        m.opened = now.addingTimeInterval(150)
        XCTAssertEqual(m.status(at:now.addingTimeInterval(32*86400)),.opened)
        XCTAssertEqual(m.lastActivity,m.opened)
    }
    func testCacheDropsBodiesAndUntrackedMessages() throws {
        let cache = try Cache(path:":memory:")
        var m = outgoing()
        m.event = "event"
        m.html = "Private content"
        m.opened = now
        try cache.save(Preferences(accounts:[account]),changed:[m,outgoing()])
        let (_,mail) = try cache.load()
        XCTAssertEqual(mail.count,1)
        XCTAssertEqual(mail.first?.body,"")
        XCTAssertNil(mail.first?.html)
        XCTAssertEqual(mail.first?.opened,now)
        try cache.save(Preferences(),deleted:[m.id])
        XCTAssertTrue(try cache.load().1.isEmpty)
    }
    @MainActor func testDemoTrackAndSimulateOpen() async throws {
        let cache = try Cache(path:":memory:")
        let box = Tracker(storage:cache)
        box.track(gmail:true)
        let a = try XCTUnwrap(box.account(box.source ?? ""))
        let item = try XCTUnwrap(Demo.drafts(a).first)
        try await box.dispatch(item)
        let sent = try XCTUnwrap(box.letters.first)
        XCTAssertTrue(box.demo)
        XCTAssertTrue(sent.body.isEmpty)
        XCTAssertEqual(sent.status(at:box.now),.pending)
        box.simulateOpen(sent)
        XCTAssertEqual(box.letters.first?.status(at:box.now),.opened)
        let first = box.letters.first?.opened
        box.simulateOpen(box.letters[0])
        XCTAssertEqual(box.letters.first?.opened,first)
        XCTAssertTrue(try cache.load().1.isEmpty)
    }
    @MainActor func testRoutesNeverSendAndIgnoreUntrustedPaths() throws {
        let box = Tracker(storage:try Cache(path:":memory:"))
        let count = box.letters.count
        for input in ["volley://send/gmail","volley://track/gmail?auto=true","volley://track/other","https://track/mail"] {
            box.route(URL(string:input)!)
            XCTAssertNil(box.panel)
        }
        for input in ["volley://track/gmail","volley://track/mail"] {
            box.route(URL(string:input)!)
            XCTAssertEqual(box.panel,.track)
            box.panel = nil
        }
        XCTAssertEqual(count,box.letters.count)
    }
    @MainActor func testSearchAndAccountFilterOnlyShowActivity() throws {
        let box = Tracker(storage:try Cache(path:":memory:"))
        box.query = "project"
        XCTAssertEqual(box.visible.first?.peer,"daniel.kim@example.net")
        box.filter = "demo-cloud"
        XCTAssertTrue(box.visible.isEmpty)
        box.reset()
        box.category = .pending
        XCTAssertFalse(box.visible.isEmpty)
        XCTAssertTrue(box.visible.allSatisfy { $0.opened == nil && $0.event != nil })
    }
    func testUntrackedMailEscapesHTMLAndPreservesUTF8() throws {
        var m = outgoing()
        m.subject = "Coffee ☕"
        m.body = "<img src=\"https://unwanted.example\"> & café"
        let data = try MIME.wire(m,pixel:nil)
        var content = MailText()
        let h = MIME.parse(data,text:&content)
        XCTAssertEqual(content.plain,m.body)
        XCTAssertEqual(MIME.header(h["subject"] ?? ""),m.subject)
        XCTAssertFalse(try XCTUnwrap(content.html).contains("<img"))
        XCTAssertEqual(h["message-id"],m.messageID)
    }

    func testReplyHeadersAndSignedImageOnlyInHTML() throws {
        let m = outgoing()
        var reply = m
        reply.references = ["<before@example.net>","<bad>\r\nBcc: test@example.net",m.messageID]
        let base = try XCTUnwrap(Tracking.endpoint("https://worker.example"))
        let pixel = Tracking.pixel(base:base,id:"c6437822-e226-4c1d-8a1e-027756be97d5",key:"test-only-0123456789abcdefghijklmnop",now:now)
        XCTAssertEqual(pixel.pathComponents.count,5)
        XCTAssertFalse(pixel.absoluteString.contains(m.to))
        XCTAssertTrue(pixel.path.hasPrefix("/p/c6437822-e226-4c1d-8a1e-027756be97d5/1802592000/"))
        var text = MailText()
        let h = MIME.parse(try MIME.wire(reply,pixel:pixel),text:&text)
        XCTAssertEqual(h["in-reply-to"],m.messageID)
        XCTAssertNil(h["bcc"])
        XCTAssertTrue(try XCTUnwrap(text.html).contains(pixel.absoluteString))
        XCTAssertFalse(text.plain.contains("worker.example"))
    }

    func testHeaderInjectionAndMultipleRecipientsRejected() throws {
        var m = outgoing()
        m.subject = "Hi\r\nBcc: bad@example.org"
        XCTAssertThrowsError(try MIME.wire(m,pixel:nil))
        for value in ["a@example.org,b@example.org","a@x.com\n","One <person@example.org>","x@x.com;z@y.org","a..b@example.org"] {
            XCTAssertFalse(value.validAddress,value)
        }
        XCTAssertThrowsError(try IMAP.quote("Name\r\nLOGOUT"))
        XCTAssertEqual(try IMAP.quote("Sent Messages"),"\"Sent Messages\"")
    }

    func testAutoReplyAndQuotedPrintable() {
        let data = Data("From: Person <test@example.net>\r\nSubject: =?utf-8?Q?Out_of_office?=\r\nTo: me@example.com\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nI=E2=80=99m =\r\naway".utf8)
        var text = MailText()
        let h = MIME.parse(data,text:&text)
        let m = MIME.letter(h,text:text,account:account,remote:"1",sent:false,fallback:now)
        XCTAssertTrue(m.automatic)
        XCTAssertEqual(m.body,"I’m away")
        XCTAssertEqual(m.subject,"Out of office")
    }

    func testTrackingFailsClosed() {
        var p = Preferences(accounts:[account,other])
        var d = Draft(account:account.id,recipient:other.email,body:"Are we still meeting?")
        func blocked(_ reviews:[Review] = [],parent:Letter? = nil) -> Bool {
            Tracking.reason(d,account:account,prefs:p,parent:parent,reviews:reviews,now:now) != nil
        }
        XCTAssertTrue(blocked())
        p.endpoint = "https://worker.example"
        XCTAssertFalse(blocked())
        d.track = false; XCTAssertTrue(blocked())
        d.track = true; d.sensitive = true; XCTAssertTrue(blocked())
        d.sensitive = false; d.subject = "Your medical records"; XCTAssertTrue(blocked())
        d.subject = ""
        var m = outgoing()
        m.group = true
        XCTAssertTrue(blocked(parent:m))
        d.recipient = "test@example.net"
        XCTAssertTrue(blocked())
        func review(_ seconds: Double, state:String = "CA") -> Review {
            Review(sender:account.email,recipient:d.recipient,senderState:"IL",recipientState:state,provider:"Gmail",
                   validUntil:now.addingTimeInterval(seconds),evidence:"Test fixture",permitsNoNotice:true)
        }
        XCTAssertTrue(blocked([review(-10)]))
        XCTAssertTrue(blocked([review(10,state:"XX")]))
        XCTAssertFalse(blocked([review(10)]))
        for url in ["http://bad.example","https://bad.example?q=secret","https://example.net/path","https://token@example.org"] {
            XCTAssertNil(Tracking.endpoint(url))
        }
    }


    func testBackgroundKeychainReadsNeverPromptAndPauseAfterDenial() throws {
        let id = UUID().uuidString
        var calls = 0
        var original = DarwinBoolean(false)
        XCTAssertEqual(SecKeychainGetUserInteractionAllowed(&original),errSecSuccess)
        for _ in 0..<4 {
            XCTAssertThrowsError(try Vault.perform(id) {
                calls += 1
                var interactive = DarwinBoolean(true)
                XCTAssertEqual(SecKeychainGetUserInteractionAllowed(&interactive),errSecSuccess)
                XCTAssertFalse(interactive.boolValue)
                return errSecInteractionNotAllowed
            })
        }
        XCTAssertEqual(calls,1)
        var after = DarwinBoolean(false)
        XCTAssertEqual(SecKeychainGetUserInteractionAllowed(&after),errSecSuccess)
        XCTAssertEqual(after.boolValue,original.boolValue)
        XCTAssertEqual(try Vault.perform("other") { errSecItemNotFound },errSecItemNotFound)
        XCTAssertThrowsError(try Vault.perform(id,restoring:true) { errSecUserCanceled })
        XCTAssertThrowsError(try Vault.perform(id) { XCTFail("Paused credential retried"); return errSecSuccess })
        XCTAssertEqual(try Vault.perform(id,restoring:true) { errSecSuccess },errSecSuccess)
        XCTAssertEqual(try Vault.perform(id) { errSecSuccess },errSecSuccess)
    }
    @MainActor func testManualRefreshUsesNonblockingNoticeForKeychainOnly() throws {
        let box = Tracker(storage:try Cache(path:":memory:"))
        box.reportRefresh([Vault.advice,"Gmail reply check · " + Vault.advice])
        XCTAssertNil(box.error)
        XCTAssertEqual(box.notice,Vault.advice)
        box.reportRefresh([Vault.advice,"Other error"])
        XCTAssertEqual(box.error,"Other error")
    }
    func testGoogleDisconnectUsesPrivateBodyAndFixedEndpoint() throws {
        XCTAssertNil(Gmail.revokeRequest(""))
        let request = try XCTUnwrap(Gmail.revokeRequest("example+/&="))
        XCTAssertEqual(request.url?.absoluteString,"https://oauth2.googleapis.com/revoke")
        XCTAssertEqual(request.httpMethod,"POST")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Content-Type"),"application/x-www-form-urlencoded")
        XCTAssertEqual(request.httpBody, Data("token=example%2B%2F%26%3D".utf8))
    }
    func testGoogleSignInLimitsDefaultAccessToIdentityAndDrafts() {
        let minimal = ["openid", "email", "https://www.googleapis.com/auth/gmail.compose"]
        XCTAssertEqual(Gmail.requestedScopes(metadata:false), minimal)
        XCTAssertEqual(Gmail.requestedScopes(metadata:true), minimal + ["https://www.googleapis.com/auth/gmail.metadata"])
    }
    func testDesktopClientDoesNotImportMailboxCredentials() throws {
        let data = Data(#"{"installed":{"client_id":"123-abc.apps.googleusercontent.com","password":"ignore","access_token":"ignore","refresh":"ignore"}}"#.utf8)
        let secret = try GoogleClient.parse(data)
        XCTAssertEqual(secret.clientID,"123-abc.apps.googleusercontent.com")
        XCTAssertTrue(secret.clientSecret.isEmpty)
        XCTAssertTrue(secret.refresh.isEmpty)
        XCTAssertTrue(secret.password.isEmpty)
    }
    func testGoogleClientRejectsWebAndUserTokens() throws {
        let data = Data(#"{"installed":{"client_id":"123-abc.apps.googleusercontent.com","client_secret":"example","refresh_token":"not-a-client-field"}}"#.utf8)
        let secret = try GoogleClient.parse(data)
        XCTAssertEqual(secret.clientID,"123-abc.apps.googleusercontent.com")
        XCTAssertTrue(secret.refresh.isEmpty)
        for invalid in [#"{"web":{"client_id":"123-abc.apps.googleusercontent.com"}}"#,
                        #"{"installed":{"client_id":"bad.example.com"}}"#, "{}"] {
            XCTAssertThrowsError(try GoogleClient.parse(Data(invalid.utf8)))
        }
    }
    func testDraftMatchingIsUniqueAndAccountBound() {
        let hint = DraftHint(from:account.email,to:"friend@example.org",subject:"Check in",body:"Coffee \n tomorrow?")
        XCTAssertEqual(hint.unique([draft()])?.source,"7")
        XCTAssertNil(hint.unique([draft(),draft()]))
        XCTAssertNil(hint.unique([draft("Changed")]))
        XCTAssertNil(hint.unique([draft(to:"elsewhere@example.org")]))
        let wrong = DraftHint(from:other.email,to:hint.to,subject:hint.subject)
        XCTAssertNil(wrong.unique([draft()]))
    }
    func testRepeatsAndIgnoredRequests() {
        var m = outgoing()
        m.opened = now
        let a = Signal(at:now.timeIntervalSince1970+60,prefetch:true)
        let b = Signal(at:now.timeIntervalSince1970+150,prefetch:false)
        XCTAssertEqual(m.merge([b,a,b]).count,2)
        XCTAssertTrue(m.matches(.automated,now:now))
        XCTAssertEqual(Stats(mail:[m]).repeats,1)
        XCTAssertEqual(m.recorded.first?.date,now)
        m.excludeSignal(b.id)
        XCTAssertTrue(m.merge([a,b]).isEmpty)
        XCTAssertEqual(Stats(mail:[m]).heatmap().flatMap{$0}.reduce(0,+),1)
        m.excludeSignal(Int64(now.timeIntervalSince1970))
        XCTAssertNil(m.opened)
        XCTAssertEqual(m.status(at:now),.automated)
        XCTAssertTrue(m.merge([Signal(at:m.expires.timeIntervalSince1970+60,prefetch:false)]).isEmpty)
    }
    func testWeekIsMondayToSundayAndFreezesAtMidnight() {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:0)!
        let last = Stats.lastWeek([],now:now,calendar:cal).0
        XCTAssertEqual(cal.component(.weekday,from:last.start),2)
        var m = outgoing()
        m.date = last.start
        m.opened = last.start.addingTimeInterval(3600)
        m.replied = last.end
        var other = m
        other.date = last.end
        let stats = Stats.lastWeek([m,other],now:now,calendar:cal).1
        XCTAssertEqual(stats.mail.count,1)
        XCTAssertEqual(stats.heatmap(calendar:cal)[0][1],1)
        XCTAssertEqual(stats.replies,0)
    }
    func testGmailHeaderCheckIsSeparateFromAReply() {
        var sent = outgoing()
        sent.to = account.email
        let message = Replies.Thread.Message(internalDate:"1800000001000",labelIds:["INBOX","SENT"],
            payload:.init(headers:[.init(name:"From",value:account.email),.init(name:"To",value:account.email)]))
        var report = Replies.Report()
        report.inspect(.init(messages:[]),tracked:[sent],account:account)
        report.inspect(.init(messages:[.init(internalDate:nil,labelIds:nil,payload:.init(headers:[]))]),tracked:[sent],account:account)
        XCTAssertTrue(report.checked.isEmpty)
        report.inspect(.init(messages:[message]),tracked:[sent],account:account)
        XCTAssertEqual(report.checked,[sent.id])
        XCTAssertTrue(report.matches.isEmpty)
    }
    func testGmailThreadChecksKeepEarliestHumanReply() {
        let sent = outgoing()
        func incoming(_ seconds:Int, automated:Bool = false) -> Replies.Thread.Message {
            var headers = [Replies.Thread.Message.Payload.Header(name:"From",value:sent.to),.init(name:"To",value:sent.from)]
            if automated { headers.append(.init(name:"Auto-Submitted",value:"auto-replied")) }
            return .init(internalDate:String((1800000000+seconds)*1000),labelIds:["INBOX"],payload:.init(headers:headers))
        }
        var report = Replies.Report()
        report.inspect(.init(messages:[incoming(1,automated:true),incoming(5),incoming(3)]),tracked:[sent],account:account)
        XCTAssertEqual(report.checked,[sent.id])
        XCTAssertEqual(report.matches,[sent.id:now.addingTimeInterval(3)])
    }
    func testReplyRequiresNewerMatchingSenderAndHumanHeaders() throws {
        let m = outgoing()
        let base = ["from":m.to,"to":account.email,"in-reply-to":m.messageID]
        let after = now.addingTimeInterval(3600)
        XCTAssertEqual(Replies.match(base,date:after,original:m,account:account),after)
        XCTAssertNil(Replies.match(base,date:now,original:m,account:account))
        for (field,value) in ["from":"other@example.net","auto-submitted":"auto-replied","content-type":"multipart/report","in-reply-to":"<other>","subject":"Out of office","list-id":"example"] {
            var h = base; h[field] = value
            XCTAssertNil(Replies.match(h,date:after,original:m,account:account),field)
        }
        let h = ["from":m.to,"to":account.email]
        XCTAssertNotNil(Replies.match(h,date:after,original:m,account:account,sameThread:true))
        XCTAssertNil(Replies.match(h,date:after,original:m,account:account))
    }
    @MainActor func testContactFiltersMenuExclusionsAndReminder() async throws {
        let box = Tracker(storage:try Cache(path:":memory:"))
        let m = try XCTUnwrap(box.letters.first)
        box.history(m.peer)
        XCTAssertGreaterThan(box.visible.count,1)
        XCTAssertTrue(box.visible.allSatisfy { $0.peer == m.peer })
        box.period = .day
        XCTAssertEqual(box.visible.count,1)
        box.prefs.menuAccount = m.account
        box.prefs.menuCount = 1
        box.prefs.menuCategory = .opened
        XCTAssertEqual(box.menuItems.first?.id,m.id)
        let a = try XCTUnwrap(box.account(m.account))
        let draft = Demo.drafts(a)[0]
        box.exclude(draft.letter.peer.uppercased(),true)
        XCTAssertNotNil(draft.reason(a,prefs:box.prefs,reviews:[],now:now))
        box.exclude(draft.letter.peer,false)
        XCTAssertNil(draft.reason(a,prefs:box.prefs,reviews:[],now:now))
        box.setReminder(m)
        XCTAssertNotNil(box.prefs.reminders[m.id])
        box.markReply(m.id,at:Date())
        XCTAssertNil(box.prefs.reminders[m.id])
        XCTAssertTrue(box.visible[0].matches(.replied,now:Date()))
    }
    @MainActor func testAlertDeduplicationAndStopping() async throws {
        let box = Tracker(storage:try Cache(path:":memory:"))
        let m = try XCTUnwrap(box.letters.first { $0.status(at:box.now) == .pending })
        let id = try XCTUnwrap(m.event)
        box.prefs.alertOptions = .first
        let t = m.date.timeIntervalSince1970
        XCTAssertTrue(box.mergeEvents([id:[Signal(at:t+5,prefetch:true)]]).isEmpty)
        XCTAssertEqual(box.mergeEvents([id:[Signal(at:t+60,prefetch:false)]]).count,1)
        XCTAssertTrue(box.mergeEvents([id:[Signal(at:t+120,prefetch:false)]]).isEmpty)
        box.prefs.alertOptions = .every
        XCTAssertEqual(box.mergeEvents([id:[Signal(at:t+120,prefetch:false),Signal(at:t+180,prefetch:false)]]).count,1)
        try await box.stop(m)
        XCTAssertTrue(box.mergeEvents([id:[Signal(at:t+240,prefetch:false)]]).isEmpty)
        XCTAssertEqual(box.letters.first { $0.id == m.id }?.status(at:Date()),.stopped)
    }
    @MainActor func testChromeImportPreservesSettingsAndRemindsOnce() async throws {
        let cache = try Cache(path:":memory:")
        try cache.save(Preferences(accounts:[account],name:"Custom"))
        var m = outgoing()
        m.event = UUID().uuidString
        m.scheduleOnImport = true
        try cache.insertFromChrome(m)
        let box = Tracker(storage:cache)
        XCTAssertEqual(box.prefs.name,"Custom")
        XCTAssertNotNil(box.prefs.reminders[m.id])
        XCTAssertTrue(box.letters[0].body.isEmpty)
        box.markReply(m.id,at:Date())
        XCTAssertNil(Tracker(storage:cache).prefs.reminders[m.id])
    }
    func testOriginalLinks() throws {
        var m = outgoing()
        m.threadID = "abc"
        let link = try XCTUnwrap(m.original(provider:.gmail))
        XCTAssertEqual(link.fragment,"all/abc")
        XCTAssertTrue(link.absoluteString.contains("me@example.com"))
        XCTAssertEqual(m.original(provider:.icloud)?.scheme,"message")
    }

    func testHostedOriginsKeysAndImageValidation() throws {
        let first = Tracking.newInstallationKey()
        XCTAssertTrue(first.hasPrefix("vol3_"))
        XCTAssertEqual(first.count,69)
        XCTAssertNotEqual(first,Tracking.newInstallationKey())
        XCTAssertTrue(Tracking.isHosted(Tracking.hosted))
        XCTAssertFalse(Tracking.isHosted(URL(string:Tracking.hosted.absoluteString+".example")!))
        XCTAssertFalse(Tracking.isHosted(Tracking.hosted.appending(path:"another")))
        let id = UUID().uuidString.lowercased()
        let secret = String(repeating:"a",count:64)
        let url = try Tracking.hostedImage(.init(id:id,secret:secret),expected:id)
        XCTAssertEqual(url.host,Tracking.hosted.host)
        XCTAssertTrue(url.path.hasSuffix(".gif"))
        XCTAssertThrowsError(try Tracking.hostedImage(.init(id:id,secret:"../other"),expected:id))
        XCTAssertThrowsError(try Tracking.hostedImage(.init(id:id,secret:secret),expected:"different"))
    }
    func testConsentShowsNoticeAndDoesNotBypassExclusions() async throws {
        let m = outgoing()
        let pixel = URL(string:"https://example.net/p/test.gif")!
        var body = MailText()
        _ = MIME.parse(try MIME.wire(m,pixel:pixel,notice:true),text:&body)
        XCTAssertTrue(body.plain.contains("With your permission"))
        XCTAssertTrue(body.html?.contains("With your permission") == true)
        let item = draft()
        var prefs = Preferences(accounts:[account],endpoint:Tracking.hosted.absoluteString)
        XCTAssertEqual(item.reason(account,prefs:prefs,reviews:[],now:now),Tracking.consentRequired)
        do { _ = try await AddOn.send(item,account:account,prefs:prefs); XCTFail("Missing consent") }
        catch { XCTAssertEqual(error.localizedDescription,Tracking.consentRequired) }
        prefs.exclusions = [item.letter.peer]
        do { _ = try await AddOn.send(item,account:account,prefs:prefs,consent:true); XCTFail("Excluded recipient") }
        catch { XCTAssertTrue(error.localizedDescription.contains("Excluded")) }
    }
    func testProviderSelectionPreservesExistingOAuth() {
        var gmail = account
        XCTAssertTrue(gmail.usesGoogleAPI)
        gmail.appPassword = true
        XCTAssertFalse(gmail.usesGoogleAPI)
        XCTAssertFalse(other.usesGoogleAPI)
    }
    func testHostedAPIWithEphemeralKey() async throws {
        guard ProcessInfo.processInfo.environment["VOLLEY_CHECK_HOST"] == "1" else {
            throw XCTSkip("Set VOLLEY_CHECK_HOST=1 to test the hosted service with a synthetic ID.")
        }
        let id = UUID().uuidString.lowercased()
        let token = Tracking.newInstallationKey()
        let base = Tracking.hosted
        let data = try JSONEncoder().encode([id])
        let link:Tracking.Link = try await HTTP.fetch(base.appending(path:"v3/register"),token:token,post:data)
        let url = try Tracking.hostedImage(link,expected:id)
        let (bytes,_) = try await HTTP.session.data(from:url)
        XCTAssertEqual(bytes.count,42)
        let events:[String:[Signal]] = try await HTTP.fetch(base.appending(path:"v2/events"),token:token,post:data)
        let erased:Tracking.Ack = try await HTTP.fetch(base.appending(path:"v3/erase"),token:token,post:data)
        XCTAssertTrue(erased.ok)
        XCTAssertEqual(events[id]?.count,1)
    }
}
