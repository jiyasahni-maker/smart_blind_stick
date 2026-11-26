import 'dart:async';
import 'dart:io' show Platform;
import 'package:another_telephony/telephony.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'models.dart';
import 'speech.dart';
import 'storage.dart';

enum EmergencyKind { sos, fall }

enum EmergencyPhase { idle, countdown, active }

/// SOS / fall flow:  trigger -> countdown (cancellable by voice or touch)
/// -> SMS with GPS link to all contacts -> location updates every 2 min
/// until the user says "I am safe".
class EmergencyManager extends ChangeNotifier {
  EmergencyManager({
    required this.speech,
    required this.store,
    required this.log,
    required this.listenOnce,
  });

  final Speech speech;
  final Store store;
  final IncidentLogger log;
  final Future<String?> Function() listenOnce;

  EmergencyPhase phase = EmergencyPhase.idle;
  EmergencyKind kind = EmergencyKind.sos;
  int secondsLeft = 0;
  String status = '';
  Timer? _countdown, _updates;

  static const _cancelWords = [
    'cancel', 'stop', 'okay', 'ok', 'fine', 'safe', 'no', 'false alarm', 'theek', 'thik', 'ठीक',
  ];

  IncidentType get _type => kind == EmergencyKind.sos ? IncidentType.sos : IncidentType.fall;

  Future<void> trigger(EmergencyKind k) async {
    if (phase != EmergencyPhase.idle) return;
    kind = k;
    phase = EmergencyPhase.countdown;
    secondsLeft = k == EmergencyKind.sos ? 5 : 15;
    status = k == EmergencyKind.sos ? 'SOS activated' : 'Possible fall detected';
    log(_type, k == EmergencyKind.sos ? 'SOS triggered' : 'Possible fall detected by stick');
    notifyListeners();
    HapticFeedback.heavyImpact();

    _countdown = Timer.periodic(const Duration(seconds: 1), (t) {
      secondsLeft--;
      HapticFeedback.vibrate();
      notifyListeners();
      if (secondsLeft <= 0) {
        t.cancel();
        _send();
      } else if (secondsLeft <= 3) {
        speech.say('$secondsLeft', prio: Prio.low, force: true);
      }
    });

    final prompt = k == EmergencyKind.sos
        ? 'S O S activated. Sending an alert in 5 seconds. Say cancel, or double tap the screen to cancel.'
        : 'Possible fall detected. Are you okay? Say I am okay, or double tap the screen. '
            'An alert will be sent in 15 seconds.';
    await speech.say(prompt, prio: Prio.urgent, force: true);

    while (phase == EmergencyPhase.countdown) {
      final heard = await listenOnce();
      if (phase != EmergencyPhase.countdown) break;
      if (heard != null && _cancelWords.any(heard.contains)) {
        cancel();
        break;
      }
      await Future.delayed(const Duration(seconds: 1));
    }
  }

  void cancel() {
    if (phase != EmergencyPhase.countdown) return;
    _countdown?.cancel();
    phase = EmergencyPhase.idle;
    status = '';
    log(_type, 'Cancelled by user');
    notifyListeners();
    speech.say('Alert cancelled. I am glad you are safe.', prio: Prio.urgent, force: true);
  }

  Future<void> _send() async {
    status = 'Getting location and sending alert';
    notifyListeners();
    speech.say('Sending emergency alert now.', prio: Prio.urgent, force: true);

    final contacts = store.contacts;
    if (contacts.isEmpty) {
      phase = EmergencyPhase.idle;
      status = '';
      log(_type, 'Alert NOT sent: no emergency contacts saved');
      notifyListeners();
      speech.say('No emergency contacts are saved. Please add one in settings.',
          prio: Prio.urgent, force: true);
      return;
    }

    final pos = await _position();
    final sent = await _sms(contacts, _message(pos));
    phase = EmergencyPhase.active;
    status = Platform.isIOS
        ? 'SMS composer opened. Tap Send to send the alert.'
        : (sent > 0 ? 'Alert sent to $sent contact(s)' : 'Could not send the alert');
    log(_type, 'Alert sent to $sent of ${contacts.length} contacts',
        lat: pos?.latitude, lng: pos?.longitude);
    notifyListeners();

    speech.say(
      Platform.isIOS
          ? 'The message composer is open. Please tap Send to send the emergency alert.'
          : (sent > 0
              ? 'Emergency alert sent to $sent contacts with your location. '
                  'Say I am safe, or double tap the screen, when you are safe.'
              : 'I could not send the message. Please call someone for help.'),
      prio: Prio.urgent,
      force: true,
    );

    _updates?.cancel();
    // iOS cannot send SMS silently; avoid opening a composer every two minutes.
    if (!Platform.isIOS && sent > 0) {
      _updates = Timer.periodic(const Duration(minutes: 2), (_) async {
        final p = await _position();
        await _sms(store.contacts, _message(p, update: true));
      });
    }
  }

  Future<void> markSafe() async {
    if (phase != EmergencyPhase.active) return;
    _updates?.cancel();
    final name = store.userName.isEmpty ? 'The user' : store.userName;
    await _sms(store.contacts, '$name says: I am safe now. Please ignore the earlier alert.');
    phase = EmergencyPhase.idle;
    status = '';
    notifyListeners();
    speech.say(Platform.isIOS
        ? 'The message composer is open. Please tap Send to tell your contacts you are safe.'
        : 'Okay. Your contacts have been told you are safe.',
        prio: Prio.urgent, force: true);
  }

  /// Sends the current location to all contacts (used by the voice command).
  Future<int> shareLocation() async {
    final p = await _position();
    return _sms(store.contacts, _message(p, update: true));
  }

  Future<void> callFirstContact() async {
    if (store.contacts.isEmpty) return;
    await launchUrl(Uri.parse('tel:${store.contacts.first.phone}'));
  }

  String _message(Position? p, {bool update = false}) {
    final name = store.userName.isEmpty ? 'The user' : store.userName;
    final loc = p == null
        ? 'Location unavailable.'
        : 'Location: https://maps.google.com/?q=${p.latitude},${p.longitude}';
    if (update) return "$name's current location. $loc";
    final what = kind == EmergencyKind.sos ? 'pressed the SOS button' : 'may have had a fall';
    return 'EMERGENCY: $name $what and may need help. $loc (sent by Smart Stick app)';
  }

  Future<Position?> _position() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (_) {
      try {
        return await Geolocator.getLastKnownPosition();
      } catch (_) {
        return null;
      }
    }
  }

  Future<int> _sms(List<Contact> contacts, String msg) async {
    var ok = 0;
    for (final c in contacts) {
      try {
        if (Platform.isAndroid) {
          // Sends silently in the background (needs SEND_SMS permission).
          await Telephony.instance.sendSms(to: c.phone, message: msg, isMultipart: true);
        } else {
          // iOS cannot send SMS silently: opens the composer, user must press send.
          await launchUrl(Uri.parse('sms:${c.phone}?body=${Uri.encodeComponent(msg)}'));
        }
        ok++;
      } catch (_) {}
    }
    return ok;
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _updates?.cancel();
    super.dispose();
  }
}
