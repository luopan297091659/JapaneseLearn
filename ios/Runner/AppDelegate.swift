import Flutter
import UIKit
import WidgetKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UNUserNotificationCenterDelegate {
  private var widgetChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(widgetURLReceived(_:)),
      name: Notification.Name("KotabiDeepLinkReceived"),
      object: nil
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "kotabi/word_widget",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    widgetChannel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "updateWordWidget":
        guard let payload = call.arguments as? [String: Any] else {
          result(FlutterError(code: "bad_args", message: "Missing widget payload", details: nil))
          return
        }
        let defaults = UserDefaults(suiteName: "group.com.kotabi.app")
        payload.forEach { key, value in
          if value is NSNull {
            defaults?.removeObject(forKey: key)
          } else {
            defaults?.set(value, forKey: key)
          }
        }
        defaults?.synchronize()
        if #available(iOS 14.0, *) {
          WidgetCenter.shared.reloadTimelines(ofKind: "KotabiWordWidget")
        }
        result(nil)
      case "consumePendingDeepLink":
        let link = UserDefaults.standard.string(forKey: "kotabi_pending_deep_link")
        UserDefaults.standard.removeObject(forKey: "kotabi_pending_deep_link")
        result(link)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  @objc private func widgetURLReceived(_ notification: Notification) {
    widgetChannel?.invokeMethod("widgetDeepLinkAvailable", arguments: nil)
  }
}
