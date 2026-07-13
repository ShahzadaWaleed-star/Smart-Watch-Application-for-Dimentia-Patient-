import 'dart:async';
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_service.dart' as memor_aid;

class LocationService {
  static Timer? _foregroundTimer;

  static Future<void> initializeBackgroundLocation() async {
    if (kIsWeb) return;

    final service = FlutterBackgroundService();

    try {
      await service.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: _onBackgroundStart,
          autoStart: false,
          isForegroundMode: true,
          notificationChannelId: 'memoraid_location',
          initialNotificationTitle: 'MemorAid Patient',
          initialNotificationContent: 'Sharing location with caregiver',
          foregroundServiceNotificationId: 1001,
          foregroundServiceTypes: [AndroidForegroundType.location],
        ),
        iosConfiguration: IosConfiguration(
          autoStart: false,
          onForeground: _onBackgroundStart,
        ),
      );
    } catch (_) {
      // Initialization error handled to prevent app crash
    }
  }

  static Future<Position> getCurrentPosition() async {
    await _ensureLocationPermission();
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 12));
  }

  static Future<Position?> getBestEffortPosition() async {
    try {
      return await getCurrentPosition();
    } catch (_) {
      try {
        return Geolocator.getLastKnownPosition();
      } catch (_) {
        return null;
      }
    }
  }

  static Future<void> startActiveLocationUpdates(String patientId) async {
    if (patientId.isEmpty) return;

    try {
      await _ensureLocationPermission();

      // Give some time for notification channel and permissions to settle
      await Future.delayed(const Duration(milliseconds: 500));

      // Start background service if not running
      final service = FlutterBackgroundService();
      if (!(await service.isRunning())) {
        await service.startService();
      }
    } catch (e) {
      debugPrint('Error starting location service: $e');
    }

    await _writeCurrentLocation(patientId);
    _foregroundTimer?.cancel();
    _foregroundTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _writeCurrentLocation(patientId);
    });
  }

  static Future<void> _writeCurrentLocation(String patientId) async {
    try {
      final position = await getCurrentPosition();
      await memor_aid.FirebaseService.writeLocation(
        patientId: patientId,
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (_) {
      // Location updates are best-effort and retry every 30 seconds.
    }
  }

  static Future<void> _ensureLocationPermission() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw const LocationServiceDisabledException();
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw const PermissionDeniedException('Location permission denied');
    }
  }
}

@pragma('vm:entry-point')
void _onBackgroundStart(ServiceInstance service) {
  DartPluginRegistrant.ensureInitialized();

  Timer.periodic(const Duration(seconds: 30), (_) async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final prefs = await SharedPreferences.getInstance();
      final patientId = prefs.getString('patientId');
      if (patientId == null || patientId.isEmpty) return;

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      await memor_aid.FirebaseService.writeLocation(
        patientId: patientId,
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (_) {
      // Keep the service alive; the next tick can succeed.
    }
  });
}
