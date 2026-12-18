import Foundation

enum Demo {
    static func mailbox(now:Date) -> (Preferences,[Letter]) {
        let accounts = [
            Account(id:"demo-home",email:"alex@example.com",label:"Personal",provider:.demo,color:0),
            Account(id:"demo-work",email:"alex@school.example",label:"Cornell",provider:.demo,color:1),
            Account(id:"demo-cloud",email:"alex@cloud.example",label:"iCloud",provider:.demo,color:2)
        ]
        func item(_ i:Int,_ name:String,_ subject:String,_ age:Int,_ open:Int? = nil) -> Letter {
            let to = name.lowercased().replacingOccurrences(of:" ",with:".")
            return Letter(account:accounts[i].id,from:accounts[i].email,to:"\(name) <\(to)@example.net>",subject:subject,body:"",
                          date:now.addingTimeInterval(-Double(age*60)),outgoing:true,inbox:false,
                          event:UUID().uuidString.lowercased(),opened:open.map { now.addingTimeInterval(-Double($0*60)) })
        }
        var mail = [
            item(0,"Sarah Chen","Interview scheduling",45,3),
            item(1,"Daniel Kim","Project proposal",90,26),
            item(2,"Olivia Brooks","Weekend plans",52),
            item(0,"Michael Lee","Summer internship follow-up",3280,142),
            item(1,"Amy Johnson","Sponsorship proposal",380),
            item(2,"James Park","Apartment tour",2130,1740),
            item(1,"Ethan Walker","Lab access for next week",3400),
            item(0,"Maya Patel","Portfolio feedback",4000,3280),
            item(1,"Sofia Rivera","Design review notes",49240)
        ]
        mail[0].merge([Signal(at:now.timeIntervalSince1970-35*60,prefetch:false),Signal(at:now.timeIntervalSince1970-17*60,prefetch:false)])
        mail[1].replied = now.addingTimeInterval(-840)
        mail[4].merge([Signal(at:now.timeIntervalSince1970-379*60,prefetch:true)])
        let monday = Stats.lastWeek([],now:now).0.start
        for k in 0..<6 {
            var m = item(k%3,["Sarah Chen","Amy Johnson","Maya Patel"][k%3],["Next steps","Studio hours","Planning notes","Resume updates","Guest list","Portfolio review"][k],0)
            m.date = monday.addingTimeInterval(Double(k*86400+(k+8)*3600))
            if k != 4 { m.opened = m.date.addingTimeInterval(700) }
            if k < 2 { m.replied = m.date.addingTimeInterval(4900) }
            mail.append(m)
        }
        var prefs = Preferences(accounts:accounts,name:"Alex")
        for i in prefs.accounts.indices { prefs.accounts[i].watchReplies = true }
        prefs.reminders[mail[3].id] = Reminder(due:now.addingTimeInterval(-1200))
        prefs.reminders[mail[2].id] = Reminder(due:now.addingTimeInterval(3*86400-3120))
        return (prefs,mail)
    }
    static func drafts(_ account:Account) -> [SavedDraft] {
        let draft = "From: \(account.email)\r\nTo: Jordan Lee <jordan@example.net>\r\nSubject: Design review on Thursday\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\nHi Jordan,\n\nDoes Thursday at 2 work for the design review?\n\nAlex"
        return [SavedDraft(raw:Data(draft.utf8),account:account,source:"demo-\(account.id)",date:Date())]
    }
}
