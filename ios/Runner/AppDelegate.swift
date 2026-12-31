import Flutter
import UIKit
import WidgetKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var widgetChannel: FlutterMethodChannel?
  private let studySpeechRenderer = StudySpeechRenderer()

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
    let speechChannel = FlutterMethodChannel(
      name: "kotabi/study_speech",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    speechChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "unavailable", message: "Speech renderer unavailable", details: nil))
        return
      }
      self.studySpeechRenderer.handle(call, result: result)
    }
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
