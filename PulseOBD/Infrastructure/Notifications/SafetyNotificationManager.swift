import Foundation
import UserNotifications

/// Phase 3: Critical & Persistent Local Notifications.
/// Manages `.timeSensitive` mechanical/thermal alerts backed by hysteresis state so alerts stay pinned
/// when the user navigates away or the car disconnects, and clear automatically once resolved.
@MainActor
final class SafetyNotificationManager: ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private let center: UNUserNotificationCenter
    private let notificationPrefix = "pulseobd.anomaly."
    private var postedIds: Set<String> = []

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorizationStatus()
            return granted
        } catch {
            await refreshAuthorizationStatus()
            return false
        }
    }

    /// Synchronizes system notifications with the active hysteresis-verified anomalies.
    /// Newly triggered anomalies post a `.timeSensitive` notification; resolved anomalies clear their pinned ID.
    func syncAnomalies(_ anomalies: [ActiveAnomalyState]) {
        let activeIds = Set(anomalies.map { notificationId(for: $0.id) })

        for anomaly in anomalies {
            let identifier = notificationId(for: anomaly.id)
            guard !postedIds.contains(identifier) else { continue }

            let content = UNMutableNotificationContent()
            content.title = anomaly.spec.title
            content.body = Self.formatAlertBody(for: anomaly)
            content.sound = .defaultCritical
            if #available(iOS 15.0, *) {
                content.interruptionLevel = .timeSensitive
            }

            let request = UNNotificationRequest(
                identifier: identifier,
                content: content,
                trigger: nil
            )
            center.add(request)
            postedIds.insert(identifier)
        }

        let resolvedIds = Array(postedIds.subtracting(activeIds))
        if !resolvedIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: resolvedIds)
            center.removeDeliveredNotifications(withIdentifiers: resolvedIds)
            postedIds.subtract(resolvedIds)
        }
    }

    /// Clears all active anomaly alerts (e.g. user resets diagnostics explicitly).
    func clearAllAlerts() {
        let ids = Array(postedIds)
        if !ids.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ids)
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
        postedIds.removeAll()
    }

    static func formatAlertBody(for anomaly: ActiveAnomalyState) -> String {
        let valueFormatted = String(format: "%.1f", anomaly.currentValue)
        let thresholdFormatted = String(format: "%.1f", anomaly.spec.triggerThreshold)
        let comparator = anomaly.spec.isHighAlert ? "above" : "below"
        return "Cause: \(anomaly.spec.sensorId) measured \(valueFormatted) (\(comparator) \(thresholdFormatted)). Impact: Risk of mechanical or battery fault. Recommended action: \(anomaly.spec.recommendedAction)"
    }

    private func notificationId(for sensorId: String) -> String {
        "\(notificationPrefix)\(sensorId)"
    }
}
