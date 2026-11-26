import 'package:flutter/material.dart';
import '../controller.dart';
import '../models.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  IncidentType? _filter; // null = all

  IconData _icon(IncidentType t) => switch (t) {
        IncidentType.obstacle => Icons.warning_amber,
        IncidentType.fall => Icons.personal_injury,
        IncidentType.rain => Icons.water_drop,
        IncidentType.sos => Icons.sos,
      };

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear all history?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Clear all')),
        ],
      ),
    );
    if (ok == true) {
      app.clearIncidents();
      app.reply('History cleared.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final items = app.incidents.where((i) => _filter == null || i.type == _filter).toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Incident history'),
            actions: [
              IconButton(
                tooltip: 'Read last incidents aloud',
                iconSize: 32,
                icon: const Icon(Icons.volume_up),
                onPressed: app.readHistory,
              ),
              IconButton(
                tooltip: 'Clear history',
                iconSize: 32,
                icon: const Icon(Icons.delete_outline),
                onPressed: app.incidents.isEmpty ? null : _confirmClear,
              ),
            ],
          ),
          body: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  for (final t in <IncidentType?>[null, ...IncidentType.values])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(t == null ? 'All' : t.label, style: const TextStyle(fontSize: 18)),
                        selected: _filter == t,
                        onSelected: (_) => setState(() => _filter = t),
                      ),
                    ),
                ]),
              ),
              Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('No incidents recorded', style: TextStyle(fontSize: 22)))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final it = items[i];
                          final loc = it.lat == null ? '' : ' Location recorded.';
                          return Semantics(
                            label: '${it.type.spoken}. ${it.detail}. ${fmtTime(it.time)}.$loc',
                            excludeSemantics: true,
                            child: ListTile(
                              minVerticalPadding: 12,
                              leading: Icon(_icon(it.type), size: 36),
                              title: Text('${it.type.label}: ${it.detail}', style: const TextStyle(fontSize: 20)),
                              subtitle: Text(
                                '${fmtTime(it.time)}${it.lat == null ? '' : '\n${it.lat!.toStringAsFixed(5)}, ${it.lng!.toStringAsFixed(5)}'}',
                                style: const TextStyle(fontSize: 16),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
