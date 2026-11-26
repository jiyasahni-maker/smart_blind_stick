import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

class Store {
  late SharedPreferences _p;
  String userName = '';
  List<Contact> contacts = [];
  List<Incident> incidents = [];
  bool voiceAlerts = true;
  bool buzzer = true;
  double speechRate = 0.5;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    userName = _p.getString('name') ?? '';
    voiceAlerts = _p.getBool('voice') ?? true;
    buzzer = _p.getBool('buzzer') ?? true;
    speechRate = _p.getDouble('rate') ?? 0.5;
    contacts = _decode<Contact>(_p.getString('contacts'), Contact.fromJson);
    incidents = _decode<Incident>(_p.getString('incidents'), Incident.fromJson);
  }

  List<T> _decode<T>(String? s, T Function(Map<String, dynamic>) f) {
    if (s == null) return [];
    try {
      return (jsonDecode(s) as List).map((e) => f(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSettings() async {
    await _p.setString('name', userName);
    await _p.setBool('voice', voiceAlerts);
    await _p.setBool('buzzer', buzzer);
    await _p.setDouble('rate', speechRate);
  }

  Future<void> saveContacts() =>
      _p.setString('contacts', jsonEncode(contacts.map((c) => c.toJson()).toList()));

  Future<void> saveIncidents() =>
      _p.setString('incidents', jsonEncode(incidents.map((i) => i.toJson()).toList()));
}
