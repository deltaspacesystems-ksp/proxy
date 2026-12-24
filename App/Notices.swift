import UserNotifications

/// Answers and questions for a user who is in another app. A question can be answered right in the notification.
@MainActor
final class Notices: NSObject, UNUserNotificationCenterDelegate {
    var onAnswer: (String) -> Void = { _ in }

    override init() {
        super.init()
        let answer = UNTextInputNotificationAction(identifier: "answer", title: "Odpowiedz", options: [],
                                                   textInputButtonTitle: "Wyślij", textInputPlaceholder: "Tak, nie albo coś innego")
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([UNNotificationCategory(identifier: "question", actions: [answer], intentIdentifiers: [])])
        center.delegate = self
    }

    func allow() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func show(_ title: String, _ text: String, isQuestion: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        content.sound = .default
        if isQuestion { content.categoryIdentifier = "question" }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let text = (response as? UNTextInputNotificationResponse)?.userText, !text.isEmpty else { return }
        await answered(text)
    }

    private func answered(_ text: String) { onAnswer(text) }
}
