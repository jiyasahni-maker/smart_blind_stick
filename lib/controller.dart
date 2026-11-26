import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'alerts.dart';
import 'ble_service.dart';
import 'emergency.dart';
import 'models.dart';
import 'speech.dart';
import 'storage.dart';
import 'voice.dart';

/// Single app-wide controller (kept simple: no extra state-management package).
final app = AppController();

class AppController extends ChangeNotifier {
  final speech = Speech();
  final ble = BleService();
  final store = Store();
  final voice = VoiceAssistant();
  late final AlertEngine alerts;
  late final EmergencyManager emergency;

  StickData latest = StickData.none;
  List<Incident> incidents = [];
  bool listening = false;
  String lastHeard = '';
  String lastReply = '';

  bool _started = false;
  bool _prevSos = false, _prevFall = false;
  LinkState _prevLink = LinkState.disconnected;

  bool get connected => ble.state.value == LinkState.connected;

  // ---------------------------------------------------------------- startup
  Future<void> init() async {
    if (_started) return;
    _started = true;
    await store.load();
    incidents = store.incidents;
    speech.enabled = store.voiceAlerts;
    speech.rate = store.speechRate;
    await speech.init();
    try {
      await _requestPermissions();
    } catch (_) {}
    await voice.init();

    alerts = AlertEngine(speech: speech, log: logIncident);
    emergency = EmergencyManager(
      speech: speech,
      store: store,
      log: logIncident,
      listenOnce: voice.listenOnce,
    );
    emergency.addListener(notifyListeners);

    ble.data.listen(_onData);
    ble.state.addListener(_onLink);
    try {
      WakelockPlus.enable(); // keep screen on while the app is open
    } catch (_) {}
    await ble.start();
    notifyListeners();
    speech.say('Smart stick assistant ready. Searching for your stick.', force: true);
  }

  Future<void> _requestPermissions() async {
    final list = <Permission>[Permission.locationWhenInUse, Permission.microphone];
    if (Platform.isAndroid) {
      list.addAll([
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.sms,
        Permission.notification,
      ]);
    } else {
      list.addAll([Permission.bluetooth, Permission.speech]);
    }
    await list.request();
  }

  // ------------------------------------------------------------ stick events
  void _onLink() {
    final now = ble.state.value;
    if (now == LinkState.connected && _prevLink != LinkState.connected) {
      HapticFeedback.mediumImpact();
      ble.setBuzzer(store.buzzer);
      speech.say('Stick connected.', prio: Prio.urgent);
    } else if (now != LinkState.connected && _prevLink == LinkState.connected) {
      latest = StickData.none;
      _prevSos = false;
      _prevFall = false;
      HapticFeedback.vibrate();
      speech.say('Stick disconnected. Reconnecting.', prio: Prio.urgent);
    }
    if (now == LinkState.bluetoothOff && _prevLink != LinkState.bluetoothOff) {
      speech.say('Bluetooth is off. Please turn on Bluetooth.', prio: Prio.urgent);
    }
    _prevLink = now;
    notifyListeners();
  }

  void _onData(StickData d) {
    latest = d;
    alerts.onData(d);
    if (d.sos && !_prevSos) emergency.trigger(EmergencyKind.sos);
    if (d.fall && !_prevFall) emergency.trigger(EmergencyKind.fall);
    _prevSos = d.sos;
    _prevFall = d.fall;
    notifyListeners();
  }

  // --------------------------------------------------------------- incidents
  void logIncident(IncidentType type, String detail, {double? lat, double? lng}) {
    incidents.insert(0, Incident(type: type, time: DateTime.now(), detail: detail, lat: lat, lng: lng));
    if (incidents.length > 500) incidents.removeLast();
    store.incidents = incidents;
    store.saveIncidents();
    notifyListeners();
  }

  void clearIncidents() {
    incidents = [];
    store.incidents = incidents;
    store.saveIncidents();
    notifyListeners();
  }

  // ---------------------------------------------------------------- settings
  void setUserName(String v) {
    store.userName = v.trim();
    store.saveSettings();
  }

  void addContact(Contact c) {
    store.contacts.add(c);
    store.saveContacts();
    notifyListeners();
  }

  void removeContact(int i) {
    store.contacts.removeAt(i);
    store.saveContacts();
    notifyListeners();
  }

  void setVoiceAlerts(bool v) {
    store.voiceAlerts = v;
    speech.enabled = v;
    store.saveSettings();
    notifyListeners();
  }

  void setStickBuzzer(bool v) {
    store.buzzer = v;
    ble.setBuzzer(v);
    store.saveSettings();
    notifyListeners();
  }

  Future<void> setSpeechRate(double v) async {
    store.speechRate = v;
    await speech.setRate(v);
    store.saveSettings();
    notifyListeners();
  }

  // ------------------------------------------------- spoken status sentences
  String _dist(int cm) {
    if (cm < 0) return 'clear';
    if (cm >= 100) return '${(cm / 100).toStringAsFixed(1)} metres';
    return '$cm centimetres';
  }

  String batteryText() =>
      latest.battery < 0 ? 'Battery level is not available.' : 'Stick battery is ${latest.battery} percent.';
  String rainText() => latest.rain ? 'Water contact detected on the sensor.' : 'The water-contact sensor is dry.';
  String obstacleText() =>
      'Ahead ${_dist(latest.front)}. Left ${_dist(latest.left)}. Right ${_dist(latest.right)}.';

  String statusText() {
    if (!connected) return 'The stick is not connected. I am searching for it.';
    final terrain = latest.terrain >= 2 ? ' ${latest.terrainLabel}.' : '';
    final alert = latest.alert > 0 ? ' Current hardware alert level ${latest.alert}.' : ' No active hardware alert.';
    return 'Stick connected. ${batteryText()} ${rainText()} ${obstacleText()}$terrain$alert';
  }

  Future<void> reply(String s) {
    lastReply = s;
    notifyListeners();
    return speech.say(s, prio: Prio.urgent, force: true);
  }

  // ---------------------------------------------------------- voice assistant
  Future<void> talk() async {
    if (listening) return;
    if (emergency.phase == EmergencyPhase.countdown) return; // emergency flow is listening
    await speech.stop();
    HapticFeedback.mediumImpact();
    if (!voice.available) {
      await reply('Voice input is not available. Please allow microphone access.');
      return;
    }
    await speech.say('Listening.', prio: Prio.urgent, force: true);
    listening = true;
    notifyListeners();
    final text = await voice.listenOnce();
    listening = false;
    notifyListeners();
    if (text == null) {
      await reply('I did not hear anything. Tap the button and try again.');
      return;
    }
    lastHeard = text;
    await handleCommand(text);
  }

  Future<void> handleCommand(String raw) async {
    final t = raw.toLowerCase();
    bool has(List<String> w) => w.any(t.contains);

    if (emergency.phase == EmergencyPhase.countdown && has(['cancel', 'stop', 'okay', 'fine', 'safe'])) {
      emergency.cancel();
      return;
    }
    if (emergency.phase == EmergencyPhase.active && has(['safe', 'okay', 'fine'])) {
      await emergency.markSafe();
      return;
    }
    if (has(['buzzer', 'beep'])) {
      final off = has(['off', 'stop', 'disable', 'silence']);
      setStickBuzzer(!off);
      return reply(off ? 'Stick buzzer off.' : 'Stick buzzer on.');
    }
    if (has(['unmute', 'voice on', 'speak again'])) {
      setVoiceAlerts(true);
      return reply('Voice alerts on.');
    }
    if (has(['mute', 'quiet', 'silent', 'voice off'])) {
      setVoiceAlerts(false);
      return reply('Voice alerts off. I will still answer you and speak during emergencies.');
    }
    if (has(['battery', 'charge'])) return reply(batteryText());
    if (has(['rain', 'wet', 'water'])) return reply(rainText());
    if (has(['share location', 'send location', 'send my location'])) {
      await reply('Sending your location to your contacts.');
      final n = await emergency.shareLocation();
      return reply(Platform.isIOS
          ? 'The message composer is open. Please tap Send to share your location.'
          : (n > 0 ? 'Location sent to $n contacts.' : 'I could not send your location. Check your contacts and SMS permission.'));
    }
    if (has(['where', 'location', 'address'])) return whereAmI();
    if (has(['help me', 'sos', 'emergency', 'send help'])) {
      emergency.trigger(EmergencyKind.sos);
      return;
    }
    if (has(['history', 'incident', 'recent', 'what happened'])) return readHistory();
    if (has(['faster', 'speed up'])) {
      await setSpeechRate((store.speechRate + 0.1).clamp(0.3, 0.8));
      return reply('Speaking faster.');
    }
    if (has(['slower', 'slow down'])) {
      await setSpeechRate((store.speechRate - 0.1).clamp(0.3, 0.8));
      return reply('Speaking slower.');
    }
    if (has(['call'])) {
      if (store.contacts.isEmpty) return reply('You have no emergency contacts saved.');
      await reply('Opening the dialer for ${store.contacts.first.name}.');
      return emergency.callFirstContact();
    }
    if (has(['connect', 'search', 'find my stick'])) {
      await reply('Searching for your stick.');
      return ble.reconnect();
    }
    if (has(['obstacle', 'distance', 'around', 'front', 'ahead', 'clear'])) return reply(obstacleText());
    if (has(['status', 'report', 'everything', 'how is', 'check'])) return reply(statusText());
    if (has(['help', 'command', 'what can'])) {
      return reply('You can say: status, battery, rain, obstacles, where am I, share location, '
          'history, S O S, buzzer on or off, mute, speak faster or slower, call contact, or I am safe.');
    }
    return reply('Sorry, I did not understand. Say help to hear what I can do.');
  }

  Future<void> whereAmI() async {
    await reply('Checking your location.');
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
      var place = '';
      try {
        final pm = await placemarkFromCoordinates(p.latitude, p.longitude);
        if (pm.isNotEmpty) {
          final x = pm.first;
          place = [x.street, x.subLocality, x.locality].where((s) => s != null && s.isNotEmpty).join(', ');
        }
      } catch (_) {}
      await reply(place.isEmpty
          ? 'I have your location but could not find the address.'
          : 'You are near $place.');
    } catch (_) {
      await reply('I could not get your location. Please check that location is turned on.');
    }
  }

  Future<void> readHistory() async {
    if (incidents.isEmpty) return reply('No incidents recorded yet.');
    final n = incidents.length < 3 ? incidents.length : 3;
    final text = incidents
        .take(3)
        .map((i) => '${i.type.spoken}, ${i.detail}, ${fmtTime(i.time)}')
        .join('. ');
    return reply('Your last $n incidents. $text');
  }
}
