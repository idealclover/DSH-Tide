import Flutter
import UIKit
import QuickLook
import Network
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, UIDocumentPickerDelegate, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
  private var picking = false
  private let monitor = NWPathMonitor()
  private var previousPath: NWPath?
  private var channel: FlutterMethodChannel?
  private var pending: FlutterResult?
  private var preview: URL?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let root = window?.rootViewController as? FlutterViewController {
      let files = FlutterMethodChannel(name: "cn.idealclover.tide/files", binaryMessenger: root.binaryMessenger)
      files.setMethodCallHandler { [weak self, weak root] call, result in
        guard let self = self, let root = root else {
          result(FlutterError(code: "unavailable", message: nil, details: nil))
          return
        }
        self.handle(call, result, root)
      }
      channel = files
      let network = FlutterMethodChannel(name: "cn.idealclover.tide/network", binaryMessenger: root.binaryMessenger)
      monitor.pathUpdateHandler = { [weak self] path in
        guard let self = self else { return }
        if let previous = self.previousPath, previous != path {
          network.invokeMethod("changed", arguments: nil)
        }
        self.previousPath = path
      }
      monitor.start(queue: .main)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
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
