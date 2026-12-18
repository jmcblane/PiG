import Foundation
import SwiftUI
@preconcurrency import UserNotifications

extension AppModel {
    func sendTestNotification() async {
        guard notificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "PiG notifications enabled"
        content.body = "Notifications are working."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "PiG.testNotification.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            guard granted else {
                statusLine = "Notifications are not allowed in System Settings."
                return
            }
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            statusLine = "Notification error: \(error.localizedDescription)"
        }
    }

    func notifyAgentFinished(controllerID: String) {
        guard notificationsEnabled, let controller = controllers[controllerID] else { return }
        let content = UNMutableNotificationContent()
        let owner = agent(for: controller)
        content.title = owner.map { "\($0.name) finished" } ?? "Agent finished"
        content.subtitle = owner?.name ?? controller.projectName
        content.body = controller.title.isEmpty || controller.title == "Untitled" ? "A background chat completed." : "\(controller.title) completed."
        content.sound = .default
        var userInfo: [AnyHashable: Any] = ["controllerID": controllerID]
        if let sessionPath = controller.sessionPath { userInfo["sessionPath"] = sessionPath }
        content.userInfo = userInfo

        let request = UNNotificationRequest(
            identifier: "PiG.agentFinished.\(controllerID).\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

}
