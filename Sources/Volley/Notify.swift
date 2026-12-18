import Foundation
import UserNotifications

enum Notify {
    static var available:Bool { Bundle.main.bundleIdentifier == "app.volley.mail" }
    static func enable() async throws {
        guard available, try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) else {
            throw VolleyError.problem("Allow notifications for Volley in System Settings → Notifications.")
        }
    }
    static func post(_ title:String,_ text:String,id:String) async -> Bool {
        guard available else { return false }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:id,content:content,trigger:nil))
            return true
        } catch { return false }
    }
}
