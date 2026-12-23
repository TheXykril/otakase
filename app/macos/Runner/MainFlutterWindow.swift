import Cocoa
import FlutterMacOS
import UserNotifications

/// Pop-ups in macOS's notification center (app/lib/desktop/popups.dart).
class Popups: NSObject, UNUserNotificationCenterDelegate {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "otakase/popups", binaryMessenger: messenger)
    super.init()
    // Outside an app bundle there is no notification center to ask for.
    guard Bundle.main.bundleIdentifier != nil else { return }
    UNUserNotificationCenter.current().delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "show", let values = call.arguments as? [String: String] else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.show(values, result)
    }
  }

  private func show(_ values: [String: String], _ result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    // macOS asks the first time only.
    center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
      guard allowed else {
        DispatchQueue.main.async { result(false) }
        return
      }
      let content = UNMutableNotificationContent()
      content.title = values["title"] ?? ""
      content.body = values["text"] ?? ""
      content.sound = .default
      content.userInfo = ["page": values["page"] ?? ""]
      let request = UNNotificationRequest(
        identifier: values["id"] ?? UUID().uuidString, content: content, trigger: nil)
      center.add(request) { error in
        DispatchQueue.main.async { result(error == nil) }
      }
    }
  }

  // Shown while Otakase is the front app too.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(macOS 11.0, *) {
      completionHandler([.banner, .list, .sound])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let page = response.notification.request.content.userInfo["page"] as? String ?? ""
    DispatchQueue.main.async { self.channel.invokeMethod("open", arguments: page) }
    completionHandler()
  }
}

/// otakase:// links, kept until the app asks (app/lib/data/app_links.dart).
class Links {
  static let shared = Links()
  private var channel: FlutterMethodChannel?
  private var waiting: String?

  func attach(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "otakase/links", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      guard call.method == "takeLink" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self?.waiting)
      self?.waiting = nil
    }
  }

  func open(_ link: String) {
    waiting = link
    channel?.invokeMethod("link", arguments: nil)
  }
}

class MainFlutterWindow: NSWindow {
  private var popups: Popups?

  override func awakeFromNib() {
    // A second shortcut invocation can exit before Dart ever shows a window.
    if ProcessInfo.processInfo.arguments.contains("--launcher") {
      alphaValue = 0
    }
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    popups = Popups(messenger: flutterViewController.engine.binaryMessenger)
    Links.shared.attach(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
