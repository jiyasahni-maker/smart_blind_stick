import 'package:flutter/material.dart';
import 'controller.dart';
import 'screens/emergency_overlay.dart';
import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartStickApp());
}

class SmartStickApp extends StatefulWidget {
  const SmartStickApp({super.key});
  @override
  State<SmartStickApp> createState() => _SmartStickAppState();
}

class _SmartStickAppState extends State<SmartStickApp> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    app.init().whenComplete(() {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    // High-contrast dark theme, large touch targets, respects system text size.
    const scheme = ColorScheme.dark(
      primary: Colors.yellow,
      onPrimary: Colors.black,
      secondary: Colors.cyanAccent,
      surface: Colors.black,
      error: Colors.redAccent,
    );
    return MaterialApp(
      title: 'Smart Stick',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: Colors.black,
        appBarTheme: const AppBarTheme(
            backgroundColor: Colors.black,
            titleTextStyle: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Colors.white)),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 72),
            textStyle:
                const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
        ),
        textTheme: const TextTheme(
            bodyMedium: TextStyle(fontSize: 18),
            titleMedium: TextStyle(fontSize: 20)),
      ),
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [child!, if (_ready) const EmergencyOverlay()],
      ),
      home: _ready
          ? const HomeScreen()
          : Scaffold(
              body: Center(
                child: Semantics(
                  label: 'Starting Smart Stick. Please wait.',
                  child: const CircularProgressIndicator(),
                ),
              ),
            ),
    );
  }
}
