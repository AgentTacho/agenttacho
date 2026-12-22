import Foundation
import UserNotifications
import UsageCore

/// Sends one macOS notification per threshold crossing (FR-028, worded in
/// the display direction, spec 030 FR-016),
/// delivers and withdraws credential notifications (spec 014 FR-007,
/// FR-011, FR-014), and delivers free limit reset reminders (spec 033
/// FR-018, FR-019).
///
/// `UNUserNotificationCenter.add` fails while the authorization status is
/// still undetermined, so notifications that arrive before the user answered
/// the permission prompt are queued and posted once authorization is
/// granted. `prepare()` triggers the prompt at launch so it is normally
/// answered long before the first notification.
@MainActor
final class NotificationPresenter {
    private enum Authorization {
        case unknown
        case requesting
        case granted
        case denied
    }

    private let log: DiagnosticLog
    /// The display direction at the moment a notification is posted, so a
    /// queued crossing reads in the direction of that moment (spec 030
    /// FR-016).
    private let direction: @MainActor () -> DisplayDirection
    /// The free reset expiry switch at the moment queued reminders are
    /// posted (spec 033 FR-017).
    private let notifyFreeResetExpiry: @MainActor () -> Bool
    private var authorization: Authorization = .unknown
    /// Crossings, credential alerts and expiry alerts waiting for
    /// authorization (spec 014 FR-014, spec 033 FR-018).
    private var pending = PendingNotificationQueue()
    /// Credential notifications posted in this run; only their withdrawal
    /// is logged, and a post that completes after its withdrawal is removed
    /// again (spec 014 FR-007, FR-010).
    private var credentialPosts = CredentialPostLedger()
    /// `UNUserNotificationCenter` needs an app bundle; without one (for example
    /// `swift run`) notifications are only logged.
    private let available = Bundle.main.bundleIdentifier != nil
    /// Told what became of every free reset reminder it was asked to
    /// deliver, once per reminder. One replaced in the queue by the next
    /// step of the same expiry time has none of its own, and neither has one
    /// the tracker takes out of the queue itself (`.dropQueued`); one found
    /// with the switch off when permission arrives does (spec 050 FR-014,
    /// FR-015). Set by the app model, which owns the tracker.
    var onReminderOutcome: (@MainActor (ResetTicketExpiryAlert, ResetTicketOutcome) -> Void)?
    /// The notification center's delegate; the center holds it weakly.
    private var clickHandler: NotificationClickHandler?

    /// With an app bundle, handles clicks from now on (spec 014 FR-013) and
    /// removes credential notifications left from an earlier run, which this
    /// run's baseline would never withdraw (FR-007, FR-008, SC-005).
    init(log: DiagnosticLog, direction: @escaping @MainActor () -> DisplayDirection,
         notifyFreeResetExpiry: @escaping @MainActor () -> Bool) {
        self.log = log
        self.direction = direction
        self.notifyFreeResetExpiry = notifyFreeResetExpiry
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        let handler = NotificationClickHandler(log: log)
        clickHandler = handler
        center.delegate = handler
        center.getDeliveredNotifications { notifications in
            let leftovers = notifications.map(\.request.identifier).filter { $0.hasPrefix(CredentialAlert.identifierPrefix) }
            if !leftovers.isEmpty {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: leftovers)
            }
            log.append(source: "notifications", message: "credential leftovers removed: \(leftovers.count)")
        }
    }

    /// Requests authorization (showing the system prompt on first use) without
    /// posting anything. Safe to call more than once.
    func prepare() {
        guard available, authorization == .unknown else { return }
        requestAuthorization()
    }

    func send(_ crossings: [ThresholdCrossing]) {
        guard !crossings.isEmpty else { return }
        guard available else {
            for c in crossings {
                log.append(source: "notifications", message: "not sent (no app bundle): \(describe(c))")
            }
            return
        }
        switch authorization {
        case .granted:
            post(crossings)
        case .requesting:
            crossings.forEach { pending.add($0) }
        case .unknown, .denied:
            // A denial is not final: the user may enable notifications in
            // System Settings later. requestAuthorization does not prompt
            // again once answered; it just reports the current status.
            crossings.forEach { pending.add($0) }
            requestAuthorization()
        }
    }

    /// Acts on the credential tracker's events (spec 014 FR-007, FR-010,
    /// FR-012, FR-014).
    func handle(_ events: [CredentialAlertEvent]) {
        for event in events {
            switch event {
            case .deliver(let alert):
                deliver(alert, event: event)
            case .suppressed:
                log.append(source: "notifications", message: "credential not sent (switch off): \(event.logMessage)")
            case .withdraw(let accountId):
                withdraw(accountId: accountId)
            }
        }
    }

    private func deliver(_ alert: CredentialAlert, event: CredentialAlertEvent) {
        guard available else {
            log.append(source: "notifications", message: "credential not sent (no app bundle): \(event.logMessage)")
            return
        }
        switch authorization {
        case .granted:
            post(alert)
        case .requesting:
            pending.add(alert)
        case .unknown, .denied:
            pending.add(alert)
            requestAuthorization()
        }
    }

    /// Acts on the expiry tracker's events: delivers like a threshold
    /// notification (queued while permission is pending, only logged
    /// without an app bundle) and logs a suppressed step (spec 033 FR-018,
    /// FR-019).
    func handle(_ events: [ResetTicketExpiryEvent]) {
        for event in events {
            switch event {
            case .deliver(let alert):
                deliver(alert)
            case .suppressed(let alert):
                log.append(source: "notifications", message: alert.logMessage(suppressed: true))
            case .dropQueued(let alert):
                // The tracker recorded it already; only a reminder that was
                // still queued is news (spec 050 FR-014).
                if pending.removeExpiry(alert) {
                    log.append(source: "notifications", message: PendingNotificationQueue.DropReason.switchOff.logMessage(for: alert))
                }
            }
        }
    }

    private func deliver(_ alert: ResetTicketExpiryAlert) {
        guard available else {
            log.append(source: "notifications", message: "not sent (no app bundle): \(alert.logMessage(suppressed: false))")
            onReminderOutcome?(alert, .failed)
            return
        }
        switch authorization {
        case .granted:
            post(alert)
        case .requesting:
            queue(alert)
        case .unknown, .denied:
            queue(alert)
            requestAuthorization()
        }
    }

    /// Queues an expiry alert and logs it, as a threshold crossing is
    /// logged when it is detected (spec 033 FR-019).
    private func queue(_ alert: ResetTicketExpiryAlert) {
        pending.add(alert)
        log.append(source: "notifications", message: "queued (authorization pending): \(alert.logMessage(suppressed: false))")
    }

    /// Removes the account's delivered notification, a request not shown
    /// yet and a queued alert (spec 014 FR-007, FR-008, FR-014).
    private func withdraw(accountId: String) {
        if pending.removeCredential(accountId: accountId) {
            log.append(source: "notifications", message: "credential dropped from queue: \(accountId)")
        }
        guard available else { return }
        let identifier = CredentialAlert.identifier(accountId: accountId)
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        if credentialPosts.withdraw(identifier) {
            log.append(source: "notifications", message: "credential withdrawn: \(CredentialAlertEvent.withdraw(accountId: accountId).logMessage)")
        }
    }

    private func requestAuthorization() {
        authorization = .requesting
        let log = self.log
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            if let error {
                log.append(source: "notifications", message: "authorization error: \(error.localizedDescription)")
            } else {
                log.append(source: "notifications", message: "authorization \(granted ? "granted" : "denied")")
            }
            // The alert style, for diagnosis (spec 024 FR-018); the capture
            // script no longer checks it (spec 031 FR-014).
            if granted {
                UNUserNotificationCenter.current().getNotificationSettings { settings in
                    let style: String
                    switch (settings.alertSetting, settings.alertStyle) {
                    case (.enabled, .banner): style = "banner"
                    case (.enabled, .alert): style = "alert"
                    default: style = "none"
                    }
                    log.append(source: "notifications", message: "alert style \(style)")
                }
            }
            Task { @MainActor in
                self?.finishAuthorization(granted: granted && error == nil)
            }
        }
    }

    private func finishAuthorization(granted: Bool) {
        authorization = granted ? .granted : .denied
        let queued = pending.drain()
        if granted {
            post(queued.crossings)
            queued.alerts.forEach { post($0) }
            // The switch and the expiry are checked again at drain time
            // (spec 033 FR-012, FR-017).
            let expiries = PendingNotificationQueue.dueExpiries(queued.expiries, notify: notifyFreeResetExpiry(), now: Date())
            expiries.post.forEach { post($0) }
            for (alert, reason) in expiries.drop {
                log.append(source: "notifications", message: reason.logMessage(for: alert))
                onReminderOutcome?(alert, reason.outcome)
            }
        } else {
            for alert in queued.expiries {
                log.append(source: "notifications", message: "not sent (authorization denied): \(alert.logMessage(suppressed: false))")
                onReminderOutcome?(alert, .failed)
            }
            for c in queued.crossings {
                log.append(source: "notifications", message: "not sent (authorization denied): \(describe(c))")
            }
            for alert in queued.alerts {
                log.append(source: "notifications",
                           message: "credential not sent (authorization denied): \(CredentialAlertEvent.deliver(alert).logMessage)")
            }
        }
    }

    private func post(_ crossings: [ThresholdCrossing]) {
        let center = UNUserNotificationCenter.current()
        // Texts from UsageCore in the direction of this moment (spec 030 FR-016).
        let direction = direction()
        for crossing in crossings {
            let content = UNMutableNotificationContent()
            let text = ThresholdNotificationText.make(crossing, direction: direction)
            content.title = text.title
            content.body = text.body
            content.sound = .default
            let identifier = "\(crossing.entityId)-\(crossing.windowKind.rawValue)-\(crossing.threshold)-\(Int(Date().timeIntervalSince1970))"
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            let log = self.log
            let description = describe(crossing)
            center.add(request) { error in
                if let error {
                    log.append(source: "notifications", message: "failed: \(description): \(error.localizedDescription)", level: .error)
                } else {
                    log.append(source: "notifications", message: "sent: \(description)")
                }
            }
        }
    }

    /// Posts under the account's stable identifier, replacing an earlier
    /// one (spec 014 FR-011). Texts come from UsageCore (FR-009, FR-010).
    private func post(_ alert: CredentialAlert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        let identifier = alert.identifier
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        let generation = credentialPosts.begin(identifier)
        let log = self.log
        let subject = CredentialAlertEvent.deliver(alert).logMessage
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if let error {
                log.append(source: "notifications", message: "credential failed: \(subject): \(error.localizedDescription)", level: .error)
            } else {
                log.append(source: "notifications", message: "credential sent: \(subject)")
                // Only a posted notification that is still current logs its
                // withdrawal (FR-010, contracts/notification-texts.md).
                Task { @MainActor in self?.recordPosted(alert.accountId, generation: generation) }
            }
        }
    }

    /// Posts an expiry reminder under its own identifier; the body's time
    /// uses the system calendar and locale at this moment (spec 033 FR-015).
    /// The log line names the account id, the step and the expiry time only
    /// (FR-019).
    private func post(_ alert: ResetTicketExpiryAlert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body(times: TimeText(format: .absolute, now: Date(), calendar: .autoupdatingCurrent,
                                                  locale: .autoupdatingCurrent))
        content.sound = .default
        let request = UNNotificationRequest(identifier: alert.identifier, content: content, trigger: nil)
        let log = self.log
        let subject = alert.logMessage(suppressed: false)
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if let error {
                log.append(source: "notifications", message: "failed: \(subject): \(error.localizedDescription)", level: .error)
            } else {
                log.append(source: "notifications", message: subject)
            }
            // Recorded only now that the system has it (spec 050 FR-014).
            let outcome: ResetTicketOutcome = error == nil ? .accepted : .failed
            Task { @MainActor in self?.onReminderOutcome?(alert, outcome) }
        }
    }

    /// Records a completed post. A post withdrawn while `add` was still
    /// running may have reached Notification Center after the removal, so
    /// it is removed again, unless a newer post replaced it (FR-007, FR-011).
    private func recordPosted(_ accountId: String, generation: Int) {
        let identifier = CredentialAlert.identifier(accountId: accountId)
        if credentialPosts.completed(identifier, generation: generation) == .withdrawn {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
            log.append(source: "notifications", message: "credential withdrawn: \(accountId)")
        }
    }

    /// Always in used percent, whatever the direction (spec 030 FR-017).
    private func describe(_ c: ThresholdCrossing) -> String {
        ThresholdNotificationText.logDescription(c)
    }
}

/// Opens the dropdown on a click on any AgentTacho notification and shows
/// notifications also while AgentTacho is the active app, which it is while
/// the dropdown is open (spec 014 FR-013, contracts/notification-texts.md).
final class NotificationClickHandler: NSObject, UNUserNotificationCenterDelegate {
    private let log: DiagnosticLog

    init(log: DiagnosticLog) {
        self.log = log
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let log = self.log
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                MenuBarOpener.open(log: log)
            }
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
