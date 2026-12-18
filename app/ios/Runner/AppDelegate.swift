import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var saveReply: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let files = FlutterMethodChannel(name: "scanworkshop/files",
                                     binaryMessenger: engineBridge.applicationRegistrar.messenger())
    files.setMethodCallHandler { [weak self] call, result in
      guard call.method == "exportCopy" else { result(FlutterMethodNotImplemented); return }
      guard let self, self.saveReply == nil,
            let args = call.arguments as? [String: Any], let path = args["path"] as? String,
            FileManager.default.fileExists(atPath: path),
            var host = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
              .filter({ $0.activationState == .foregroundActive })
              .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else {
        result(FlutterError(code: "picker", message: "Cannot present file picker", details: nil))
        return
      }
      while let presented = host.presentedViewController { host = presented }
      self.saveReply = result
      let picker = UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: path)], asCopy: true)
      picker.delegate = self
      picker.isModalInPresentation = true
      host.present(picker, animated: true)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let reply = saveReply
    saveReply = nil
    reply?(urls.first?.lastPathComponent)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let reply = saveReply
    saveReply = nil
    reply?(nil)
  }
}
