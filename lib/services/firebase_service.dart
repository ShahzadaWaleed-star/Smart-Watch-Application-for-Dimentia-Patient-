import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FirebaseService {
  static bool isReady = false;

  static FirebaseFirestore get firestore => FirebaseFirestore.instance;

  static Future<void> initialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      isReady = true;
    } catch (_) {
      // If initialization fails, check if an app was already initialized
      isReady = Firebase.apps.isNotEmpty;
    }
  }

  static Future<String> getOrCreatePatientId(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final savedPatientId = prefs.getString('patientId');
    if (savedPatientId != null && savedPatientId.trim().isNotEmpty) {
      return savedPatientId.trim();
    }

    if (!context.mounted) return '';

    final controller = TextEditingController();
    final patientId = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Patient ID'),
          content: TextField(
            controller: controller,
            autofocus: true,
            minLines: 1,
            decoration: const InputDecoration(
              labelText: 'Shared patientId',
              hintText: 'Enter the caregiver patientId',
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () {
                final value = controller.text.trim();
                if (value.isNotEmpty) {
                  Navigator.of(dialogContext).pop(value);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    final value = patientId?.trim() ?? '';
    await prefs.setString('patientId', value);
    return value;
  }

  static Future<String> getPatientName(String patientId) async {
    if (patientId.isEmpty || !isReady) return 'Friend';

    try {
      final snapshot = await firestore.collection('patients').doc(patientId).get();
      final data = snapshot.data();
      final name = data?['name'] ?? data?['patientName'] ?? data?['firstName'];
      if (name is String && name.trim().isNotEmpty) {
        return name.trim();
      }
    } catch (_) {
      // Friendly fallback keeps the patient screen usable offline.
    }

    return 'Friend';
  }

  static Future<bool> logSosIncident({
    required String patientId,
    double? latitude,
    double? longitude,
    String? emergencyPhone,
    String status = 'requested',
  }) async {
    if (!isReady || patientId.isEmpty) return false;

    try {
      await firestore.collection('incidents').doc(patientId).collection('log').add({
        'type': 'sos',
        'lat': latitude,
        'lng': longitude,
        'status': status,
        'emergencyPhone': emergencyPhone,
        'timestamp': FieldValue.serverTimestamp(),
        'createdAtDevice': DateTime.now().toIso8601String(),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> writeLocation({
    required String patientId,
    required double latitude,
    required double longitude,
  }) async {
    if (!isReady) return;

    await firestore.collection('locations').doc(patientId).set({
      'lat': latitude,
      'lng': longitude,
      'timestamp': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<QuerySnapshot<Map<String, dynamic>>> getReminderItems(String patientId) async {
    if (!isReady) {
      throw StateError('Firebase is not initialized');
    }

    return firestore.collection('reminders').doc(patientId).collection('items').get();
  }

  static Future<void> acknowledgeReminder(String patientId, String reminderId) async {
    if (!isReady) return;

    await firestore.collection('reminders').doc(patientId).collection('items').doc(reminderId).set({
      'acknowledged': true,
      'acknowledgedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
