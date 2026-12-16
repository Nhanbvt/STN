import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let spx = SpxIOS()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let vc = window?.rootViewController as? FlutterViewController {
      spx.register(messenger: vc.binaryMessenger)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Phím tắt iOS (chạm mặt sau 3 lần): stn://spx?text=<chữ đọc từ ảnh chụp màn hình SPX>
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if spx.handle(url: url) { return true }
    return super.application(app, open: url, options: options)
  }
}

/// Bản iOS của cầu nối SPX: không có AccessibilityService, nên chữ đến từ Phím tắt
/// (Chụp màn hình → Trích xuất văn bản → mở stn://spx?text=...). Cùng tên kênh với Android
/// để phần Dart (takeQueue, consumeLaunchAction, events) dùng chung.
final class SpxIOS: NSObject, FlutterStreamHandler {
  private let queueKey = "spx_ios_queue"
  private var sink: FlutterEventSink?
  private var launchAction: String?

  func register(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "com.trungnhan.so_thu_nhap/spx", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "takeQueue":
        result(self.takeQueue())
      case "consumeLaunchAction":
        let a = self.launchAction
        self.launchAction = nil
        result(a)
      case "isEnabled":
        result(false)
      default:
        result(nil)
      }
    }
    let ev = FlutterEventChannel(name: "com.trungnhan.so_thu_nhap/spx_events", binaryMessenger: messenger)
    ev.setStreamHandler(self)
  }

  func handle(url: URL) -> Bool {
    guard url.scheme?.lowercased() == "stn", url.host?.lowercased() == "spx" else { return false }
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    let text = items.first(where: { $0.name == "text" })?.value ?? ""
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
    enqueue(text)
    if let s = sink {
      s(["type": "pending"])
    } else {
      launchAction = "pending"
    }
    return true
  }

  private func enqueue(_ text: String) {
    let d = UserDefaults.standard
    var q = d.array(forKey: queueKey) as? [[String: String]] ?? []
    q.append(["text": text, "lastCode": "", "package": "ios.shortcut", "label": "Phím tắt iOS"])
    if q.count > 50 { q.removeFirst(q.count - 50) }
    d.set(q, forKey: queueKey)
  }

  private func takeQueue() -> [[String: String]] {
    let d = UserDefaults.standard
    let q = d.array(forKey: queueKey) as? [[String: String]] ?? []
    d.removeObject(forKey: queueKey)
    return q
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}
