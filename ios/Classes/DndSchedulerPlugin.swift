import Flutter
import UIKit
import UserNotifications

/// iOS has no public API that lets a third-party app turn Do Not Disturb or a
/// Focus mode on or off. The best this plugin can do on iOS is post a local
/// notification at the start of each range asking the user to turn it on.
public class DndSchedulerPlugin: NSObject, FlutterPlugin {
    private static let idPrefix = "dev.dndscheduler."
    private static let storeKey = "dev.dndscheduler.ranges"
    private static let maxPending = 64 // iOS limit on pending local notifications per app

    private let center = UNUserNotificationCenter.current()

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "dev.dndscheduler/methods",
                                           binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(DndSchedulerPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "hasPermission":
            center.getNotificationSettings { s in
                DispatchQueue.main.async { result(s.authorizationStatus == .authorized) }
            }

        case "requestPermission":
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in
                DispatchQueue.main.async { result(nil) }
            }

        case "canScheduleExactAlarms":
            result(true)

        case "requestExactAlarmPermission":
            result(nil)

        case "schedule":
            guard let args = call.arguments as? [String: Any],
                  let raw = args["ranges"] as? [[String: Any]] else {
                result(FlutterError(code: "BAD_ARGS", message: "ranges missing", details: nil))
                return
            }
            let title = args["reminderTitle"] as? String ?? "Turn on Do Not Disturb"
            let body = args["reminderBody"] as? String ?? ""
            let ranges: [[String: Int64]] = raw.compactMap {
                guard let s = ($0["start"] as? NSNumber)?.int64Value,
                      let e = ($0["end"] as? NSNumber)?.int64Value else { return nil }
                return ["start": s, "end": e]
            }
            UserDefaults.standard.set(ranges, forKey: Self.storeKey)
            reschedule(ranges: ranges, title: title, body: body) { result(nil) }

        case "getScheduled":
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let stored = UserDefaults.standard.array(forKey: Self.storeKey) as? [[String: Int64]] ?? []
            result(stored.filter { ($0["end"] ?? 0) > now })

        case "cancelAll":
            UserDefaults.standard.removeObject(forKey: Self.storeKey)
            removeOurs { result(nil) }

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func removeOurs(then done: @escaping () -> Void) {
        center.getPendingNotificationRequests { reqs in
            let ids = reqs.map(\.identifier).filter { $0.hasPrefix(Self.idPrefix) }
            self.center.removePendingNotificationRequests(withIdentifiers: ids)
            DispatchQueue.main.async { done() }
        }
    }

    private func reschedule(ranges: [[String: Int64]], title: String, body: String,
                            then done: @escaping () -> Void) {
        removeOurs {
            let now = Date()
            let upcoming = ranges
                .compactMap { $0["start"] }
                .map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
                .filter { $0 > now }
                .prefix(Self.maxPending)

            for start in upcoming {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: start.timeIntervalSince(now), repeats: false)
                let id = Self.idPrefix + String(Int64(start.timeIntervalSince1970))
                self.center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
            done()
        }
    }
}
