import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';

import 'firebase_service.dart';

class PatientReminder {
  const PatientReminder({required this.id, required this.message});

  final String id;
  final String message;
}

class ReminderService {
  static final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();

  static Future<void> initializeNotifications() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings();
    const settings = InitializationSettings(android: androidSettings, iOS: iosSettings);

    try {
      await _notifications.initialize(settings: settings);
      final androidPlugin = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();

      // Explicitly create the notification channel for the background location service.
      // This prevents the "Bad notification for startForeground" crash on Android 14.
      const locationChannel = AndroidNotificationChannel(
        'memoraid_location',
        'Location Service',
        description: 'Used for background location sharing',
        importance: Importance.max,
      );
      await androidPlugin?.createNotificationChannel(locationChannel);
    } catch (_) {
      // Notification support varies on web/desktop during development.
    }
  }

  static Future<void> scheduleDailyReminders(String patientId) async {
    if (patientId.isEmpty) return;

    final snapshot = await FirebaseService.getReminderItems(patientId).catchError((_) => null);
    if (snapshot == null) return;
    var notificationId = 2000;

    for (final doc in snapshot.docs) {
      final data = doc.data();
      final message = (data['message'] ?? data['text'] ?? data['title'])?.toString();
      final time = data['time']?.toString();
      if (message == null || message.trim().isEmpty) continue;

      await _notifications.show(
        id: notificationId++,
        title: 'MemorAid Reminder',
        body: message.trim(),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'memoraid_reminders',
            'MemorAid reminders',
            channelDescription: 'Daily reminders for the patient',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        payload: '${doc.id}|${time ?? ''}',
      );
    }
  }

  static Future<PatientReminder?> nextDueReminder(String patientId) async {
    final snapshot = await FirebaseService.getReminderItems(patientId).catchError((_) => null);
    if (snapshot == null) return null;
    final now = DateTime.now();
    final todayKey = DateFormat('yyyy-MM-dd').format(now);
    final currentMinutes = now.hour * 60 + now.minute;

    for (final doc in snapshot.docs) {
      final data = doc.data();
      if (data['acknowledged'] == true && data['acknowledgedDate'] == todayKey) {
        continue;
      }

      final message = (data['message'] ?? data['text'] ?? data['title'])?.toString().trim();
      if (message == null || message.isEmpty) continue;

      final time = data['time']?.toString();
      if (time == null || !_isDue(time, currentMinutes)) continue;

      return PatientReminder(id: doc.id, message: message);
    }

    return null;
  }

  static bool _isDue(String time, int currentMinutes) {
    final parts = time.split(':');
    if (parts.length < 2) return false;

    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return false;

    final reminderMinutes = hour * 60 + minute;
    return currentMinutes >= reminderMinutes && currentMinutes <= reminderMinutes + 2;
  }
}
