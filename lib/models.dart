import 'dart:convert';

enum IncidentType { obstacle, fall, rain, sos }

extension IncidentTypeX on IncidentType {
  String get label => switch (this) {
        IncidentType.obstacle => 'Obstacle',
        IncidentType.fall => 'Fall',
        IncidentType.rain => 'Rain',
        IncidentType.sos => 'SOS',
      };

  String get spoken => this == IncidentType.sos ? 'S O S' : label;
}

typedef IncidentLogger = void Function(
  IncidentType type,
  String detail, {
  double? lat,
  double? lng,
});

/// Severity aligned with the current ESP32 firmware.
/// Front sensor: 20/40/70/100 cm. Side sensors: 12/25/40 cm,
/// with side severity capped at danger because they are not forward-facing.
int obstacleLevel(int cm, {bool side = false}) {
  if (cm < 0) return 0;
  if (!side) {
    if (cm <= 20) return 4;
    if (cm <= 40) return 3;
    if (cm <= 70) return 2;
    if (cm <= 100) return 1;
    return 0;
  }
  if (cm <= 12) return 3;
  if (cm <= 25) return 2;
  if (cm <= 40) return 1;
  return 0;
}

class StickData {
  const StickData({
    this.front = -1,
    this.left = -1,
    this.right = -1,
    this.rain = false,
    this.sos = false,
    this.fall = false,
    this.battery = -1,
    this.terrain = 0,
    this.alert = 0,
    this.rainAdc = -1,
    this.rainMv = -1,
    this.rainStatus = 'UNKNOWN',
    this.mpuOk = false,
    this.pitch = 0,
    this.roll = 0,
  });

  // Existing application fields.
  final int front, left, right;
  final bool rain, sos, fall;
  final int battery;
  final int terrain;
  final int alert;

  // Additional ESP32 telemetry.
  final int rainAdc;
  final int rainMv;
  final String rainStatus;
  final bool mpuOk;
  final double pitch;
  final double roll;

  static const none = StickData();

  String get terrainLabel => switch (terrain) {
        1 => 'Sudden stick movement',
        2 => 'Possible stairs',
        3 => 'Slope or ramp',
        4 => 'Steep slope',
        _ => 'Normal',
      };

  /// Converts a JSON value into an integer safely.
  static int _toInt(dynamic value, {int fallback = -1}) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) {
      return num.tryParse(value)?.round() ?? fallback;
    }
    return fallback;
  }

  /// Converts a JSON value into a double safely.
  static double _toDouble(dynamic value, {double fallback = 0}) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value) ?? fallback;
    }
    return fallback;
  }

  /// Converts common JSON boolean representations safely.
  static bool _toBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;

    if (value is String) {
      final normalized = value.trim().toUpperCase();
      return normalized == 'TRUE' ||
          normalized == 'YES' ||
          normalized == '1' ||
          normalized == 'ON';
    }

    return false;
  }

  /// Converts the firmware terrain value into the app's integer format.
  static int _parseTerrain(dynamic value) {
    if (value is num) return value.toInt();

    final terrain = value?.toString().trim().toUpperCase() ?? '';

    if (terrain.contains('STAIR')) return 2;
    if (terrain.contains('STEEP')) return 4;
    if (terrain.contains('SLOPE') || terrain.contains('RAMP')) return 3;
    if (terrain.contains('SUDDEN') || terrain.contains('MOVEMENT')) return 1;

    return 0;
  }

  /// Parses the firmware rain status.
  static bool _parseRain(Map<String, dynamic> json) {
    // Prefer an explicit boolean from the firmware if available.
    if (json.containsKey('rain')) {
      return _toBool(json['rain']);
    }

    final status = json['rain_status']?.toString().trim().toUpperCase() ?? '';

    return status.contains('RAIN') ||
        status.contains('WET') ||
        status.contains('WATER') ||
        status.contains('PUDDLE');
  }

  /// Parses JSON telemetry received from the ESP32.
  static StickData? fromJson(Map<String, dynamic> json) {
    try {
      return StickData(
        front: _toInt(json['front_cm']),
        left: _toInt(json['left_cm']),
        right: _toInt(json['right_cm']),

        rain: _parseRain(json),
        sos: _toBool(json['sos']),

        // The current firmware telemetry does not necessarily
        // provide a separate fall field. Do not invent one.
        fall: _toBool(json['fall']),

        // The current firmware does not report battery percentage.
        battery: _toInt(json['battery'], fallback: -1),

        terrain: _parseTerrain(json['terrain']),
        alert: _toInt(json['alert_level'], fallback: 0),

        rainAdc: _toInt(json['rain_adc']),
        rainMv: _toInt(json['rain_mv']),
        rainStatus: json['rain_status']?.toString() ?? 'UNKNOWN',

        mpuOk: _toBool(json['mpu_ok']),
        pitch: _toDouble(json['pitch']),
        roll: _toDouble(json['roll']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses incoming BLE notification bytes.
  ///
  /// Current ESP32 firmware sends JSON, not the old 12-byte packet.
  static StickData? parse(List<int> bytes) {
    try {
      if (bytes.isEmpty) return null;

      final decoded = utf8.decode(bytes, allowMalformed: false).trim();

      if (decoded.isEmpty) return null;

      final dynamic json = jsonDecode(decoded);

      if (json is! Map<String, dynamic>) return null;

      return fromJson(json);
    } catch (_) {
      return null;
    }
  }
}

class Incident {
  Incident({
    required this.type,
    required this.time,
    required this.detail,
    this.lat,
    this.lng,
  });

  final IncidentType type;
  final DateTime time;
  final String detail;
  final double? lat, lng;

  Map<String, dynamic> toJson() => {
        't': type.index,
        'time': time.millisecondsSinceEpoch,
        'd': detail,
        'lat': lat,
        'lng': lng,
      };

  factory Incident.fromJson(Map<String, dynamic> j) => Incident(
        type: IncidentType.values[(j['t'] as int).clamp(0, 3)],
        time: DateTime.fromMillisecondsSinceEpoch(j['time'] as int),
        detail: j['d'] as String,
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
      );
}

class Contact {
  Contact({required this.name, required this.phone});

  final String name, phone;

  Map<String, dynamic> toJson() => {'n': name, 'p': phone};

  factory Contact.fromJson(Map<String, dynamic> j) =>
      Contact(name: j['n'] as String, phone: j['p'] as String);
}

/// Keeps digits and '+'; a bare 10-digit number is assumed to be Indian (+91).
String normalisePhone(String raw) {
  final s = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  if (RegExp(r'^\d{10}$').hasMatch(s)) return '+91$s';
  return s;
}

String fmtTime(DateTime t) {
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];

  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final ap = t.hour < 12 ? 'AM' : 'PM';

  return '${t.day} ${m[t.month - 1]}, $h:${t.minute.toString().padLeft(2, '0')} $ap';
}
