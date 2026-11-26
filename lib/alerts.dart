import 'models.dart';
import 'speech.dart';

class _Obs {
  _Obs(this.dir, this.cm, {this.side = false}) : level = obstacleLevel(cm, side: side);
  final String dir;
  final int cm;
  final bool side;
  final int level;
}

/// Turns live stick data into spoken alerts, with throttling so the user is
/// not flooded. Fall and SOS are handled by EmergencyManager.
class AlertEngine {
  AlertEngine({required this.speech, required this.log});
  final Speech speech;
  final IncidentLogger log;

  final Map<String, DateTime> _last = {};
  String _obsSig = '';
  int _prevTerrain = 0;
  bool _prevRain = false;
  final Set<int> _batteryAnnounced = {};

  bool _due(String key, int ms) {
    final now = DateTime.now();
    final t = _last[key];
    if (t == null || now.difference(t).inMilliseconds >= ms) {
      _last[key] = now;
      return true;
    }
    return false;
  }

  void onData(StickData d) {
    _obstacles(d);
    _terrain(d);
    _rain(d);
    _battery(d);
  }

  String _near(_Obs o) {
    if (o.level == 4) return 'very close';
    if (o.cm >= 100) return 'about ${(o.cm / 100).toStringAsFixed(1)} metres';
    return '${o.cm} centimetres';
  }

  void _obstacles(StickData d) {
    final items = [
      _Obs('on your left', d.left, side: true),
      _Obs('ahead', d.front),
      _Obs('on your right', d.right, side: true),
    ].where((o) => o.level >= 2).toList();

    if (items.isEmpty) {
      _obsSig = '';
      return;
    }
    items.sort((a, b) => b.level.compareTo(a.level));
    final top = items.first;
    final sig = items.map((o) => '${o.dir}${o.level}').join('|');

    // New situation -> speak almost immediately; same situation -> repeat slowly.
    final gap = sig != _obsSig ? 800 : (top.level == 4 ? 1500 : (top.level == 3 ? 2500 : 5000));
    if (!_due('obs', gap)) return;
    _obsSig = sig;

    final first = '${top.level == 4 ? 'Stop! ' : ''}Obstacle ${top.dir}, ${_near(top)}.';
    final rest = items.skip(1).map((o) => '${o.dir}, ${_near(o)}').join('. ');
    speech.say(rest.isEmpty ? first : '$first Also $rest.',
        prio: top.level >= 3 ? Prio.urgent : Prio.low);

    if (top.level >= 3 && _due('obsLog', 15000)) {
      log(IncidentType.obstacle, 'Obstacle ${top.dir}, ${top.cm} cm');
    }
  }

  void _terrain(StickData d) {
    if (d.terrain >= 2 && d.terrain != _prevTerrain && _due('terrain${d.terrain}', 8000)) {
      final msg = switch (d.terrain) {
        2 => 'Possible stairs.',
        3 => 'Slope or ramp.',
        _ => 'Steep slope. Take care.',
      };
      speech.say(msg, prio: Prio.normal);
    }
    _prevTerrain = d.terrain;
  }

  void _rain(StickData d) {
    if (d.rain && !_prevRain) {
      if (_due('rain', 30000)) {
        speech.say('Water contact detected on the sensor.', prio: Prio.normal);
        log(IncidentType.rain, 'Water contact detected');
        _last['rainRemind'] = DateTime.now();
      }
    } else if (d.rain && _due('rainRemind', 120000)) {
      speech.say('Water is still detected on the sensor.', prio: Prio.low);
    }
    _prevRain = d.rain;
  }

  void _battery(StickData d) {
    final b = d.battery;
    if (b < 0) return;
    if (b > 25) {
      _batteryAnnounced.clear();
      return;
    }
    final crossed = [20, 10, 5].where((t) => b <= t && !_batteryAnnounced.contains(t)).toList();
    if (crossed.isNotEmpty) {
      _batteryAnnounced.addAll(crossed);
      speech.say('Stick battery low, $b percent. Please charge soon.', prio: Prio.normal);
    }
  }
}
