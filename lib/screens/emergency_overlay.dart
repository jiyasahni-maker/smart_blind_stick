import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import '../controller.dart';
import '../emergency.dart';

/// Full-screen emergency UI. During the countdown the WHOLE screen is one
/// giant "cancel" button, so it can be hit (or double-tapped under TalkBack)
/// without looking.
class EmergencyOverlay extends StatelessWidget {
  const EmergencyOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app.emergency,
      builder: (context, _) {
        final e = app.emergency;
        if (e.phase == EmergencyPhase.idle) return const SizedBox.shrink();
        final countdown = e.phase == EmergencyPhase.countdown;
        return Positioned.fill(
          child: Material(
            color: countdown ? Colors.red.shade900 : Colors.green.shade900,
            child: SafeArea(child: countdown ? _Countdown(e) : _Active(e)),
          ),
        );
      },
    );
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown(this.e);
  final EmergencyManager e;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '${e.status}. Cancel alert. Double tap anywhere to cancel.',
      child: InkWell(
        onTap: e.cancel,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(e.status.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: Colors.white)),
              const SizedBox(height: 16),
              const Text('Sending alert in', style: TextStyle(fontSize: 22, color: Colors.white)),
              Text('${e.secondsLeft}',
                  style: const TextStyle(fontSize: 120, fontWeight: FontWeight.bold, color: Colors.white)),
              const SizedBox(height: 16),
              const Text('TAP ANYWHERE TO CANCEL\nor say "cancel"',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.yellow)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Active extends StatelessWidget {
  const _Active(this.e);
  final EmergencyManager e;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text(e.status,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white)),
          const SizedBox(height: 4),
          Text(Platform.isIOS
                  ? 'On iPhone, each message must be sent manually from the Messages composer.'
                  : 'Location updates are sent every 2 minutes while the alert is active.',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, color: Colors.white)),
          const SizedBox(height: 16),
          Expanded(
            flex: 3,
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                onPressed: e.markSafe,
                child: const Text('I AM SAFE', style: TextStyle(fontSize: 40)),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            flex: 2,
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: e.callFirstContact,
                child: const Text('CALL CONTACT'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
