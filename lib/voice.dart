import 'dart:async';
import 'package:speech_to_text/speech_to_text.dart';

/// Wraps speech-to-text: listens once and returns the lower-cased transcript.
class VoiceAssistant {
  final SpeechToText _stt = SpeechToText();
  bool _ok = false;
  bool get available => _ok;

  Future<void> init() async {
    try {
      _ok = await _stt.initialize();
    } catch (_) {
      _ok = false;
    }
  }

  Future<String?> listenOnce(
      {Duration timeout = const Duration(seconds: 7)}) async {
    if (!_ok || _stt.isListening) return null;
    final done = Completer<String?>();
    var heard = '';
    try {
      await _stt.listen(
        onResult: (r) {
          heard = r.recognizedWords.toLowerCase();
          if (r.finalResult && !done.isCompleted) done.complete(heard);
        },
        listenOptions: SpeechListenOptions(
          listenFor: timeout,
          pauseFor: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      return null;
    }
    final text = await done.future.timeout(
      timeout + const Duration(seconds: 2),
      onTimeout: () => heard.isEmpty ? null : heard,
    );
    if (_stt.isListening) await _stt.stop();
    return (text == null || text.trim().isEmpty) ? null : text;
  }
}
