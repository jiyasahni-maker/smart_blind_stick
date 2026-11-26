import 'package:flutter_tts/flutter_tts.dart';

/// low    = skipped if something is already being spoken
/// normal = queued
/// urgent = interrupts whatever is being spoken
enum Prio { low, normal, urgent }

class Speech {
  final FlutterTts _tts = FlutterTts();
  bool enabled = true;
  double rate = 0.5;
  bool _speaking = false;
  bool _ready = false;

  Future<void> init() async {
    try {
      await _tts.setLanguage('en-IN');
    } catch (_) {}
    await _tts.setSpeechRate(rate);
    await _tts.setVolume(1.0);
    await _tts.awaitSpeakCompletion(true);
    try {
      await _tts.setQueueMode(1); // Android: add to queue instead of flushing
    } catch (_) {}
    _tts.setStartHandler(() => _speaking = true);
    _tts.setCompletionHandler(() => _speaking = false);
    _tts.setCancelHandler(() => _speaking = false);
    _tts.setErrorHandler((_) => _speaking = false);
    _ready = true;
  }

  /// [force] speaks even when voice alerts are muted (answers to the user and emergencies).
  Future<void> say(String text, {Prio prio = Prio.normal, bool force = false}) async {
    if (!_ready || (!enabled && !force)) return;
    if (prio == Prio.low && _speaking) return;
    if (prio == Prio.urgent) await _tts.stop();
    await _tts.speak(text);
  }

  Future<void> stop() => _tts.stop();

  Future<void> setRate(double r) async {
    rate = r;
    await _tts.setSpeechRate(r);
  }
}
