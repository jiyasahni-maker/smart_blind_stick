import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'models.dart';

enum LinkState { bluetoothOff, disconnected, scanning, connecting, connected }

/// Connects to the ESP32 stick over BLE (Nordic-UART style service) and
/// auto-reconnects forever.
class BleService {
  static const serviceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const rxUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e'; // phone -> stick
  static const txUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e'; // stick -> phone

  final state = ValueNotifier<LinkState>(LinkState.disconnected);
  final _data = StreamController<StickData>.broadcast();
  Stream<StickData> get data => _data.stream;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _rx;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<List<int>>? _notifySub;
  bool _running = false;
  bool _askedTurnOn = false;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    unawaited(_loop());
  }

  Future<void> _loop() async {
    while (_running) {
      if (state.value != LinkState.connected) {
        await _connectOnce();
      }
      await Future.delayed(const Duration(seconds: 3));
    }
  }

  Future<void> _connectOnce() async {
    try {
      final adapter = await FlutterBluePlus.adapterState
          .where((s) => s != BluetoothAdapterState.unknown)
          .first
          .timeout(const Duration(seconds: 3), onTimeout: () => BluetoothAdapterState.unknown);
      if (adapter != BluetoothAdapterState.on) {
        state.value = LinkState.bluetoothOff;
        if (Platform.isAndroid && !_askedTurnOn) {
          _askedTurnOn = true;
          try {
            await FlutterBluePlus.turnOn();
          } catch (_) {}
        }
        return;
      }

      state.value = LinkState.scanning;
      final found = Completer<BluetoothDevice?>();
      final sub = FlutterBluePlus.onScanResults.listen((results) {
        if (results.isNotEmpty && !found.isCompleted) found.complete(results.last.device);
      });
      await FlutterBluePlus.startScan(
        withServices: [Guid(serviceUuid)],
        timeout: const Duration(seconds: 8),
      );
      final dev = await found.future.timeout(const Duration(seconds: 9), onTimeout: () => null);
      await sub.cancel();
      await FlutterBluePlus.stopScan();
      if (dev == null) {
        state.value = LinkState.disconnected;
        return;
      }

      state.value = LinkState.connecting;
      await dev.connect(timeout: const Duration(seconds: 10));
      final services = await dev.discoverServices();
      final svc = services.firstWhere((s) => s.uuid == Guid(serviceUuid));
      BluetoothCharacteristic? tx;
      for (final c in svc.characteristics) {
        if (c.uuid == Guid(txUuid)) tx = c;
        if (c.uuid == Guid(rxUuid)) _rx = c;
      }
      if (tx == null) throw Exception('TX characteristic missing');
      await tx.setNotifyValue(true);

      _device = dev;
      await _notifySub?.cancel();
      _notifySub = tx.onValueReceived.listen((v) {
        final d = StickData.parse(v);
        if (d != null) _data.add(d);
      });
      await _connSub?.cancel();
      _connSub = dev.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected && state.value == LinkState.connected) {
          _rx = null;
          state.value = LinkState.disconnected;
        }
      });
      state.value = LinkState.connected;
    } catch (_) {
      state.value = LinkState.disconnected;
      try {
        await _device?.disconnect();
      } catch (_) {}
    }
  }

  Future<void> setBuzzer(bool on) async {
    try {
      await _rx?.write(utf8.encode(on ? 'B1' : 'B0'));
    } catch (_) {}
  }

  /// Drops the current link; the loop then scans and connects again.
  Future<void> reconnect() async {
    try {
      await _device?.disconnect();
    } catch (_) {}
  }

  Future<void> stop() async {
    _running = false;
    await reconnect();
  }
}
