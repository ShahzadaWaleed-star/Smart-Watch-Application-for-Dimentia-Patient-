import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'screens/home_screen.dart';
import 'services/firebase_service.dart';
import 'services/location_service.dart';
import 'services/reminder_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // The app can still open so setup screens/docs are reachable.
  }

  try {
    await FirebaseService.initialize();
    await ReminderService.initializeNotifications();
    await LocationService.initializeBackgroundLocation();
  } catch (_) {
    // If some services fail to initialize, we still want to show the UI
  }

  runApp(const MemorAidPatientApp());
}

class MemorAidPatientApp extends StatelessWidget {
  const MemorAidPatientApp({super.key});

  @override
  Widget build(BuildContext context) {
    const calmBlue = Color(0xFF2F80ED);

    return MaterialApp(
      title: 'MemorAid Patient',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFEFF6FF),
        colorScheme: ColorScheme.fromSeed(
          seedColor: calmBlue,
          primary: calmBlue,
          secondary: const Color(0xFF0F9F9A),
          error: const Color(0xFFD94B4B),
          surface: Colors.white,
        ),
        fontFamily: 'Roboto',
        textTheme: const TextTheme(
          bodyLarge: TextStyle(fontSize: 18),
          bodyMedium: TextStyle(fontSize: 18),
          titleMedium: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            textStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
