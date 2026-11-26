# Smart Stick Companion App

Flutter companion app for the ESP32 Smart Blind Stick.

## Current firmware contract

The app is aligned with `firmware/Smart_Blind_Stick_Tuned_Firmware.ino`:

- BLE device name: `SMART_STICK`
- Nordic-UART service / RX / TX UUIDs are defined in `lib/ble_service.dart`.
- ESP32 sends one JSON notification per second with `front_cm`, `left_cm`, `right_cm`, `rain_status`, `mpu_ok`, `pitch`, `roll`, `terrain`, `sos`, and `alert_level`.
- Front obstacle zones: 20 / 40 / 70 / 100 cm.
- Side obstacle zones: 12 / 25 / 40 cm, capped below critical severity.
- Rain sensor is presented as **water contact**, because it detects water on the sensor plate.
- App's Stick Buzzer setting sends `B1` / `B0`; firmware supports these commands. SOS sound overrides the normal buzzer-off setting.

## Important hardware limitations

The current firmware does **not** transmit battery percentage or a fall-detection field. The app therefore shows battery as unavailable and does not infer a human fall from MPU stick movement. SOS button activation is supported. The MPU terrain labels (slope, steep inclination, stair-like movement) are experimental and require physical validation.

On iPhone, iOS does not allow an app to silently send SMS. The app opens the Messages composer and the user must tap Send. Automatic two-minute SMS updates are enabled only on Android where SMS permission and device support allow them.

## Run locally

```bash
flutter clean
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run -d <device-id>
```

Use a physical phone for BLE testing; iOS Simulator does not provide a real connection to the ESP32 BLE peripheral.

## Android release

```bash
flutter build apk --release
```

APK output: `build/app/outputs/flutter-apk/app-release.apk`.

## iOS

Open `ios/Runner.xcworkspace` in Xcode, configure Signing & Capabilities for the Runner target, then run on a physical iPhone. Permission purpose strings are included in `ios/Runner/Info.plist`.

## Safety note

This is a prototype companion app, not a certified mobility aid. Validate sensor coverage, alert timing, emergency workflows, and battery/power behaviour with a sighted tester before any real-world use. Never rely on this prototype as the sole means of navigation.
