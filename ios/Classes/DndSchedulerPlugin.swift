import Flutter
import UIKit
import UserNotifications

/// iOS has no public API that lets a third-party app turn Do Not Disturb or a
/// Focus mode on or off. The best this plugin can do on iOS is post a local
/// notification at the start of each range asking the user to turn it on.
public class DndSchedulerPlugin: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
    private static let idPrefix = "dev.dndscheduler."
    private static let storeKey = "dev.dndscheduler.ranges"
    private static let maxPending = 64 // iOS limit on pending local notifications per app

    private static let maxCalendarBytes = 5 * 1024 * 1024

    private let center = UNUserNotificationCenter.current()
    private var channel: FlutterMethodChannel?

    /// Calendar text waiting for Dart to collect it.
    private var pendingCalendar: String?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "dev.dndscheduler/methods",
                                           binaryMessenger: registrar.messenger())
        let instance = DndSchedulerPlugin()
        instance.channel = channel
        registrar.addMethodCallDelegate(instance, channel: channel)
        // Apps that adopted UIScene get scene callbacks; older ones get the
        // application callbacks. Registering for both covers either.
        registrar.addApplicationDelegate(instance)
        registrar.addSceneDelegate(instance)
    }

    // MARK: - Receiving .ics files ("Open in" / "Copy to <app>")

    public func application(_ application: UIApplication,
                            open url: URL,
                            options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        return acceptCalendar(at: url)
    }

    public func scene(_ scene: UIScene,
                      willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
        // Cold start: the file that launched the app arrives here.
        var handled = false
        for ctx in connectionOptions?.urlContexts ?? [] {
            if acceptCalendar(at: ctx.url) { handled = true }
        }
        return handled
    }

    public func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
        var handled = false
        for ctx in URLContexts {
            if acceptCalendar(at: ctx.url) { handled = true }
        }
        return handled
    }

    private func acceptCalendar(at url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size > Self.maxCalendarBytes {
            return false
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              text.range(of: "BEGIN:VCALENDAR", options: .caseInsensitive) != nil else {
            return false
        }
        pendingCalendar = text
        channel?.invokeMethod("incomingChanged", arguments: nil)
        return true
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

        case "takeIncomingCalendar":
            let text = pendingCalendar
            pendingCalendar = nil
            result(text)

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
