import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';

class DeviceInfo extends Equatable {
  const DeviceInfo({required this.model, this.batteryPercent});

  final String model;

  /// Null when the platform can't tell, like an iOS simulator.
  final int? batteryPercent;

  @override
  String toString() =>
      batteryPercent == null ? model : '$model · battery $batteryPercent%';

  @override
  List<Object?> get props => [model, batteryPercent];
}

/// Asks the native side (MainActivity.kt / AppDelegate.swift) for device info.
class DeviceInfoChannel {
  const DeviceInfoChannel([this._channel = const MethodChannel(name)]);

  static const name = 'lumio/device_info';
  final MethodChannel _channel;

  /// Returns null instead of throwing, it's only shown in the debug panel.
  Future<DeviceInfo?> read() async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>(
        'getDeviceInfo',
      );
      if (map == null) return null;
      return DeviceInfo(
        model: map['model'] as String? ?? 'Unknown device',
        batteryPercent: map['battery'] as int?,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
