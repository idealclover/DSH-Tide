import Flutter
import UIKit
import UserNotifications
import QuickLook
import Network
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterPluginRegistrant, UIDocumentPickerDelegate, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
  private let notices = TideNotifications()
  private var picking = false
  private var monitor: NWPathMonitor?
  private var previousPath: NWPath?
  private var channel: FlutterMethodChannel?
  private var pending: FlutterResult?
  private var preview: URL?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // The Main storyboard creates the Flutter controller after app launch.
    pluginRegistrant = self
    UNUserNotificationCenter.current().delegate = notices
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func register(with registry: FlutterPluginRegistry) {
    GeneratedPluginRegistrant.register(with: registry)
    guard let messenger = registry.registrar(forPlugin: "TideBridge")?.messenger() else { return }
    notices.attach(messenger)
    let files = FlutterMethodChannel(name: "cn.idealclover.tide/files", binaryMessenger: messenger)
    files.setMethodCallHandler { [weak self] call, result in
      guard let self = self,
            let root = UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene })
              .first(where: { $0.activationState == .foregroundActive })?
              .keyWindow?.rootViewController as? FlutterViewController else {
        result(FlutterError(code: "unavailable", message: nil, details: nil))
        return
      }
      self.handle(call, result, root)
    }
    channel = files

    monitor?.cancel()
    previousPath = nil
    let current = NWPathMonitor()
    monitor = current
    let network = FlutterMethodChannel(name: "cn.idealclover.tide/network", binaryMessenger: messenger)
    current.pathUpdateHandler = { [weak self, weak current] path in
      guard let self = self, let current = current, self.monitor === current else { return }
      if let previous = self.previousPath, previous != path {
        network.invokeMethod("changed", arguments: nil)
      }
      self.previousPath = path
    }
    current.start(queue: .main)
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult, _ root: UIViewController) {
    guard pending == nil, root.presentedViewController == nil else {
      result(FlutterError(code: "busy", message: nil, details: nil))
      return
    }
    if call.method == "pick" {
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
      picker.allowsMultipleSelection = true
      picker.delegate = self
      picking = true
      pending = result
      root.present(picker, animated: true)
      return
    }
    guard let args = call.arguments as? [String: Any], let path = args["path"] as? String,
          let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
          FileManager.default.fileExists(atPath: path) else {
      result(FlutterError(code: "unavailable", message: nil, details: nil))
      return
    }
    let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    guard url.deletingLastPathComponent().deletingLastPathComponent().path ==
            cache.appendingPathComponent("tide-files").resolvingSymlinksInPath().path else {
      result(FlutterError(code: "unavailable", message: nil, details: nil))
      return
    }
    switch call.method {
    case "save":
      let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
      picker.delegate = self
      pending = result
      root.present(picker, animated: true)
    case "open":
      if QLPreviewController.canPreview(url as NSURL) {
        preview = url
        let viewer = QLPreviewController()
        viewer.dataSource = self
        viewer.delegate = self
        pending = result
        root.present(viewer, animated: true)
      } else {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = root.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: root.view.bounds.midX,
          y: root.view.bounds.midY, width: 1, height: 1)
        pending = result
        sheet.completionWithItemsHandler = { [weak self] _, finished, _, _ in self?.finish(finished) }
        root.present(sheet, animated: true)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func finish(_ completed: Any) {
    picking = false
    let result = pending
    pending = nil
    preview = nil
    result?(completed)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard picking else { finish(!urls.isEmpty); return }
    DispatchQueue.global(qos: .userInitiated).async {
      let fm = FileManager.default
      var created = [URL]()
      do {
        let root = try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
          .appendingPathComponent("tide-files", isDirectory: true)
        let rows = try urls.map { url -> [String: String] in
          let folder = root.appendingPathComponent("draft-" + UUID().uuidString, isDirectory: true)
          try fm.createDirectory(at: folder, withIntermediateDirectories: true)
          created.append(folder)
          let dest = folder.appendingPathComponent("attachment")
          try fm.copyItem(at: url, to: dest)
          return ["path":dest.path, "name":url.lastPathComponent]
        }
        DispatchQueue.main.async { self.finish(rows) }
      } catch {
        for folder in created { try? fm.removeItem(at: folder) }
        DispatchQueue.main.async { self.finish(FlutterError(code:"read_failed",message:nil,details:nil)) }
      }
    }
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if picking { finish([String]()) } else { finish(false) }
  }
  func numberOfPreviewItems(in controller: QLPreviewController) -> Int { preview == nil ? 0 : 1 }
  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
    return preview! as NSURL
  }
  func previewControllerDidDismiss(_ controller: QLPreviewController) { finish(true) }
}

private final class TideNotifications: NSObject, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?
  private var pending: String?

  func attach(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "cn.idealclover.tide/notifications", binaryMessenger: messenger)
    channel = bridge
    bridge.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "request":
        self.center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
          DispatchQueue.main.async { result(allowed) }
        }
      case "allowed":
        self.center.getNotificationSettings { settings in
          let enabled = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
          DispatchQueue.main.async { result(enabled) }
        }
      case "take":
        result(self.pending)
        self.pending = nil
      case "show":
        guard let args = call.arguments as? [String: Any],
              let title = args["title"] as? String, let tag = args["tag"] as? String, tag.count == 64 else {
          result(nil)
          return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "打开潮信查看会话"
        if args["silent"] as? Bool != true { content.sound = .default }
        content.threadIdentifier = tag
        let request = UNNotificationRequest(identifier: tag, content: content, trigger: nil)
        self.center.add(request) { error in
          DispatchQueue.main.async {
            if error != nil {
              result(FlutterError(code: "NOTIFICATIONS", message: "通知未发出", details: nil))
            } else {
              result(nil)
            }
          }
        }
      case "cancel":
        if let tag = call.arguments as? String {
          self.center.removeDeliveredNotifications(withIdentifiers: [tag])
          self.center.removePendingNotificationRequests(withIdentifiers: [tag])
        }
        result(nil)
      case "clear":
        self.pending = nil
        self.center.removeAllPendingNotificationRequests()
        self.center.removeAllDeliveredNotifications()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completionHandler: @escaping () -> Void) {
    DispatchQueue.main.async { [weak self] in
      if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
        self?.pending = response.notification.request.identifier
        self?.channel?.invokeMethod("tap", arguments: nil)
      }
      completionHandler()
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    if #available(iOS 14.0, *) { completionHandler([.banner, .sound]) }
    else { completionHandler([.alert, .sound]) }
  }
}
