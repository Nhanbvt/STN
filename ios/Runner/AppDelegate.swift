import Flutter
import UIKit
import Vision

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
    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      // Phím tắt kiểu cũ: chữ đã trích xuất sẵn trong link.
      enqueue(["text": text])
      notify()
      return true
    }
    // Phím tắt mới: Chụp ảnh màn hình → Sao chép vào bảng nhớ tạm → mở stn://spx.
    // STN tự đọc ảnh bằng Vision, giữ toạ độ để phần Dart xếp theo cột như Android.
    guard let img = UIPasteboard.general.image, let cg = img.cgImage else {
      notify()
      return true
    }
    let req = VNRecognizeTextRequest { [weak self] r, _ in
      let obs = (r.results as? [VNRecognizedTextObservation]) ?? []
      var arr: [[String: Any]] = []
      for o in obs {
        guard let c = o.topCandidates(1).first else { continue }
        let b = o.boundingBox
        arr.append(["t": c.string, "x": b.minX, "y": 1 - b.maxY, "w": b.width, "h": b.height])
      }
      let json = (try? JSONSerialization.data(withJSONObject: arr)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
      DispatchQueue.main.async {
        guard let self = self else { return }
        if !arr.isEmpty { self.enqueue(["text": "", "boxes": json]) }
        self.notify()
      }
    }
    req.recognitionLevel = .accurate
    req.usesLanguageCorrection = false
    var langs = ["en-US"]
    if #available(iOS 15.0, *) {
      if let sup = try? req.supportedRecognitionLanguages(), sup.contains("vi-VN") || sup.contains("vi-VT") {
        langs = [sup.contains("vi-VN") ? "vi-VN" : "vi-VT", "en-US"]
      }
    }
    req.recognitionLanguages = langs
    DispatchQueue.global(qos: .userInitiated).async {
      try? VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:]).perform([req])
    }
    return true
  }

  private func notify() {
    if let s = sink {
      s(["type": "pending"])
    } else {
      launchAction = "pending"
    }
  }

  private func enqueue(_ extra: [String: String]) {
    let d = UserDefaults.standard
    var q = d.array(forKey: queueKey) as? [[String: String]] ?? []
    var item = ["text": "", "lastCode": "", "package": "ios.shortcut", "label": "Phím tắt iOS"]
    for (k, v) in extra { item[k] = v }
    q.append(item)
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
