import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LumioDeviceInfo") {
      DeviceInfoChannel.register(with: registrar.messenger())
    }
  }
}

// Kept in this file so no Xcode project changes are needed.
enum DeviceInfoChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    // same channel name as lib/data/device/device_info_channel.dart
    let channel = FlutterMethodChannel(name: "lumio/device_info", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getDeviceInfo":
        result(deviceInfo())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func deviceInfo() -> [String: Any] {
    let device = UIDevice.current
    device.isBatteryMonitoringEnabled = true
    let level = device.batteryLevel  // -1 on the simulator
    return [
      "model": "\(device.model) (iOS \(device.systemVersion))",
      "battery": level < 0 ? NSNull() : Int((level * 100).rounded()),
    ]
  }
}
