import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/data/device/device_info_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(DeviceInfoChannel.name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('reads model and battery from the native side', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getDeviceInfo');
      return {'model': 'Google Pixel 8 (Android 15)', 'battery': 85};
    });
    final info = await const DeviceInfoChannel().read();
    expect(
      info,
      const DeviceInfo(
        model: 'Google Pixel 8 (Android 15)',
        batteryPercent: 85,
      ),
    );
    expect('$info', 'Google Pixel 8 (Android 15) · battery 85%');
  });

  test('no battery on a simulator just leaves it out', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'model': 'iPhone (iOS 18.2)', 'battery': null},
    );
    expect('${await const DeviceInfoChannel().read()}', 'iPhone (iOS 18.2)');
  });

  test('a missing native side returns null instead of crashing', () async {
    expect(await const DeviceInfoChannel().read(), isNull);
  });
}
