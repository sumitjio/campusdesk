import Flutter
import PDFKit
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let pdfQueue = DispatchQueue(label: "app.campusdesk.pdf")
  private let reminders = CircularNotificationDelegate()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    UNUserNotificationCenter.current().delegate = reminders
    return launched
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CampusDeskDocuments") else { return }
    reminders.bind(registrar.messenger())
    FlutterMethodChannel(name: "app.campusdesk/documents", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak self] call, result in
        guard let self else { return }
        let arguments = call.arguments as? [String: Any] ?? [:]
        let path = arguments["path"] as? String
        switch call.method {
        case "pages", "render":
          self.pdfQueue.async {
            guard let path, let file = self.checkedFile(path), let document = PDFDocument(url: file) else {
              DispatchQueue.main.async { result(FlutterError(code: "pdf", message: "Could not read the PDF.", details: nil)) }
              return
            }
            if call.method == "pages" {
              DispatchQueue.main.async { result(document.pageCount) }
            } else if let index = arguments["page"] as? Int, index >= 0, index < document.pageCount,
                      let page = document.page(at: index) {
              let bounds = page.bounds(for: .cropBox)
              guard bounds.width > 0 && bounds.height > 0 else {
                DispatchQueue.main.async { result(nil) }
                return
              }
              let scale = min(1440 / bounds.width, 1800 / bounds.height)
              let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .cropBox)
              let bytes = image.pngData().map { FlutterStandardTypedData(bytes: $0) }
              DispatchQueue.main.async { result(bytes) }
            } else {
              DispatchQueue.main.async { result(nil) }
            }
          }
        case "share":
          let url = path.flatMap(self.checkedFile) ?? (arguments["url"] as? String).flatMap({ URL(string: $0) })
          let item: Any? = url.map { $0 as Any } ?? arguments["text"]
          guard let item,
                let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive }),
                let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            result(FlutterError(code: "share", message: "Could not share the item.", details: nil))
            return
          }
          var presenter = root
          while let presented = presenter.presentedViewController { presenter = presented }
          let activity = UIActivityViewController(activityItems: [item], applicationActivities: nil)
          activity.popoverPresentationController?.sourceView = presenter.view
          activity.popoverPresentationController?.sourceRect = CGRect(
            x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
          presenter.present(activity, animated: true)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private func checkedFile(_ path: String) -> URL? {
    guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
    let directory = support.appendingPathComponent("circulars").resolvingSymlinksInPath().path
    let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    return file.deletingLastPathComponent().path == directory && file.pathExtension == "pdf" ? file : nil
  }
}

private final class CircularNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?
  private var opened: String?

  func bind(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "app.campusdesk/reminders", binaryMessenger: messenger)
    channel = bridge
    bridge.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "takeOpened":
        let identifier = self.opened
        self.opened = nil
        result(identifier)
      case "cancel":
        guard let id = call.arguments as? String else {
          result(FlutterError(code: "reminder", message: "Missing reminder ID.", details: nil))
          return
        }
        self.center.removePendingNotificationRequests(withIdentifiers: [id])
        self.center.removeDeliveredNotifications(withIdentifiers: [id])
        result(nil)
      case "schedule":
        self.schedule(call.arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func schedule(_ value: Any?, result: @escaping FlutterResult) {
    guard let arguments = value as? [String: Any],
          let id = arguments["id"] as? String,
          let title = arguments["title"] as? String,
          let due = arguments["deadline"] as? NSNumber,
          let at = arguments["at"] as? NSNumber else {
      result(FlutterError(code: "reminder", message: "Missing reminder details.", details: nil))
      return
    }
    center.requestAuthorization(options: [.alert, .sound]) { [weak self] allowed, _ in
      let date = Date(timeIntervalSince1970: at.doubleValue / 1000)
      let interval = date.timeIntervalSinceNow
      guard let self, allowed, interval > 0 else {
        DispatchQueue.main.async { result(false) }
        return
      }
      let deadline = Date(timeIntervalSince1970: due.doubleValue / 1000)
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = "Deadline: \(DateFormatter.localizedString(from: deadline, dateStyle: .medium, timeStyle: .short))"
      content.sound = .default
      content.userInfo = ["circularReminder": id]
      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
      self.center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { error in
        DispatchQueue.main.async { result(error == nil) }
      }
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    guard let id = response.notification.request.content.userInfo["circularReminder"] as? String else {
      completionHandler()
      return
    }
    DispatchQueue.main.async { [weak self] in
      self?.opened = id
      self?.channel?.invokeMethod("opened", arguments: nil)
      completionHandler()
    }
  }
}
