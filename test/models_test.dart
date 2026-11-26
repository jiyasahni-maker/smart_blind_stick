import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_stick/models.dart';

void main() {
  group('firmware-aligned obstacle zones', () {
    test('front sensor uses 20/40/70/100 cm thresholds', () {
      expect(obstacleLevel(20), 4);
      expect(obstacleLevel(40), 3);
      expect(obstacleLevel(70), 2);
      expect(obstacleLevel(100), 1);
      expect(obstacleLevel(101), 0);
      expect(obstacleLevel(-1), 0);
    });

    test('side sensors use shorter zones and cap severity at danger', () {
      expect(obstacleLevel(12, side: true), 3);
      expect(obstacleLevel(25, side: true), 2);
      expect(obstacleLevel(40, side: true), 1);
      expect(obstacleLevel(41, side: true), 0);
    });
  });

  test('parses the current ESP32 BLE JSON packet', () {
    final packet = utf8.encode(
      '{"front_cm":38,"left_cm":31,"right_cm":88,'
      '"rain_status":"WATER CONTACT","mpu_ok":true,'
      '"pitch":21.5,"roll":2.0,"terrain":"SLOPE / RAMP",'
      '"sos":false,"alert_level":3}',
    );
    final data = StickData.parse(packet);

    expect(data, isNotNull);
    expect(data!.front, 38);
    expect(data.left, 31);
    expect(data.right, 88);
    expect(data.rain, isTrue);
    expect(data.mpuOk, isTrue);
    expect(data.terrain, 3);
    expect(data.alert, 3);
    // The current firmware does not transmit battery or fall detection.
    expect(data.battery, -1);
    expect(data.fall, isFalse);
  });
}
