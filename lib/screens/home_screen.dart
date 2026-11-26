import 'package:flutter/material.dart';
import '../ble_service.dart';
import '../controller.dart';
import '../emergency.dart';
import '../models.dart';
import 'history_screen.dart';
import 'settings_screen.dart';

Color levelColor(int l) => switch (l) {
      4 => Colors.redAccent,
      3 => Colors.deepOrangeAccent,
      2 => Colors.amber,
      1 => Colors.lightGreenAccent,
      _ => Colors.greenAccent,
    };

String levelWord(int l) => switch (l) {
      4 => 'critical',
      3 => 'danger',
      2 => 'warning',
      1 => 'caution',
      _ => 'clear',
    };

String linkText(LinkState s) => switch (s) {
      LinkState.connected => 'Stick connected',
      LinkState.connecting => 'Connecting to stick',
      LinkState.scanning => 'Searching for stick',
      LinkState.bluetoothOff => 'Bluetooth is off',
      LinkState.disconnected => 'Stick not connected',
    };

String _alertLabel(int level) => switch (level) {
      5 => 'SOS active',
      4 => 'Critical obstacle',
      3 => 'Danger',
      2 => 'Warning',
      1 => 'Caution',
      _ => 'No active alert',
    };

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app, app.ble.state]),
      builder: (context, _) {
        final d = app.latest;
        final link = app.ble.state.value;
        final live = link == LinkState.connected;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Smart Stick'),
            actions: [
              IconButton(
                tooltip: 'Incident history',
                iconSize: 32,
                icon: const Icon(Icons.history),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
              ),
              IconButton(
                tooltip: 'Settings',
                iconSize: 32,
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Semantics(
                      container: true,
                      label: linkText(link),
                      excludeSemantics: true,
                      child: Card(
                        color: live ? Colors.green.shade800 : Colors.grey.shade800,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(children: [
                            Icon(live ? Icons.bluetooth_connected : Icons.bluetooth_searching, size: 36),
                            const SizedBox(width: 12),
                            Text(linkText(link), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                          ]),
                        ),
                      ),
                    ),
                    Row(children: [
                      Expanded(child: _DistanceTile('Left', d.left, live, side: true)),
                      Expanded(child: _DistanceTile('Front', d.front, live)),
                      Expanded(child: _DistanceTile('Right', d.right, live, side: true)),
                    ]),
                    Row(children: [
                      Expanded(child: _InfoTile(Icons.battery_std, 'Battery', !live ? '—' : (d.battery < 0 ? 'N/A' : '${d.battery}%'), !live ? 'unknown' : (d.battery < 0 ? 'not available' : '${d.battery} percent'))),
                      Expanded(child: _InfoTile(Icons.water_drop, 'Water contact', !live ? '—' : (d.rain ? 'DETECTED' : 'Dry'), !live ? 'unknown' : (d.rain ? 'detected on sensor' : 'sensor dry'))),
                    ]),
                    _InfoTile(Icons.terrain, 'Terrain', !live ? '—' : d.terrainLabel, !live ? 'unknown' : d.terrainLabel),
                    _InfoTile(Icons.notifications_active, 'Hardware alert', !live ? '—' : _alertLabel(d.alert), !live ? 'unknown' : _alertLabel(d.alert)),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => app.reply(app.statusText()),
                      icon: const Icon(Icons.record_voice_over, size: 32),
                      label: const Text('Read status aloud'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
                      onPressed: () => app.emergency.trigger(EmergencyKind.sos),
                      icon: const Icon(Icons.sos, size: 36),
                      label: const Text('SOS (5 second countdown)'),
                    ),
                    if (app.lastHeard.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text('You said: "${app.lastHeard}"', style: const TextStyle(fontSize: 16, color: Colors.white70)),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    height: 110,
                    child: FilledButton.icon(
                      onPressed: app.talk,
                      icon: Icon(app.listening ? Icons.hearing : Icons.mic, size: 48),
                      label: Text(app.listening ? 'Listening…' : 'Tap and speak', style: const TextStyle(fontSize: 28)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DistanceTile extends StatelessWidget {
  const _DistanceTile(this.label, this.cm, this.live, {this.side = false});
  final String label;
  final int cm;
  final bool live;
  final bool side;

  @override
  Widget build(BuildContext context) {
    final l = live ? obstacleLevel(cm, side: side) : 0;
    final value = !live ? '—' : (cm < 0 ? 'Clear' : '$cm cm');
    final spoken = !live
        ? 'unknown'
        : (cm < 0 ? 'clear' : '$cm centimetres, ${levelWord(l)}');
    return Semantics(
      label: '$label: $spoken',
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.all(4),
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          color: live ? levelColor(l) : Colors.grey.shade800,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(children: [
          Text(label, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: live ? Colors.black : Colors.white)),
          Text(value, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: live ? Colors.black : Colors.white)),
          Text(live ? levelWord(l).toUpperCase() : '', style: const TextStyle(fontSize: 14, color: Colors.black)),
        ]),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile(this.icon, this.title, this.value, this.spoken);
  final IconData icon;
  final String title, value, spoken;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$title: $spoken',
      excludeSemantics: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(icon, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 16, color: Colors.white70)),
                Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
