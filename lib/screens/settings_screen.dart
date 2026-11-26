import 'package:flutter/material.dart';
import '../controller.dart';
import '../models.dart';
import '../speech.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _name = TextEditingController(text: app.store.userName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _addContact() async {
    final n = TextEditingController();
    final p = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add emergency contact'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: n, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
          TextField(
            controller: p,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone number'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    final phone = normalisePhone(p.text);
    if (ok == true && n.text.trim().isNotEmpty && phone.length >= 10) {
      app.addContact(Contact(name: n.text.trim(), phone: phone));
      app.reply('Contact ${n.text.trim()} saved.');
    } else if (ok == true) {
      app.reply('Contact not saved. Please enter a name and a valid phone number.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final s = app.store;
        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _name,
                style: const TextStyle(fontSize: 20),
                decoration: const InputDecoration(
                  labelText: 'Your name (used in emergency messages)',
                  border: OutlineInputBorder(),
                ),
                onChanged: app.setUserName,
              ),
              const SizedBox(height: 24),
              const Text('Emergency contacts', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              if (s.contacts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No contacts yet. SOS and fall alerts cannot be sent without one.', style: TextStyle(fontSize: 18)),
                ),
              for (var i = 0; i < s.contacts.length; i++)
                ListTile(
                  title: Text(s.contacts[i].name, style: const TextStyle(fontSize: 20)),
                  subtitle: Text(s.contacts[i].phone, style: const TextStyle(fontSize: 18)),
                  trailing: IconButton(
                    tooltip: 'Remove ${s.contacts[i].name}',
                    iconSize: 32,
                    icon: const Icon(Icons.delete),
                    onPressed: () => app.removeContact(i),
                  ),
                ),
              if (s.contacts.length < 5)
                FilledButton.icon(
                  onPressed: _addContact,
                  icon: const Icon(Icons.person_add, size: 32),
                  label: const Text('Add emergency contact'),
                ),
              const Divider(height: 40),
              SwitchListTile(
                title: const Text('Voice alerts', style: TextStyle(fontSize: 20)),
                subtitle: const Text('Spoken obstacle, rain and battery alerts. Emergencies are always spoken.'),
                value: s.voiceAlerts,
                onChanged: app.setVoiceAlerts,
              ),
              SwitchListTile(
                title: const Text('Stick buzzer', style: TextStyle(fontSize: 20)),
                subtitle: const Text('Sound on the stick itself'),
                value: s.buzzer,
                onChanged: app.setStickBuzzer,
              ),
              const SizedBox(height: 8),
              const Text('Speech speed', style: TextStyle(fontSize: 20)),
              Slider(
                value: s.speechRate.clamp(0.3, 0.8),
                min: 0.3,
                max: 0.8,
                divisions: 5,
                label: '${(s.speechRate * 100).round()}%',
                semanticFormatterCallback: (v) => '${(v * 100).round()} percent',
                onChanged: app.setSpeechRate,
              ),
              FilledButton.tonal(
                onPressed: () => app.speech.say(
                  'This is how alerts will sound. Obstacle ahead, 40 centimetres.',
                  prio: Prio.urgent,
                  force: true,
                ),
                child: const Text('Test voice'),
              ),
            ],
          ),
        );
      },
    );
  }
}
